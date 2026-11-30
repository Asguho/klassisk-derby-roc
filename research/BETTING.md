# Terminal betting decisions

`./derby advise tests/kernels/three-colors.txt` ranks the first seat's legal bets in a supplied joint terminal distribution. Every row specifies the winner, odds and all players' settled economic wealth in the same outcome. The two benchmark kernels are synthetic stress fixtures. Their probabilities do not estimate an actual lineup.

## Input and scope

1. Select `sequential`, `sequential-raw`, `best-response`, `simultaneous-pure`, `simultaneous-mixed=N` or `verify-mixed`. An optional second word `sixths` makes conditional wealth columns integer sixths of a krone, so a three-way residual can be represented exactly. Odds, buying power and chips always use whole kroner.
2. Enter three cash limits for personal stakes. These differ from terminal wealth. In `sequential` the players commit once each in seat order 0, 1, 2 and observe earlier commitments. In `best-response` seat 0 acts and the other two have already committed. Include their stakes and returns in the corresponding wealth columns.
3. Enter the number of distinct participating colors, 1–5. Consecutive color IDs start at 0 and map to the supplied lineup. Horses of the same color share one destination.
4. For every positive-probability outcome, enter six integers `weight winning_color gross_multiplier wealth0 wealth1 wealth2`. Relative integer weights give exact probabilities when divided by their sum. Use `-1 0` for a refunded, abandoned race. Base wealth must exclude the acting bettors' personal stakes and proceeds. Horse values, awards, debt, commissions, insurance and Toto distributions can all vary by row. Equal colors with different odds, accounts or wealths generally require separate rows.
5. `verify-mixed` also reads `mix seat count destination100 destination200 destination500 destination1000`. Counts for each seat sum to the same positive denominator up to 1,000. Each listed bet must be affordable. A destination of −1 leaves that chip unused. `simultaneous-mixed` without an iteration count runs 64 updates. Counts from 0 through 999 are accepted.

The distribution must be valid for **every candidate bet**. A staking decision can change later borrowing, fees on liquid balances, solvency, purchases or another player's response during the race. Reusing one fixed kernel in those states is unsound. Supplying sampled weights gives an exact answer for the empirical distribution only. Neither the overall simulator nor global horse rankings provide a general terminal betting distribution. Visible board markers establish observability after their placement. Commitment order in the 2023 edition is unresolved.

Each chip has a different denomination. Since 200 exceeds 100, 500 exceeds 300, and 1,000 exceeds 800, each subset sum identifies exactly which chips were used. A vector of color stakes therefore uniquely specifies a physical allocation. The full unfiltered list has `(colors+1)^4` elements. Filters apply to affordability and available colors. An action may have the same continuation as another despite a different stake vector.

## Exact comparisons

For outcome mass `w`, assign `6w/k` points to each of the `k` wealth leaders. Win numerators share denominator `6 sum(w)`. Wealth numerators share denominator `scale sum(w)`. Supported input bounds certify signed integer products and sums. The sequential dynamic program selects the acting seat's greatest win probability and then its own greatest expected wealth. A remaining tie selects the first lexicographic chip assignment, with unused preceding each color. Full continuation payoff vectors propagate to earlier seats. This convention selects one subgame-perfect outcome where complete indifference permits several.

For the last mover, let `M` in each row be the greater of both rivals' wealths. The outcome payoff only depends on whether the bettor's own wealth lies below, at or above `M`, and whether both rivals equal `M`. Binary search maps `M` to the first attainable wealth at least that large. Store this rank and whether equality is possible with one or two rivals. Two histories with the same vector of such keys assign every last move identical win utility and expected wealth. Cache that player's chosen move and recompute the full vector in each history. Storing a full three-seat value at this key would be unsound. The dictionary compares complete keys on collisions.

After some rows have been evaluated, `points_so_far + 6 * remaining_mass` bounds an action's best possible numerator. Stop only when that bound cannot beat the incumbent's exact lexicographic score, including its precomputed expected wealth and the stable ordering. The test applies to the acting last seat. No zero-sum pruning of another seat's value is used. `sequential-raw` disables memoization and partial expansion.

For simultaneous pure equilibria the solver retains **every** own primary-and-secondary maximizing response against each rival pair. It intersects the three best-response correspondences and counts all pure equilibria. Where there are many it displays up to four examples. Zero certifies absence of a pure equilibrium in that kernel.

## Mixed strategies and error certificates

Conditional on one kernel row and independent mixed strategies, let `L_i` and `E_i` denote the probabilities that rival `i` has strictly lower and exactly equal wealth to a given own action. The split-win probability is

```
L_1 L_2 + (E_1 L_2 + L_1 E_2)/2 + E_1 E_2/3.
```

