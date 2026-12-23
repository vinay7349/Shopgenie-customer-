import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../features/nearby_shops/services/location_service.dart';
import '../features/nearby_shops/services/shop_routing.dart';
import '../models/smart_bag_item.dart';
import '../models/store_item.dart';
import '../services/shop_service.dart';
import '../services/shopping_planner.dart';

class BagShopPlanner extends StatefulWidget {
  const BagShopPlanner(
      {super.key, required this.items, this.preferredLocation});

  final List<SmartBagItem> items;
  final DeviceLocation? preferredLocation;

  @override
  State<BagShopPlanner> createState() => _BagShopPlannerState();
}

enum _Order {
  nearest('Nearest shops'),
  minimum('Minimum shop visits'),
  balanced('Smart Balance'),
  route('Route order');

  const _Order(this.label);
  final String label;
}

class _BagShopPlannerState extends State<BagShopPlanner> {
  late final Future<List<StoreItem>> _shops;
  late DeviceLocation? _location = widget.preferredLocation;
  _Order _order = _Order.minimum;
  bool _locating = false;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    final ids = widget.items.map((item) => item.storeId).toSet();
    _shops = Future.wait(ids.map(ShopService.fetchShopById));
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final result = await const GeolocatorLocationService()
          .getCurrentLocation()
          .timeout(const Duration(seconds: 20));
      if (mounted) {
        setState(() {
          _location = result.location;
          if (_location == null) {
            _locationError = 'Current location unavailable.';
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _locationError = 'Current location unavailable.');
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  ShoppingStop _stop(StoreItem shop) =>
      (id: shop.id, latitude: shop.lat!, longitude: shop.lng!);

  @override
  Widget build(BuildContext context) => SafeArea(
        child: FutureBuilder(
          future: _shops,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                    'Could not load the selected shops. Close the planner and try again.'),
              );
            }
            final shops = snapshot.data;
            if (shops == null) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: LinearProgressIndicator(),
              );
            }
            return _plan(shops);
          },
        ),
      );

  Widget _plan(List<StoreItem> shops) {
    final location = _location;
    final origin = location == null
        ? null
        : (id: '', latitude: location.latitude, longitude: location.longitude);
    final mapped = shops.where((shop) => shop.lat != null && shop.lng != null);
    final distances = {
      if (origin != null)
        for (final shop in mapped) shop.id: haversineKm(origin, _stop(shop)),
    };
    final furthest = distances.values.fold<double>(0, (a, b) => a > b ? a : b);
    final units = <String, int>{};
    for (final item in widget.items) {
      final available = (item.stock?.floor() ?? 0).clamp(0, item.quantity);
      units.update(item.storeId, (count) => count + available,
          ifAbsent: () => available);
    }
    final totalUnits = units.values.fold(0, (a, b) => a + b);
    final ordered = shops.toList();
    if (origin != null && _order == _Order.nearest) {
      ordered.sort((a, b) => (distances[a.id] ?? double.infinity)
          .compareTo(distances[b.id] ?? double.infinity));
    } else if (origin != null && _order == _Order.balanced) {
      double score(StoreItem shop) => balancedShopScore(
            shopUnits: units[shop.id] ?? 0,
            totalUnits: totalUnits,
            distance: distances[shop.id] ?? furthest,
            maxDistance: furthest,
          );
      ordered.sort((a, b) {
        if (distances.containsKey(a.id) != distances.containsKey(b.id)) {
          return distances.containsKey(a.id) ? -1 : 1;
        }
        return score(b).compareTo(score(a));
      });
    } else if (origin != null && _order == _Order.route) {
      final byId = {for (final shop in shops) shop.id: shop};
      ordered
        ..clear()
        ..addAll(nearestNeighborRoute(origin, mapped.map(_stop).toList())
            .map((stop) => byId[stop.id]!))
        ..addAll(shops.where((shop) => !distances.containsKey(shop.id)));
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      children: [
        Text('Shopping optimizer',
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final order in _Order.values)
              ChoiceChip(
                label: Text(order.label),
                selected: _order == order,
                onSelected: (_) => setState(() => _order = order),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_order == _Order.minimum)
          Text(
              '${shops.length} selected shops are needed for your current list. Each product stays with its selected shop.')
        else if (origin == null)
          const Text('Use your location to order the selected shops.')
        else
          const Text(
              'Distances are straight-line estimates. Open directions for a road route.'),
        if (_locationError != null) Text(_locationError!),
        if (origin == null)
          TextButton.icon(
            onPressed: _locating ? null : _locate,
            icon: const Icon(Icons.my_location),
            label: Text(_locating ? 'Getting location…' : 'Use my location'),
          ),
        for (final shop in ordered)
          ListTile(
            leading: const Icon(Icons.storefront_outlined),
            title: Text(shop.name),
            subtitle: Text([
              '${units[shop.id] ?? 0} planned units currently available',
              if (distances[shop.id] case final km?)
                '${km.toStringAsFixed(1)} km',
              if (shop.lat == null || shop.lng == null) 'Location unavailable',
            ].join(' · ')),
            trailing: shop.lat == null || shop.lng == null
                ? null
                : IconButton(
                    tooltip: 'Get directions',
                    icon: const Icon(Icons.directions_outlined),
                    onPressed: () async {
                      try {
                        if (await launchUrl(
                          shopNavigationUrl(
                              LatLng(shop.lat!, shop.lng!), TravelMode.drive),
                          mode: LaunchMode.externalApplication,
                        )) {
                          return;
                        }
                      } catch (_) {
                        // Show the same message when no directions app is available.
                      }
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Could not open directions.')),
                        );
                      }
                    },
                  ),
          ),
      ],
    );
  }
}
