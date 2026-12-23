import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../models/product_item.dart';
import '../providers/auth_provider.dart';
import '../services/api_config.dart';
import '../services/customer_api.dart';

Future<bool?> showBagQuantity(
  BuildContext context, {
  required String productId,
  required Future<bool> Function(int quantity) onAdd,
}) =>
    showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _BagQuantitySheet(productId: productId, onAdd: onAdd),
    );

class _BagQuantitySheet extends StatefulWidget {
  const _BagQuantitySheet({required this.productId, required this.onAdd});

  final String productId;
  final Future<bool> Function(int quantity) onAdd;

  @override
  State<_BagQuantitySheet> createState() => _BagQuantitySheetState();
}

class _BagQuantitySheetState extends State<_BagQuantitySheet> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1');
  final _api = CustomerApi();
  late Future<({ProductItem product, int existing})> _details;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _details = _load();
  }

  Future<({ProductItem product, int existing})> _load() async {
    final id = int.tryParse(widget.productId);
    if (id == null || id < 1) throw const FormatException();
    final signedIn = context.read<AuthProvider>().isAuthenticated;
    final res = await http
        .get(Uri.parse(ApiConfig.fullUrl('/products/$id/')))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw const CustomerApiException('This product is unavailable.', 404);
    }
    final product = ProductItem.fromJson(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
    );
    var existing = 0;
    if (signedIn) {
      final list = await _api.request('/shopping-list/') as Map;
      for (final row in (list['items'] as List).whereType<Map>()) {
        if (row['product']?['id'].toString() == widget.productId) {
          existing = row['quantity'] as int;
          break;
        }
      }
    }
    return (product: product, existing: existing);
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  int get _count => int.tryParse(_quantity.text.trim()) ?? 0;

  int _limit(ProductItem product, int existing) =>
      ((product.inStock ? product.stock.floor() : 0) - existing)
          .clamp(0, (999 - existing).clamp(0, 999));

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final count = _count;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final fresh = await _load();
      if (!mounted) return;
      if (count > _limit(fresh.product, fresh.existing)) {
        setState(() {
          _details = Future.value(fresh);
          _error = 'Current stock cannot cover the combined quantity.';
        });
        return;
      }
      final saved = await widget.onAdd(count);
      if (mounted) Navigator.pop(context, saved);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is CustomerApiException
            ? error.message
            : 'Could not save. Check your connection and retry.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
          child: FutureBuilder(
            future: _details,
            builder: (_, snapshot) => ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(
                  16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
              children: [
                Row(children: [
                  Expanded(
                      child: Text('Add to Smart Bag',
                          style: Theme.of(context).textTheme.titleLarge)),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ]),
                if (snapshot.hasError)
                  TextButton(
                    onPressed: () => setState(() => _details = _load()),
                    child: const Text(
                        'Could not load current product details. Retry'),
                  )
                else if (snapshot.data case final details?)
                  ..._detailsWidgets(details.product, details.existing)
                else
                  const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      );

  List<Widget> _detailsWidgets(ProductItem product, int existing) {
    final limit = _limit(product, existing);
    final unit = product.unit.toUpperCase() == 'PIECE'
        ? 'piece'
        : product.unit.toLowerCase();
    final paise = (product.price * 100).round();
    final stock = product.stock
        .toStringAsFixed(product.stock % 1 == 0 ? 0 : 3)
        .replaceFirst(RegExp(r'(\.\d*?[1-9])0+$'), r'$1');
    const fallback = Icon(Icons.shopping_bag_outlined);
    return [
      Card(
        child: ListTile(
          leading: SizedBox(
            width: 54,
            height: 54,
            child: product.imageUrl == null
                ? fallback
                : Image.network(product.imageUrl!,
                    fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback),
          ),
          title: Text(product.name),
          subtitle: Text([
            product.brand,
            product.size,
            product.storeName,
            '₹${(paise / 100).toStringAsFixed(2)} per $unit',
            product.inStock ? '$stock $unit available' : 'Out of stock',
          ].where((text) => text.isNotEmpty).join(' · ')),
        ),
      ),
      if (existing > 0)
        Text(
            '$existing already in Smart Bag. Adding more will make ${existing + _count} total.'),
      const SizedBox(height: 8),
      Form(
        key: _form,
        child: Row(children: [
          IconButton.outlined(
            tooltip: 'Decrease quantity',
            onPressed: _saving || _count <= 1
                ? null
                : () => setState(() => _quantity.text = '${_count - 1}'),
            icon: const Icon(Icons.remove),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              controller: _quantity,
              enabled: !_saving,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: 'Quantity ($unit)'),
              onChanged: (_) => setState(() => _error = null),
              validator: (_) =>
                  _count < 1 ? 'Enter a whole number above zero.' : null,
            ),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            tooltip: 'Increase quantity',
            onPressed: _saving || _count >= limit
                ? null
                : () => setState(() => _quantity.text = '${_count + 1}'),
            icon: const Icon(Icons.add),
          ),
        ]),
      ),
      if (_count > limit)
        const Text('Insufficient stock for the combined quantity.'),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Estimated item total'),
        trailing: Text('₹${(paise * _count / 100).toStringAsFixed(2)}'),
      ),
      if (_error != null) Text(_error!),
      FilledButton(
        onPressed: _saving || _count < 1 || _count > limit ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Add to Smart Bag'),
      ),
    ];
  }
}
