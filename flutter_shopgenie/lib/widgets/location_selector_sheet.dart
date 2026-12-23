import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../features/nearby_shops/services/location_service.dart';
import '../screens/customer_locations_screen.dart';
import '../services/customer_api.dart';
import '../services/customer_geocoding.dart';

class LocationSelectorSheet extends StatefulWidget {
  const LocationSelectorSheet({
    super.key,
    this.selected,
    required this.authenticated,
    required this.onManageSaved,
  });

  final Map<String, dynamic>? selected;
  final bool authenticated;
  final VoidCallback onManageSaved;

  @override
  State<LocationSelectorSheet> createState() => _LocationSelectorSheetState();
}

class _LocationSelectorSheetState extends State<LocationSelectorSheet> {
  final _geocoding = CustomerGeocoding();
  final _query = TextEditingController();
  late Map<String, dynamic>? _selected = widget.selected;
  late final Future<dynamic>? _saved =
      widget.authenticated ? CustomerApi().request('/locations/') : null;
  List<CustomerAddress> _results = [];
  Timer? _debounce;
  int _request = 0;
  bool _searching = false;
  bool _locating = false;
  bool _permissionUnavailable = false;
  String? _message;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _geocoding.close();
    super.dispose();
  }

  void _search(String input) {
    _debounce?.cancel();
    final request = ++_request;
    final query = input.trim();
    setState(() {
      _results = [];
      _message = null;
      _searching = query.length >= 3;
    });
    if (query.length < 3) return;
    _debounce = Timer(const Duration(milliseconds: 550), () async {
      try {
        final rows = await _geocoding.search(query);
        if (!mounted || request != _request) return;
        setState(() {
          _results = rows;
          if (rows.isEmpty) _message = 'No matching addresses found.';
        });
      } on CustomerGeocodingUnavailable catch (error) {
        if (mounted && request == _request) {
          setState(() => _message = error.message);
        }
      } finally {
        if (mounted && request == _request) setState(() => _searching = false);
      }
    });
  }

  void _select(CustomerAddress address, {LatLng? point}) {
    final coordinates = point ?? address.point;
    _debounce?.cancel();
    _request++;
    _query.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _selected = {
        'address': address.label,
        'short_address': address.shortLabel,
        'latitude': coordinates.latitude,
        'longitude': coordinates.longitude,
        if (address.pincode != null) 'pincode': address.pincode,
      };
      _searching = false;
      _results = [];
      _message = null;
    });
  }

  Future<void> _gps() async {
    setState(() {
      _locating = true;
      _message = null;
    });
    try {
      final result = await const GeolocatorLocationService()
          .getCurrentLocation()
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      final gps = result.location;
      if (gps == null) {
        setState(() {
          _permissionUnavailable =
              result.status == LocationAccessStatus.denied ||
                  result.status == LocationAccessStatus.permanentlyDenied;
          _message = result.status == LocationAccessStatus.serviceDisabled
              ? 'Turn on device location and try again, or choose an address.'
              : 'Current location is unavailable. Search or choose on the map.';
        });
        return;
      }
      final pin = LatLng(gps.latitude, gps.longitude);
      CustomerAddress? address;
      try {
        address = await _geocoding.reverse(pin);
      } on CustomerGeocodingUnavailable {
        // The GPS fix can still center the map.
      }
      if (!mounted) return;
      if (address == null) {
        await _map(initial: {
          'latitude': pin.latitude,
          'longitude': pin.longitude,
          'address': '',
        });
      } else {
        _select(address, point: pin);
      }
    } catch (_) {
      if (mounted)
        setState(() =>
            _message = 'Could not get your location. Search or use the map.');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _map({Map<String, dynamic>? initial}) async {
    final selection = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerLocationEditor(
          location: initial ?? _selected,
          selectOnly: true,
        ),
      ),
    );
    if (mounted && selection != null) setState(() => _selected = selection);
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return SafeArea(
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Row(children: [
              Expanded(
                  child: Text('Select Location',
                      style: Theme.of(context).textTheme.titleLarge)),
              IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close)),
            ]),
            TextField(
              controller: _query,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search area, address or PIN code',
              ),
              onChanged: _search,
            ),
            if (_searching || _locating) const LinearProgressIndicator(),
            for (final address in _results)
              ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(address.label),
                onTap: () => _select(address),
              ),
            ListTile(
              leading: const Icon(Icons.my_location),
              title: const Text('Use current location'),
              onTap: _locating || _permissionUnavailable ? null : _gps,
              trailing: _permissionUnavailable
                  ? TextButton(
                      onPressed: () =>
                          const GeolocatorLocationService().openAppSettings(),
                      child: const Text('Settings'),
                    )
                  : null,
            ),
            ListTile(
              leading: const Icon(Icons.map_outlined),
              title: const Text('Choose on map'),
              onTap: _locating ? null : () => _map(),
            ),
            if (_message != null) Text(_message!),
            if (selected != null)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: const Text('Selected location'),
                  subtitle: Text(selected['address'].toString()),
                ),
              ),
            if (_saved != null)
              FutureBuilder(
                future: _saved,
                builder: (_, snapshot) {
                  final data = snapshot.data;
                  final rows = data is Map ? data['results'] : null;
                  return Column(
                    children: [
                      if (rows is List)
                        for (final row
                            in rows.whereType<Map<String, dynamic>>())
                          ListTile(
                            leading: const Icon(Icons.bookmark_outline),
                            title: Text(row['label'].toString()),
                            subtitle: Text(row['address'].toString()),
                            onTap: () => setState(() => _selected = row),
                          ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onManageSaved();
                        },
                        icon: const Icon(Icons.add_location_alt_outlined),
                        label: const Text('Add or manage saved locations'),
                      ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: selected == null || _locating
                  ? null
                  : () => Navigator.pop(context, selected),
              child: const Text('Confirm Location'),
            ),
            if (_geocoding.isConfigured)
              const Center(child: Text('Address data by Geoapify')),
          ],
        ),
      ),
    );
  }
}
