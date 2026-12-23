import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../features/nearby_shops/services/location_service.dart';
import '../features/nearby_shops/services/shop_routing.dart';
import '../models/product.dart';
import '../models/scan_result.dart';
import '../models/smart_bag_item.dart';
import '../models/store_item.dart';
import '../services/scan_api_service.dart';
import '../theme/app_colors.dart';
import '../widgets/customer_action.dart';
import '../widgets/customer_scan_camera.dart';

class AiScanScreen extends StatefulWidget {
  const AiScanScreen({
    super.key,
    required this.onProductScanned,
    this.onOpenShop,
    this.onSearch,
    this.preferredLocation,
  });

  final ValueChanged<SmartBagItem> onProductScanned;
  final ValueChanged<StoreItem>? onOpenShop;
  final VoidCallback? onSearch;
  final DeviceLocation? preferredLocation;

  @override
  State<AiScanScreen> createState() => _AiScanScreenState();
}

class _AiScanScreenState extends State<AiScanScreen> {
  final _picker = ImagePicker();
  bool _cameraOpen = false;
  bool _readingGallery = false;
  bool _analyzing = false;
  bool _locating = false;
  bool _compare = false;
  ScanResponse? _response;
  XFile? _lastPhoto;
  String? _error;
  DeviceLocation? _currentLocation;

  DeviceLocation? get _location => _currentLocation ?? widget.preferredLocation;

  void _openCamera() {
    setState(() {
      _cameraOpen = true;
      _lastPhoto = null;
      _response = null;
      _error = null;
    });
  }

