import 'package:flutter_test/flutter_test.dart';
import 'package:shopgenie/services/shopping_planner.dart';

void main() {
  test('bounded budget prefers priority and preserves selected quantities', () {
    final plan = planBudget([
      (id: 'important', price: 3600, quantity: 2, priority: 3),
      (id: 'regular', price: 1300, quantity: 3, priority: 1),
    ], 5000);
    expect(plan.quantities, {'important': 1, 'regular': 1});
    expect(plan.cost, 4900);
    expect(plan.score, 4);
  });

  test('budget handles unstocked, free and unaffordable lines', () {
    final plan = planBudget([
      (id: 'free', price: 0, quantity: 2, priority: 1),
      (id: 'unavailable', price: 0, quantity: 0, priority: 3),
      (id: 'paid', price: 1, quantity: 5, priority: 3),
    ], 0);
    expect(plan.quantities, {'free': 2});
    expect(plan.cost, 0);
  });

  test('nearest neighbor visits each selected shop once', () {
    const origin = (id: '', latitude: 0.0, longitude: 0.0);
    const near = (id: 'near', latitude: 0.0, longitude: 1.0);
    const far = (id: 'far', latitude: 0.0, longitude: 3.0);
    expect(haversineKm(origin, near), closeTo(111.195, .01));
    expect(haversineKm(origin, origin), 0);
    expect(nearestNeighborRoute(origin, [far, near]), [near, far]);
  });

  test('balance weighs fulfillment and distance without comparing prices', () {
    expect(balancedShopScore(shopUnits: 6, totalUnits: 10, distance: 2, maxDistance: 4),
        closeTo(.565, .0001));
  });
}
