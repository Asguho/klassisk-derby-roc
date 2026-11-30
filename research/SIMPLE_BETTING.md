# Endgame betting with four markers

**There is an exact lookup for all twenty ordered two-year-old duels when you bet last, both rivals have passed, and the finish cannot change anyone’s wealth except through your own bet.** Give the table the horses in starting order, the number of rivals tied for richest (one or two), and your deficit in kroner. A lead is a negative deficit. The 1,443 rows cover every integer deficit. Marker destinations are −1 for unused, 0 for the first mover and 1 for the second. Blank bounds extend indefinitely. Each row maximizes your tournament win probability, then your expected wealth. For example, with Caruso starting before Figaro and both rivals 11,000 kr. ahead, put 100 and 1,000 on Caruso, 200 and 500 on Figaro. Your exact probability of winning is 22,499,368,951,877 / 120,679,663,104,000, about 18.64%. [Exact lookup](../data/neutral-duel-optimal-bets.csv)

## A three-band rule for play

Use this card if all four markers are affordable, both rivals passed and their estates and yours have no finish-dependent exposure. Measure your **deficit against the richest rival**, after accounting for all finish-independent assets and obligations.

| Your position | 1st mover | 2nd mover |
| --- | ---: | ---: |
| Already leading | Pass | Pass |
| Level or 1–6,200 kr. behind | 1,000 | 800 |
| 6,201–10,199 kr. behind | 1,200 | 600 |
| 10,200–34,200 kr. behind | Put all 1,800 on the horse indicated by the odds card for your deficit | |
| More than 34,200 kr. behind | Every allocation has zero winning probability | |

For the middle split, the 1,000 and 200 markers go on the first mover. For the all-in row, read the line for the actual ordered pair. It gives the better color for 10× or 20×, for 20× alone, and for the 16,200-kr. boundary where a 10× return ties the richest rival. At 34,200 a 20× return ties. When a large lead or deficit makes many bets equivalent for winning, use the exact lookup for the expected-wealth tie-break. [Printable odds card with exact probabilities](../data/simple-bet-odds-card.csv) · [Roc implementation](../src/SimpleBetRules.roc)

The three-band rule captured **96.52% of the improvement over passing** across 1,120,016 held-out positions. Mean regret was **0.3565 percentage points** and the worst was **7.39 points**. It matched the optimum on winning probability in 1,004,808 positions. Of 547,216 positions where some improvement was available, it captured at least 90% in 482,839. The 572,800 positions where passing already achieved the optimum contribute zero available gain. Every possible lead from −35,000 to +35,000 kr. receives equal weight, for eight ordered lineups and both ways the two rivals can occupy first place. Any inferior rival wealth gives the same primary utility as the tested 3,000-kr. separation because only the number tied for richest can change a win or tie. [Measured results](../benchmarks/simple-betting.json)

A simpler version splits 1,000/800 through a deficit of 8,200, then uses the odds card. It captured 94.38% on the same exhaustive deficit sweep. Choosing the first mover automatically above 8,200 reduced capture to 86.05%. An early check with only 13 sampled wealth gaps put that last figure at 97.25%, which motivated the exhaustive check. The measured ratios depend on how the testing positions are weighted.

### Why there is an exact rule above 14,200 kr.

Let *x* and *y* be your stakes on the two colors. A win by the first color at gross odds *g* adds *gx − x − y* to your terminal wealth. To have a chance of matching your deficit on **both** colors, even at 20×, the deficit must be at most *20 min(x,y) − x − y*. The largest legal value is **14,200**, using 1,000/800. The smaller stake is at most 800. Without the 1,000 marker the combined stake is at most 800. With it on one side, the other cannot exceed 800 and an additional krone on the larger side only raises the cost. Thus, above 14,200, a split can pay enough on at most one color. Moving all markers onto that color weakly improves the payoff on every outcome that could produce a win or tie. An abandoned race refunds all stakes and leaves a trailing bettor behind.

