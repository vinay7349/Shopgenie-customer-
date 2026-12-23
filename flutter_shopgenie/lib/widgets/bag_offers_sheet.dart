import 'package:flutter/material.dart';

import '../models/offer_item.dart';
import '../models/smart_bag_item.dart';
import '../services/shop_api_service.dart';

class BagOffersSheet extends StatefulWidget {
  const BagOffersSheet({super.key, required this.items});

  final List<SmartBagItem> items;

  @override
  State<BagOffersSheet> createState() => _BagOffersSheetState();
}

class _BagOffersSheetState extends State<BagOffersSheet> {
  late Future<List<OfferItem>> _offers = _load();

  Future<List<OfferItem>> _load() async {
    final api = ShopApiService();
    try {
      final groups = <String, Set<String>>{};
      for (final item in widget.items) {
        groups.putIfAbsent(item.storeId, () => {}).add(item.id);
      }
      final rows = await Future.wait(groups.entries.map((group) async {
        final offers = await api.fetchOffers(shopId: group.key);
        return offers.where((offer) =>
            offer.productIds.isEmpty ||
            offer.productIds.any(group.value.contains));
      }));
      return rows.expand((group) => group).toList();
    } finally {
      api.close();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _offers,
        builder: (context, snapshot) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text('In-store offers',
                style: Theme.of(context).textTheme.titleLarge),
            const Text(
                'Confirm promotion terms at the shop. Your estimate uses the selling prices.'),
            if (snapshot.hasError)
              TextButton(
                onPressed: () => setState(() => _offers = _load()),
                child: const Text('Could not load offers. Retry'),
              )
            else if (snapshot.data == null)
              const LinearProgressIndicator()
            else if (snapshot.data!.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('No active offers for these shops or products.'),
              )
            else
              for (final offer in snapshot.data!)
                ListTile(
                  leading: const Icon(Icons.local_offer_outlined),
                  title: Text(offer.title),
                  subtitle: Text([
                    offer.storeName,
                    offer.description,
                    offer.validTill,
                    offer.terms,
                  ].where((text) => text.isNotEmpty).join('\n')),
                ),
          ],
        ),
      );
}
