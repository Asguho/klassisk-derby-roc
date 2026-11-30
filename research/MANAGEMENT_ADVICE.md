# Conditional advice from a current management state

`derby advise data/management-advice.txt` evaluates the current manager's legal action sequences, applies each candidate to the actual holdings, lets the remaining managers act, and plays the current race and all subsequent races through terminal settlement. It takes no random opening deal. Three fixed policies govern the other players and later decisions by the current player. It ranks plans by the focal seat's terminal win utility, with fractional credit for tied winners. It reports a conditional policy comparison, not an equilibrium or a certified optimal plan.

The header is `advice RACE CURRENT_STARTER SEED TRIALS_PER_PLAN MAX_PLANS strict|UNMARKED_MULTIPLIER`. Use race numbers 2–10, because the selected game profile has no regular management before race one. A zero plan limit evaluates every representative. A positive limit includes passing, then takes a seeded subset of the remaining legal successors before observing any rollout. The inventory lists physical shares and jockeys, and shared rules collapse exchangeable physical copies and identical completed successors. Horses retain their separate identities. Each single action and permitted ordered pair uses the same sequential legality checks as actual play. Existing management action types are retained when testing affordability and remaining actions.

After the header, use these rows:

| Row | Meaning |
|---|---|
| `policies shares cash horses` | Three continuation policies, in seat order. The available names are cash, shares, horses and adaptive. |
| `toto-strip as-laid` | The game driver's as-laid, upright and historical strip options are supported. |
| `order 2 0` | Remaining management turns starting with the focal actor. This list must be the suffix of the clockwise order from the current race starter. |
| `used buy` | A space-separated list of distinct regular actions already used by the focal actor. Leave the row empty after “used” at the start of a turn. |
| `toto 60000` | Actual current Toto balance. |
| `seat 12000 4000 1` | Cash, principal debt and number of Toto shares. Supply three seat rows in seat order. |
| `companies - 2 - - - -` | Owners of jockey service, stable, insurer, trainer, private bank and agency in this order. A hyphen means bank/unowned. |
| `bonds - -` and `jockeys - - - - -` | Owners of the two bonds and five star jockeys. |
| `horse 0 0 1 0` | Horse ID in HorseData.all, owner, wins and sickness (0 or 1). Omitted horses are in the bank with zero wins and healthy. Supply bank-held horses with wins explicitly. |
| `illness-card auto` | Auto retains card 7 if any horse is sick, clear requires no sick horses, and held permits keeping the card even if its drawer had no idle horse. |

The phase is after the previous race was settled, before entry, insurance and personal bets. The available race decks are freshly shuffled under the historical boundary convention. The illness card, if retained, stays outside the pile until the new start. All known prior wins, ownership and cash belong to the supplied state. The parser checks age-specific individual win-count reachability, total wins across completed races, debt and unique company restrictions. It does not prove global reachability of every cash/inventory combination.

Every candidate is evaluated on the same fresh bank of pseudorandom trial streams. For each plan the tool reports final win utility and mean net wealth over all samples when all finish. When paths end on an unresolved rule or bankruptcy, that path has a possible utility in [0,1]. Its value remains unresolved; the all-trial point estimate and mean wealth then become null. Recommendations compare the conservative sampled lower mean, number of frontiers, then accumulated wealth, then plan length. The full reason histogram accompanies each candidate. If every trial of every plan is unresolved, no recommendation is made.

The reported 95% intervals cover all tested actor-plan win means simultaneously under independent sampling. With K tested plans and n trials per plan, the radius is at least sqrt(log(40K)/(2n)), applied to sampled lower and upper means, then clipped to [0,1]. The code rounds the logarithm upward using powers of two. Common random numbers across plans preserve this union bound. The intervals do not quantify edition uncertainty or protect against an improvement among omitted plans. When very few samples are requested they can span the entire range.

A regression checks a final position where no horse can meet the win requirement. A buyer can turn a losing three-way share tie into sole plurality immediately before liquidation. The shared ten-race continuation agrees with the separate cancelled-race exact subgame on the benefit of the share. Other tests check turn order, duplicate action types, the first-race restriction and held sickness. Run `scripts/roc test src/ManagementAdvice.roc`.

## Race-nine comparison

The sample input has seat 0 holding Caruso and Avalon, 12,000 cash, 4,000 debt and one Toto share. Seat 1 has two shares, the pot is 60,000, and the sampled opponents use cash and horses policies. The races remain stochastic. Each plan changes the actual inventory and available cash before registration for races nine and ten. The unmarked-multiplier scenario in this example is 2.

The experiment enumerated 409 legal sequences, retaining 138 representative successors. Each was sampled 128 times. On seed 202311 the sampled preference was to sell Avalon and buy Solitude (win utility 0.4336, estimated final wealth 138,174 kr.). Buying a share scored 0.3984 with **higher** estimated wealth of 143,309 kr. Passing scored 0.2969. A second independent bank of 128 seeds, initialized at 570319, again ranked the horse exchange first (0.3984), followed by 0.3906 for the next plan. Passing scored 0.3203 in that run. The simultaneous interval for the leading plan on the first bank was [0.246, 0.621]. This comparison does not certify the exchange against buying a share. The competing plans' wealth and winning probability rankings differ in the first sample.