From 14,201 through 16,199 the primary optimum is all-in on the larger joint probability of that color paying 10× or 20×. At exactly 16,200 compare its 20× probability plus its 10× probability divided by the number sharing first in the resulting tie. Above 16,200 compare 20× probabilities. Beyond 34,200 no bet suffices. This proves the primary objective for any probabilities on the specified odds and refund support. The exact lookup resolves secondary wealth preferences among all 81 allocations. The exhaustive sweep also verified the bound in every held-out lineup. The same all-in reduction applies under outcome-dependent rival wealth if the focal bettor needs more than 14,200 on every nonabandoned outcome and the joint kernel is independent of its stake. In that case the qualifying payout can differ by outcome.

## When rivals have bet or own the runners

As last bettor, consider **passing, 1,800 on either horse, 1,100 on either horse, 1,200/600 in either direction, and copying either rival's visible markers**. That gives at most nine choices, including pass. Copying can preserve a financial lead over a rival whose own bet would otherwise reverse it. To choose among the nine, count an outright tournament win as 1 and a tie with one or two rivals as ½ or ⅓. Weight those scores by joint finish frequencies, including zero payouts and abandonment. The calculator does that arithmetic with frequencies pooled from twelve training lineups. It accepts both prior commitments, the three pre-stake estates and the two horses’ specified prize and lameness exposures. Its forecast applies to the unnamed matchup represented by that pool. [Calculator](../scripts/simple-bet-guide) · [Training kernel](../data/simple-bet-pooled.bets)

For example, A puts 200 on the second horse and 1,000 on the first. B puts 100 on the second and 500 on the first. A starts with 100,000 kr., B with 97,000 and you with 99,200. With zero horse-related payouts, run the following from the project root. Destinations are listed in 100, 200, 500, 1,000 marker order for each earlier bettor.

```sh
scripts/simple-bet-guide -1 1 -1 0 1 -1 0 -1 100000 97000 99200 0 0 0 1800
```

The calculator selects 1,200 on the first horse and 600 on the second. If this specific lineup is Figaro first against Caruso, the exact best bet is only 300 on Caruso. The shortlist bet wins about 33.00% of the time, passing about 45.59%, and the best bet about 67.63%. This is a 34.63-point regret case. A was concentrating on the first mover, who has the higher race-winning probability; the best response depends on how much the competing payouts change each estate.

| Test set | Cases | Gain captured by seven choices | Gain captured with copying | Mean regret with copying | Worst regret with copying |
| --- | ---: | ---: | ---: | ---: | ---: |
| Held-out lineups and new gaps | 2,496 | 90.27% | 92.46% | 1.19 pp | 34.63 pp |
| Changed rival portfolios and prize terms | 832 | 83.76% | 92.57% | 1.00 pp | 30.46 pp |
| Fresh randomized public bets, gaps and prizes | 2,400 | 90.84% | 93.61% | 1.00 pp | 40.89 pp |

The original seven-choice menu was fitted before examining the held-out sets. The improvement from copying was suggested by studying errors in the first stress set. The randomized set was generated afterwards with fixed seed 734143 and tested without changing the rule. On that set it achieved at least 90% of available gain in 1,708 of 2,002 positive-gain cases and matched the optimum in 2,045 of all 2,400. Fourteen choices underperformed passing. The randomized set reuses the four unseen horse pairs with new financial positions. It does not supply four additional independent pairs. [Scenario generator and all per-group results](../benchmarks/simple_betting.py) · [Exact metric numerators](../benchmarks/simple-betting.json)

On the primary test, always maximizing the bettor’s own expected wealth captured 31.96% of available winning-probability gain. Passing when ahead and backing the first mover otherwise captured 9.63%. Giving the seven-choice menu the actual joint kernel increased its capture to 93.33%. Giving all 81 choices the pooled kernel reached 97.47%. On the separate **first public bettor** experiment, the later two bettors responded rationally to every commitment. The seven-choice menu without any earlier bet to copy captured 84.91% using the pooled model, or 91.42% when priced with each true kernel and its rational replies, across 208 held-out cases.

