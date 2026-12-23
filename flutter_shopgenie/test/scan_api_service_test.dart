import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shopgenie/services/api_config.dart';
import 'package:shopgenie/services/scan_api_service.dart';

void main() {
  late HttpServer server;
  late Object result;
  late String path;
  late String? authorization;
  late String upload;
  final photo = XFile.fromData(
    Uint8List.fromList([0xff, 0xd8, 0xff, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
    name: 'capture-without-an-extension',
  );

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    ApiConfig.overrideBaseUrl = 'http://127.0.0.1:${server.port}/api';
    server.listen((request) async {
      path = request.uri.path;
      authorization = request.headers.value('authorization');
      upload = await request.cast<List<int>>().transform(latin1.decoder).join();
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(result));
      await request.response.close();
    });
  });

  tearDown(() async {
    ApiConfig.overrideBaseUrl = null;
    await server.close(force: true);
  });

  test(
      'uses public Django multipart and preserves product and shop availability',
      () async {
    result = {
      'found': true,
      'product': {'id': '31', 'name': 'Sample', 'price': 30, 'store_id': '17'},
      'shops': [
        {
          'shop_id': 17,
          'name': 'Sample shop',
          'price': '30.00',
          'stock_quantity': '19',
          'distance_km': 1.5,
        }
      ],
      'scan_time_ms': 1100,
    };
    final response = await ScanApiService.scan(
      image: photo,
      latitude: 12.9,
      longitude: 77.6,
    );
    expect(path, '/api/products/guest-scan/');
    expect(authorization, isNull);
    expect(upload, contains('name="image"; filename="scan.jpg"'));
    expect(upload.toLowerCase(), contains('content-type: image/jpeg'));
    expect(upload, contains('name="latitude"'));
    expect(response.product?.id, '31');
    expect(response.shops.single.stockQuantity, 19);
    expect(response.shops.single.distanceKm, 1.5);
    expect(response.scanTimeMs, 1100);
  });

  test('keeps a real no-match distinct from an invalid response', () async {
    result = {'found': false, 'shops': []};
    final response = await ScanApiService.scan(image: photo);
    expect(response.found, isFalse);
    result = {'found': true, 'product': null};
    await expectLater(
      ScanApiService.scan(image: photo),
      throwsA(isA<ScanApiException>().having(
        (e) => e.kind,
        'kind',
        ScanErrorKind.unavailable,
      )),
    );
  });
}