  Future<void> _gallery() async {
    if (_readingGallery || _analyzing || _locating) return;
    setState(() => _readingGallery = true);
    try {
      final image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (!mounted || image == null) return;
      await _scan(image);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open the photo. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _readingGallery = false);
    }
  }

  Future<void> _scan(XFile photo) async {
    if (_analyzing) return;
    final location = _location;
    setState(() {
      _cameraOpen = false;
      _analyzing = true;
      _lastPhoto = photo;
      _response = null;
      _error = null;
      _compare = false;
    });
    final elapsed = Stopwatch()..start();
    try {
      final result = await ScanApiService.scan(
        image: photo,
        latitude: location?.latitude,
        longitude: location?.longitude,
      );
      assert(() {
        debugPrint('Customer scan completed: found=${result.found}, '
            'request_ms=${elapsed.elapsedMilliseconds}, '
            'ai_ms=${result.scanTimeMs}');
        return true;
      }());
      if (mounted) setState(() => _response = result);
    } on ScanApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          if (error.kind == ScanErrorKind.invalidImage) _lastPhoto = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not finish the scan. Try again.');
      }
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  Future<void> _useLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final result = await const GeolocatorLocationService()
          .getCurrentLocation()
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (result.location == null) {
        _locationNotice();
      } else {
        setState(() => _currentLocation = result.location);
      }
    } catch (_) {
      if (mounted) _locationNotice();
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _locationNotice() => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Location unavailable. You can still scan products.'),
        ),
      );

  Future<void> _directions(ScanShop shop) async {
    final location = _location;
    try {
      final opened = await launchUrl(
        shopNavigationUrl(
          LatLng(shop.lat!, shop.lng!),
          TravelMode.drive,
          origin: location == null
              ? null
              : LatLng(location.latitude, location.longitude),
        ),
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // A browser or maps app may be unavailable.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open directions.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = _response;
    return Scaffold(
      appBar: AppBar(title: const Text('AI Scan')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              key: ValueKey((_cameraOpen, _analyzing, result != null, _error)),
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              children: [
                if (_cameraOpen)
                  CustomerScanCamera(
                    onConfirm: _scan,
                    onCancel: () => setState(() => _cameraOpen = false),
                  )
                else if (_analyzing)
                  const _ScanNotice(
                    icon: Icons.manage_search_outlined,
                    title: 'Identifying product',
                    message:
                        'Checking the photo against published shop listings.',
                    processing: true,
                  )
                else if (result != null &&
                    result.found &&
                    result.product != null)
                  ..._resultWidgets(result)
                else if (_error != null || result != null) ...[
                  _ScanNotice(
                    icon: _error == null
                        ? Icons.search_off_outlined
                        : Icons.info_outline,
                    title: _error == null
                        ? 'Product not recognized'
                        : 'Could not complete the scan',
                    message: _error ??
                        'Try another angle with good light and the full label visible.',
                  ),
                  const SizedBox(height: 12),
                  if (_error != null && _lastPhoto != null)
                    OutlinedButton.icon(
                      onPressed: () => _scan(_lastPhoto!),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry this photo'),
                    ),
                  _captureActions('Scan again'),
                  if (widget.onSearch != null)
                    TextButton.icon(
                      onPressed: widget.onSearch,
                      icon: const Icon(Icons.search),
                      label: const Text('Search products instead'),
                    ),
                ] else ...[
                  const _ScanNotice(
                    icon: Icons.center_focus_strong_outlined,
                    title: 'Find this product in local shops',
                    message: 'Scan one item with its label facing the camera, '
                        'or choose a clear photo from your gallery.',
                  ),
                  const SizedBox(height: 12),
                  _captureActions('Open camera'),
                  const SizedBox(height: 12),
                  if (_location == null)
                    TextButton.icon(
                      onPressed: _locating ? null : _useLocation,
                      icon: const Icon(Icons.near_me_outlined),
                      label: Text(_locating
                          ? 'Getting location…'
                          : 'Use location for nearby availability'),
                    )
                  else
                    Text(
                      'Showing distances from your selected location.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _captureActions(String label) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: _readingGallery || _locating ? null : _openCamera,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(label),
          ),
          OutlinedButton.icon(
            onPressed: _readingGallery || _locating ? null : _gallery,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(
                _readingGallery ? 'Opening gallery…' : 'Choose from gallery'),
          ),
        ],
      );

  List<Widget> _resultWidgets(ScanResponse result) {
    final product = result.product!;
    final shops = result.shops.toList();
    if (_compare) shops.sort((a, b) => a.price.compareTo(b.price));
    final sourceShop =
        shops.where((shop) => '${shop.shopId}' == product.storeId).firstOrNull;
    return [
      _ProductSummary(
        product: product,
        shop: sourceShop,
        onView: () => _viewProduct(product, sourceShop),
        onSave: () => performCustomerAction(context,
            resource: 'saved-products', id: product.id, tab: 2),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: Text('Shop availability',
                style: Theme.of(context).textTheme.titleMedium),
          ),
          if (shops.length > 1)
            FilterChip(
              label: const Text('Compare prices'),
              selected: _compare,
              onSelected: (value) => setState(() => _compare = value),
            ),
        ],
      ),
      const SizedBox(height: 6),
      if (shops.isEmpty)
        Text(_location == null
            ? 'No current shop availability was returned for this product.'
            : 'No participating shop was found within 5 km.'),
      for (final shop in shops) _shopCard(shop),
      const SizedBox(height: 12),
      if (sourceShop != null && sourceShop.stockQuantity > 0)
        FilledButton.icon(
          onPressed: () =>
              widget.onProductScanned(SmartBagItem.fromProduct(product)),
          icon: const Icon(Icons.shopping_bag_outlined),
          label: const Text('Add to Smart Bag'),
        ),
      OutlinedButton.icon(
        onPressed: _openCamera,
        icon: const Icon(Icons.center_focus_strong_outlined),
        label: const Text('Scan again'),
      ),
    ];
  }

  Widget _shopCard(ScanShop shop) => Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.storefront_outlined),
                title: Row(
                  children: [
                    Flexible(child: Text(shop.name)),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Approved shop',
                      child: Icon(Icons.verified_outlined,
                          size: 16,
                          color: Theme.of(context).colorScheme.primary),
                    ),
                  ],
                ),
                subtitle: Text([
                  shop.stockQuantity > 0 ? 'In stock' : 'Out of stock',
                  if (shop.distanceKm != null)
                    '${shop.distanceKm!.toStringAsFixed(1)} km away',
                ].join(' • ')),
                trailing: Text('₹${shop.price.toStringAsFixed(2)}',
                    style: Theme.of(context).textTheme.titleSmall),
              ),
              Wrap(
                spacing: 4,
                children: [
                  if (widget.onOpenShop != null)
                    TextButton(
                      onPressed: () => widget.onOpenShop!(shop.toStoreItem()),
                      child: const Text('View shop'),
                    ),
                  if (shop.lat != null && shop.lng != null)
                    TextButton.icon(
                      onPressed: () => _directions(shop),
                      icon: const Icon(Icons.directions_outlined),
                      label: const Text('Get directions'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );

  void _viewProduct(Product product, ScanShop? shop) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Product details',
                  style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: 12),
              _ProductSummary(product: product, shop: shop),
              if (shop != null) _shopCard(shop),
              if (shop != null && shop.stockQuantity > 0)
                FilledButton.icon(
                  icon: const Icon(Icons.shopping_bag_outlined),
                  label: const Text('Add to Smart Bag'),
                  onPressed: () {
                    Navigator.pop(sheet);
                    widget.onProductScanned(SmartBagItem.fromProduct(product));
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanNotice extends StatelessWidget {
  const _ScanNotice({
    required this.icon,
    required this.title,
    required this.message,
    this.processing = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool processing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: theme.colorScheme.primaryContainer,
              foregroundColor: theme.colorScheme.primary,
              child: Icon(icon),
            ),
            const SizedBox(height: 14),
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(message, style: theme.textTheme.bodyMedium),
            if (processing) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProductSummary extends StatelessWidget {
  const _ProductSummary({
    required this.product,
    this.shop,
    this.onView,
    this.onSave,
  });

  final Product product;
  final ScanShop? shop;
  final VoidCallback? onView;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const fallback =
        Icon(Icons.shopping_bag_outlined, color: AppColors.primaryGreen);
    final image = product.image;
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        children: [
          ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 52,
                height: 52,
                child: image != null && image.isNotEmpty
                    ? Image.network(image,
                        fit: BoxFit.cover,
                        cacheWidth: 160,
                        errorBuilder: (_, __, ___) => fallback)
                    : fallback,
              ),
            ),
            title: Text(product.name, style: theme.textTheme.titleMedium),
            subtitle: Text([
              if (product.brand.isNotEmpty) product.brand,
              if (product.category.isNotEmpty) product.category,
              if (product.size.isNotEmpty) product.size,
              '₹${(shop?.price ?? product.price).toStringAsFixed(2)}',
            ].join(' • ')),
            trailing: onSave == null
                ? null
                : IconButton(
                    tooltip: 'Save product',
                    onPressed: onSave,
                    icon: const Icon(Icons.bookmark_border),
                  ),
          ),
          if (onView != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: TextButton(
                    onPressed: onView, child: const Text('View product')),
              ),
            ),
        ],
      ),
    );
  }
}
