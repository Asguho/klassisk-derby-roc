# Exact two-runner races from the starting grid

Three players remain at the table. Two of them enter one horse each, and the third has no runner. Both runners start at field zero with fresh decks and their real ordered programmes. The projection assumes fixed solvency, no star jockeys and the documented base rules. Red cards are drawn in the game; for these fixed entries, their financial consequences cannot change the observed track outcomes under this condition. The exact calculation sums those branches analytically. It does not value the two horses' owners or betting positions.

## Complete winner and abandonment distributions

Every distinct ordered pair of the five age-two horses was solved from the starting grid. All twenty runs closed every permutation unit with zero dropped states. Percentages below show the **row horse's unconditional probability of winning when it moves first** against the column horse. Subtracting from 100% includes abandonment as well as the rival winning.

| First mover | Figaro | Caruso | Rigoletto | Isolde | Tristan |
|---|---:|---:|---:|---:|---:|
| Figaro | — | 57.60 | 58.89 | 59.15 | 59.51 |
| Caruso | 44.34 | — | 52.92 | 52.87 | 51.35 |
| Rigoletto | 44.08 | 52.58 | — | 53.66 | 53.95 |
| Isolde | 43.85 | 53.00 | 55.31 | — | 54.65 |
| Tristan | 45.16 | 54.03 | 55.64 | 56.16 | — |

**Figaro is the favorite against all four peers in either order.** For every one of the six pairings among Caruso, Rigoletto, Isolde and Tristan, the favorite changes when the order is reversed. The first-mover advantage for these pairings varies by horse and opponent. For example, moving Isolde ahead of Tristan instead of behind increases Isolde's probability by 12.86 percentage points; moving Figaro ahead of Caruso increases Figaro's by 4.45 points. This is an exact result for the specified race profile and grid. It does not establish the asset's value to an owner who must decide whether to retain, sell or buy it over ten races.

| Order | Figaro wins | Tristan wins | Abandoned |
|---|---:|---:|---:|
| Figaro, Tristan | 59.514835% | 38.376957% | 2.108209% |
| Tristan, Figaro | 52.712319% | 45.156221% | 2.131460% |

All exact masses have denominator 2,432,902,008,176,640,000, or 20!. With Figaro first its winning numerator is 1,447,937,615,279,394,720; with Tristan first Figaro's numerator is 1,282,439,071,904,199,840. The sampled cross-check used 100,000 fresh races in each order, producing 59,481 and 52,561 Figaro wins respectively, with 2,125 and 2,182 abandonments. Exact calculations and sampled estimates use separate commands.

## Finite draw bound

The 2023 two-year-old lane has only six blue fields, at 2, 6, 12, 17, 22 and 27. Positive moves never revisit one of them. A card directing a horse to a field behind the leader has no effect when that destination is not ahead. No entering horse reaches field 2: Caruso starts 1,3 in cumulative distance, and each of the other four starts at 3 or 4. Before an individual's first blue encounter its movement is deterministic. Only Caruso reaches field 6. Consequently any two distinct age-two runners can make at most nine ordinary blue draws in total; for Figaro and Tristan that maximum is eight.

For age-two programmes, a compulsory pre-finish draw under the base rules must terminate the race unless its physical ID is in {8,11,12,13,14,15,18,19,20}. Cards 9 and 10, for example, finish a normally completing two-year-old: its printed programme cannot exceed four, and a horse already holding the unique steady card cannot draw it a second time from the unseen prefix. Elimination can remove the other horse's chance to finish, but is already included among the nine exceptional cards. Before the initially unknown deck is exhausted, each such ID is drawn at most once. At most nine ordinary draws plus nine unsuccessful pre-finish draws plus a terminal draw give a conservative bound of **19 Galop draws per age-two duel**, or 18 for Figaro/Tristan. Thus no member of this family can need the returned Galop queue before termination. Positive movement, finite skips, and the fact that the rearmost active horse cannot remain waiting for another horse behind it also preclude a draw-free cycle.

This proof is specific to the documented base profile and fresh age-two lineups. It permits exact horizon-based merging from start to finish without enumerating deck permutations. Each output reports unresolved mass explicitly, including if a user supplies a smaller voluntary width or horizon.

## Joint physical outcomes, payout and independent verification

The detailed solver retains absolute finishing round and elimination cause in addition to the winner-only canonical key. Its outcome describes the winning horse and color, remaining placement order, runner-up coordinate, gross multiplier when printed, and horses removed through lameness or disqualification. The probability distribution is sparse, with 157 joint cells for Figaro/Tristan and 163 for Tristan/Figaro.

