# Betting on the exact Figaro–Tristan duels

With Figaro first, Figaro wins 59.515% of races. With Tristan first, Figaro still wins 52.712%. The most profitable bet can change when the horses swap starting order. At two illustrative gross multipliers of 2, the expected net gain per 1 kr on Figaro falls from 2.4160 to 2.3436 kr. On Tristan it rises from 2.0977 to 3.1528 kr. The largest printed payout is particularly important. Tristan wins at 20× on 9.74% of all races starting second and 15.26% starting first. A winner-only distribution misses this effect. [Exact track kernels](DUEL.md)

## Results with the confirmed zero returns

Each of the 20 ordered two-year-old duels was solved again with both unmarked and absent payouts set to zero. Three sequential public bettors have 100,000 kr. apiece, all four markers and no other exposure. Each chooses among 81 allocations. Across the 20 lineups, the first bettor passes eight times, places all four markers on one color eleven times and splits the bet once under the specified tie rule. With Figaro first against Caruso, the first bettor puts 200 kr. on Figaro and 1,600 kr. on Caruso. An independent integer utility calculation checked every complete betting profile. This projection fixes all other wealth and conditions on the documented track model. [Reproducible experiment](../benchmarks/confirmed_duel_bets.py) · [Results and action vectors](../benchmarks/confirmed-duel-bets.json)

## Symbolic returns

Let *U* denote gross odds when a running second horse is outside a printed band and *A* gross odds when no second horse remains. The player receives no gross payout for a losing marker. Abandonment refunds the stake. The player has since confirmed U = A = 0. The archived sensitivity calculations below varied both parameters. The two-symbol formula assumes a common value across unmarked fields. The race-specific checkpoint retains the exact runner-up field if a future rule provides field-specific payouts.

For a marker of value *s* on color *c*, the expected **net** change is *s(K + BU + CA)/D*, where *D* = 2,432,902,008,176,640,000 = 20!. K sums the gross payouts attributable to printed odds and subtracts one stake on every nonabandoned permutation. B and C count winning permutations with the indicated unknown odds. Multiplying a kr coefficient by 100, 200, 500 or 1,000 gives the exact value for each physical marker. The net change for an allocation is the sum over its four markers, including zero for an unused marker.

| First mover | Bet | K | B for unmarked runner | C for absent runner |
|---|---|---:|---:|---:|
| Figaro | Figaro | 4,836,927,733,056,613,440 | 297,640,523,315,520,000 | 222,832,786,333,913,280 |
| Figaro | Tristan | 4,229,299,354,243,717,440 | 16,146,143,541,158,400 | 420,974,702,721,321,120 |
| Tristan | Figaro | 4,963,816,312,361,435,520 | 111,603,900,517,401,600 | 257,351,215,900,793,760 |
| Tristan | Tristan | 6,801,789,045,495,673,440 | 38,367,005,491,584,000 | 395,938,157,842,866,240 |

With Figaro first, Tristan is the better monetary bet precisely when 198,141,916,387,407,840 A > 607,628,378,812,896,000 + 281,494,379,774,361,600 U, approximately A > 3.06663 + 1.42067 U. With Tristan first, the monetary advantage switches to Figaro precisely when 73,236,895,025,817,600 U > 1,837,972,733,134,237,920 + 138,586,941,942,072,480 A. Equality gives identical expected net returns. Both investments have positive expected returns for all nonnegative U and A in this projection, so a wealth-maximizing bettor with 1,800 kr can put all four markers on a maximizing color. The choice of 2 for a numerical illustration supplies no evidence about either missing rule. [Machine-readable coefficients and sensitivity runs](../benchmarks/duel-betting.json)

With the confirmed A = 0, Figaro is always the better monetary bet when moving first for any nonnegative U in this projection. With Tristan first, he is the better monetary bet for integer U up to 25. Figaro overtakes him at U = 26.

## Winning the projected game

Three public bettors commit all four markers in seat order 0, 1, 2. They maximize the probability of the highest terminal wealth, split tied victories, and use their own expected wealth to break exact utility ties. Remaining ties take the first allocation in physical marker order, with destinations unused, color 0, color 1. The color-zero horse is Figaro and the color-one horse Tristan in both input files. These conditions specify an equilibrium selection for this public sequential game.

Each row fixes terminal wealth before personal betting. In the first experiment only the relative financial lead varies. All three have 1,800 kr available to stake. Seats 1 and 2 have equal nonbet wealth of 100,000 kr, and seat 0's nonbet wealth is 100,000 plus the indicated lead. U = A = 2. Each row below shows how seat 0 divides the 1,800 kr between Figaro, Tristan and unused markers, followed by its winning probability.

