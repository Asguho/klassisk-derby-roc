# Final management with a guaranteed cancellation

`./derby cancelled data/cancelled-management.txt` solves a deterministic suffix of the ten-race game. It starts after race nine with the supplied remaining regular management turns. A manager can pass or take any legal ordered sequence of one or two different action types. The bank holds all unsold inventory, including horses. Priority is each seat's probability of finishing first, followed by its own terminal wealth. Debt is subtracted, every horse has its marked value, and the historical ordinary-plus-residual Toto liquidation applies. A tied wealth leader receives `1/k`. This is a conditional result under the bank-trading profile. An opening history that realizes the example holdings has not been established.

## Entry condition

Race ten admits only prior winners. Under the documented cancellation-before-registration convention, fewer than two eligible entrants means no fee, wager, draw, purse or marked win. Timings of interest and coupons are selected separately for cancellation. Before accepting the cut, the solver counts every healthy eligible horse across player and bank holdings. If `A` are currently held by players and `B` by the bank, with `m` remaining manager turns that can still buy, the number that can register is at most `A + min(B,m)`. Each newly held eligible horse costs one purchase, the managers cannot create wins, and selling a horse moves it out of players' holdings. We require this upper bound to be at most one. This admits all lines with at most one eligible horse globally. It can also admit a final manager facing several eligible horses still in the bank. The bound is sufficient and may reject states where lack of funding precludes enough entrants. Individual win counts are checked against the programme. The whole joint state remains conditional.

The timing and source conventions are detailed in the [rule register](RULES.md). The search uses shared `Economy.plans`, `Market.install`, `FinancialRaceEnd.cancel`, forced-sale transitions, `FinancialRaceEnd.score_with` and `Scoring`. A voluntary purchase through the bank is the only mechanism for acquiring a bank-held horse in this pre-registration phase. A player who exhausts legal sales and available credit defaults on that invoice. The engine continues with the surviving players. A branch in which every player exits retains an unresolved winner.

## State input

The example lists all mandatory rows. Blank lines and lines beginning with `#` are ignored.

| Row | Interpretation |
|---|---|
| `management N grouped scheduled exclude-jockeys` | Budget in visited states; `raw` keeps every physical plan; `none` suppresses both debt interest and bond coupons on cancellation; `count-jockeys` includes their face value |
| `order 0 1 2` | Remaining public, consecutive management turns in their actual order. Zero through three distinct seat IDs. Earlier managers' effects must already be in the supplied holdings |
| `used buy` | Action types already consumed by the first remaining manager; accepts zero, one or two distinct `buy`, `sell`, `borrow`, `repay` labels |
| `toto 100000` | Endogenous balance carried into this state. No race-ten bets are placed after cancellation |
| `seat 8000 0 1` | Cash, debt and share count; exactly three lines, seats 0, 1, 2 |
| `companies - - - - - -` | Owners in order Jockey-tjenesten, Galopstald, Galopforsikringen, Trænertjenesten, Den private bank, Hesteagenturet. `-` denotes the public bank |
| `bonds - -` and `jockeys - - - - -` | Owners of the 25k and 50k bonds and five star markers, respectively |
| `horse 0 0 1 0` | Horse ID from `HorseData.all`, owner, number of prior wins, illness flag. Unspecified horses are healthy, bank-held and have zero wins |

Personal betting, entry, insurance purchases for an actual race, and jockey assignment are absent because no race can start under the selected cancellation timing. Bilateral private trades are outside this rules profile.

## Compression and bounds

Every child at a manager's decision represents the end of that manager's turn, so the used-type mask is discarded then. Within siblings the other players' holdings are fixed. Group lots with identical asset class, both normal and agency quotes, and eligibility for purchase and sale. Distinct company kinds remain distinct. No more horses can run, so names, age, color and movement programmes can be omitted in this particular suffix. States with the same cash, debt and owned counts in each class have identical bank counts and are isomorphic via permutations of identical physical lots. Bank cash movements within the turn are determined by the manager's change in cash. Shares contribute by count, jockeys and bonds by their distinct valuation classes, and company transfers by kind. Legal actions, all future transfer amounts and final scores are preserved. No money is rounded in the state key.

A further tie between complete plans favors fewer actions, then lexicographic action class order (borrow, repay by remaining balance, buy by lot class, sell by lot class). Lot class order comes from the fixed inventory. Identical physical copies have the same rank. Sorting by original physical slot before resolving a tie could make another indifferent manager's choice depend on a discarded permutation. A single representative of each economically identical successor suffices with class-invariant tie resolution. The raw variant uses the same preferences.

If exact, a child returns three win utilities and three wealths. Within any player decision the greatest child lower utility for the actor can safely discard children whose upper utility is strictly smaller. With several possible optimizers, take the coordinatewise envelope of the survivors and use the greatest lower bound for the actor's coordinate. The components always sum to 6, so each upper bound can additionally be capped at `6 - sum(other lower bounds)`. The complementary lower bound uses the other upper bounds. Unexplored children first receive `[0,6]` in each coordinate. An exact actor action may guarantee a win even while a tied choice's wealth remains unknown. Output then identifies a `certified_primary_action` and leaves `wealth_sixths` null. The full selected principal variation is reported only to the extent justified by both objectives.

