# Calibrating financial race decisions against exact values

A planner that chose whether to take a legal stable tip after **eight paired rollouts** selected an action with strictly lower full-game win probability on **41 of 512** state/seed combinations. That cost an average **2.04 percentage points** of game-winning utility. Covering the first galop draw by multiplicity before resampling reduced those figures to **13 of 512 and 0.43 points**, at the same number of continuations per action. In one eight-rollout case the ordinary planner surrendered 52.38 points. The state generator intentionally concentrates on wealth thresholds; these rates apply to this benchmark distribution.

## Experiment

The hypothesis was that sampling a small number of likely race winners suffices for financial action selection in a late race. The comparison measured the actual loss in winning probability against exhaustive calculation, even when the planner gave its recommended action a high estimated value. Budgets were 1, 4, 8, 32 and 128 continuations per action. The baseline is the current fixed PreserveCash in-race policy, which declines an optional tip. A second comparison changed only the first-draw sampling scheme. The methods share all card rules, subsequent movement, odds, bet, Toto, settlement and tie scoring.

A stable-tip decision is a regular **in-race chance-card decision**. After a 1,000 kr. tip has been offered on a participating color the owner may decline, or take it and put 1,000 kr. in escrow. This is separate from placing the four regular betting markers before the start. This calibration does not directly measure the all-allocation pre-race finder in AdaptiveBet, or the earlier management planner. Both available tip actions were considered, so there is no shortlist error here.

### Generated state distribution

128 final-race positions were generated independently of planner rollouts. Four separate planning seeds were used for each. The raw table records the horse names in move order, race round, tip color, per-player post-wager cash and shares, previous 200 kr. marker and its color, Toto pot, wealth-margin targets and the remaining unknown pool. The generator is deterministic from its seed and integer state ID.

- There are three different age-two horses, one per player, all with one previous win. The lineup is drawn without replacement from five horses. The data contain 52 distinct ordered lineups. Seat 0 has just landed on its final red square, field 29, with the other horses at 31. The tip targets one of the other two colors. The shared movement column is selected from rounds 9–12.
- The next unknown galop prefix contains one to five copies of the +2 card and one to four skip cards (physical cards 11–14). There are 2–9 cards in the prefix. The known bottom queue contains the rest of the physical deck, with an observed finishing card 10 first. All 20 galop and all 30 chance cards are accounted for. The remaining red deck cannot affect these continuations: every active horse is at or past the last red field and no later draw in this suffix sends it back to a red field.
- Seat 0 starts with 600,000 kr. and the other two cash balances range from 262,200 to 795,000 kr. Shares are drawn separately from 0 to 3 per seat. The pot ranges from 0 to 70,000 in steps of 1,000. The prescribed black/blue final bet pays on the same outcome as the tip and an already committed ordinary 200 kr. marker. There is no debt, company ownership, insurance or jockey. Finishing prizes, changes in horse value, the historical Toto liquidation and terminal ties are included.
- 64 **crossing** states target a small lead for the drawer when the non-tip rival wins, and a recoverable deficit when the tip color wins. 32 **broad** states choose the two immediate rivals' target margins independently within ±30,000. Another 32 **tie** states target the thresholds at which taking the tip ties one opponent. Target margins use an immediate finish and may differ from eventual margins when horses skip and move. The 600,000 cash offset keeps this a solvent test. These designed predecessor snapshots have not all been shown reachable through a complete opening-to-race-ten history.

55 positions strictly favor taking the tip, 38 strictly favor passing and 35 tie on winning probability. None tie on both winning probability and expected wealth. The pass baseline loses an average **15.00 percentage points** relative to the exact action across the 128 positions.

### Oracle and sampling

The oracle expands each successor to termination. With (m) copies in a prefix of (n) unknown cards it assigns probability (m/n); a known queue head is deterministic. It uses a common integer probability mass of (n!), so terminal win and wealth numerators are exact with denominator (6n!). The factor of six handles all tied-winner utilities for three players. There were 1,948 exhaustive terminal visits across the 256 action trees. A second implementation, FinanceSearch, visited 5,844 nodes. Its outward-rounded intervals contained every exact utility and wealth numerator, with no unresolved rule, depth or budget branches. Both checks share the physical game transitions, so they validate search and weighting rather than independently validating the rule transcription.

Ordinary paired rollouts run the actual financial simulator independently across trials, pairing the random stream for passing and betting within a trial. The planner compares its own summed terminal utilities, breaking ties by summed final wealth and then passing. The stratified variant begins each block with a fresh random permutation of the physical copies in the first unknown pool. Every completed block visits each possible first draw exactly as often as its multiplicity requires. Remaining draws follow the usual conditional simulator. Randomization prevents a bias from an incomplete last block or from ordering the physical copies by card ID. The 512 state/seed comparisons at each budget include four repeated valuations of each state; they are not 512 independently generated positions.

| Trials per action | Ordinary wrong / 512 | Stratified wrong / 512 | Ordinary mean regret (points) | Stratified mean regret (points) | Ordinary / stratified mean absolute error of the selected probability (points) |
|---:|---:|---:|---:|---:|---:|
| 1 | 141 | 150 | 8.271 | 9.080 | 30.22 / 30.31 |
| 4 | 72 | 43 | 3.749 | 1.851 | 14.91 / 9.95 |
| 8 | 41 | 13 | 2.042 | 0.434 | 10.85 / 6.71 |
| 32 | 7 | 2 | 0.218 | 0.033 | 5.36 / 2.99 |
| 128 | 1 | 1 | 0.0065 | 0.0065 | 2.77 / 1.44 |

“Wrong” counts only strictly suboptimal winning probability. Regret is the true optimal winning probability minus the true winning probability of the sampled choice. Valuation error compares the planner's estimate for its chosen action with that action's exact value. Eight ordinary rollouts overestimated selected values by 4.30 points on average. Eight stratified rollouts overestimated by 1.07 points. At 128 trials, lexicographic errors still occurred 23 times for ordinary sampling and 14 times for stratification, mostly when the primary utilities tied and the sample gave misleading evidence about their equality. Even correct choices can have imprecise probability estimates.

The extra structure did not improve the single-rollout comparison. It helped from four draws onward, where a block can start covering a meaningful fraction of the first-draw mass. At eight draws ordinary regret was 3.29 points in the crossing cohort, 0.21 in the broad cohort, and 1.37 in the tie cohort. A single nominal accuracy rate therefore depends strongly on how financial thresholds are sampled.

## Reproduction and raw numbers

Run `scripts/benchmark-calibration` in the project root. It compiles `src/CalibrationBench.roc` with the pinned compiler's optimizer, runs the two policies and exact checker, independently checks output dimensions, integer denominators, sampled action comparisons and deck-structure inputs, and writes `benchmarks/calibration/state-and-rollout-values.csv.gz` and `benchmarks/calibration/summary.json`. Each row contains the exact and sampled win/wealth numerators for both choices; the sampled denominator is six times the trial count. The seed for cases differs from the seed for the planner. `scripts/roc test src/CalibrationBench.roc` additionally checks a position with known exact values and verifies the permutation inventory.

The next calibration should use action states saved from forward ten-race game histories and explicitly weight them by their actual frequency under a specified policy. Extending the same comparison to multiple future decision makers would distinguish error from modelling a rival policy from the sampling error measured here.