| Seat 0 lead | Figaro first: Figaro / Tristan / unused (kr) | Win probability | Tristan first: Figaro / Tristan / unused (kr) | Win probability |
|---:|---|---:|---|---:|
| −20,000 | 700 / 1,100 / 0 | 9.738% | 800 / 1,000 / 0 | 5.088% |
| −5,000 | 100 / 1,700 / 0 | 20.372% | 600 / 200 / 1,000 | 5.088% |
| −1,000 | 1,100 / 200 / 500 | 20.372% | 0 / 1,800 / 0 | 0% |
| 0 | 0 / 1,800 / 0 | 39.080% | 0 / 1,800 / 0 | 45.867% |
| +1,000 | 1,800 / 0 / 0 | 61.623% | 1,600 / 200 / 0 | 54.844% |
| +5,000 | 1,600 / 200 / 0 | 80.752% | 1,300 / 500 / 0 | 74.814% |
| +20,000 | 800 / 1,000 / 0 | 96.300% | 800 / 1,000 / 0 | 96.784% |

At equal wealth with Figaro first, seat 0 commits all four markers to Tristan. Both followers then bet 1,800 kr on Figaro. Seat 0 wins on a Tristan victory and receives one third on abandonment. Its exact win numerator is 5,704,623,767,318,287,680 over 6D. If seat 0 instead maximizes monetary return and commits everything to Figaro, the followers respond with Tristan and Figaro, respectively. Its win numerator falls to 4,446,394,140,870,776,160 over 6D. The win-maximizing action gives up about 573 kr of expected wealth to gain 8.62 percentage points. At a 1,000-kr deficit and Figaro first, leaving the 500-kr marker unused helps achieve a 20.37% chance. The maximum-EV allocation has zero win probability at that same position.

A larger lead raises a seat's chance for a *fixed* profile of all three bets. Opponents can change their responses as the lead changes. With Tristan first and a 5,000-kr deficit, the selected equilibrium allows seat 0 to share a three-way tie when Tristan wins at 20×, contributing 5.088%. At a 1,000-kr deficit its selected equilibrium has zero chance. An independent complete-profile oracle reproduced the reversal. This example relies on the specified equilibrium selection. It does not establish the direction of the effect across other selections or simultaneous betting.

To check whether the equal-wealth example depended on those particular horses, the experiment was repeated for **all 20 ordered pairs** of distinct two-year-olds. The favorite and monetary-EV leader differed in nine. In all 20, the first public bettor in the selected equilibrium put every marker on the less frequent winning color and both followers put theirs on the favorite. First-seat winning probability ranged from 39.080% to 47.133%. In eleven positions, committing to the monetary-EV leader instead strictly reduced that seat's winning probability. These results are conditional on equal nonbet wealth, full cash, this marker menu, U = A = 2, and subsequent public rational responses. The nonzero-lead experiments show how even a small change in holdings can reverse or diversify this allocation. Every pair's separate symbolic unmarked and absent-runner coefficients are also recorded. [Twenty exact ordered betting kernels](../benchmarks/duel-betting-all-pairs.json)

## Exact schedule for every integer financial lead

For each order the solver also computed a complete allocation schedule for the flat exposure case at U = A = 2. Holding one seat's marker choice and the joint outcome fixed gives that seat a fixed wealth adjustment. Vary seat 0's nonbet lead by *d*. A terminal ranking can change only when *d* equals the rival's adjustment minus seat 0's adjustment. Enumerating all legal marker pairs and positive-weight outcomes gives 715 distinct possible ties, ranging from −36,000 to +36,000 kr. Between consecutive ties every one of the 531,441 profiles retains its utility vector. Seat 0's expected wealth for **every** action increases by the same *d*. Its secondary preference and those of the other seats are unchanged throughout the interval. Backward induction therefore selects the same profile throughout that interval. Equality points require separate treatment.

The 715 equality points, 714 intervening intervals and two exterior tails produce 1,431 integer ranges per order. A single representative per range suffices for an exact answer for any integer lead in this projection. All three bettor decisions are still optimized for each representative. Outside ±36,000 kr, seat 0 is guaranteed to lose or win, respectively, whatever any bettor does. The compressed CSV files give each integer range, all players' allocations, exact win numerators and a baseline for expected wealth. For the chosen profile add *dD* to the seat-zero wealth numerator to obtain its wealth at lead *d*. In the schedules F marks the first **color code** (Figaro) and S marks the second (Tristan) in both racing orders. [Figaro-first schedule](../benchmarks/figaro-tristan-bet-leads.csv.gz) · [Tristan-first schedule](../benchmarks/tristan-figaro-bet-leads.csv.gz)

