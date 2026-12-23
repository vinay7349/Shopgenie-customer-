import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../widgets/location_selector_sheet.dart';
import 'customer_activity_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../features/nearby_shops/services/location_service.dart';
import '../models/product_item.dart';
import '../providers/auth_provider.dart';
import '../services/customer_api.dart';
import '../services/shop_service.dart';
import '../widgets/customer_action.dart';
import '../widgets/bag_quantity_dialog.dart';
import '../models/smart_bag_item.dart';
import '../models/store_item.dart';
import '../models/user_role.dart';
import '../widgets/custom_bottom_nav_bar.dart';
import 'ai_scan_screen.dart';
import 'bag_screen.dart';
import 'feed_screen.dart';
import 'home_screen.dart';
import 'map_screen.dart';
import 'profile_screen.dart';
import 'shop_detail_screen.dart';
import 'search_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onLogin;
  final VoidCallback onRegister;
  final VoidCallback? onLogout;

  const MainNavigationScreen({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
    required this.onLogin,
    required this.onRegister,
    this.onLogout,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  UserRole _userRole = UserRole.shopper;
  int _currentTab = 0; // 0: Home, 1: Map, 2: AI Scan, 3: Search, 4: Smart Bag
  String _currentLocation = 'Select location';
  Map<String, dynamic>? _shoppingLocation;
  final _locationStorage = const FlutterSecureStorage();
  StoreItem? _selectedStore;
  int? _activeFeedTab; // null if not in feed, 0: Feed, 1: Offers
  int? _feedTabBeforeShop;
  bool _isProfileOpen = false;

  final List<SmartBagItem> _cartItems = [];

  int get _cartCount => _cartItems.fold(0, (sum, i) => sum + i.quantity);

  final _customerApi = CustomerApi();
  DeviceLocation? _preferredLocation;
  bool _bagBusy = false;
  int _hiddenBagCount = 0;
  String _restoredSearch = '';

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated) _restorePreferredLocation();
    final intent = auth.completedIntent;
    auth.completedIntent = null;
    final tab = intent?['tab'];
    _restoredSearch = intent?['query'] as String? ?? '';
    if (tab is int && tab >= 0 && tab <= 4) _currentTab = tab;
    if (auth.isAuthenticated) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        if (intent != null) {
          try {
            await applyCustomerAction(intent);
            if (mounted) _toast('Saved to your account.');
            final shopId = intent['shop'];
            if (shopId is String) {
              final shop = await ShopService.fetchShopById(shopId);
              if (mounted) setState(() => _selectedStore = shop);
            }
          } catch (_) {
            if (mounted) _toast('Could not finish saving. Please retry.');
          }
        }
        if (!mounted) return;
        await _loadCustomerData();
      });
    }
  }

  Future<void> _loadCustomerData() async {
    await Future.wait([
      _changeCart(() async {}),
      _restorePreferredLocation(),
    ]);
  }

  String get _locationKey =>
      'shopping_location_${context.read<AuthProvider>().user?.id ?? 'guest'}';

  Future<void> _restorePreferredLocation() async {
    final key = _locationKey;
    try {
      final stored = await _locationStorage.read(key: key);
      if (!mounted || _locationKey != key || _shoppingLocation != null) return;
      if (stored != null) {
        final decoded = jsonDecode(stored);
        if (decoded is Map<String, dynamic>) {
          _setPreferredLocation(decoded);
          return;
        }
      }
      if (!context.read<AuthProvider>().isAuthenticated) return;
      final response =
          await _customerApi.request('/locations/?preferred=true') as Map;
      final locations =
          (response['results'] as List).cast<Map<String, dynamic>>();
      final preferred =
          locations.where((location) => location['preferred'] == true);
      if (mounted && _locationKey == key && _shoppingLocation == null) {
        _setPreferredLocation(preferred.isEmpty ? null : preferred.first);
      }
    } catch (_) {
      // Public map browsing remains available.
    }
  }

  void _setPreferredLocation(Map<String, dynamic>? row) {
    if (!mounted) return;
    final lat = double.tryParse(row?['latitude'].toString() ?? '');
    final lng = double.tryParse(row?['longitude'].toString() ?? '');
    if (row != null &&
        (lat == null ||
            lng == null ||
            !lat.isFinite ||
            !lng.isFinite ||
            lat.abs() > 90 ||
            lng.abs() > 180 ||
            (row['address']?.toString().trim().isEmpty ?? true))) return;
    setState(() {
      _shoppingLocation = row;
      _preferredLocation = lat == null || lng == null
          ? null
          : DeviceLocation(latitude: lat, longitude: lng);
      final address = row?['address'] as String?;
      _currentLocation =
          row?['short_address'] as String? ?? address ?? 'Select location';
    });
  }

  Future<void> _selectShoppingLocation() async {
    final auth = context.read<AuthProvider>();
    final selection = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .92),
      builder: (_) => LocationSelectorSheet(
        selected: _shoppingLocation,
        authenticated: auth.isAuthenticated,
        onManageSaved: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => CustomerActivityScreen(
              section: ActivitySection.locations,
              onPreferredLocation: _persistShoppingLocation,
            ),
          ),
        ),
      ),
    );
    if (mounted && selection != null) await _persistShoppingLocation(selection);
  }

  Future<void> _persistShoppingLocation(Map<String, dynamic>? row) async {
    _setPreferredLocation(row);
    if (row != null && !identical(_shoppingLocation, row)) return;
    try {
      if (row == null) {
        await _locationStorage.delete(key: _locationKey);
      } else {
        await _locationStorage.write(key: _locationKey, value: jsonEncode(row));
      }
    } catch (_) {
      if (mounted) _toast('Location selected for this session only.');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _changeCart(Future<void> Function() update) async {
    final auth = context.read<AuthProvider>();
    final account = auth.user?.id;
    if (_bagBusy || account == null || !auth.isAuthenticated) return;
    _bagBusy = true;
    try {
      await update();
      final data = await _customerApi.request('/shopping-list/') as Map;
      final rows = (data['items'] as List).cast<Map<String, dynamic>>();
      if (!mounted || auth.user?.id != account || !auth.isAuthenticated) return;
      setState(() {
        _cartItems.clear();
        _hiddenBagCount = data['hidden_item_count'] as int;
        for (final row in rows) {
          final p =
              ProductItem.fromJson(row['product'] as Map<String, dynamic>);
          _cartItems.add(SmartBagItem(
            id: p.id,
            storeId: p.storeId,
            storeName: p.storeName,
            name: p.name,
            price: p.price,
            image: p.imageUrl,
            stock: p.stock,
            quantity: row['quantity'] as int,
          ));
        }
      });
    } catch (error) {
      if (mounted && auth.user?.id == account) {
        _toast(error is CustomerApiException
            ? error.message
            : 'Could not load your shopping list. Try reopening it.');
      }
    } finally {
      _bagBusy = false;
    }
  }

  Future<void> _onAddToCart(SmartBagItem item) async {
    final saved = await showBagQuantity(
      context,
      productId: item.id,
      onAdd: (quantity) async {
        if (!context.read<AuthProvider>().isAuthenticated) {
          await performCustomerAction(context,
              resource: 'shopping-list',
              id: item.id,
              tab: _currentTab,
              quantity: quantity,
              query: _currentTab == 3 ? _restoredSearch : null,
              shopId: _selectedStore?.id);
          return false;
        }
        await _customerApi.request('/shopping-list/${item.id}/',
            method: 'POST', body: {'quantity': quantity});
        return true;
      },
    );
    if (!mounted || saved != true) return;
    await _changeCart(() async {});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Added to your Smart Bag.'),
      action: SnackBarAction(
          label: 'View Smart Bag',
          onPressed: () {
            setState(() {
              _selectedStore = null;
              _currentTab = 4;
            });
          }),
    ));
  }

  void _incrementCartItem(SmartBagItem item) => _changeCart(() async {
        await _customerApi.request('/shopping-list/${item.id}/',
            method: 'POST', body: {'quantity': 1});
      });

  void _decrementCartItem(SmartBagItem item) => _changeCart(() async {
        await _customerApi.request('/shopping-list/${item.id}/',
            method: 'PATCH');
      });

  void _clearCart() => _changeCart(() async {
        await _customerApi.request('/shopping-list/', method: 'DELETE');
      });

  bool get _hasInternalBackState =>
      _selectedStore != null ||
      _isProfileOpen ||
      _activeFeedTab != null ||
      _currentTab != 0;

  void _handleBack() {
    if (_selectedStore != null) {
      setState(() {
        _selectedStore = null;
        if (_feedTabBeforeShop != null) {
          _activeFeedTab = _feedTabBeforeShop;
          _feedTabBeforeShop = null;
        }
      });
      return;
    }

    if (_isProfileOpen) {
      setState(() => _isProfileOpen = false);
      return;
    }

    if (_activeFeedTab != null) {
      setState(() => _activeFeedTab = null);
      return;
    }

    if (_currentTab != 0) {
      setState(() => _currentTab = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_hasInternalBackState,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _hasInternalBackState) {
          _handleBack();
        }
      },
      child: _buildScreen(context),
    );
  }

  Widget _buildScreen(BuildContext context) {
    // 1. Shopper sub-screens overlay (shop detail, feed/offers, profile)
    if (_selectedStore != null) {
      return ShopDetailScreen(
        store: _selectedStore!,
        onBack: () {
          _handleBack();
        },
        onStartScan: () {
          setState(() {
            _selectedStore = null;
            _feedTabBeforeShop = null;
            _activeFeedTab = null;
            _currentTab = 2; // switch to AI Scan
          });
        },
        onAddToCart: (item) {
          _onAddToCart(item);
        },
      );
    }

    if (_activeFeedTab != null) {
      return Scaffold(
        body: FeedScreen(
          initialTabIndex: _activeFeedTab!,
        ),
        bottomNavigationBar: CustomBottomNavBar(
          currentIndex: _currentTab,
          cartCount: _cartCount,
          onTabSelected: (tab) {
            setState(() {
              _activeFeedTab = null;
              _feedTabBeforeShop = null;
              _currentTab = tab;
            });
          },
        ),
      );
    }

    if (_isProfileOpen) {
      return ProfileScreen(
        userRole: _userRole,
        themeMode: widget.themeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
        onLogin: widget.onLogin,
        onRegister: widget.onRegister,
        onPreferredLocation: _persistShoppingLocation,
        onLogout: () {
          setState(() {
            _cartItems.clear();
            _hiddenBagCount = 0;
            _preferredLocation = null;
            _shoppingLocation = null;
            _currentLocation = 'Select location';
          });
          widget.onLogout?.call();
        },
        onRoleChanged: (role) {
          setState(() {
            _userRole = role;
          });
        },
        onBack: () {
          setState(() {
            _isProfileOpen = false;
          });
        },
      );
    }

    // 2. Main 5-Tab Shopper View
    Widget bodyContent;
    switch (_currentTab) {
      case 0:
        bodyContent = HomeScreen(
          shoppingLocation: _preferredLocation,
          currentLocation: _currentLocation,
          userRole: _userRole,
          onLocationChanged: _selectShoppingLocation,
          onRoleChanged: (newRole) {
            setState(() {
              _userRole = newRole;
            });
          },
          onSelectStore: (store) {
            setState(() {
              _selectedStore = store;
            });
          },
          onOpenScanner: () {
            setState(() {
              _currentTab = 2; // AI Scan
            });
          },
          onOpenMap: () {
            setState(() {
              _currentTab = 1;
            });
          },
          onOpenSearch: () {
            setState(() {
              _currentTab = 3;
            });
          },
          onOpenFeed: () {
            setState(() {
              _feedTabBeforeShop = null;
              _activeFeedTab = 0;
            });
          },
          onOpenOffers: () {
            setState(() {
              _feedTabBeforeShop = null;
              _activeFeedTab = 1;
            });
          },
          onOpenProfile: () {
            setState(() {
              _isProfileOpen = true;
            });
          },
        );
        break;

      case 1:
        bodyContent = MapScreen(
          preferredLocation: _preferredLocation,
          currentLocation: _currentLocation,
          onSelectStore: (store) {
            setState(() {
              _selectedStore = store;
            });
          },
          onOpenScanner: () {
            setState(() {
              _currentTab = 2; // AI Scan
            });
          },
        );
        break;

      case 2:
        bodyContent = AiScanScreen(
          onProductScanned: _onAddToCart,
          preferredLocation: _preferredLocation,
          onSearch: () => setState(() => _currentTab = 3),
          onOpenShop: (store) {
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (routeContext) => ShopDetailScreen(
                  store: store,
                  onBack: () => Navigator.pop(routeContext),
                  onStartScan: () => Navigator.pop(routeContext),
                  onAddToCart: _onAddToCart,
                ),
              ),
            );
          },
        );
        break;

      case 3:
        bodyContent = SearchScreen(
          shoppingLocation: _preferredLocation,
          initialQuery: _restoredSearch,
          onQueryChanged: (query) => _restoredSearch = query,
          onSelectStore: (store) {
            setState(() {
              _selectedStore = store;
            });
          },
          onAddToCart: (item) {
            _onAddToCart(item);
          },
        );
        break;

      case 4:
        if (!context.watch<AuthProvider>().isAuthenticated) {
          bodyContent = Scaffold(
            appBar: AppBar(title: const Text('Shopping List')),
            body: Center(
                child: FilledButton(
                    onPressed: widget.onLogin,
                    child: const Text('Continue with Google'))),
          );
          break;
        }
        bodyContent = BagScreen(
          cartItems: _cartItems,
          hiddenItemCount: _hiddenBagCount,
          onIncrement: _incrementCartItem,
          onDecrement: _decrementCartItem,
          onClearCart: _clearCart,
          preferredLocation: _preferredLocation,
          onRefresh: () => _changeCart(() async {}),
          onGoToSearch: () => setState(() => _currentTab = 3),
          onGoToScan: () {
            setState(() {
              _currentTab = 2; // AI Scan
            });
          },
        );
        break;

      default:
        bodyContent = const SizedBox.shrink();
    }

    return Scaffold(
      body: bodyContent,
      bottomNavigationBar: CustomBottomNavBar(
        currentIndex: _currentTab,
        cartCount: _cartCount,
        onTabSelected: (tab) {
          if (tab == 4) _changeCart(() async {});
          setState(() {
            _selectedStore = null;
            _activeFeedTab = null;
            _feedTabBeforeShop = null;
            _isProfileOpen = false;
            _currentTab = tab;
          });
        },
      ),
    );
  }
}
