import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shopgenie/screens/bag_screen.dart';
import 'package:shopgenie/widgets/quick_action_cards.dart';

void main() {
  testWidgets('Smart Bag shows exactly two equal-width quick actions',
      (tester) async {
    var scanned = false;
    var searched = false;
    await tester.pumpWidget(MaterialApp(
      home: BagScreen(
        cartItems: const [],
        onIncrement: (_) {},
        onDecrement: (_) {},
        onClearCart: () {},
        onGoToScan: () => scanned = true,
        onGoToSearch: () => searched = true,
        onRefresh: () async {},
      ),
    ));

    final cards = find.byType(QuickActionCard);
    expect(cards, findsNWidgets(2));
    expect(tester.getSize(cards.first).width, tester.getSize(cards.last).width);
    await tester.tap(find.text('Scan & Add'));
    await tester.tap(find.text('Search & Add'));
    expect(scanned, isTrue);
    expect(searched, isTrue);
  });
}
