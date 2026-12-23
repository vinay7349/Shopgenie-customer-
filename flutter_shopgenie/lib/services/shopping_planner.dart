import 'dart:math' as math;

typedef BudgetLine = ({String id, int price, int quantity, int priority});
typedef BudgetPlan = ({int cost, int score, Map<String, int> quantities});
typedef ShoppingStop = ({String id, double latitude, double longitude});

/// Prices and budget are integer paise. A plan only proposes existing lines.
BudgetPlan planBudget(List<BudgetLine> lines, int budget) {
  if (budget < 0 ||
      lines.any(
          (line) => line.price < 0 || line.quantity < 0 || line.priority < 1)) {
    throw ArgumentError('Invalid budget or shopping line.');
  }
  var plans = <int, BudgetPlan>{
    0: (cost: 0, score: 0, quantities: {}),
  };
  for (final line in lines) {
    var remaining = line.quantity;
    for (var bundle = 1; remaining > 0; bundle *= 2) {
      final quantity = math.min(bundle, remaining);
      remaining -= quantity;
      final extraCost = line.price * quantity;
      final extraScore = line.priority * quantity;
      final candidates = Map<int, BudgetPlan>.of(plans);
      for (final previous in plans.values) {
        final cost = previous.cost + extraCost;
        final score = previous.score + extraScore;
        if (cost > budget || score <= (candidates[cost]?.score ?? -1)) continue;
        candidates[cost] = (
          cost: cost,
          score: score,
          quantities: {
            ...previous.quantities,
            line.id: (previous.quantities[line.id] ?? 0) + quantity,
          },
        );
      }
      final costs = candidates.keys.toList()..sort();
      plans = {};
      var best = -1;
      for (final cost in costs) {
        final candidate = candidates[cost]!;
        if (candidate.score <= best) continue;
        plans[cost] = candidate;
        best = candidate.score;
        if (plans.length > 50000) {
          throw const FormatException(
              'This budget is too large for an on-device plan.');
        }
      }
    }
  }
  return plans.values.last;
}

double haversineKm(ShoppingStop from, ShoppingStop to) {
  const radians = math.pi / 180;
  final deltaLat = (to.latitude - from.latitude) * radians;
  final deltaLng = (to.longitude - from.longitude) * radians;
  final a = math.pow(math.sin(deltaLat / 2), 2) +
      math.cos(from.latitude * radians) *
          math.cos(to.latitude * radians) *
          math.pow(math.sin(deltaLng / 2), 2);
  return 6371 * 2 * math.asin(math.sqrt(a.clamp(0, 1)));
}

List<ShoppingStop> nearestNeighborRoute(
  ShoppingStop origin,
  List<ShoppingStop> stops,
) {
  final remaining = List<ShoppingStop>.of(stops);
  final route = <ShoppingStop>[];
  var current = origin;
  while (remaining.isNotEmpty) {
    var bestIndex = 0;
    var bestDistance = haversineKm(current, remaining.first);
    for (var index = 1; index < remaining.length; index++) {
      final distance = haversineKm(current, remaining[index]);
      if (distance < bestDistance ||
          (distance == bestDistance &&
              remaining[index].id.compareTo(remaining[bestIndex].id) < 0)) {
        bestIndex = index;
        bestDistance = distance;
      }
    }
    current = remaining.removeAt(bestIndex);
    route.add(current);
  }
  return route;
}

/// Larger coverage and shorter distance improve the score.
/// Normalization is relative to the farthest visible shop.
double balancedShopScore({
  required int shopUnits,
  required int totalUnits,
  required double distance,
  required double maxDistance,
}) =>
    0.65 * (totalUnits == 0 ? 0 : shopUnits / totalUnits) +
    0.35 * (maxDistance == 0 ? 1 : 1 - distance / maxDistance);
