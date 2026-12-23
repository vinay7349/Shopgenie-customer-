import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shopgenie/features/nearby_shops/services/location_service.dart';
import 'package:shopgenie/models/store_item.dart';
import 'package:shopgenie/services/customer_geocoding.dart';
import 'package:shopgenie/services/shopping_location_distance.dart';
import 'package:shopgenie/widgets/location_selector_sheet.dart';

void main() {
  test('address lookup preserves locality, city, and PIN and caches repeats', () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.url.path, '/v1/geocode/search');
      expect(request.url.queryParameters['text'], '575001');
      return http.Response(jsonEncode({
        'results': [
          {
            'lat': 12.8, 'lon': 74.8, 'formatted': 'Test area, Test city',
            'suburb': 'Test area', 'city': 'Test city', 'postcode': '575001',
          }
        ],
      }), 200);
    });
    final api = CustomerGeocoding(client: client, apiKey: 'test-key');
    addTearDown(api.close);
    final first = (await api.search('575001')).single;
    expect(first.shortLabel, 'Test area, Test city');
    expect(first.pincode, '575001');
    await api.search('575001');
    expect(requests, 1);
  });

  test('shopping location orders mapped shops and keeps unmapped shops', () {
    StoreItem shop(String id, double? longitude) =>
        StoreItem.fromJson({'id': id, 'name': id, 'latitude': 0, 'longitude': longitude});
    final shops = [shop('far', 2), shop('unknown', null), shop('near', 1)];
    final result = sortByShoppingLocation(shops, const DeviceLocation(latitude: 0, longitude: 0));
    expect(result.map((shop) => shop.id), ['near', 'far', 'unknown']);
    expect(result.first.distance, '111.2 km straight-line');
    expect(result.last.distance, isEmpty);
  });

  testWidgets('guest location selector starts without a shop address list', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LocationSelectorSheet(
        authenticated: false,
        onManageSaved: () {},
      )),
    ));
    expect(find.text('Select Location'), findsOneWidget);
    expect(find.text('Use current location'), findsOneWidget);
    expect(find.text('Choose on map'), findsOneWidget);
    expect(find.text('SHOP ADDRESSES'), findsNothing);
  });
}
