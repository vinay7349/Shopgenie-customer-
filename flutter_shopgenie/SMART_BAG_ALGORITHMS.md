# Smart Bag planner algorithms

The planner reads the authenticated shopping list. Product prices, shop IDs, and stock come from the Django catalog response. The bag contains distinct shop listings. A photograph or similar product name never establishes cross-shop equivalence. Planner previews leave the saved list unchanged.

| Algorithm | Formula and inputs | Output and complexity | Limitation |
| --- | --- | --- | --- |
| Haversine | Given latitude and longitude in radians, a = sin²(Δlat/2) + cos(lat₁)cos(lat₂)sin²(Δlon/2), and d = 2 × 6,371 × asin(√a). | Straight-line distance in km, O(1) per pair. | GPS uncertainty and the spherical Earth approximation affect distance. Road navigation opens separately. |
| Fixed-shop coverage | Each selected listing i has a single eligible shop s(i). Choose the smallest S such that s(i) belongs to S for every selected listing. The exact answer is the set of distinct s(i). Available units per shop sum min(requested units, available units). | Required shop count and availability by shop, O(n) for n bag lines. | A selected listing with insufficient stock remains short. Overlapping set cover requires verified equivalent products in multiple shops. |
| Weighted Sum Model | Score = 0.65 × (shop available units / total available units) + 0.35 × (1 − distance / maximum mapped distance). Zero denominators have explicit fallbacks. | Orders mapped selected shops by score. O(n + m log m) for n lines and m shops. | Weights are UI design choices. Scores are relative to the current bag and mapped shops. |
| Bounded knapsack | Maximize Σ(priorityᵢ × quantityᵢ) subject to Σ(priceᵢ × quantityᵢ) ≤ budget and each quantity capped by requested and available units. Use integer paise, binary quantity bundles, and discard dominated cost-score states. | Proposed quantities and estimated total. If B is the number of bundles and P is the maximum number of retained states, frontier ordering costs O(B × P log P), plus quantity-map copying. | The solver declines overly large frontiers. Priorities of 1, 2, and 3 are per unit. The result is a preview. |
| Nearest Neighbor | Starting at the chosen location, repeatedly select the unvisited mapped shop with minimum Haversine distance from the current stop. | Ordered shop stops, O(m²) time and O(m) space. | Greedy sequencing can miss the shortest full route. Unmapped shops appear after mapped stops. |

## Verification

Run flutter test test/shopping_planner_test.dart. The tests cover a priority-versus-quantity budget choice, stock limits, free and unaffordable items, known Haversine distance, unique route stops, and the weighted score. The focused run covering these tests plus Account & Activity, scan multipart, and storefront regressions passed 14 tests.

Shopping-history frequency and Apriori are pending. A bag entry is evidence of shopping intent. Recommendations based on actual purchases require a separately recorded in-store shopping history, and Apriori needs enough completed lists to support defensible co-occurrence counts.
