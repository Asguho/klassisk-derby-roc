# Certified deck events from the start of race ten

For `data/start.financial`, a depth-20, width-300,000 calculation proves a unique final game winner on **5.22366%** of all permutations of the two fresh decks. The result applies to every continuation policy, including all legal choices on included tip cards. It conditions on the specified holdings, wagers, entrants, starting cursor and rules. It gives no optimal opening move. The certified utility intervals are still wide.

| Seat | Lower bound, approximately | Upper bound, approximately |
| --- | ---: | ---: |
| 0 | 0.0387601 | 0.9865235 |
| 1 | 0.0036790 | 0.9387438 |
| 2 | 0.0097975 | 0.9520712 |

Decimal endpoints are rounded here. The machine result stores exact integers over `20! × 30!` in `benchmarks/economic-loans-wide.jsonl`. The denominator counts every physical deal of both decks. No normalization to accepted paths occurs. Each lower numerator counts deals on which that seat wins strictly under every policy. The upper numerator subtracts every deal where a rival must beat the seat, including cases where the overall winner remains unresolved.

## Experiment and proof

The hypothesis was that a single racing event can determine the economic winner across many red deck orders, despite nonlinear tax, credit and optional betting. Previous joint word discovery and first-stretch suffix expansion certified about `1.02e-7` combined winner mass on the same opening. We held the fixture and its official card inventory fixed and changed how events are counted.

1. Enumerate blue paths using the same `Race` transitions as the general engine. On a red landing, count one event and advance to the next runner. Only use completed paths with all three horses still racing, known placing and necessary printed odds. Each player owns exactly their own runner, without star jockeys, so these retained paths contain no order or jockey choices. A physical red square can only trigger on a positive advance. Six red squares per horse give at most 18 encounters, so a fresh red deck cannot recycle before the finish. An entry in the proof relates a terminal blue path to a *restricted* red subset for which this projection is valid.
2. Record the number of red encounters `r`, ordered placings and printed gross odds. For a uniform fresh red deck, the first `r` cards form a uniform subset of 30 physical identities, independent of the separately shuffled blue deck. On the restricted subsets below, red effects never eliminate or reposition an entrant. Mandatory bills are payable with the available credit. This proves the red count used in the product is the count in the actual joint race for each credited pair of decks.
3. In a three-runner blue/black/white lineup with no other owned horses, companies or bonds, cards 3, 4, 6, 7, 17, 18, 23 and 24 leave all player money/titles unchanged. The retained illness card has no eligible horse. It cannot recur before the finish. Without shares, 26/27 pay nobody and 29/30 offer no saleable asset. With shares, exclude 29/30 to protect against intervening sales. Model 26 and 27 as separate, uniformly drawn physical copies of an interim dividend. With fixed shares the first and second ordinary payouts are determined by the opening balance and all three holdings. The second uses the pot remaining after the first. Their timing still affects cash tax, liquidity, borrowing and bonus payments. The other six excluded physical IDs are 5 and 10–14. Their possible strategic consequences remain in the unresolved probability mass.
4. Cards 1, 2, 8, 9, 15, 16, 19 and 28 have financial effects. Per player, enumerate every subset, every card order and all possibilities for which player draws 8 and 16. Normal transfers call `Chance.apply` and `Chance.settle`, including forced borrowing at the printed debt rungs. Since no player owns a company, each transfer is between an individual and the bank. Replacing the other two cash balances by the fixture balances for a local step preserves that player's output. Any unpayable simulated step makes this calculation reject the position. The affordable optional tips 20–22 add up to three separate 1,000-kr. escrow debits. Compute every possible local cash/debt state for each count of offered tips in arbitrary order, allowing Pass or a funded bet at each offer. Card 25 adds another optional transition from any eligible player account to the next debt rung, increasing cash by the principal difference. For issued shares, add the exact first and second dividend credits to each account at all possible times and retain the number of prior dividends. Combining individual extrema independently enlarges the set of conceivable joint balances. A strict inequality that survives this enlargement holds in the real game.
5. Bound local net cash after interest by taking the min and max of `cash − principal − interest(principal)` over the local states. Verify interest never exceeds the 10,000-kr. third prize, so all three can settle it without a new loan. Add the actual race prize, actual win-adjusted horse value, submitted marker returns on the winning color, and modeled Toto liquidation of the remaining pot plus any prescribed winning stake to the same outcome, in sixths of a krone. At most one physical tip matches the winning color. If present, permit any seat its full gross return in its upper bound; each seat's lower bound receives zero. When odds are unmarked, exclude subsets containing the winning tip, and exclude the blue path entirely if the winning color has a personal or scheduled stake. A strict separation of the bounds proves a win or loss under the edition rulings implemented in this repository.
6. Let `S` be the subset of the eight active cards, `t` the number of active-color tip cards and `N` the neutral count (12 or 8). Let `b` be 0 or 1 according to the presence of the optional loan. For issued shares let `d` be the number of interim dividend cards, otherwise set `d=0`. Each category has `C(N, r−|S|−t−b−d) × C(2,d)` completions from these neutral and dividend cards. There are `C(2,t)` tip subsets excluding the racing winner's tip and `C(2,t−1)` including it. Multiply the counts by `r!(30−r)!` and by the blue permutation count. Categories differ by the actual drawn physical set and hence are disjoint. Adding integers over these regions proves the reported lower bounds. Unknown decisions, unresolved odds, dropped branches and tied winners receive zero lower credit.