Precompute ranks of attainable wealth and use integer histograms per row and seat. This contracts the product distribution without enumerating action triples. Against the product of the opponents' mixtures, the best unrestricted deviation is among the pure actions by linearity. Consequently each `unilateral_win_gain_numerators[i] / win_denominator` is the exact maximal improvement against those opponents, including deviations to mixed strategies. It measures Nash regret, not distance from a particular equilibrium's value. Wealth gain is separately computed for an exactly indifferent primary best response. The largest gain certifies an epsilon-equilibrium for win probability in that kernel. `primary_equilibrium` and `lexicographic_equilibrium` distinguish the two notions.

The candidate generator synchronously best-responds to opponents' empirical marginal frequencies, starting with unused chips. Among visited product profiles it retains the smallest measured maximum regret. Convergence in general three-player games is not assumed. `verify-mixed` checks a supplied strategy directly, with no search.

### A conditional game without a lexicographic mixed equilibrium

Three colors win with weights 4, 2, 1 and gross odds 2. Players A and B each have 100 kr available. Before these last bets A's wealth is 1,050, B's is 1,000 and C has 0 wealth and no available chips. Denote passing or staking on color 0, 1, 2 by P, 0, 1, 2. In units of one seventh, A's win probability is

| A / B | P | 0 | 1 | 2 |
|---|---:|---:|---:|---:|
| P | 7 | 3 | 5 | 6 |
| 0 | 4 | 7 | 5 | 6 |
| 1 | 2 | 3 | 7 | 6 |
| 2 | 1 | 3 | 5 | 7 |

A can guarantee a win against any pure B by copying. B can sometimes win against any pure A by betting a different color. Thus no pure equilibrium exists. The four actions' expected personal betting profits are 0, 100/7, −300/7 and −500/7 kr for either active seat. They are distinct and independent of opponents' strategies. Against any opponents' mixtures, among the pure primary best responses **exactly one** has maximal expected wealth. Any mixture giving weight elsewhere is strictly worse in the lexicographic ordering. Every lexicographic best response must therefore be pure. This game has no lexicographic Nash equilibrium of any kind.

On the primary win-probability objective A mixes `(7,9,1,0)/17` and B mixes `(4,3,10,0)/17`. Multiplying the matrix by the opposite mixture shows that each supported action is a best response and that neither unused color improves upon it. A wins with probability **87/119** and B with **32/119**. The rational profile and zero unilateral primary gains are verified by `./derby advise tests/kernels/lexicographic.txt`. The tie-utility wealth gains are 1,100/119 and 4,400/119 kr. This result concerns this constructed kernel. It does not establish that this kernel arises in play or that the official full game lacks an equilibrium.

## Experiments

The test was whether affordability and exact thresholds make full-chip three-seat search feasible. The raw baseline traverses all final action profiles. Compression changes only last-seat response reuse and chance expansion. The machine used Roc `--opt=speed` on x86-64 Linux. CPU, wall time, RSS, counts and outputs are saved under `benchmarks/`. Compilation is excluded from timings. The measured solver executable used a CLI harness with the same `Endgame.run` entry point. Runtime and RSS vary by host.

| Colors | Method | Last-seat action profiles evaluated | Chance rows tested in last-seat comparisons | Wall time | Peak RSS |
|---|---|---:|---:|---:|---:|
| 3 | Raw | 16,777,216 | 50,331,648 | 0.230 s | 10.4 MiB |
| 3 | Grouped and bounded | 4,617,472 | 7,120,128 | 0.070 s | 15.2 MiB |
| 5 | Raw | 2,176,782,336 | 10,883,911,680 | 35.87 s | 10.8 MiB |
| 5 | Grouped and bounded | 640,310,832 | 1,246,214,049 | 7.43 s | 68.7 MiB |

All ranked root actions, utilities, expected wealths and continuations agreed between methods. The five-color case has 1,679,616 distinct first-two-action profiles. Of these, 1,185,549 reused a last-seat decision. This demonstrates how branching and memory increase even with short kernels. It gives no benchmark for coupled in-race financial decisions or ten-race complexity.

For the three-color fixture, with two opponents fixed at zero new stakes, A wins with probability 4/5. Public sequential rational play gives win probabilities `(1/5,1/2,3/10)` and A stakes only 500 and 1,000 on color 1. In simultaneous play there is no pure equilibrium. The largest unilateral win gain from the initial all-pass strategy was 0.8. After 64 empirical updates the best observed product mixture reduced it to 0.042324 or less. After 999 updates the maximum was exactly `524794259/56471520000`, below 0.009294. For five colors the corresponding 999-update regret was `488854737/28927721250`, below 0.016900. These certificates cover the specified joint outcomes and information models only.

