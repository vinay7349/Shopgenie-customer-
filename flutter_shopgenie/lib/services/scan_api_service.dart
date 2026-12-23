import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

import '../models/scan_result.dart';
import 'api_config.dart';

enum ScanErrorKind { invalidImage, unavailable, network, busy }

class ScanApiException implements Exception {
  const ScanApiException({required this.kind, required this.message});

  final ScanErrorKind kind;
  final String message;
}

class ScanApiService {
  ScanApiService._();

  static const _maxBytes = 5 * 1024 * 1024;
  static const _timeout = Duration(seconds: 45);

  /// This public catalog endpoint supports guests and signed-in shoppers.
  /// Personal actions use CustomerApi and its separate account credential.
  static Future<ScanResponse> scan({
    required XFile image,
    double? latitude,
    double? longitude,
    double radiusKm = 5,
  }) async {
    final client = http.Client();
    try {
      return await _send(
        client,
        image,
        latitude: latitude,
        longitude: longitude,
        radiusKm: radiusKm,
      ).timeout(_timeout);
    } on TimeoutException {
      throw const ScanApiException(
        kind: ScanErrorKind.network,
        message: 'The scan took too long. Try this image again.',
      );
    } on http.ClientException {
      throw const ScanApiException(
        kind: ScanErrorKind.network,
        message: 'Cannot reach ShopGenie. Check your connection and retry.',
      );
    } finally {
      client.close();
    }
  }

  static Future<ScanResponse> _send(
    http.Client client,
    XFile image, {
    required double? latitude,
    required double? longitude,
    required double radiusKm,
  }) async {
    final int length;
    final List<int> bytes;
    try {
      length = await image.length();
      bytes = length > 0 && length <= _maxBytes
          ? await image.readAsBytes()
          : const [];
    } on Exception {
      throw const ScanApiException(
        kind: ScanErrorKind.invalidImage,
        message: 'This photo could not be opened. Capture or choose it again.',
      );
    }
    final format = _imageFormat(bytes);
    if (length > _maxBytes || bytes.length > _maxBytes || format == null) {
      throw const ScanApiException(
        kind: ScanErrorKind.invalidImage,
        message: 'Choose a JPEG, PNG, or WebP photo under 5 MB.',
      );
    }

    final request = http.MultipartRequest(
      'POST',
      Uri.parse(ApiConfig.fullUrl('/products/guest-scan/')),
    );
    request.headers['Accept'] = 'application/json';
    request.files.add(http.MultipartFile.fromBytes(
      'image',
      bytes,
      filename: 'scan.${format == 'jpeg' ? 'jpg' : format}',
      contentType: MediaType('image', format),
    ));
    if (latitude != null && longitude != null) {
      request.fields['latitude'] = latitude.toString();
      request.fields['longitude'] = longitude.toString();
    }
    request.fields['radius_km'] = radiusKm.toString();
    final response = await http.Response.fromStream(await client.send(request));
    switch (response.statusCode) {
      case 200:
        return _parse(response.bodyBytes);
      case 400:
      case 413:
      case 415:
        throw const ScanApiException(
          kind: ScanErrorKind.invalidImage,
          message: 'This photo was rejected. Try a clear JPEG, PNG, or WebP.',
        );
      case 429:
        throw const ScanApiException(
          kind: ScanErrorKind.busy,
          message: 'Too many scans in a short time. Wait a moment and retry.',
        );
      default:
        throw const ScanApiException(
          kind: ScanErrorKind.unavailable,
          message: 'Product scanning is temporarily unavailable. Try again.',
        );
    }
  }

  static ScanResponse _parse(List<int> bytes) {
    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is! Map<String, dynamic> || json['found'] is! bool) {
        throw const FormatException();
      }
      final result = ScanResponse.fromJson(json);
      if (result.found && result.product == null) {
        throw const FormatException();
      }
      return result;
    } on FormatException {
      throw const ScanApiException(
        kind: ScanErrorKind.unavailable,
        message: 'ShopGenie returned an incomplete result. Please retry.',
      );
    }
  }

  static String? _imageFormat(List<int> bytes) {
    if (bytes.length < 12) return null;
    if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) return 'jpeg';
    if (bytes[0] == 0x89 &&
        String.fromCharCodes(bytes.getRange(1, 4)) == 'PNG') {
      return 'png';
    }
    if (String.fromCharCodes(bytes.getRange(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.getRange(8, 12)) == 'WEBP') {
      return 'webp';
    }
    return null;
  }
}
