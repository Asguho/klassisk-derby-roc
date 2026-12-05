# A whole-game policy tournament

**The hand-playable `split-markers` checklist won 65.38% against the cash/horse pair and 39.50% against the shares/protect-lead pair on a separate 1,200-opening holdout.** It also had the highest observed win rate of its four tested policies in both matchups. The simultaneous 95% upper limits on its true shortfall from the best of those four were 4.12 and 3.94 percentage points. See the checklist and regret bounds below. [Hand-playable checklist](#a-hand-playable-betting-checklist-on-fresh-openings)

**Buying an early fee company did not demonstrate a general improvement over `protect-lead`.** Across the two equally weighted matchups the paired change was −0.17 percentage points, with a 95% interval from −2.71 to +2.40 points. Personal betting had a larger measured effect. Under otherwise identical company-first policies, enabling adaptive bets increased the winning rate by 19.50 points against cash and horse buyers (simultaneous 95% interval +13.78 to +25.42) and by 9.58 points against share and protect-lead buyers (+4.14 to +15.00).

## Holdout results

All 21,120 pilot and holdout games reached terminal scoring. The table shows the focal stable's **whole-game winning utility** as a percentage over the 1,200 held-out seeds in each opponent matchup. Currency is its mean terminal wealth in kroner, rounded to the nearest krone. The hand-playable `shares` rule produced 46.42% and 23.83%. The no-bet company rule still uses final-race computation for its certificates.

| Focal strategy | Cash / Horses | Wealth (kr.) | Shares / Protect-lead | Wealth (kr.) |
|---|---:|---:|---:|---:|
| `cash` | 29.54% | 9,706 | 23.71% | 9,318 |
| `horses` | 40.50% | 12,448 | 25.33% | 18,467 |
| `shares` | 46.42% | 53,830 | 23.83% | 6,526 |
| `adaptive` | 62.50% | 96,658 | 34.54% | 23,556 |
| `finish-aware` | 62.50% | 96,658 | 34.54% | 23,556 |
| `protect-lead` | 64.00% | 87,846 | 37.29% | 15,853 |
| `company-shares` | 66.17% | 98,708 | 34.79% | 17,642 |
| `company-no-bets` | 46.67% | 51,099 | 25.21% | 4,992 |

The pilot selected `company-shares` and the existing `protect-lead` reference. On held-out games the new company rule gained 2.17 points against cash/horse opponents and lost 2.50 against shares/protect-lead. The simultaneous per-matchup intervals (−1.94 to +6.33 and −6.75 to +1.83 points) include zero. Under equal matchup weights `protect-lead` achieved 50.65%, `company-shares` 50.48%, and `shares` 35.13%. The company rule's pooled gain over hand-playable `shares` was +15.35 points (simultaneous interval +10.85 to +19.68); this comparison changes both investments and the betting/late-game policy. The paired ablation above isolates personal betting conditional on the other rules. The two `company-shares` cash/horse and shares/protect-lead seat-specific rates respectively were (64.00%, 66.50%, 68.00%) and (39.75%, 29.88%, 34.75%) across 400 seeds per seat. Distinct seeds by seat introduce sampling variation; these observed differences do not identify a causal seat advantage.

`protect-lead` increased the observed winning rate over `adaptive` in each profile while reducing mean final wealth. Its final-entry certificate can deliberately forgo the last race's upside to secure a unique win. Against the two tested opponent pairs it remains a reasonable reference when choosing a single existing strategy. These trials measure unilateral policy substitutions against fixed opponents, conditional on the stated model. They give no opening-state equilibrium or exploitability bound. A next experiment can vary the number of shares already available or held by each rival when a fee-company purchase first becomes legal, and compare purchasing against passing on identical continuations. This would test whether loss of a scarce share opportunity explains the sign change between the two matchups.

## Decision rules

`company-shares` tries to buy a fee-collecting company during regular management in races two through five. While the stable owns neither A/S Trænertjenesten nor A/S Galopstald, it first considers the trainer, then Galopstald. It buys only if that company appears in the legal menu and its cash after the purchase covers one current-race entry fee. Otherwise it follows `protect-lead`. An eligible seat with no horse suited to today's race still reserves that fee. Existing legal-action generation enforces the two different management action types. The purchase preference can use an already available loan-funded balance but does not request financing. This tests whether an earlier state-specific benefit from company ownership carries over to whole games. Earlier experiments used two selected race-two investment opportunities. [Earlier conditional experiment](EARLY_INVESTMENTS.md)

The two candidates play as follows.

| Decision | `company-shares` | `company-no-bets` |
|---|---|---|
| Regular management | Early company rule, otherwise buy the first affordable Toto share; if no target is available, repay as far as possible while retaining 2,000 kr. | Same |
| Personal bets | Run eight fixed-seed race forecasts. Screen every affordable marker allocation using marked wealth standings and rerun the three highest screened allocations plus passing with the stake charged before the race. | Leave all four personal markers unused. The syndicate still places its prescribed stakes. |
| Final registration | Normally enter the largest affordable roster. Decline if this forces cancellation and the resulting settled estate is a unique win. | Same |
| During the race | Use the underlying share policy's extra-trade, card and forced-sale choices. In race ten, consider a certified override when a remaining horse is within six fields of home. The policy checks six strategic/random events and at most 256 nodes. If the search cannot certify an action, keep the default. | Same |

The `shares` control is an ordinary hand-playable checklist. Buy the first affordable share during regular management, otherwise repay while retaining 2,000 kr. Take an optional extra trade when it permits buying a share. Enter the largest affordable legal roster, keep the catalogue-order tie, and place no personal bets. Assign an available star jockey to the first registered horse, decline insurance, use the available star exception, pass optional non-share offers, choose the cheapest mandatory purchase, and take the first remaining legal option on ties or compulsory sales. The `cash` control omits purchases, and `horses` prioritizes the first affordable horse. The adaptive controls change marker betting, `finish-aware` adds the near-finish search, and `protect-lead` also checks whether a withdrawal secures a win. The regular share priority has no pot threshold. Each policy faces the actual correlated race, finance, debt and Toto outcomes. [Policy implementation](../src/SimplePolicyStudy.roc) · [Bet screening](../engine/AdaptiveBet.roc) · [Final entry proof](ENTRY_POLICY.md) · [Finish search](FINISH_POLICY.md)

## Paired experiment

Each policy played from the randomized opening against two ordered, fixed opponent pairs. The next clockwise rival used `cash` or `shares`, respectively. The other rival used `horses` or `protect-lead`. Every trial index rotated the focal seat modulo three. All eight focal policies and both matchup profiles received the same mixed seed at each index. An action can change later draws and economic outcomes. The settings were zero opening pot, photographed Toto strip as laid, strict model odds, absolute-seat invoice ordering, and the model's bank trades, cancellation income, bankruptcy and final distribution conventions. Tied first place received the applicable fraction of a win.

The 120 pilot openings (40 per seat) selected one of the two new company rules and one of six existing controls. Selection maximized mean lower winning utility across the two equally weighted opponent profiles. Pilot ties preferred `protect-lead` among controls and `company-shares` among new candidates. A disjoint 1,200 openings (400 per seat) assessed every policy after selection. The same openings were reused across the two opponent profiles, so their pooled differences are computed within seed before inference. The raw file preserves each policy, ordered rivals, physical seat, pre-mix index, mixed seed, exact sixths of terminal utility and wealth, Toto balance and any frontier race. [Experiment and analysis](../benchmarks/simple_policy_study.py) · [Per-game data](../benchmarks/simple_policy_games.csv.gz) · [Full results](../benchmarks/simple_policy_results.json)

## Translating sampling error into intervals

A missing terminal result contributes the whole interval from zero to one. A pair's lower difference subtracts the reference's upper utility from the candidate's lower utility. Its upper difference reverses those endpoints. These bounds preserve a game's possible outcomes without replacing a frontier by a loss. The absolute-rate family uses two-sided Hoeffding with a Bonferroni adjustment over 16 rates.

For paired differences in [−1,1], split the family error budget equally between Hoeffding and a test based on nonnegative products, then across tails and comparisons. For the second bound, average each consecutive block of three paired differences into X, covering one trial per physical seat. For a hypothesized mean at most m and fixed r in {1/8,1/4,1/2,3/4}, the factor `1 − r + r(1 + X)/(1 + m)` is nonnegative and has expectation at most one. The product across independent blocks still has expectation at most one. Average those products across the four fixed values of r; Markov's inequality rejects when that average exceeds the reciprocal tail error. The factor decreases with m, so bisection gives a lower confidence limit. Apply the same procedure to negated upper endpoints for the upper limit. Intersect the two methods' limits after splitting their error budgets. The 14 per-matchup paired comparisons share one 95% family, the six selected-candidate contrasts against existing controls share another, the two paired personal-betting ablations share a third family, and the independently pilot-selected pooled contrast has its own 95% interval. These statistical interpretations assume independent pseudorandom openings across indices, with the same distribution of three-seat blocks. A policy's terminal utility from a fixed seed is deterministic.

## Reproduce

```sh
scripts/roc build --opt=speed --output=.build/simple-policy src/SimplePolicyStudy.roc
scripts/roc test src/SimplePolicyStudy.roc
python3 benchmarks/simple_policy_study.py .build/simple-policy
scripts/roc build --opt=speed --output=.build/simple-policy-reference src/Main.roc
python3 benchmarks/simple_policy_verify.py .build/simple-policy .build/simple-policy-reference
.build/simple-policy move company-shares data/decision-live-exact.game
```

For verification, supply a native main CLI built from the same source revision, including priced training labels. The public advisor returns a legal action ID and label for the actor whose turn the transcript reaches. The selected policy also controls that seat's forecasts; the other seats retain their declared profiles. A study command such as `.build/simple-policy scan shares cash horses 3000 3` plays three complete games with seat rotation. The driver checkpoints each 30-game block by executable checksum and reuses complete blocks on restart.

The original native run completed in 242.8 seconds using three worker processes on the shared machine. The exact reserve boundary, company priority, ownership stop and late cutoff are covered by the Roc tests. The CLI differential check compares 36 complete baseline outcomes across rotated seats, resolves the trainer and Galopstald menu by legal ID, and checks the recorded final horse-order decision. [Validation driver](../benchmarks/simple_policy_verify.py)

## A hand-playable betting checklist on fresh openings

`split-markers` keeps the `shares` management, insurance, forced-sale, jockey and card rules above. It uses neither race forecasts nor a game-tree search. At race-ten registration, decline if declining forces cancellation even when later seats enter as many horses as legally possible and immediate settlement makes this seat the unique winner. When payment would require a forced sale, this shortcut makes no change. Otherwise enter the largest affordable legal roster. Carry out the following marker rule on each personal betting turn.

1. With fewer than two participating colors leave all markers unused. For races one through nine set aside 200 kr. before selecting markers. During race ten use the full cash balance.
2. During race ten also pass if this seat's current marked estate leads **each** surviving rival by strictly more than 34,200 kr. Add cash, horse values at their win counts, companies, bonds and the model's ordinary-plus-residual liquidation of the current Toto balance. Subtract debt and exclude jockey resale value. This snapshot includes stakes already posted by earlier bettors. Future results, prizes, remaining interest and bets can change the lead. The threshold is a heuristic.
3. Rank horses in current move order. If all starters are two-year-olds on the same starting field and nobody has a star or a skipped opening stride, put Figaro first when present. Read down the resulting list for the first **two distinct colors**. Betting is on colors.
4. Consider the 1,000, 500, 200 and 100 kr. markers in that order. Set aside any marker larger than the remaining spendable cash. Put the first marker you can afford on the leading color and every subsequent affordable marker on the second. Subtract each placed marker from spendable cash. With 1,800 spendable this produces 1,000/800. With 900 it produces 500/300. On the supplied race-one betting turn its 1,800 kr. cash produces 1,000 on Figaro's White and 600 on Blue after the 200 kr. reserve. The rule handles physical chips directly and does not borrow to bet. [Opening example](../data/opening-betting-actions.game)

At the known final-race horse-order checkpoint the checklist retains the existing order and moves Caruso first. The exact conditional win probabilities are 4291/18720 for Caruso first and 14111/14560 for Tristan first. This is one reached decision where the checklist loses **73.9942 percentage points of winning probability** relative to the certified move. It is an exact conditional counterexample to universally optimal play, distinct from average whole-tournament regret. [Checkpoint](../data/decision-live-exact.game)

The rule was frozen before running a separate 1,200-opening seed block starting at pre-mix index 9,814,530,000. Only the checklist and the three prespecified `cash`, `shares` and `protect-lead` controls competed. With both original ordered opponent profiles this gives an additional 9,600 complete-game attempts, 400 focal games per physical seat per policy and profile. A shared seed within each case pairs all four strategies. For each matchup the absolute winning utility and three paired contrasts are included in one joint 95% family of eight quantities across both matchups. The same bounded-variable and seed-block tests apply. Tested-class regret is the advantage of the strongest of these four feasible policies over the checklist. Its interval maximizes the three paired gap bounds and zero, covering selection of the empirical strongest control. Against the very best possible response to the two fixed rivals, that class-regret lower bound still applies. The only general upper bound here is one minus the checklist's lower winning-probability bound. [Separate experiment](../benchmarks/simple_policy_checklist.py) · [Games](../benchmarks/simple_policy_checklist_games.csv.gz) · [Results](../benchmarks/simple_policy_checklist_results.json)

### Checklist results

All 9,600 games reached final scoring. Scores below average each seat's share of a terminal win. The focal seat occupied each physical position 400 times per matchup.

| Policy | Facing Cash / Horses | Mean wealth (kr.) | Facing Shares / Protect-lead | Mean wealth (kr.) |
|---|---:|---:|---:|---:|
| Split-markers checklist | 65.375% | 87,455 | 39.500% | 18,949 |
| `protect-lead` | 64.375% | 88,868 | 37.125% | 17,443 |
| `shares` | 47.042% | 53,910 | 22.833% | 5,045 |
| `cash` | 28.250% | 8,341 | 23.042% | 7,083 |

| Paired checklist advantage, percentage points | Facing Cash / Horses | Facing Shares / Protect-lead |
|---|---:|---:|
| Over `cash` | +37.13 [30.78, 43.61] | +16.46 [10.24, 22.74] |
| Over `shares` | +18.33 [12.24, 24.66] | +16.67 [10.86, 22.63] |
| Over `protect-lead` | +1.00 [−4.12, 5.99] | +2.38 [−3.94, 8.73] |

The checklist's own simultaneous 95% winning-utility intervals are **60.47–70.28%** and **34.59–44.41%**. Against cash/horse buyers its rates in seats 0, 1 and 2 were 67.00%, 63.375%, and 65.75%. Against shares/protect-lead they were 41.25%, 36.50%, and 40.75%. These are descriptive seat estimates. The measured gains over `shares` include both wagering and the final-registration shortcut; the tournament did not isolate their individual contributions or establish a Figaro-specific gain.

Among the four tested policies, observed regret was **0.00 pp in both matchups**. Under the simultaneous bounds, true regret in that class lies in [0, 4.12] and [0, 3.94] pp. Against unrestricted best responses to the same fixed opponents, only [0, 39.53] and [0, 65.41] pp are established. There is evidence of improvement over the two passive controls in both matchups. Neither interval versus `protect-lead` establishes a winning-probability advantage. The hand rule nevertheless supplies a practical policy with no simulation requirement. A fresh blocked comparison could separately toggle the split, Figaro priority and final cancellation shortcut.

```sh
python3 benchmarks/simple_policy_checklist.py .build/simple-policy
.build/simple-policy move split-markers data/opening-betting-actions.game
```

### Stress test against two betting rivals and two horse buyers

The same compiled checklist and the two fixed controls `protect-lead` and `cash` played 900 fresh, paired openings against each opponent profile. In one profile the next clockwise rival used `adaptive` and the other used `protect-lead`; both can place personal bets and buy shares. In the other both rivals used `horses`, prioritizing affordable horse purchases and leaving their personal markers unused. The focal seat rotated through 300 games per physical seat for each row. Pre-mix seed indices began at 14,217,360,000. All settings, action priorities and thresholds stayed fixed. The two absolute checklist rates and four paired contrasts have a separate simultaneous 95% family. The previous holdout contributed no games to these results. [Stress-test outcomes](../benchmarks/simple_policy_stress_games.csv.gz) · [Intervals and seat breakdown](../benchmarks/simple_policy_stress_results.json)

```sh
python3 benchmarks/simple_policy_checklist.py .build/simple-policy --stress
```

All **5,400** games settled. Each cell in the first three rows is the observed chance of winning the entire game, including a tied winner's share. Square brackets in the last two rows give simultaneous 95% intervals for the paired differences in percentage points.

| Focal policy or paired comparison | Two bettors (`adaptive` / `protect-lead`) | Two `horses` buyers |
|---|---:|---:|
| Hand-playable `split-markers` | 37.28% | 71.17% |
| `protect-lead` | 33.89% | 69.72% |
| `cash` | 25.44% | 24.78% |
| Checklist minus `protect-lead` | +3.39 pp [−3.31, +9.95] | +1.44 pp [−4.68, +7.40] |
| Checklist minus `cash` | +11.83 pp [+5.42, +18.21] | +46.39 pp [+38.94, +53.66] |

The checklist's absolute winning-utility intervals were 31.75–42.80% and 65.64–76.69%, respectively. Its point estimate led the three-policy field in each matchup. True regret within that three-policy field has a simultaneous upper bound of 3.31 points against two bettors and 4.68 against two horse buyers. Its positive paired differences over `cash` survived in both settings. Comparison with `protect-lead` remains unresolved. The different matchup win rates are measured against these specific policy pairs; the two-bettor profile also changes how the opponents invest and cannot isolate a causal effect of rival betting.