## Search comparisons

The word method proposes a full joint blue history and counts each distinct terminal blue word once. Its proposal frequency never enters the proof. The beam method enumerates all outgoing blue outcomes at each retained state, merging by the `TrackDP` horizon-valid structural key plus red count. Only all-active cells enter the graph. Their waiting effects and individual positions suffice to recover the entire terminal order and odds. The known blue bottom queue is omitted only within a horizon where the unknown prefix cannot be exhausted before the last draw. After merging, keep the specified number of largest-mass successor cells. Dropped mass always stays unresolved. Ties in search priority can change coverage without affecting validity.

| Mode | Budget | Certified winner mass | CPU seconds | Wall seconds | Peak KiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blue words, exclude active tips | 100,000 | 0.00277937 | 1.77 | 2.97 | 13,896 |
| Blue words, include active tips | 100,000 | 0.00796589 | 1.45 | 3.69 | 14,944 |
| Blue words, include active tips | 1,000,000 | 0.01724445 | 9.89 | 20.03 | 57,032 |
| Beam, exclude active tips | 10,000 | 0.00562701 | 2.56 | 6.95 | 90,948 |
| Beam, include active tips | 10,000 | 0.01670753 | 1.81 | 3.39 | 89,684 |
| Beam, include active tips | 30,000 | 0.02310508 | 4.52 | 7.32 | 200,884 |
| Beam, include active tips | 100,000 | 0.0307848 | 19.40 | 34.98 | 446,828 |
| Beam, include active tips and loan | 10,000 | 0.02397442 | 1.79 | 2.58 | 108,256 |
| Beam, include active tips and loan | 100,000 | 0.04411720 | 13.57 | 17.93 | 485,272 |
| Beam, include active tips and loan | 300,000 | 0.05223659 | 46.96 | 113.02 | 1,218,184 |

Timings are separate native runs on a shared host. Width 300,000 generated 19,246,974 blue arcs and admitted terminal blue paths of mass 0.514231. Thus even complete expansion of the retained blue paths would leave most of their probability unresolved by this red classification. The next target is title-changing red cards, liquidation on elimination and the red drawer sequence. Each is a source of information discarded by the current proof. Returning only a favorite from such a broad interval would be unjustified.

For `data/toto-start.financial`, the hypothetical starting pot is 400,000 kr. and seats hold 0/2/1 shares plus different submitted wagers. With width 30,000, excluding optional borrowing and interim dividends certifies a strict win for seat 1 on 0.00567872 of the deals. Including borrowing increases that mass to 0.00875443. Including both interim dividends increases it to 0.0198355. No other seat has a positive lower bound on the enumerated events. Pot changes on the prescribed bet use the realized winner and multiplier. Changing share ownership changes which card subsets the proof can cover. The difference in certified mass does not estimate the causal share value or the probability that seat 1 actually wins.

## Reproduction

```sh
scripts/roc build --opt=speed src/EconomicBoundsBench.roc --output=/tmp/derby-economic
scripts/roc build src/Main.roc --output=/tmp/derby-finance
python3 tests/verify_economic_bounds.py /tmp/derby-economic /tmp/derby-finance
python3 benchmarks/economic_bounds.py /tmp/derby-economic --mode beam --widths 100 1000 10000 30000 100000 300000
python3 benchmarks/economic_bounds.py /tmp/derby-economic --mode beam-core --widths 10000
python3 benchmarks/economic_bounds.py /tmp/derby-economic --widths 100 1000 10000 100000 1000000
/tmp/derby-economic beam 20 30000 data/toto-start.financial
```

The independent harness passed 36,864 local range comparisons, 1,014 ordered two-red financial comparisons, eight raw/merged blue census pairs and 30 enumerations of physical red subsets. The Roc tests also count all eligible structural red categories against the binomial coefficient at every supported draw count.

The Python harness independently transcribes fees, debt rungs and interest, uses forward subset propagation, and compares every local range with Roc. A deterministic two-red suffix checks ordered physical card pairs against the normal financial engine, including explicit enumeration of both responses to a funded tip. Raw and merged blue trees are compared at short horizons. Direct enumeration of physical red subsets also checks all-policy tally multiplicities, payoff extrema, initial wager returns and largest-holder distributions in fixtures with and without issued shares. Bench modes `beam-core` and `words-core` omit funded tip and loan cards from credited rectangles. Modes `beam-tips` and `words-tips` include tips and omit the loan. The core/tips ablations reproduce the corresponding no-share probabilities in the table.
