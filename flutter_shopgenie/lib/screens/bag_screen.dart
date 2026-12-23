import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../features/nearby_shops/services/location_service.dart';
import '../models/smart_bag_item.dart';
import '../widgets/bag_budget_sheet.dart';
import '../widgets/bag_offers_sheet.dart';
import '../widgets/bag_shop_planner.dart';
import '../theme/app_colors.dart';
import '../widgets/quick_action_cards.dart';
import '../widgets/smart_bag_card.dart';

class BagScreen extends StatelessWidget {
  const BagScreen({
    super.key,
    required this.cartItems,
    this.hiddenItemCount = 0,
    required this.onIncrement,
    required this.onDecrement,
    required this.onClearCart,
    required this.onGoToScan,
    required this.onGoToSearch,
    required this.onRefresh,
    this.preferredLocation,
  });

  final List<SmartBagItem> cartItems;
  final int hiddenItemCount;
  final ValueChanged<SmartBagItem> onIncrement;
  final ValueChanged<SmartBagItem> onDecrement;
  final VoidCallback onClearCart;
  final VoidCallback onGoToScan;
  final VoidCallback onGoToSearch;
  final Future<void> Function() onRefresh;
  final DeviceLocation? preferredLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groups = <String, List<SmartBagItem>>{};
    for (final item in cartItems) {
      groups.putIfAbsent(item.storeId, () => []).add(item);
    }
    final count = cartItems.fold(0, (sum, item) => sum + item.quantity);
    final total = cartItems.fold(0.0, (sum, item) => sum + item.totalPrice);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Bag'),
        actions: [
          if (cartItems.isNotEmpty &&
              !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android)
            IconButton(
              tooltip: 'Share shopping list',
              icon: const Icon(Icons.share_outlined),
              onPressed: () async {
                final text = [
                  'ShopGenie shopping list',
                  for (final item in cartItems)
                    '${item.quantity} × ${item.name} (${item.storeName})',
                  'Estimated total ₹${total.toStringAsFixed(2)}',
                ].join('\n');
                try {
                  await const MethodChannel('shopgenie/customer/share')
                      .invokeMethod<void>('shareShoppingList', text);
                } on PlatformException {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Could not open sharing.')),
                    );
                  }
                }
              },
            ),
          IconButton(
            tooltip: 'Refresh prices and availability',
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh),
          ),
          if (cartItems.isNotEmpty || hiddenItemCount > 0)
            TextButton(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text('Clear shopping list?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        child: const Text('Clear list'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) onClearCart();
              },
              child: const Text('Clear list'),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    theme.brightness == Brightness.light
                        ? AppColors.feedBlueBg
                        : theme.colorScheme.surfaceContainerHighest,
                    theme.scaffoldBackgroundColor,
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: QuickActionCard(
                        label: 'Scan & Add',
                        icon: Icons.auto_awesome,
                        iconColor: AppColors.aiViolet,
                        iconBgColor: const Color(0xFFF3E8FF),
                        onTap: onGoToScan,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: QuickActionCard(
                        label: 'Search & Add',
                        icon: Icons.search,
                        iconColor: AppColors.feedBlue,
                        iconBgColor: AppColors.feedBlueBg,
                        onTap: onGoToSearch,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (cartItems.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.shopping_bag_outlined),
                  title: Text('Your shopping list is empty'),
                  subtitle:
                      Text('Scan or search for a product to get started.'),
                ),
              )
            else
              Card(
                child: ListTile(
                  title: const Text('Estimated total'),
                  subtitle: Text('$count items in ${groups.length} shops'),
                  trailing: Text(
                    '₹${total.toStringAsFixed(2)}',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
            if (cartItems.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.account_balance_wallet_outlined),
                    label: const Text('Budget planner'),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      isScrollControlled: true,
                      constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * .85),
                      builder: (_) => BagBudgetSheet(items: List.of(cartItems)),
                    ),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.local_offer_outlined),
                    label: const Text('In-store offers'),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      builder: (_) => BagOffersSheet(items: List.of(cartItems)),
                    ),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.route_outlined),
                    label: const Text('Shopping optimizer'),
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      showDragHandle: true,
                      isScrollControlled: true,
                      constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(context).height * .85),
                      builder: (_) => BagShopPlanner(
                          items: List.of(cartItems),
                          preferredLocation: preferredLocation),
                    ),
                  ),
                ],
              ),
            if (hiddenItemCount > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                    '$hiddenItemCount saved entries are no longer publicly available.'),
              ),
            for (final items in groups.values) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
                child: Text(
                  items.first.storeName.isEmpty
                      ? 'Shop'
                      : items.first.storeName,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SmartBagCard(
                    item: item,
                    onIncrement: () => onIncrement(item),
                    onDecrement: () => onDecrement(item),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
