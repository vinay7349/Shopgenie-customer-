import '../features/nearby_shops/services/location_service.dart';
import '../models/store_item.dart';
import 'shopping_planner.dart';

List<StoreItem> sortByShoppingLocation(
  List<StoreItem> shops,
  DeviceLocation? location,
) {
  if (location == null) return shops;
  final origin =
      (id: '', latitude: location.latitude, longitude: location.longitude);
  final distances = {
    for (final shop in shops)
      if (shop.lat != null && shop.lng != null)
        shop.id: haversineKm(
            origin, (id: shop.id, latitude: shop.lat!, longitude: shop.lng!)),
  };
  final ordered = [...shops]..sort((a, b) {
      final order = (distances[a.id] ?? double.infinity)
          .compareTo(distances[b.id] ?? double.infinity);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
  return [
    for (final shop in ordered)
      shop.copyWith(
          distance: distances[shop.id] == null
              ? ''
              : '${distances[shop.id]!.toStringAsFixed(1)} km straight-line'),
  ];
}
