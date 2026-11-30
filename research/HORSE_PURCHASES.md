# What is a second horse worth before race two?

Seat 0 could afford ten bank-owned horses after repaying its debt. Buying Rusch for 4,000 kr. produced a higher sample chance of winning the ten-race tournament than passing in both sets of 512 continuations. The independent confirmation estimated **+9.18 percentage points**, with a conservative two-sided 95% interval of **−0.36 to +18.22 points**. The experiment leaves the sign uncertain at that confidence level.

## Position and comparison

Opening seed 194 dealt seat 0 Tristan, seat 1 Isolde and seat 2 Figaro. Race one finished with Isolde winning, the Toto account holding 20,000 kr., Caruso also belonging to seat 1 and Orkan to seat 2. All three seats had zero Toto shares. Seat 0 managed first in race two, repaid its 2,000 kr. debt, and had 8,000 kr. and one regular action left. Seat 1 had 2,700 kr. cash and 4,000 kr. debt, seat 2 had 4,200 kr. cash and 4,000 kr. debt. The game transcript reproduces the deal, draws, complete holdings and prior repayment. This opening had previously been selected for studying a solvent first manager with access to several investments. [Playable input](../data/horse-purchase-race2.training)

The question was whether adding a horse improved the resulting stable's *probability of winning*, including its future eligibility, liquidity, operating costs, stakes and asset sales. Roc evaluated every legal second action. A horse purchase therefore consumes exactly the same management opportunity in every horse arm. At strict betting odds, all 30 actions used the same 512 fresh trial streams per action and ran from the decision through race ten. Seat 0 subsequently followed the Shares policy, seat 1 the Horses policy and seat 2 the Cash policy. All 15,360 continuations reached settlement. The rival who buys horses can respond to the choice through the remaining inventory. [Continuation and pairing](../src/DecisionRollouts.roc) · [Policy definitions](GAMEPLAY.md)

| Action | Cost (kr.) | Win chance | Change vs pass (pp) | Expected final wealth (kr.) |
|---|---:|---:|---:|---:|
| Pass | 0 | 66.60% | 0.00 | 125,114 |
| Rigoletto | 2,000 | 72.46% | +5.86 | 139,349 |
| Rapid | 3,000 | 75.39% | +8.79 | 162,676 |
| Vitesse | 3,000 | 72.75% | +6.15 | 143,007 |
| Comet | 4,000 | 74.22% | +7.62 | 140,818 |
| Rusch | 4,000 | 76.56% | +9.96 | 148,210 |
| Avalon | 5,000 | 73.63% | +7.03 | 141,525 |
| Whispering | 5,000 | 73.73% | +7.13 | 147,841 |
| Solitude | 5,000 | 69.92% | +3.32 | 138,404 |
| Sweet Sue | 5,000 | 67.97% | +1.37 | 127,799 |
| Rose Room | 5,000 | 70.51% | +3.91 | 143,360 |
| Galopstald | 6,000 | 78.91% | +12.30 | 159,520 |
| First Toto share | 6,000 | 73.05% | +6.45 | 141,554 |

The table includes every affordable bank-owned horse. Orkan already belongs to seat 2, leaving two matched-price pairs among the three-year-olds. Rapid and Vitesse each cost 3,000 kr., and Comet and Rusch each cost 4,000 kr. All five four-year-olds cost 5,000 kr. Rapid yielded the largest mean final wealth among horses. Rusch yielded the highest sample winning utility among horses. Buying Galopstald yielded the highest sample winning utility across the full menu. The simultaneous 95% paired intervals in the 30-action table extend roughly 18.76 percentage points to each side of each non-reference change, so these sample orderings do not statistically resolve the best purchase. The full results include these intervals, the number of improved and worsened outcomes, and paired standard errors. [All 30 actions](../benchmarks/horse-purchase-race2.csv)

## Independent check

After the first 512 trials, the only contrast selected for confirmation was Rusch against passing. Before examining the second seed block, the sample count, contrast, 1/4 test fraction and two-sided coverage were fixed. With analysis seed 83,164,729, Rusch won a 75.78% share of first-place utility vs 66.60% on passing. Out of 512 matched continuations, buying improved utility in 137 and reduced it in 89. Both arms finished every trial. These outcomes can include split first places, so counting improved minus worsened trials alone would give a different effect. [Confirmation](../benchmarks/horse-purchase-confirmation.json)

For the confidence calculation let each trial's paired utility difference be D in [−1,1]. To test mean D ≤ x, set Y = (D − x)/(1 + |x|). A product over independent trials of (1 + Y/4) is nonnegative with expectation at most one under the tested null. A product exceeding 40 rejects with one-sided error at most 1/40. The same calculation for −D bounds the other tail. This uses the usual independent-random-stream interpretation of distinct deterministic analysis seeds, with dependence between the two branches of each pair retained.

Only aggregates are required. For |y| ≤ 1 and λ = 1/4, integration of the log derivative gives log(1 + λy) ≥ λy + [λ + log(1 − λ)]y². The sum of D is read from exact integer split-utility totals. The sum of D² is at most the number of trials on which utility changes. Substituting into the centered sum of Y² gives a conservative lower bound on the log product. The script searches a grid with spacing 0.01 percentage points for rejected thresholds. Because the true test product decreases with x, taking the largest lower rejection and its reverse-direction counterpart retains coverage. This confirmation concerns one state, one purchased horse and the named continuation policies.

## Reproduce

```sh
python3 benchmarks/horse_purchases.py --binary /path/to/derby > /tmp/purchases.csv
python3 benchmarks/horse_purchases.py --binary /path/to/derby --confirm
```

Use the release binary or the project launcher. The simulator and action evaluation run in Roc. The helper checks that the menu contains every affordable horse, verifies terminal utility conservation and calculates the independent confidence bounds. Wall times for the two 15,360-continuation calls were 52.05 and 36.49 seconds on the shared x86-64 worker. [Analysis helper](../benchmarks/horse_purchases.py)
