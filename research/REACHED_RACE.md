# Solving a public position reached inside the tenth race

Seven races finish and two cancel before race ten in the seed-24 example. Figaro wins race one, Rigoletto race two, Tristan race three, Isolde race five, Orkan race six, Tristan race seven and Caruso race nine. Both Caruso and Tristan qualify for race ten and belong to seat 2. The three stables pass on personal bets in this race. At the start of the owner's turn in round 13, both horses occupy field 30. The blue and black syndicate strip exposes the final pot to the same finish as the prizes.

Run `./derby --human advise data/played-final.game`. The file's first line specifies a public replay offset, an event-depth limit, a node budget and an optional exhaustive check. A normal tournament profile occupies the remaining lines. The CLI reconstructs the first nine races and the posted financial commitments of race ten. It executes only the requested prefix of that race, then discards the random generator. From the checkpoint it draws from the remaining public card counts and the known discard queues. The tool returns the earlier action trace, current card information, three players' balances, placement and alternatives.

## A certified horse-order decision

| First horse seat 2 moves | Exact probability of winning the game |
|---|---:|
| Caruso | 4291/18720 ≈ 22.92% |
| Tristan | 14111/14560 ≈ 96.92% |

The new sole-finisher ruling closes all earlier intervals in this strict replay. Moving Tristan first increases seat 2's winning probability by about 73.99 percentage points. The resulting game-winning vector is (449/14560, 0, 14111/14560). The integer exhaustive and bounded searches agree under the documented tournament conventions for settlement and later decisions. [Roc replay input](../data/played-final.game) · [Regression test](../tests/verify_reached.py)

## Two reached states with exact values

| Opening seed and final-race replay offset | Final positions | Winning utilities for seats 0, 1, 2 | Exact permutation-tree work |
|---|---|---|---|
| 57, step 30 | Rigoletto on 30, Caruso lame | 8/9, 1/9, 0 | 448 nodes, 384 terminal evaluations |
| 76, step 72 | Isolde on 31, Caruso and Figaro on 27 | 0, 7457/8580, 1123/8580 | 1,945 nodes, 1,604 terminal evaluations and 80 decisions |

These are conditional game-winning utilities at observed points in a played final race. The earlier players followed their declared policies. The solver assumes no prior commitment to those policies beyond the checkpoint. The exact expected wealths in seed 76 are −3,200, 2,811,200/39 and −7,561,900/143 kr. Negative net estates are possible for players who can pay their cash obligations while retaining debt.

Two computations verify each value. The bounded solver uses outward integer rounding, equality-checked memoization and lexicographic action elimination. The independent exhaustive traversal uses arbitrary-precision integer weights. Its initial denominator is six times the product of the two unknown deck factorials. A draw of one of k equally likely remaining physical cards divides its incoming count by k, a duplicated effect multiplies that count by its multiplicity, and a public decision compares whole vectors using a common incoming count for each alternative. Signed expected wealth is accumulated exactly. A legal unresolved draw, depth cutoff or exhausted node budget precludes an exhaustive result. At a played terminal we settle all personal bets, prizes, tips, Toto, interest, coupons and future forced sales in tournament order. [Integer search](../src/ExactFinanceMass.roc) · [Settlement adapter](../engine/TournamentSettlement.roc)

The regression suite compares all exact payoffs by rational arithmetic and independently replays each example through the original tournament entry point to the realized final settlement. The discovery run screened seeds 1 through 130 for late choice points and last mandatory blue encounters. Its selected examples demonstrate reachability and do not estimate how frequently certification succeeds in ordinary games. [Discovery driver](../benchmarks/played_reach.py) · [End-to-end checks](../tests/verify_reached.py)

## Earlier sensitivity experiment (before the sole-finisher ruling)

The photographed six marked odds are unchanged throughout this experiment. That earlier experiment assigned a common gross multiplier to unmarked and absent runners. The current engine fixes the absent-runner return at zero. Every integer from 0 to 100 was tried separately in the seed-24 game. The prior history and observed checkpoint matched across all 101 runs. Tristan first was certified in every case. For multipliers 0–12 his owner's utility is exactly 14111/14560. For multipliers 14–100 it is exactly 59561/72072. At 13 the fixed-grid computation encloses a third value. Exhaustive integer enumeration over 5,546 nodes gives seat 2 exactly **199093/221760**. [Exact checkpoint](../benchmarks/reached-odds13-exact.json) These are sensitivity profiles. The earlier strict action certificate requires no numerical guess for that payout. [Per-multiplier results](../benchmarks/reached-thresholds.csv) · [Reproduction driver](../benchmarks/played_thresholds.py)