| Conditional or unconditional quantity | Figaro first | Tristan first |
|---|---:|---:|
| Sole remaining horse at normal finish | 26.46% | 26.85% |
| Two survivors, runner-up in unmarked territory | 12.90% | 6.16% |
| Printed multiplier 20 at finish | 15.29% | 20.09% |
| Mean printed gross odds given Figaro wins and the field has a printed number | 7.783 | 8.040 |
| Mean printed gross odds given Tristan wins and the field has a printed number | 13.314 | 13.823 |

The missing 2023 ruling on unmarked or absent runner-up therefore affects 39.36% and 33.02% of the two respective race distributions. This uncertainty is separate from abandonment. Even on marked outcomes alone, using a single unconditional average multiplier for either horse loses the dependency between winner and payout.

A separately written Python oracle independently models all five age-two programmes, lane, front-edge order, waiting/steady/skip effects, compulsory draws, and both types of elimination. It uses an integer base-eight remaining-card encoding and propagates exact integer mass on immutable two-runner states. It keeps absolute rounds and both physical terminal positions. The complete independent graphs agreed with **all 4,101 joint cell masses across the 20 ordered races**, including gross odds, all lameness/protest combinations and abandonment. Figaro/Tristan and Tristan/Figaro account for 320 of these cells. This differential check tests the computation under the chosen interpretation. Agreement across implementations cannot establish missing physical rules.

The twenty winner-only runs generated 199,997,423 draw arcs in aggregate and used 280.91 CPU seconds. The largest worker used 604,396 KiB of measured RSS. The most demanding observed layer was 506,902 states for Rigoletto/Caruso. Figaro/Tristan alone required 5,406,654 arcs and a peak layer of 151,075 states; reversing the order required 5,109,672 arcs and 145,429 peak states. The exact kernels preserve legal side effects that influence track outcomes. Economically correlated Chance payments are outside this projection.

## First-card partition and rule sensitivity

For Figaro/Tristan in both orders we reran all fourteen distinct first-card strata. A cap of 50,000 cells per layer left four strata incompletely resolved in each order. A second pass at 100,000 finished all eight. Weighting each exact stratum by its number of physically identical first cards yielded the original three terminal masses, exactly. In the accepted strata, the largest layer contained 60,219 cells with Figaro first and 56,231 in reverse. The accepted workers took 12.82 and 16.77 aggregate CPU seconds respectively. Partitioning lowers the peak memory requirement for these two races while permitting independent workers.

Nine single-rule changes were tested on the complete fresh Figaro/Tristan duel with Figaro moving first. Every result below has zero unresolved probability.

| Change from documented base rule | Figaro win probability |
|---|---:|
| Base | 59.514835% |
| Test stretch using effective movement alone | 59.514835% |
| Card 19 waits for a named follower | 59.514835% |
| Return a skip card early | 59.514835% |
| Compare positions using the simulator bend geometry | 59.514835% |
| Suppress new encounters on bonus landings | 59.280379% |
| Require an extra draw when bonus crosses finish | 59.349023% |
| Card 10 repeats printed programme slot | 59.535756% |
| Test stretch using printed movement alone | 59.541557% |
| Stretch skip loses both current and next move | 56.989107% |

Several equalities follow from the experimental setup. An age-two steady speed of four is at least the printed movement, so the base maximum and effective-only finish tests coincide. A two-runner race has at most one follower. Both horses occupy the same lane, so a strictly increasing remapping of progress preserves every comparison. No returned Galop card can be drawn again in this duel, so releasing a held skip card earlier has no observable track effect. By contrast, the extra skipped turn changes Figaro's probability by 2.526 percentage points. All alternative profiles and permanent result JSONs are in benchmarks/duels. The twenty detailed joint runs collectively used 458.24 CPU seconds with a largest worker RSS of 612,072 KiB.

## Reproduction

```sh
./derby duel data/figaro-tristan.duel
./derby duel data/tristan-figaro.duel
./scripts/roc build --opt=speed --output=/tmp/derby-research src/Main.roc
python benchmarks/duel_study.py /tmp/derby-research --jobs 2 --output /tmp/age-two-duels
python benchmarks/duel_study.py /tmp/derby-research --joint --jobs 2 --output /tmp/age-two-joint
python tests/verify_duel_exact.py --all
```

A duel file supplies `HORIZON WIDTH [joint] [RULE_PROFILE]` on line one, then the two names in movement order. An optional fourth line conditions on a sequence of canonical Galop cards. A conditioned outcome mass has denominator (20 − prefix length)!; multiply by the prefix multiplicity to return it to common units over 20!. Using `sample SEED N` on line one selects an independent seeded track simulation instead. The structured results and measurement data are in benchmarks/duels.