## Stage D results

The fixture has a 100,000-kr Toto pot and one share per stable. Cash is (8,000, 5,000, 6,000), debt (0, 0, 2,000). Caruso, held by seat 0, has the only previous win. Seats 1 and 2 own Tristan and Figaro. In the historical cancellation-income profile the optimum changes when a manager has already exhausted a purchase. Each suffix below starts from the same displayed holdings with the specified remaining managers. The two- and one-manager experiments represent their predecessors having passed.

| Remaining managers | Raw settled leaves | Grouped settled leaves | Raw wall s | Grouped wall s | Winner |
|---|---:|---:|---:|---:|---|
| none | 1 | 1 | 0.005 | 0.004 | 0 |
| 2 | 247 | 46 | 0.008 | 0.006 | 2 |
| 1, 2 | 45,017 | 1,668 | 0.621 | 0.041 | 1 |
| 0, 1, 2 | 10,316,842 | 72,102 | 104.33 | 2.07 | 0 |

The full search's raw and grouped solutions agree on every chosen physical action, all three utilities and all three terminal wealths. Seat 0 buys a share. Seat 1 sells Tristan and buys a share with the proceeds. Seat 2 buys a share. Wealths in sixths of a krone are `(236000,206000,198800)`. At a 20,000-node budget, buying a share already certifies seat 0's win. The 10,000-node run still returned the full `[0,1]` for each player. With seat 0's purchase type already consumed, the optimum becomes a pass for seat 0 and a win for seat 1. At pot zero all three sell their existing shares under the selected face-price resale term. If ordinary income is suppressed in the 100,000-kr fixture, seat 1 can borrow and buy without reducing its endpoint through interest.

The group key removes 332,155 equivalent plans at the decision nodes actually reached. It avoids about 99.30% of the raw terminal evaluations in the three-manager run. Native `--opt=speed` timings exclude build time. Linux process RSS was approximately 10–11 MiB; process startup dominates the smallest cases. `scripts/management-benchmark --full-raw` repeats the dense case, validates the compressed answer, and records variants. [Raw results](../benchmarks/cancelled-management.json) · [Node-budget experiment](../benchmarks/cancelled-bounds.csv)

## When the value of a share changes the winner

Use `./derby cancelled data/cancelled-share-contest.txt`. Only seat 2 remains to act, all three have one share and no debt, cash is (6,500, 6,500, 6,000), and no horse qualifies. Use no cancellation interest or coupons, resale at par and the same historical Toto liquidation. For every integral pot `P` in the supported range the optimum is **sell a share when `P < 11000`, buy a share when `P ≥ 11000`**. This is a result for these holdings and options.

- Selling produces wealth 12,000 for the actor. The two rivals have equal wealth `6500 + P/2` under equal residual division. Sale wins strictly exactly when `P < 11000`.
- Keeping one share yields `6000 + P/3` for the actor and `6500 + P/3` for each rival, a loss for every pot.
- After buying a share the actor has cash zero and the unique largest holding. Each rival gets a dividend `d = 100 floor(P/1000)` for `P ≥ 10000` and zero otherwise. The actor collects `P - 2d`. At `P ≥ 11000`, `P - 3d ≥ 0.7P > 6500`; buying wins strictly. For `P < 11000`, buying yields at most `P < 12000` and keeping is also less lucrative than selling.
- No other action can increase relative wealth beyond these choices. Public-bank trades of horses and companies at the actor's budget are at face value with equal terminal marks, and borrowing and repaying leave cash minus debt unchanged in this profile. Neither a bond nor the horse agency is affordable even with one financing action. A jockey bought before cancellation can only reduce wealth. A player may sell then buy but cannot buy twice. These comparisons exhaust the legal plans, independently of the grouped search.

At `P = 12000`, selling yields 12,000 and a loss, holding yields 10,000 and a loss, buying yields **9,600 and a unique win**. This gives a concrete strategic difference between wealth and winning probability. The six equal-score units avoid rounding a tied payout. [Sensitivity grid](../benchmarks/share-contest.csv)

## A missing timing rule can change the winner

In `data/cancelled-coupon.txt` the three players have cash `(26000,1000,25000)` and hold no assets or debt. All horses are bank-held maidens, and seat 2 is the only remaining manager. With interest and coupons on a canceled race, buying the small bond exhausts seat 2's cash and earns the last 2,500-kr coupon. Seat 2 wins with 27,500. Without scheduled income, passing preserves 25,000 and seat 0 wins with 26,000. No accessible discounted horse purchase can exceed that amount because the agency costs 50,000 and a regular manager can buy at most once. Both legal-action searches are exhaustive for the input. Thus the missing 2023 cancellation-income rule changes an optimal decision and seat 2's win probability from zero to one in this conditional position. The example establishes the need for the printed rule before this class can yield a unique official answer.

The sensitivity tables can be regenerated with `scripts/management-benchmark --scan budgets` and `scripts/management-benchmark --scan shares`. The standard management benchmark also asserts the opposite winners under the two coupon conventions.