Both complete rankings are in `benchmarks/management-advice.json`. To reproduce the second bank, change only the planning seed in the header of the example file. The unchanged number of tested candidates in both runs matters because sampling a fresh **subset of plans** would conflate changes in selection with changes in estimated continuation values.

## Every legal plan and its change versus passing

`./derby actions data/management-advice.txt` returns one row for every legal physical sequence, in engine order. The first row ends the turn immediately. Subsequent rows include single actions and every feasible ordered pair of different types. The first action may finance the second. A positive plan cap still applies to the older `management-advice` command. The `actions` command includes the entire menu at any cap. Each buy or sale identifies the asset, physical slot, and price paid or received at that point in the sequence. Borrowing and repayment identify the amount and resulting debt. [Management input](../data/management-advice.txt) · [Table implementation](../src/ManagementTable.roc)

All plans use the same trial seeds. Each trial compares that plan's terminal win utility with the same seat's utility after passing, with all subsequent players following the supplied policies. The difference is measured in **percentage points**. One player's strategy for later turns is held fixed along with the other two players' strategies. This is an estimate of the value of the current commitment. It gives no guarantee about opponents who subsequently change policy.

The table retains every asset slot even when two have the same purchase price or function. It evaluates an exact physical successor just once. Two action sequences qualify for this reuse only when they produce identical cash, debt, bank counter-entry and stock at every slot after the current manager's turn ends. From the common initial state of these bank-only trades this fixes title ownership and all other persistent world fields. A completed buy-and-sell that restores the exact pass successor has a zero paired difference with zero uncertainty under this model.

| JSON field | Meaning |
|---|---|
| `reference_id`, `recommended_id` | Pass has ID 0. With complete observations, the recommendation maximizes sampled winning probability, using sampled wealth for a tie. It can be null when unresolved paths prevent ranking. |
| `recommendation_basis`, `compatible_best_ids` | An empirical recommendation can have competitors with overlapping simultaneous intervals. Every row whose upper bound reaches the largest lower bound remains compatible with first place. |
| `legal_action_count`, `distinct_evaluated_successors` | Counts of physical legal sequences and distinct exact successors used for evaluations. |
| `label`, `moves`, `after_plan` | Readable ordered transactions, typed machine moves and resulting cash, principal and share count. |
| `win_probability`, `win_interval` | Sampled mean terminal utility and simultaneous 95% interval in [0,1]. |
| `delta_pp`, `delta_interval_pp`, `paired_standard_error_pp` | Paired mean difference from pass, simultaneous 95% interval, and sample standard error. All three use percentage points. |
| `sample_win_bounds`, `sample_delta_bounds_pp` | Identification bounds over this sample before accounting for sampling uncertainty. The per-trial ranges are [0,1] for an unresolved utility and [−1,1] for the difference of two unresolved utilities. |
| `unresolved_trials`, `unresolved_pairs`, `frontier_reasons` | Counts and causes of unresolved values. A point estimate is null when a needed terminal utility is missing. An exactly identical pass successor has known zero difference even on a shared frontier. |
| `expected_final_wealth_kr`, `wealth_sixths_sum_resolved` | Mean marked final wealth when all outcomes are known, and integer numerator accumulated on resolved trials. |

With K displayed physical plans and n independent trial streams, use ε ≥ sqrt(log(80K)/(2n)). Each level interval expands its sample bounds by ε, and each difference interval expands by 200ε percentage points. This applies Hoeffding's inequality to bounded independent trial outcomes and Bonferroni across the lower and upper endpoints of both families. Correlation among action rows from the paired seeds is allowed. Exact successor aliases narrow their difference from pass by identity. Empirical paired standard errors use the observed trial-by-trial differences with Bessel's correction. They are reported separately from the distribution-free intervals. Interpreting the statistical intervals treats the pseudorandom streams as independent trials.

On the supplied race-nine example, 409 physical plans map to 208 exact successors. All seven available Toto share slots remain separate buy actions, and 33 plans, including pass itself, restore the pass successor. With 128 trials per successor at the example's historical 2× unmarked-band setting, the best observed plan sells Avalon for 5,000 kr and buys Solitude for 5,000 kr. Its 43.359375% sampled win utility exceeds the 29.6875% pass value by 13.671875 percentage points. The paired standard error is 6.365 pp. The simultaneous difference interval of [−26.635, 53.978] pp includes zero. This run cannot establish that the exchange improves on passing. The strict odds setting uses the player's confirmed zero payouts. [Roc regression fixtures](../src/ManagementAdvice.roc)

`./derby actions data/early-management-actions.txt` runs a conditional nine-race continuation starting at race two under strict odds. The input specifies the post-settlement balances and one previous winner. A complete opening history for that economic state is unverified. Wall time and memory depend on the number of distinct successor states, sample count and policies. [Early fixture](../data/early-management-actions.txt) · [Native benchmark](../benchmarks/early-management-table.json)
