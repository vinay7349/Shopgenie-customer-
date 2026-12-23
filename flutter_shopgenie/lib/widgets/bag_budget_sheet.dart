import 'package:flutter/material.dart';

import '../models/smart_bag_item.dart';
import '../services/shopping_planner.dart';

class BagBudgetSheet extends StatefulWidget {
  const BagBudgetSheet({super.key, required this.items});

  final List<SmartBagItem> items;

  @override
  State<BagBudgetSheet> createState() => _BagBudgetSheetState();
}

class _BagBudgetSheetState extends State<BagBudgetSheet> {
  final _budget = TextEditingController();
  final _priorities = <String, int>{};
  BudgetPlan? _plan;
  String? _error;

  @override
  void dispose() {
    _budget.dispose();
    super.dispose();
  }

  void _calculate() {
    final amount = double.tryParse(_budget.text.trim());
    if (amount == null || !amount.isFinite || amount < 0 || amount > 1000000) {
      setState(() {
        _plan = null;
        _error = 'Enter a budget between ₹0 and ₹10,00,000.';
      });
      return;
    }
    try {
      final result = planBudget([
        for (final item in widget.items)
          (
            id: item.id,
            price: (item.price * 100).round(),
            quantity: (item.stock?.floor() ?? 0).clamp(0, item.quantity),
            priority: _priorities[item.id] ?? 2,
          ),
      ], (amount * 100).round());
      setState(() {
        _plan = result;
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() {
        _plan = null;
        _error = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      children: [
        Text('Budget planner', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text(
            'Choose priorities to preview a plan using the items and stock in your bag.'),
        const SizedBox(height: 12),
        TextField(
          controller: _budget,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration:
              InputDecoration(labelText: 'Budget (₹)', errorText: _error),
          onChanged: (_) => setState(() {
            _plan = null;
            _error = null;
          }),
        ),
        for (final item in widget.items)
          ListTile(
            title: Text(item.name),
            subtitle: Text(item.storeName),
            trailing: DropdownButton<int>(
              value: _priorities[item.id] ?? 2,
              items: const [
                DropdownMenuItem(value: 1, child: Text('Low')),
                DropdownMenuItem(value: 2, child: Text('Normal')),
                DropdownMenuItem(value: 3, child: Text('High')),
              ],
              onChanged: (value) => setState(() {
                _priorities[item.id] = value!;
                _plan = null;
              }),
            ),
          ),
        FilledButton(onPressed: _calculate, child: const Text('Preview plan')),
        if (plan != null) ...[
          const SizedBox(height: 12),
          Text('Planned total ₹${(plan.cost / 100).toStringAsFixed(2)}'),
          if (plan.quantities.isEmpty)
            const Text('No available items fit this budget.'),
          for (final item in widget.items)
            if (plan.quantities[item.id] case final quantity?)
              Text('${item.name} × $quantity'),
          const Text('Your saved bag is unchanged.'),
        ],
      ],
    );
  }
}