After merging adjacent ranges with identical equilibrium chips and utilities, there are 99 bands with Figaro first and 172 with Tristan first. Seat 0 uses 23 distinct allocations across the first schedule and 66 across the second. A one-kr increase at a boundary can cause a drop in the selected equilibrium probability. For example with Figaro first, moving from −200 kr to −199 kr changes seat 0's chance from 12.7923% to zero. With Tristan first the −1,999 through −1 kr interval yields zero. These figures concern different games with different follower incentives. Fixed-profile wealth monotonicity alone cannot justify pruning strategic lead states across a public betting phase. Both complete schedules took 97.59 CPU seconds combined. [Timing and memory](../benchmarks/duel-betting-leads.json)

## Ownership and correlated wealth

A second experiment gives each runner one previous win and its own owner, Figaro for seat 0 and Tristan for seat 1. Seat 2 has no runner. The adjustment for a winner is 100,000 kr in Derby prize money plus 2,000 kr for moving from its one-win to two-win card value. A surviving runner-up adds 25,000 kr. Lameness subtracts the 4,000-kr pre-race title value, and disqualification leaves that title in the stable. All three players start the betting calculation with 1,800 kr available. The baseline nonbet marks are 100,000, 100,000 and 195,000 kr, before applying these adjustments. [Race ten programme](../engine/Programme.roc) · [Horse price table](../engine/HorseData.roc)

With Tristan first, seat 0 bets 1,500 kr on Figaro and 300 kr on Tristan. Both opponents put all markers on Tristan. Seat 0 now wins whenever Figaro wins, for 52.712%. Putting all four markers on Tristan maximizes its expected wealth but gives it only 23.896% against rational subsequent bettors. The winning-probability optimum costs about 1,214 kr of expected wealth. Lifting seat 0's initial mark by 8,000 kr changes its allocation to 1,100 kr Figaro and 700 kr Tristan while preserving the 52.712% win probability. With Figaro first at equal owners' marks, seat 0 instead commits everything to Figaro.

These rows prescribe specific nonbet wealth as a function of the joint track outcome. They suppress financial Chance effects, ownership changes and liquidity feedback during the race, and assume zero personal exposure to the Toto account. Actual horse owners may face fees, loans, sickness, asset purchases, insurance or forced sales. In particular, spending more of one's cash on markers may change future legal actions. This projection only applies when the conditional nonbet row and track distribution are independent of those personal allocations. A solver for the actual final race must propagate such effects and the final syndicate residual jointly. [Full financial boundary study](PLAYED_BOUNDARY.md)

## Computation and reproduction

The solver enumerates all 81 allocations available to a player with full cash. It computes official chip denominations and net payments with Betting.roc, integrates the exact permutation counts using I128, and solves all three public decisions by backward induction. The kernel's denominator exceeds the original Endgame parser's supported range. The implementation uses its tie utility and independently checks every root response against its raw search on a smaller kernel. For the 30 policy and odds comparisons, 14,896,386 joint betting profiles were evaluated. All numerical utility vectors sum exactly to 6D. A separate NumPy verifier enumerates every complete profile, computes the individual winners, and recovers all three players' choices using exact integer arithmetic after a checked greatest-common-divisor reduction. It verifies the root pass and monetary-EV counterfactuals as well. The independent oracle agreed on all 30 scenarios, all 20 ordered equal-wealth matchups, and 62 additional checks of the lead schedules. It separately reconstructed every one of the 715 tie points from integer marker sums.

Input files start with the two horses in color-code order, then the starting horse index, unmarked and absent multipliers, a three-seat available-cash line, a three-seat baseline-wealth line and the winner premium, runner-up premium and lameness loss. Each remaining row has permutation mass, winning color, gross quote, runner-up code and lame-horse bit mask. Codes use −1 for an absent placing. Odds tokens U, A and R designate unmarked, absent and abandonment refund. A printed gross multiple is a decimal integer. [Figaro first](../data/figaro-tristan.bets) · [Tristan first](../data/tristan-figaro.bets) · [Roc implementation](../src/DuelBetting.roc)

```sh
./derby duel-bets data/figaro-tristan.bets
scripts/roc test src/ModuleTests.roc
python3 benchmarks/duel_betting.py --leads --all-pairs
python3 benchmarks/duel_betting.py --verify --leads --all-pairs
python3 tests/verify_duel_betting.py --all --leads --all-pairs
```