A separate two-color fixed-opponent fixture in `Endgame.roc` uses weights 3 and 2 at gross 3 and 4, with base wealths 2,600, 3,000 and 2,800. Against committed opponents, the win-first optimum assigns the 100 and 500 chips to color 1 and the 200 and 1,000 to color 0. The actor wins either way and expects 3,920 kr. Putting all chips on color 0 maximizes expected wealth at 4,040 kr and wins with probability 3/5. The exact wealth-maximizer is separable when only own expected wealth matters and the stake budget admits all chips. These observations do not support a universal diversification policy.

To reproduce, run `scripts/solver-benchmark --verify` for three colors and `scripts/solver-benchmark --fixture five-colors` for five. The seeded independent Python verifier materializes each normal-form payoff table, intersects best-response sets and explicitly multiplies mixed-profile probabilities. Across 48 generated small games it checked 14,467 pure profiles and 240 CLI evaluations. Five games lacked a pure equilibrium and three had multiple pure equilibria. The verifier compares full ranked principal variations and exact payoff and regret numerators. An exact continuation for the full game would additionally need endogenous outcome rows or joint search incorporating the cash-dependent card effects.

The public sequential recursion follows Luckhardt and Irani's `maxⁿ` construction, using a card mass expectation wherever a chance outcome follows a commitment. Korf and subsequent work show why ordinary two-player deep alpha–beta cutoffs cannot generally be transferred to three or more individually optimizing players. The local tests above compare only the acting seat against admissible bounds and return a complete vector for continuation choices. [Luckhardt and Irani, 1986](https://aaai.org/Papers/AAAI/1986/AAAI86-025.pdf) · [Korf, 1991](https://www.sciencedirect.com/science/article/pii/000437029190082U) · [Sturtevant and Korf, 2000](https://cdn.aaai.org/AAAI/2000/AAAI00-031.pdf)

## Additional exact reductions and algorithm comparisons

Two terminal rows may have different absolute wealths while yielding the same decision for every possible action profile. Within each row subtract seat 0's base wealth from all three wealths. If the resulting two nontrivial differences, winning color and gross odds match, add the row weights. No player's rank or ties change. Restore the unconditional weighted sum of removed shifts once in each expected-wealth numerator. This is an exact projection for these terminal objectives, including mixed deviations. The original joint kernel remains the source for individual wealth distributions or conditional variance. An earlier decision with taxes on cash or another transaction after the shock cannot use this argument.

The experiment deliberately generated thirty common-wealth translations of each of the three base outcome rows. In that stress case, coalescing reduced 90 rows to 3. Keeping the same threshold cache and cutoff, checked last-seat outcomes fell from 224,631,267 to 7,120,128 and wall time from 3.32 s to 0.287 s. Raw full-profile evaluation took 8.02 s and checked 1,509,949,440 rows. All four ranked plans, utilities and mean wealths matched exactly. Future measured game kernels may contain fewer common shifts. `scripts/solver-benchmark --translated-copies 30` reproduces this comparison. [Translated-row experiment](../benchmarks/translated-kernel.json)

On the original fixture, toggling one mechanism at a time gives 50,331,648 checked rows without the cache or cutoff, 25,428,135 with only the cutoff, 13,852,416 with only the cache, and 7,120,128 with both. Repeated timings under differing CPU load vary more than these deterministic operation counts. Run `scripts/solver-benchmark --ablation`. [Ablation results](../benchmarks/betting-ablation.json)

### Discovering rational mixed equilibria

`./derby advise tests/kernels/support-discovery.txt` receives the payoff kernel and budgets, without any proposed mixing weights. `simultaneous-support` builds the primary-payoff bimatrix from the common outcome rows for two strategic seats; the fixed seat retains its wealth and may win or tie. For each pair of candidate supports of the same size, the solver constructs the two linear systems consisting of normalization and the weighted indifferences among supported pure moves. Integer determinants and Cramer's rule recover candidate probabilities. The inequalities for all omitted actions, realized win utilities, and wealth tie breaks are then checked by the independent CDF-based best-response evaluator. The search prefers a lexicographic equilibrium whenever one is discovered. The witness yields the `(7,9,1,0)/17` and `(4,3,10,0)/17` profile directly in Roc. The pure census also certifies nonexistence of a lexicographic equilibrium when every active seat has distinct own EVs and no pure profile meets the best-response criterion.

This bounded support search accepts at most seven actions per active seat, up to four strategies per support and a common rational denominator up to 1,000. For four strategies the non-normalization entries of the indifference system have magnitude at most `6 × 10^9`. The determinant expansion is bounded by `4! (6 × 10^9)^3`, within signed I128. The solver skips singular systems, asymmetric support sizes and larger denominators. Failure to find a witness returns an unresolved status. The limits constrain discovery; a returned exact equilibrium has been checked against the full legal action sets. [Discovery certificate](../benchmarks/mixed-discovery.json)
