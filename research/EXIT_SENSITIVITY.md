# Bankruptcy exit and bounds on winning utility

Assume that when the race engine identifies one insolvent seat and cannot continue, that player has left the game and receives zero terminal winning utility. The other two seats must split one unit of utility. Earlier Danish and Swedish rules support leaving after exhaustive liquidation. The Danish 2023 disposition of a bankrupt stable and its property is still unknown. This is a separate sensitivity calculation. The engine's strict results and archived raw trials retain their original frontier treatment. [Source audit](SOURCE_FOLLOWUP.md)

## Results from the policy holdout

In each profile below seat 1 retains cash and seat 2 buys horses. Only seat 0’s fixed policy varies. The starting Toto balance is zero, the strip uses the colors physically aligned in the photograph, and the conditional gross payout for unmarked spaces is 2. Each row uses the same 512 seed indices, starting at 290000. Every unresolved path in these three profiles names seat 2 as exiting.

| Seat 0 policy | Finished / exits | Strict sample interval for seat 2 | Historical-exit sample utility for seat 2 | Width removed | Exit-profile 95% interval for seat 2 |
|---|---:|---:|---:|---:|---:|
| Adaptive | 497 / 15 | 18.65%–21.58% | 191/1024 = 18.65% | 2.93 pp | 11.81%–25.49% |
| Cash | 498 / 14 | 43.16%–45.90% | 221/512 = 43.16% | 2.73 pp | 36.33%–50.00% |
| Shares | 496 / 16 | 31.25%–34.38% | 5/16 = 31.25% | 3.13 pp | 24.41%–38.09% |

The rightmost column measures sampling uncertainty under independent-trial modeling, with simultaneous coverage across three seats within each fixed profile. The rational values are exact for those 512 sampled paths under the exit assumption. The variable seed inputs produce a deterministic reproducible pseudorandom sample. A point-identified sample mean still has sampling error as an estimate of the game distribution.

The exit assumption leaves the seat 0 policy comparison identical on these held-out seeds. For example, seat 0’s adaptive sample interval remains 65.33%–68.26%, since it could win or lose any of the 15 games in which seat 2 exited. On the 128-seed selection sample with horse buyers in seats 0 and 2, eight exits named seat 0, one named seat 1 and five named seat 2. Seat 0’s sample interval contracts from [19/64, 13/32] to [19/64, 11/32], a reduction of 6.25 percentage points.

The separate strict-odds sensitivity block shows where the assumption has little effect. It has 136 resolved outcomes, three named seat 2 exits and 373 other unresolved cases. Seat 2’s upper bound falls by only 3/512, from 395/512 to 392/512. The four selection rows, three holdouts, two odds sensitivities and seven unilateral-deviation rows all appear in the machine-readable analysis. The early-investment sample file only records frontier race numbers. Those rows cannot identify which seat left.

## Exact identification on a fixed seed block

Let Sᵢ be the resolved sum of seat i’s utility measured in sixths, N the number of seeds, Eᵢ the number of frontier cases naming seat i alone and M the count of every other frontier. Write F = M + ∑Eᵢ. Every seed belongs to one of the resolved, named-exit or other-frontier groups.

The strict interval is [Sᵢ/(6N), Sᵢ/(6N)+F/N]. The exit assumption makes exactly Eᵢ of those upper-end contributions zero, so the revised upper endpoint is Sᵢ/(6N)+(F−Eᵢ)/N. Each marginal is sharp given these restrictions alone. Lower endpoints give no utility from pending games to the selected seat. Upper endpoints assign that seat all the winning utility whenever it is eligible. The missing upper endpoints for two surviving seats cannot both be attained on the same path.

More generally, for any vector of weights w the upper endpoint of the weighted utility sum over all unresolved paths is M·max(w) + ∑ᵢ Eᵢ·max{wⱼ | j≠i}. Maximization separates by path. The maximizing move in each simplex assigns the unit of utility to one eligible seat. The lower endpoint is the negative of the upper endpoint for −w. In particular, weights (1,1,1) force the missing total to F exactly. This allows joint bounds without inventing the ownership, decisions or races after an exit.

For each seat, the lower and upper per-seed utility variables are bounded in [0,1]. Using one-sided Hoeffding bounds for three lower and three upper means, a union bound adds or subtracts sqrt(log(120)/(2N)) to form the reported intervals, clipped to [0,1]. Coverage is row-specific, does not assert independence between seats or policies on the same seeds and does not extend across all policy searches.

## Reproduction

Run `python benchmarks/exit_sensitivity.py` to reclassify exact integer counts from the two Roc trial archives. The verifier independently checks all 27 weight vectors in {−3,0,2}³ against every extreme completion of a four-frontier example, including competing claims on the same unresolved utility. It checks that resolved sixths sum to six times the resolved sample size, reasons and per-race counts both sum to F, and the width removed is Eᵢ/N.

For an independent check against individual Roc executions, build the current binary and run `python benchmarks/exit_sensitivity.py --verify-holdout .build/derby`. It reruns each holdout seed exactly once per policy and checks resolved scores, all three exit counts, other-frontier counts, incident races and every reason string against the original 512-trial blocks. All 1,536 individual archived-build replays reproduced those counts. Independent CSV output matched byte for byte. [Analysis](../benchmarks/exit_sensitivity.py) · [Exact output](../benchmarks/exit-sensitivity.csv) · [Policy trials](../benchmarks/policy-trials.jsonl) · [Unilateral trials](../benchmarks/unilateral.jsonl)