## Experimental design and coverage

The underlying race kernels start two distinct age-two runners from field zero, without star jockeys, under the fixed-solvency projection. They preserve the joint winner, odds, runner and lameness outcome across all 20! Galop permutation units. Printed 2×, 3×, 4×, 5×, 10× and 20× odds use the runner-up’s actual position. A winner with an unmarked or missing runner-up returns zero. Abandonment refunds the stake. [Track assumptions and verified distributions](DUEL.md)

1. Split by **unordered** horse pair using a fixed SHA-256 ordering. Training used six pairs, each in both orders. The four holdouts were Caruso–Rigoletto, Caruso–Isolde, Caruso–Figaro and Isolde–Tristan. Both orders of each pair always stayed together. The odds-card version uses only which color has the stronger known payout tail for the held-out match. Its thresholds and split sizes were selected using training pairs. The pooled shortlist receives no matchup-specific forecast at decision time.
2. In each training fold, pool five of the six pairs and forecast the sixth. Greedily add mirrored marker shapes until cross-validated aggregate gain capture exceeds 90%. The additions were 1,800/0, 1,200/600 and 1,100/0. Their successive captures were 76.52%, 85.71% and 90.03%. Keep pass and legal ties throughout. At test time the fixed menu uses a single pooled kernel over all six training pairs. In the neutral slice, dynamic programming over contiguous deficit bands fitted the short card using only that training kernel.
3. The first test crosses 13 held-out lead/deficit levels, two rival-wealth separations, six public rival betting profiles, two horse exposure profiles and eight ordered matches. The two exposure profiles were 0/0/0 and 10,000/3,000/2,000 kr. for winning, finishing second and becoming lame. These are projection parameters, separate from the official race programme. The fresh random test includes amounts differing by one krone near marker thresholds.
4. Roc exhaustively scores every legal commitment in each last-bettor state. In the public-first experiment it reuses the existing three-player backward induction with all 81 choices per seat. The exact comparator uses winning utility, own expected wealth and then the earliest legal allocation. Regret and gain capture in this report measure the primary utility. Equal utility with lower expected wealth therefore has zero primary regret. [Roc benchmark](../src/SimpleBetStudy.roc)
5. For the dense neutral test, terminal utility can change only at integer deficits *gx − x − y* or *gy − x − y*, plus zero for abandonment. Test each equality and one representative of each intervening integer interval, weighted by its cardinality. This gives 285 strata for each order and rival tie count. To export the exact lookup, select the lexicographic optimum, then merge contiguous strata choosing the same four marker destinations. For the 253 merged rows where win probability varies, the CSV supplies exact minimum and maximum probabilities. An independent integer implementation checked all 81 utilities and expected-wealth tie order on 80 boundary/interval cases across all twenty lineups.
6. Gain capture is the ratio of summed improvements over passing to summed improvements available from the exact best response. It gives more weight to positions with more at stake. No-gain positions contribute zero to the denominator, and mistakes in them still count against the numerator. The JSON includes the count of individual positions reaching 90% of the available gain, the primary-optimal count and the worst regret. The scenarios form a designed grid. They do not estimate the frequency of these positions in tournaments.

These results address the final bet under the stated projection. Earlier races, separate Toto payouts or chance charges correlated with bets, changes of solvency, hidden bets and unobserved subsequent commitments each require an appropriate continuation model.

```sh
scripts/roc test src/SimpleBetRules.roc
OPENBLAS_NUM_THREADS=1 python benchmarks/simple_betting.py --write-reference > /tmp/simple-betting.json
cmp benchmarks/simple-betting.json /tmp/simple-betting.json
```
