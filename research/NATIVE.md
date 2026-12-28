# A fast game engine and a learned Derby player

The engine simulates the three-player, ten-race 2023 programme. Each stable tries to finish richest. A sole win scores 1, an equal first place scores 1 divided by the number tied, and a loss scores 0. Three equally strong players average one third. The cash leader can rationally decline a race, while a trailing player may need to take a risk even when the expected cash return is negative.

The original pass-4 backward-induction player (BI) is the benchmark for playing strength. It won [85.1% against two checklist opponents](BACKWARD_INDUCTION.md). The new players clear the one-third baseline against two copies of BI. Chance and the quality of the opposing stables still matter considerably. An opening strategy with near-certain victory against BI remains an open goal.

## Start here

Use a recent Python 3, NumPy 2 and Zig 0.15.2 on a 64-bit little-endian machine. The shell scripts target macOS and Linux. The Mac build uses the SDK installed by Command Line Tools. From the project root, run

```sh
uv venv
uv pip install -r native/requirements.txt
./derby ml serve
```

A standard Python virtual environment with the same requirements also works. The launcher prefers `.venv/bin/python` and the Zig wheel. It rebuilds the native shared library under `.build/` as needed. For an explicit build use `scripts/native`. For runtime safety checks use `MODE=ReleaseSafe scripts/native`. Build the fast library again before timing it.

- Open the printed local address to play seat 0 against two computer stables. The Python server hosts one in-memory game on loopback. The distributed game defaults to Champion-v2. A model directory without `self.npy` defaults to Champion. Pick different rivals in the header before starting a new game or launch with `--bot NAME`. Use the full-game check next to a sampled recommendation to compare up to four leading choices on 2,048 fresh draws each. Use **Check all choices** for a bound over the whole menu, with a budget of 32,768 continuations or 8,192 when the continuation includes BI. Both checks leave the position untouched and preserve the result for that decision. Reloading resumes that table. Undo restores the previous decision including both decks. **Save game** downloads a Roc-compatible transcript. A link inside each review saves the position *before* that choice. Use `./derby ml serve --resume saved.game` to play from a transcript, or `./derby ml advise --position saved.game` to analyze it. The restored table starts a fresh review and undo history. Starting a new game replaces the table.
- Run `./derby ml play --seed 42 --seats champion sprint sprint` for a match trace and a final JSON record with replayable native moves. Seats here are physical player numbers, beginning at zero.
- Run `./derby ml advise --seed 42 --race 6 --seat 0 --samples 512 --top 5` for advice at the next nontrivial decision in or after race 6. The seat policies take earlier decisions. Supply `--moves` with a prefix of native action codes to recreate a specific line.
- Use `--position` with a [management position](../data/bi-advice.txt) or a [saved Roc training transcript](../data/decision-live-exact.game). A transcript contains integer **indices** into original menus. The advisor translates the native options back into one or two original answers in `answer_ids`. A single legal choice can require no answer.
- Short forms include `./derby serve`, `./derby play --seed 42`, `./derby advise --position FILE` and `./derby benchmark --seats A B C`. The original Roc file commands still work.
- Run `./derby ml --help` or `./derby ml COMMAND --help` for settings.

The default bots run from the small [NumPy files](../derby_ml/models/). The base models and symmetric self-play can be trained independently of BI. The distribution also includes race-specific models of game value and management plans trained while playing BI. These supply Counter-v2 and Tactician without a runtime dependency on BI. The reference opponent, real BI reply search and experiments that train against BI additionally need `benchmarks/backward/pass4/bundle.txt`. This large file is excluded from Git. Follow the [original training instructions](BACKWARD_INDUCTION.md) to regenerate it. On first use [the converter](../derby_ml/convert.py) packs the original tree thresholds and double-precision leaves into a memory-mapped cache keyed by the SHA-256 of the file. The loader verifies a checksum before using the cache and rebuilds it after corruption.

## How to estimate a move

For an action `a` available to player `p` in a public position `s`, estimate

```text
Q(s,a) = E[final first-place share of p | s, a, continuation policies]
best   = argmax over legal a of Q(s,a)
```

The expectation includes every unknown card still possible given the public draw history. The seed used to play a game can reconstruct the position. It is never a feature of the learned players or a source of their future cards in search. Candidates see the same fresh random streams, so common events tend to cancel when comparing them. Changes in actions can change which cards are drawn and how many.

1. Enumerate legal choices, including every distinct management successor and affordable wager. Copy the position and apply the candidate. A deterministic prefix can be shared until the action that may reveal the first card.
2. Sample the remaining unseen physical cards without replacement. Cards already returned to the bottom stay in their known order. Simulate the remaining decisions with the selected policies.
3. By default, stop at the next race. A neural network estimates the remaining stables’ win shares from that market. Eliminated players get zero. At a terminal state use the actual payout, including fractional ties. With `--depth 10`, play all the way to settlement.
4. Sort by the average. The reported `se` is the standard error of this sample mean. It measures draw noise under the chosen continuation, and cannot measure network bias or opponent mistakes. If a simulated branch reaches an unsettled rule, its possible score is in [0,1]. It contributes zero to `win` and one to `upper`. The latter measures rule uncertainty only.
5. The best-looking candidate among hundreds of noisy estimates can be lucky. With `--confirm N`, freeze the displayed shortlist and run N independent full games for each finalist. Each difference and paired standard error is relative to the original first choice. The report counts draws on which the alternative did better, worse or equally well. The confirmation can disagree because it plays beyond the network horizon.

The conservative `simultaneous_ci95` covers the paired differences for the whole fixed shortlist under the selected continuation. For K alternatives to the leader, each difference is bounded by −1 and 1. The Hoeffding radius for N independent pairs is `sqrt(2 log(40 K) / N)`. The comparison uses the lower and upper possible means on unresolved pairs and clips to [−1, 1]. If the interval crosses zero, either action may be better. These are sampling bounds. They assume fresh independent streams and do not account for different opponents, earlier elimination in a playoff or an imperfect value model.

```sh
./derby ml advise --position data/bi-advice.txt --samples 512 --top 4 --confirm 4096
./derby ml advise --position data/decision-live-exact.game --exact 10000
```

By default all continuations use Sprint. `--opponents checklist` uses the checklist for both opponents, including their management decisions and jockey assignments. `--opponents bi` uses pass-4 management and the original race policies for the other seats and can be substantially slower, especially with confirmation over multiple races. The default estimator follows the continuation. Against Sprint, the advisor uses sprint-relative-center. Against Checklist, it uses sprint-relative-checklist-center. Both have fallbacks to earlier estimates for the same opponents. For a more expensive forecast of the next set of purchases, choose `--estimator sprint-projected` or `--opponents checklist --estimator sprint-projected-checklist`. Against BI the advisor uses sprint-relative-bi-center with its own fitted correction. Its fallbacks are sprint-bi, backward2, backward and second. The options for `--estimator` are listed in `./derby advise --help`. Explicitly naming a model selects its unadjusted probabilities. Use `--calibration` to request a particular fit. There is no network evaluation once play reaches a terminal state. These settings are independent of `--seats`, which determines how to get to the position. The browser shows the simulated opponents. The initial evaluation uses Sprint for the human's remaining moves and models the real checklist or BI opponents when selected. Other opponents are approximated with Sprint. Full-game comparisons and review checks use the actual opponent policies for non-search bots and Sprint for expensive search players. BI checks can take longer. A separate paired check runs when a human disagrees with a sampled recommendation.

An optional full-strength confirmation can use any combination of bots, including the expensive search settings. Give the acting player first, then its two rivals clockwise. Each candidate gets a fresh copy of the position with the future reshuffled before applying the move. For example, to test the finalists as Grand playing against two BI stables, run

```sh
./derby ml advise --position data/bi-advice.txt --opponents bi --samples 2048 --top 4 --confirm 2048 --confirm-seats grand bi bi
```

To broaden the full-game comparison, pass `--playoff 40000` to that command. The advisor starts with *every* legal candidate. It divides the game budget across rounds, gives the survivors the same new draws in each round and removes the lower half until only `--top` finalists remain. It keeps earlier results. The initial evaluation breaks ties. The output shows each round, budget spent and per-finalist sample count. Each playoff estimate is subject to selection bias, and a lucky early round can remove a good candidate. The separate `--confirm` streams remain independent of the playoff. A playoff with Grand can take several minutes.

In the [saved race-nine analysis](../benchmarks/native/market-playoff.json), the full-game playoff used 39,998 games over seven rounds. Of 138 plans, the top choice was to borrow 4,000 kr and buy Rigel. In the subsequent 8,192 fresh games per finalist it scored 34.69%, nearly identical to buying Aldebaran after borrowing (34.67%). The paired standard error of their difference was 0.72 percentage points. The simultaneous 95% interval for Aldebaran relative to Rigel ran from −3.44 to +3.40 points. The data cannot distinguish them. Borrowing and buying Cassiopeja scored 33.87%, while repaying to 2,000 kr of debt and buying Cassiopeja scored 30.87%. The latter was 3.82 points behind Rigel with a paired standard error of 0.73 points. Its simultaneous interval ran from −7.24 to −0.40 points. To reproduce this result, add `--playoff 40000` and change `--confirm` to 8192 in the command above.

### Plan the follow-up before valuing a purchase

```sh
./derby advise --position data/bi-advice.txt --plan 64 --samples 2048 --top 4
./derby advise --position data/bi-advice.txt --opponents bi --plan 4096 \
  --calibration benchmarks/native/advisor-bi.json --samples 131072 --top 6 --confirm 32768 --control 4
```

Which horses would you enter if you bought this one? The [pre-race planner](../native/planning.zig) answers that question separately for every move. Given a fixed policy for each opponent, it follows their replies and enumerates every available registration, jockey choice, legal ticket and affordable insurance choice for the acting stable. A cancellation skips later prompts. The opponent's simulated jockey contest uses a separate public stream with seed zero. A change in the real replies calls for replanning.

The pilot uses `--plan` draws to select a continuation for each root, with the next market model as its objective. The last race uses awards and settlement. Then `--samples` fresh draws estimate each selected line. The pilot and evaluation streams occupy disjoint ranges, so increasing the evaluation count leaves the choices fixed. Use `--depth 10` to play all reported evaluations through settlement. With `--confirm` the final check takes only the displayed lines, holds the listed replies fixed through your last planned decision and switches to the confirmation policies after it. The intervals include Monte Carlo variation. They cannot cover errors in the opponent model, value function or pilot selection.

In Python, call `rank(game, plan=64, samples=2048)` and pass a result row to `derby_ml.planning.explain(game, row, "sprint")`. For a player, `Search(complete_plan=True, plan=64, plan_from=9, joint=9, ...)` enables the same enumeration on market finalists in races nine and ten. At live entry, jockey and betting decisions from the joint threshold onward, the player optimizes again using that phase's draws. The simulation budgets for those phases must be positive to trigger search.

The browser's **Plan ahead** button displays up to six of the highest scoring plans, including the other players' expected replies. Only your first decision changes the game. The **Check these plans** button plays each displayed line to settlement on fresh draws and reports simultaneous intervals against the first. The first three plans are expanded by default. A significant improvement farther down the list opens the remaining plans as well.

#### When the model chooses the wrong purchase

The [race-nine position](../data/bi-advice.txt) offers 138 management moves. Their follow-ups against two BI opponents span 156,903 lines. In the [original experiment](../benchmarks/native/plan-market.json), the calibrated backward2 network gave borrowing and buying a Toto share 30.87% and borrowing and buying Rigel 29.61%. With the plans held fixed, **32,768 fresh games per plan reversed this comparison**. Toto scored 27.47% and Rigel scored 29.80%. Rigel's gain was between 0.53 and 4.13 percentage points at 95% simultaneous confidence over the displayed comparisons. Reducing the model's sampling error alone cannot fix that kind of mistake.

The optional [control variate](../derby_ml/controls.py) keeps the raw audit intact. For each draw let Y be the full result and C the next-market forecast from the same public continuation stream. Run K additional, independent short forecasts with average A. The second estimate averages

```text
Z = Y + K/(K+1) × (A − C)
```

The coefficient, policies, short model and first move are fixed before confirmation. A and C have the same expectation, even if the network is biased. A missing short forecast always contributes 0.5. An unresolved full game gives separate lower and upper endpoints. Individual corrected draws can fall outside [0,1], so their means are left unclipped. The independent stream blocks preserve pairing across moves. With frozen plans this starts from each line’s last planned decision. With a custom full-game lineup the cheap predictor still uses the selected `--opponents` policy.

For paired differences the range width is 2 + 4K/(K+1). The [bound](../derby_ml/controls.py) uses the sum of squared residuals from the previous running mean and a mixture of fixed bets. The corrected and original intervals each cover their own family of comparisons at 95%. Picking the tighter interval after seeing both would require a further selection adjustment.

Here `--control 4` reduced the estimated variance of the Rigel–Toto difference by **16.9%**. The paired standard error fell from 0.352 to 0.321 percentage points. The corrected difference was +2.33 points with a simultaneous interval of +0.95 to +3.72. This interval also uses a different concentration bound. The [race-eight check against Sprint](../benchmarks/native/control-sprint.json) saved almost no paired variance on several moves. The extra forecasts cost time, so use this option selectively.

```sh
./derby advise --position data/bi-advice.txt --opponents bi --plan 4096 \
  --calibration benchmarks/native/advisor-bi.json --samples 1024 \
  --certify 1800000 --tolerance .01 --top 6 --confirm 32768
```

With `--plan`, both `--playoff` and `--certify` preserve one selected line for **every** legal first move. The [full-menu check](../benchmarks/native/plan-certificate.json) spent 737,536 games and found a third possibility, borrowing 4,000 kr and buying Aldebaran. The resulting 95% upper bound on the loss from that choice was 0.902 percentage points among those 138 fixed plans. None of the audited branches was unresolved. On the independent confirmation draws, Aldebaran scored 29.80% and Rigel scored 29.33%. The simultaneous interval for Rigel minus Aldebaran was −2.27 to +1.33 points. Which is better remains uncertain. There could be better follow-ups to any of the purchases.

#### Covering every last-race combination

```sh
./derby advise --position data/decision-final-plans.game --opponents checklist \
  --plan 262144 --samples 524288 --top 4 --confirm 32768
```

In this [final registration](../data/decision-final-plans.game), the [winning plan in the simulation](../benchmarks/native/final-plans.json) entered Rusch and Aldebaran, placed all 1,800 kr on Yellow and bought insurance. Its independent estimate was 48.37%. The best possible combination of these pre-race choices had an estimated upper bound of 48.76%, and the selected line had a lower bound of 48.15%. Using the unrounded numbers, the **95% upper bound on loss was 0.596 percentage points across all 5,000 lines**. These include the alternatives discarded during the pilot.

This stronger guarantee is available only in the last race. Every pilot then reaches settlement, so no learned value is needed. The true best line is fixed before sampling. Its pilot average cannot exceed the largest pilot average, counting unresolved games as wins. Applying a one-sided Chernoff bound to that maximum therefore protects the optimum. For the other side, freeze the selected lines and use fresh draws, counting unresolved games as losses. Protect all the re-evaluated lines together, since any could be recommended. Each side spends half the error probability. [The implementation](../derby_ml/planning.py) inverts the binary relative entropy bound, valid for independent scores between zero and one including ties. Sharing streams between alternatives is allowed. The draw counts must be fixed in advance. The guarantee applies to the specified replies and Sprint's later decisions, even if a separate confirmation uses other players. It does not cover adaptive changes to those policies.

### Exact play in the last race

For small final races, `--exact NODES` expands the public tree using rational probabilities, grouping equivalent physical cards by multiplicity. Each player takes the continuation maximizing its own win share and keeps the first legal action on a tie. A cutoff reports separate lower and upper win-share bounds for each action. The sampled ranking uses its own continuation. Keep the two results separate. In the example above, after 191 original answers, the tree has 5,546 nodes. Moving Tristan first gives an exact share of **14111/14560**. Moving Caruso first gives **4291/18720**. These are position-specific results. [Exact evaluator](../derby_ml/exact.py)

Add `--exact-policy sprint` to enumerate the chance outcomes with Sprint playing all subsequent moves. On this position the two values remain unchanged after replacing the optimizing players with Sprint. A [first sample](../benchmarks/native/million-pairs.json) of a million paired continuations estimated 96.8763% for Tristan. Its 95% interval narrowly missed the exact value of 96.9162%. In a [separate sample of ten million pairs](../benchmarks/native/ten-million-pairs.json), the estimates were 96.91765% for Tristan and 22.92642% for Caruso. Both exact values fell within their intervals on that run. The [cross-check](../tests/verify_native_batch.py) kept all twenty million positions live together (6.4 GB of raw states) and compared every sampled outcome against full play, with zero mismatches. It then recycled ten million positions in place without changing the others. The two paths share Zig rules. The independent Roc comparisons below check the rule translation.

For a best response against two fixed rivals, use `--exact-policy best-vs-sprint` or `best-vs-checklist`. The latter starts at betting, after the simulated jockey contest. BI plays Checklist from that point onward. The default `maxn` instead optimizes each seat at its own decisions. Its tie convention is part of the solution.

```sh
./derby advise --position data/decision-continuation.game --exact 5000 --exact-policy sprint
./derby advise --position data/decision-continuation.game --exact 5000 --exact-policy best-vs-sprint
./derby advise --position data/decision-bounded.game --exact 150000 --exact-policy best-vs-sprint
```

The [first position](../data/decision-continuation.game) shows why the policy matters. With Sprint at every later prompt, Solitude first scores 2413/2880 (83.78%) and Rose Room first scores 4289/5760 (74.46%). Optimizing the acting seat's later decisions raises Rose Room to 995/1152 (86.37%) and reverses the choice. In the [second position](../data/decision-bounded.game), the 150,000-node budget proves action 1 optimal. Its lower bound is 2253/13552 (16.62%) against an exact 71/27720 (0.26%) for action 0. Completing all 222,758 nodes gives 12671/27720 (45.71%) for action 1.

The [Zig solver](../native/endgame.zig) accumulates signed 256-bit integers. Each node represents six times the product of the factorials of the remaining unseen deck sizes. Unseen suffixes have equal probability. Printed duplicates share one branch with a multiplicity, and returned cards stay in known order. At a cutoff the solver folds the unfinished path back to the root. Unvisited leaves can award any share from zero to one. A `provable_best` action is at least as good as every alternative throughout those ranges. If a rule is unresolved, bounds assume a completion of the rules with valid win shares. A bot with `endgame_nodes` set uses completed rankings or proven choices late in the last race and otherwise falls back to its ordinary policy.

A [separate Python enumerator](../tests/verify_native_exact.py) uses the same legal transitions and independent Fraction arithmetic. Across [2,396 searches](../benchmarks/native/exact-verification.json) and 4,751,965 nodes it agreed on all cutoffs, utilities, wealth fractions and tie orders. It compared 779 root actions from 110 completed searches. A low test cap of 2,048 nodes deliberately exercised cutoffs on the random sample. An additional 534 interruptions of solved trees always enclosed the exact result, with 60 correct early proofs. The timed calls used 0.66 CPU seconds in Zig including the Python interface and 63.72 seconds in the reference implementation.

The [late-decision audit](../benchmarks/native/endings.json) sampled the first nontrivial on-track choice by Express-v2 at or after movement round nine in the last race against two BI players. Both rivals use Checklist for the rest of that race. Of 30,000 independent games, 10,806 reached such a choice. At a limit of 300,000 nodes per position, 6,207 trees completed and 6,352 positions had a provably optimal action. With the same future policy against both opponents, the average loss on **fully solved trees** was 0.586 percentage points for Sprint, 0.027 for Focus-v2, 0.011 for Dash and 0.011 for Apex. Many decisions were ties. A time-limited audit can disproportionately finish simpler trees. The report includes conservative bounds over all sampled positions, including the unfinished ones.

```sh
./derby ml endings --seats express-v2 bi bi --policies checklist sprint focus-v2 dash ultra apex \
  --first 15510000000 --games 30000 --round 9 --nodes 300000 --out .build/endings.json
```

### How far could the recommendation be from the best legal move?

```sh
./derby ml advise --position data/decision-live-exact.game --samples 8 --certify 2000 --top 2
./derby ml advise --position data/bi-advice.txt --samples 128 --certify 2500000 --tolerance 0.01 --top 6
```

With `--certify`, the ranking from the initial screen only breaks ties. Each surviving action gets the same fresh full-game scenarios in every round. The leader has the largest observed lower mean. When the evidence places another option strictly below it, drop that option. Stop at the requested tolerance or the total game budget. The default tolerance is zero. `--top` limits the display, never the number of choices that enter the comparison. The normal `--confirm` option can still provide fresh estimates for the selected finalists. `--confirm-seats` sets the continuation for both operations.

The [confidence calculation](../derby_ml/confidence.py) allows repeated checks. For each ordered pair, let D be the first move's utility minus the second's on a common deal, in [−1, 1]. Give the first option one on its unresolved branches, the second zero. This bounds the unknown difference from above. At the true mean m of this conservative D, each factor `1 + f (m − D)` is nonnegative with conditional expectation one for any fixed f in (0, 1/2]. The average of twelve products, one for each f from 1/2 to 1/4096 in powers of two, is a nonnegative martingale starting at one. The probability of ever crossing a threshold H is at most 1/H. For K moves, use H = K(K−1)/0.05, covering all ordered pairs at all rounds. Inverting the monotone product average gives an upper limit on the gap. A true best move survives each elimination on the joint coverage event, so the largest remaining upper gap to the current leader bounds the leader's regret.

These are frequentist bounds under independent simulations from the stated continuation. The guarantee applies to `certificate.regret_upper`, not to an adaptively selected sample mean. Each dropped row names the leader against which it was eliminated. `within_tolerance: false` means the data did not establish the requested precision.

- On the [two-runner decision](../benchmarks/native/bounded-order.json), 128 continuations sufficed to identify Tristan, in agreement with the exact tree.
- On the [138-plan market](../benchmarks/native/bounded-market.json), the selected move was to borrow 4,000 kr and buy a Toto share. At 560,640 full games, five contenders remained. The upper bound on regret was 0.009995, just under one percentage point. All three continuations used Sprint. The earlier playoff used Grand against two BI players, a different question.

- Switching continuations on that market changes the answer. With Cruise-v2 continuing against two BI players, [424,192 full games](../benchmarks/native/bounded-market-bi.json) put borrowing 4,000 kr and buying Rigel within 0.72 percentage points of the best plan. This needs the original bundle.

```sh
./derby advise --position data/bi-advice.txt --opponents bi --estimator backward \
  --confirm-seats cruise-v2 bi bi --certify 1200000 --tolerance .01 --top 6 --samples 512 --workers 4
```

### Choosing before you know the opponents

```sh
./derby advise --position data/bi-advice.txt --samples 128 \
  --scenario sprint sprint sprint --scenario sprint checklist checklist \
  --scenario sprint gallop gallop --certify 24000000 --tolerance .01 --top 6
```

Each scenario names the actor's continuation and the next two players clockwise. A conservative decision can be good under several assumptions without being the top choice under any one of them. For each action, subtract its expected win share from the best expected share **within** each scenario. Choose the action whose largest shortfall is smallest. This compares one deterministic move with other deterministic moves, assuming the scenario is unknown when choosing.

The [market example](../benchmarks/native/robust-market.json) considered all 138 plans. The sample leaders against Sprint and Gallop bought a Toto share. The one against Checklist bought Cassiopeja. All three borrowed 4,000 kr first. The best compromise was to borrow 4,000 kr and buy Rigel. Its estimated largest shortfall was 2.31 points.

The 95% bounds answer different questions. After 7,211,841 simulated games, `regret_upper` put the loss relative to the best scenario-specific move at most 3.01 percentage points. The `minimax_gap_upper` bound put the extra loss relative to the best fixed compromise at most 0.992 points. The requested tolerance applies to the second number. Both claims are conditional on the supplied scenarios covering the situation of interest.

The calculation divides the error probability over scenarios as well as ordered pairs. Within each one it bounds every action's advantage over the current compromise. The largest upper bound across all actions and scenarios is a bound on the compromise's regret. For each alternative it also bounds its disadvantage relative to each scenario's sample leader from below. Subtract the smallest of those lower bounds, clipping at zero, to bound the gap to the optimal compromise. An action can leave the search only if a witness beats it in every scenario. This preserves both the scenario winners and the optimum compromise. The samples can be shared across scenarios.

### Race probabilities and the whole game

```sh
./derby ml advise --seed 42 --forecast --top 3
./derby ml advise --seed 42 --race 8 --phase entry --estimator self --top 5
```

The first command stops at a wager and includes the learned field forecast. The probability beside a horse is its chance of first place conditional on someone finishing. The gross estimate for a colour adds each runner’s expected marked payout on that colour. It counts a race without a winner as zero marked payout. The full game also refunds bets on an abandoned race. The track model moves the more advanced stablemate first, declines optional falls and ignores withdrawals for lack of money. The financial search uses the actual posted stakes, cards, debts, prizes, refunds and ownership. It ranks the actions by **game** win share. The most likely winning horse, the most lucrative colour and the best game decision can therefore differ.

Supply `--phase` to stop at a particular type of decision. In Python, `derby_ml.forecast.estimate(game)` accepts a game at the betting phase. The browser also shows the forecast at that point.

## Choosing a bot

Use `./derby bots` for the installed players. The browser groups these same choices by style. `./derby bots --all` includes missing files and `./derby bots --json` exposes the list to another program. A player trained **against** BI can run independently if it predicts responses locally. The third column below marks those that load the original BI trees during play.

| Policy | How it plays | Requires the original bundle |
|---|---|---|
| checklist | Original simple rules, also useful for throughput tests | No |
| bi | Original pass-4 management trees and checklist race decisions | Yes |
| prior | Hand-initialized economic evaluation | No |
| sprint | Evolved economic evaluation, no move simulations | No |
| sprint-v2 | Another 800 generations of evolution at the same inference cost | No |
| sprint-v3 | Another generation selected on a separate 1.2-million-game match | No |
| rally | Sprint-v3 moving the trailing stablemate first | No |
| rally-v2 | Rally with the opening ticket against Sprint | No |
| rally-v3 | Rally-v2 with payout prediction and a learned movement decision only at the finish | No |
| rally-v4 | Rally-v3 with a response to rivals using the original split-stake opening book | No |
| gambit | Sprint-v2 with an opening wager priced against two Sprint players | No |
| pace | Sprint with a learned payout forecast to choose its wager | No |
| relay | Pace with a learned comparison of registrations | No |
| tempo | Pace with a learned choice of which stablemate should move first | No |
| gallop | Gambit with learned race payouts and move order | No |
| neural | Sprint with learned management scoring | No |
| stride | Neural management and the payout forecast, without search | No |
| cruise | Learned management, registration, betting and move order, without search | No |
| tactician | Scores management plans with nine models trained on real BI replies, then bets like Pace | No |
| cruise-v2 | Cruise with Sprint-v2 and Tactician's management scorer | No |
| express | A distilled model selects 24 plans for Cruise-v2 to score | No |
| express-v2 | Express with the same opening as Gambit | No |
| pioneer | Express with an opening wager priced against two BI players | No |
| focus | Cruise-v2 with selective simulations for move order, wagering, chance cards and sales | No |
| focus-v2 | Express-v2 with broader early wagers and selective simulations during a race | No |
| focus-v3 | Rally value model and response book with eight market plans and extra draws on difficult moves | No |
| blitz | A six-plan market search and more simulations near the finish | No |
| search | Six management candidates and a learned value after one race | No |
| deep | Twelve candidates, a neural management prior and a second simulation pass | No |
| champion | General search, 20 candidates and an exhaustive final wager | No |
| champion-v2 | Browser default, 48 candidates, nine self-play networks and an exhaustive final wager | No |
| summit | Larger symmetric search with the payout forecast and a 72-plan shortlist | No |
| sweep | Models two Checklist opponents in every phase and uses value estimates trained against them | No |
| sweep-v2 | Adds the Checklist opening, split wagers and a wider search | No |
| counter | Models checklist-style race decisions by the rivals | No |
| dash | Sprint-v2, learned management and entry, a selective search with real BI replies and the second BI value model | Yes |
| dash-v2 | Dash modeling its own trailing-first movement in simulations | Yes |
| flash | Uses a learned shortlist of the twelve most likely BI replies before scoring them with the original trees | Yes |
| specialist | Uses real BI management replies when refining the best four plans | Yes |
| elite | Experiments with ten finalists and stratified deck samples | Yes |
| grand | Larger simulation budgets, 48 plans and eight finalists | Yes |
| counter-v2 | Grand's search budget, a race-specific value network and fast replies | No |
| grand-v2 | The race-specific network with actual BI replies on the finalists | Yes |
| ultra | Grand-v2 with 72 shortlisted plans, 16 finalists and larger simulation budgets | Yes |
| apex | Experimental 96-plan shortlist with 24 finalists, a learned betting policy and exhaustive final wager | Yes |
| surge | Experimental per-race settings, from Dash early to Apex for race ten | Yes |
| wave | The same race schedule as Surge with fast replies and no BI trees | No |

The budgets live in [search.py](../derby_ml/search.py). Each count is a number of fresh draws per candidate. The tuple follows the first nine entries of `derby_ml.engine.PHASES`. Search bots shortlist plans for speed. The advisor can afford to score **every** legal action. Regular bot wager search includes no bet and the largest affordable bet on each colour. Exhaustive search can cover up to 1,296 placements. It shares one race per subset of paid chips and replays settlement for each possible winning stake. The shortcut relies on the rollout policies ignoring the destinations of other seats' chips. There is a test comparing it against independent action-by-action simulation. The experimental balanced sampler stratifies unseen card ranks for up to 512 draws per pass. The advisor uses independent streams for its error estimates.

For new experiments, `dataclasses.replace(BOTS["champion"], width=32, finalists=8)` returns a new immutable search configuration. `Search.joint` sets the first race where registration and star assignment are compared by their best available follow-up wager. `Search.plan` allocates inner search draws for follow-up decisions on management finalists. `Search.screen` gives every plan a small preliminary simulation budget. With `Search.halving=True`, shortlisted management finalists divide a fixed budget across successive rounds. In a 3,000-game development run, the variant scored 58.12% against two BI players versus 58.87% for Grand-v2 on the same deals. The paired difference ranged from −2.84 to +1.34 points at 95% confidence. This experiment also changed the search width and enabled the payout network. I kept the original settings. The advisor’s full-game `--playoff` always starts from the complete legal menu.

A [Schedule](../derby_ml/config.py) changes the whole player on selected race boundaries. For example, `Schedule(((1, BOTS["gallop"]), (7, BOTS["focus"]), (10, BOTS["champion-v2"])))` keeps the fast policy for six races and switches twice. Each component can have its own actor, network, response model and budget. The native lineup keeps the schedule with the logical role through seat rotations. Use a schedule in `Lineup`, `match` or `choose` as you would a single policy.

### The first wager

There are five two-year-olds, three distinct registered runners in turn order and three possible positions in the betting order. That gives 5 × 4 × 3 × 3 = 180 standard positions per opponent profile. Each of four chips can stay in hand or go to any of three colours. At the initial 1,800 kr balance all 256 allocations are legal.

[Opening training](../derby_ml/opening.py) compares all tickets on 8,192 common draws per position, then rechecks the winner, the best single-colour ticket or pass, and Sprint's choice on 2,048 new draws. [All three profiles](../benchmarks/native/opening.json) preferred splitting the stake in every opening. Against Sprint the estimates were 35.94%, 34.51% and 33.33% respectively. These are one-race forecasts. The separate Gambit match below tests the resulting policy to the end of real games.

Published players use the original opening valuations for reproducible play. `./derby ml opening --advisor --out .build/new-book.npy` tries the latest advisor networks with the same procedure. The choice is priced for a particular continuation, so changing the book needs a new full-game check.

To price a best response against other players who also split their chips, use `./derby ml opening --respond-to derby_ml/models/opening.npy --policy sprint-v3 --estimator sprint-relative --out .build/response.npy`. This replaces only the Sprint part of the output. It replays the earlier seats’ tickets before reaching the focal player, compares every legal ticket there and uses the frozen book for later seats. Each slot is a best response to the **old** book with a learned market estimate. This calculation does not establish an equilibrium among three seats all switching at once.

The [Rally-v4 response](../benchmarks/native/response.json) used 32,768 shared draws and 8,192 separate check draws per position, with Sprint-v3 making later fast choices and the symmetric Sprint-relative network pricing the next market. It changed 144 of 180 tickets. Each actor uses its own selected table when several players sit at the same table.

The table describes a fixed model of earlier and later bets. It uses registration order, the three identities and the bettor's slot. It does not adapt to a surprise earlier stake. A declined entry, nonstandard pot or different starting cash falls back to the live policy. `Search.split_until` can instead search a pass and every allocation of the largest affordable set of chips for early races. `Search.hedge` prices every affordable allocation starting at the specified race, including holding back part of a stake.

#### Looking ahead to later bettors

```sh
./derby ml wager_tree --samples 4096 --audit 2048 --out .build/tree.npy
./derby ml wager_tree --respond --out .build/tree-response.npy
PYTHONPATH=. .venv/bin/python tests/verify_native_openings.py
```

The [sequential solver](../derby_ml/wager_tree.py) studies one restricted game. All three stables enter their original horse and spend all four chips. Each bettor observes earlier tickets. For every ordered field there are 81 possible tickets, 531,441 complete combinations and 6,643 histories requiring a decision. The last bettor chooses the best reply to every pair of earlier tickets. The second anticipates those replies, then the first anticipates both. With `--respond`, future seats instead use the Sprint slice of `--book`. Both modes react to earlier actions. They optimize the sampled next-market objective under a specified continuation.

The [Zig evaluator](../native/opening.zig) samples the race once for all combinations. With a single runner per stable, the remaining Sprint decisions ignore chip destinations. For each possible winner, only the subset of each player’s four chips on that colour changes settlement. The evaluator replays financial settlement for all 16³ subset combinations. An abandoned race refunds every chip. Equal pre-settlement finances, placings, odds and bonus tickets can share the same results. [A check against the ordinary action evaluator](../benchmarks/native/opening-payoffs.json) found a maximum absolute error below 3 × 10⁻¹⁶ over 14,580 tickets across all 60 fields and three slots. This establishes implementation agreement on the tested streams. Full-game strength requires a separate match.

#### Learning from game outcomes

The [full-game opening trainer](../derby_ml/opening_returns.py) changes one stable’s first ticket. Both rivals retain a fixed opening book, and all later decisions use the specified player. The objective is the share of games won at race ten. The training sample contains no evaluations from a market value network.

```sh
./derby ml opening_returns --bot rally-v4 --samples 4096 --audit 8192 \
  --workers 4 --out .build/settled-opening.npy
./derby benchmark --seats rally-v4 rally-v4 rally-v4 --compare rally-v4 \
  --first 17220000000 --games 360000 --book .build/settled-opening.npy
```

With every chip invested, the ticket leaves zero cash. For these fixed policies the other bettors ignore the focal ticket, and each stable has just one runner in the first race. The simulator plays the race once, then branches at the payout. Only the subset of chips backing the winning colour matters. Sixteen possible subsets cover all 81 tickets. In an abandoned race every bet receives the same refund. Each branch then plays to settlement with the same future stream.

For each of 60 fields and three betting slots the trainer subtracts a penalty, by default one paired standard error, from the gain over the incumbent. An exact tie keeps the old ticket. This is a selection heuristic. To evaluate the selected book, the trainer replays each changed ticket alongside the incumbent on separate streams using direct game simulation. It averages the differences across the 180 equally weighted cases, including zero for unchanged tickets. `gain_range` includes the worst and best possible value of unresolved results. The approximate 95% interval also includes within-case sampling uncertainty.

The tournament option `--book` changes the first role only, even when all seats have the same player name. The Python equivalent is `Lineup(seats, role_books=[book, None, None])`. Both keep the original model files untouched.

### Allocating move-order simulations

```sh
./derby ml allocation --games 24000 --samples 256 --limit 16 --matches 90000 --out .build/allocation.json
```

The [allocation study](../benchmarks/native/allocation.json) split 24,000 deals in half. It drew one order decision per eligible race, weighting that observation by the number of opportunities in the race. A bank of 256 paired continuations judges nine different search budgets using a separate bank of 256 draws. The first 12,000 games fit a schedule for each average budget by enumerating the 10,000 assignments across four groups. Each group can combine a network difference with the simulated difference. The second 12,000 games evaluate the selected schedules on 93,367 positions representing 1,549,427 opportunities.

`Search.order_schedule` holds four (draws per action, prior weight) pairs in the order quiet, early, late and finishing. Each unit of prior weight counts like one draw of the network's predicted win-share difference. A positive prior by itself selects the network. A zero pair selects the fast heuristic. Leave the fixed move-order count and `movement` at zero when using a schedule.

At an average budget of 16, the selected schedule used 12.01 draws per action in the test split and gave slightly better estimated decisions. In the independent 90,000-game test against two Pace players, the scheduled player scored 35.88% versus 35.54% using a fixed 16 draws. The paired interval for the gain was −0.04 to +0.71 points. This supports a cost saving, with a strength difference still uncertain.

## Using the engine from Python

Build first with `scripts/native`, then use the environment that contains NumPy.

```python
import numpy as np
from derby_ml.engine import Game, Games, mixed
from derby_ml.search import SPRINT, choose, confirm, match, rank

g = Game(42)
observation = g.public()
options = rank(g, samples=512)
audit = confirm(g, [r["action"] for r in options[:3]], samples=2048)
branch = g.copy().apply(options[0]["action"])
g.apply(choose(g, "champion"))

games = Games(mixed(np.arange(100_000)))
mid = games.advance(50, policy=SPRINT, workers=10)
finished = games.advance(10001, policy=SPRINT, workers=10)
results = match(np.arange(600), ["search", "sprint", "sprint"], workers=10)
```

The row view `games[7]` and contiguous slices share memory. Use `.copy()` on a row for an independent branch. Do not write to overlapping views concurrently. A batch advance returns a copy with columns for phase, actor, race, rule status and three terminal utilities in sixths. Phase 9 means settled and 10 means unresolved. Only a settled game has a final utility. The exhaustive public `Game.public()` observation contains names, cash, debt, holdings, runners, wagers, pending bills, each deck's unseen multiset and its known return queue. The internal state also has a fast dense observation for array-based clients.

For an interactive training loop, keep the same threads alive across steps. A `Workers` context accepts the same work as a numerical worker count. Each operation waits for all its ranges before returning. Use one range per worker for many short, similar steps or `Workers(10, ranges=8)` to spread uneven searches across the threads.

```python
from derby_ml.engine import Workers

with Workers(10) as pool:
    batch = Games(mixed(np.arange(16_384)), workers=pool)
    for step in range(100):
        state = batch.advance(1, workers=pool)
    final = batch.advance(None, workers=pool)
```

`./derby benchmark --speed checklist --games 16384 --steps 100 --workers 10` times both fresh and reused workers, alternating which batch moves first. The timer covers each single-decision call. After each call it checks that the two summaries agree, then plays out the remaining races and compares all terminal summaries.

```python
batch = Games([42, 43, 44])
observation = batch.observe(with_cards=True)
offsets, choices = batch.legal()
actions = np.full(len(batch), -1, dtype=np.int32)
for i in range(len(batch)):
    row = choices[offsets[i]:offsets[i+1]]
    if row.size:
        actions[i] = row[0]
batch.step(actions)
```

A reusable `Lineup` can run a different native policy in each seat and pause on external decisions. Its optional `rotation` argument is the physical seat of the first role, supplied once or per row. The returned summary stays in physical seat order. Here is a complete example in which Python makes all the moves for the first role.

```python
from derby_ml.search import Lineup

games = Games([42, 43, 44])
players = Lineup([None, "sprint", "search"])
while True:
    state = players.advance(games)
    pending = np.flatnonzero(state[:, 0] < 9)
    if not len(pending):
        break
    actions = np.full(len(games), -1, dtype=np.int32)
    for i in pending:
        actions[i] = games[i].choose("champion")
    games.step(actions)
```

Use `seek` to collect a specific decision without a Python loop over turns. This example stops for the first management action by role zero in race seven, with three different starting seats.

```python
players = Lineup(["gallop", "sprint", "checklist"])
batch = Games([100, 101, 102])
found = players.seek(batch, "manage", 7, rotation=[0, 1, 2])
for i in np.flatnonzero(found):
    print(batch[i].public()["actor"], len(batch[i].legal()))
```

A false entry means the requested decision was absent or the simulation reached an externally controlled player first. Pass one race per game to study different stages in one call.

For many simultaneous decisions, score a batch directly. This example deals 1,024 games, sees the full legal menu for each and applies the highest estimated win share. A completed game automatically receives the pause action.

```python
from derby_ml.search import rank_batch

games = Games(mixed(np.arange(1024)))
streams = mixed(np.arange(1024) + 600000)
advice = rank_batch(games, streams, samples=64, workers=8)
print(advice.ranking(0)[:3])
games.step(advice.best)
branches = games.fork([7, 7, 9], seeds=[31, 32, 33])
copies = games[7].forks(mixed(np.arange(5000)))
games.reset([55, 56], rows=[7, 9])
```

`rank_batch` shares a stream across moves within a position. It returns offsets and packed actions in legal order, plus aligned win estimates, standard errors and unresolved counts. `ranking(i)` sorts one row for display. One sample gives no standard error. Use distinct streams across independent trials. Forks keep every public fact including the return queues and replace the generator for future draws. A source may appear more than once. Reset indices must be distinct. To stay within a memory budget, score contiguous windows of a large batch and pass a matching slice of the stream array.

The dense output of `observe()` is a copy of the first 216 columns below. Pass `with_cards=True` to append 155 more, equivalent to `Game.cards`. The ranges in the table include both endpoints. IDs are zero-based, with owner 3 for the bank. For high-volume runs, slice first to bound temporary memory.

| Columns | Contents |
|---|---|
| 0–7 | Phase, actor, race, pot, status, active card, turn index, runner count |
| 8–13 | Three marked wealth values and three current first-place shares, all in sixths |
| 14–28 | Cash, debt, Toto shares, eliminated flag, insurance for each seat |
| 29–92 | 43 title owners, 20 horse win counts and a sickness bit mask |
| 93–142 | Zero-based round, runner cursor, then up to six runners with horse ID, owner, position, star, skip, wait, steady and out |
| 143–165 | Bets by seat and colour, four recap fields, active count and turn order |
| 166–215 | Last move of each runner, 43 title values and current entry fee |
| 216–281 and 282–347 | Galop and Chance decks, each with a count and 32 slots for unknowns followed by a count and 32 slots for known returns |
| 348–370 | Held illness, live runner mask, stretch flag, used categories, accepted trade, pending horse, five tip owners, outstanding bill count, three bill triples, settlement flag and step count |

The packed menu is one flat vector with an offset for each game and a final sentinel. Use a small contiguous window when many rows are at betting decisions. A value of -1 pauses a row. A batch is checked completely before committing any move. Invalid moves leave the entire batch untouched.

`match` uses one independent mixed seed per integer ID and rotates the supplied roles through the seats by ID modulo three. It puts the output back in role order. Columns 0–2 are win shares in sixths, 3–5 final wealth in sixths of a krone, 6 the pot, 7 the rule status and 8–10 the final share counts. Divide by six only for the first six columns. `role_nets` can override the value estimator for a specific role, with one flat 3,168-weight network or a table of nine. Use `None` to leave a role unchanged.

### Resuming or splitting a long tournament

Tournaments and league promotion tests use at most 250,000 deals per batch on each side by default. Change `--batch` to fit available memory or save results more frequently. A reusable worker pool handles all batches. One bad or unfinished game never becomes a win. The league hash and paired test cover the original sequence of deals regardless of batch boundaries.

For an expensive search tournament, add `--checkpoint DIR` and rerun the same command after an interruption. Every completed block stores the eleven result integers per game (44 bytes, plus a small archive header), its original timing and a checksum. The directory key includes the compiled engine, seats, settings and model weights. A changed challenger can reuse the same control games. Keep the same batch size and deal range to get the same blocks. Disk use grows with game count, so streaming without checkpoints is preferable for cheap billion-game tests.

```sh
./derby benchmark --seats rally-v4 rally-v3 rally-v3 --compare rally-v3 --first 19000000000 \
  --games 60000 --batch 1500 --checkpoint .build/blocks --shard 1 2
./derby benchmark --seats rally-v4 rally-v3 rally-v3 --compare rally-v3 --first 19000000000 \
  --games 60000 --batch 1500 --checkpoint .build/blocks --shard 2 2
./derby benchmark --seats rally-v4 rally-v3 rally-v3 --compare rally-v3 --first 19000000000 \
  --games 60000 --batch 1500 --checkpoint .build/blocks --merge-only --out .build/result.json
```

The two producers can run independently. Shards take turns by batch, starting at index one, and report only progress. The final pass verifies the blocks in deal order and rebuilds the paired intervals and row hashes. `--merge-only` stops on a missing block. Omit it to simulate missing blocks. An invalid archive or checksum stops both modes. Reported simulation times include the recorded times of reused games, so they cannot measure the wall time of a parallel run.

## Implementation and scope

The [Zig game](../native/game.zig) advances to the next decision, settlement or unresolved rule. One position is a fixed-size value with no heap allocations or shared mutable state. A slab can hold independent live games without a thread per game. Python submits disjoint ranges through the [C interface](../native/lib.zig) with the interpreter lock released. The hot loop, legal move generation, model evaluation and race search all run in Zig.

- The [track](../native/track.zig) represents bends in sixtieths of a field and keeps pauses, order swaps, retained cards, steady runners and withdrawals. The [decks](../native/tables.zig) select the nth set bit among remaining physical cards and keep a separate FIFO of returned cards.
- [Race replay](../native/replay.zig) groups trades that produce the same runners, jockeys and starting positions. Within one sample it records movement to each red card, lameness or finish. It replays every financial effect and decision separately. A withdrawal, a short unseen deck or the end of the recording returns control to ordinary simulation. This is safe only while the ordering and fall policies are fixed and shared. Tests compare individual scores and track outcomes, including insolvencies.
- The [market](../native/market.zig) enumerates legal first and second actions of distinct categories. A bit set tracks which combinations of titles and debt rows have appeared. The discount agency gets a separate check for buying at half price and selling at full price. Equivalent physical shares and star jockeys use canonical representatives. The [transcript bridge](../native/transcript.zig) restores the original menu indices.
- The [BI evaluator](../native/bi.zig) maps each seat's 196 input columns to a shared set of 240 distinct columns. It checks which comparisons are constant over the menu, then traverses each tree once for up to 128 plans, with a bit for each plan at a branch. It preserves tree order, double-precision scores and original tie order. In seven alternating 45-game batches with all three seats using BI, the median CPU time went from 0.823 to 0.632 seconds. Results agreed in all 315 games. The original 9,000-game archive also matched.
- The supported profile uses strict odds, a zero starting pot in ordinary games, absolute invoice order, scheduled income on cancellations and no final face value for jockeys. BI positions and compatible transcripts may specify a pot. Alternative profiles, edited draw streams and the original proof and bound tools remain available through Roc.
- If an entry fee exceeds available credit, the printed horse price is missing, every seat exits, or the simulation reaches its step guard, the engine reports a frontier. It never gives a fictitious winner. [Rules and conventions](RULES.md)

## Training and replacing the incumbent

```sh
WORKERS=10 scripts/train-native .build/trained
DERBY_MODELS=.build/trained ./derby ml play --seed 42
./derby ml league --out .build/league --rounds 3 --matches 6000 --seed 1701
./derby ml league --bot sprint-v2 --out .build/fast --rounds 3 --generations 800 \
  --deals 96 --pairs 96 --matches 120000 --seed 309 --workers 4
DERBY_MODELS=.build/league/models ./derby ml benchmark --seats search sprint sprint --games 6000
```

The [training script](../scripts/train-native) writes checkpoints and a per-stage log into its output directory. It sets `DERBY_MODELS` to that directory, so an empty directory tests the whole sequence from the start. The base run evolves three Sprint generations, fits the initial value and management models, learns race payouts, registration and movement, and generates the opening book. The final manifest records the model hashes. Changes of CPU or BLAS may change floating-point results.

| Optional flag | Additional work |
|---|---|
| `--self-play` | Symmetric value networks, the Sprint advisor and Rally-v4's response table |
| `--checklist` | Checklist-specific value models and calibration |
| `--reference` | BI value models, trade ranking, reply distillation and calibration. Requires the pass-4 bundle |
| `--all` | All three training paths |
| `--resume` | Skip completed model stages of an unchanged run in the same directory |

Use a fresh destination when changing model inputs or training settings. A checkpoint alone may represent a partially trained model, so a resumed run checks for a successful stage marker in its log. It verifies that the weights are readable and finite and checks for required training arrays, including any projected markets. It starts an interrupted or incomplete stage again and repeats the requested calibration checks. A full rebuild also keeps the public feature and target collections for comparing alternative fits. Plan for several gigabytes of working space.

The trainers use NumPy for optimization and manual gradients. The inherited programme and the repo's [horse strength estimates](../bi/RaceRatings.roc) supply domain features. The base learners start from random weights. Only the optional reference path depends on the earlier BI player.

1. **Evolve a fast policy.** Score each management successor using cash, debt, liquidity for the next entry fees, rent, titles, insurance, future qualifying horses and likely shares of the pot. Learn 32 coefficients per race. For 600 updates, [evolve.py](../derby_ml/evolve.py) tries 96 directions and their negatives on the same 32 deals per pair. Its gradient combines the perturbations with payoff differences. Training rewards split wins and a smaller smooth wealth-gap signal. Opponents include past checkpoints. That gives 3,686,400 optimization games plus separate checkpoint tests. Sprint averages the last eight checkpoints. Sprint-v2 takes that average as its starting point and runs 800 further updates with 64 deals per pair. Its 9,830,400 additional training games leave the decision code and the 320-weight policy size unchanged.
2. **Estimate the chance of winning.** Generate 300,000 complete games with a mixture of checkpoints and exploration. Record all nine race boundaries together. Each player has 64 features including share priority, relative wealth, ownership, cash, debt, the starting order and eligible runners. The same 64 → 32 → 32 → 1 network with ReLU activations scores each seat. Mask eliminated players, then normalize the three scores with softmax. [value.py](../derby_ml/value.py) computes the derivatives of cross entropy and [optim.py](../derby_ml/optim.py) implements Adam directly. All positions from the same game are assigned to the same split. The first 5% of games select the checkpoint. Validation cross entropy was 0.941787, versus log(3) ≈ 1.098612 for a uniform guess.
3. **Teach the management shortlist.** In 40,000 games, collect groups of eight sibling choices at each management stage. These include high-ranked plans, pass, a checklist choice and exploration, with possible repeats. Pair the 16 simulation streams across the siblings. [teacher.py](../derby_ml/teacher.py) fits the next-state values from these 46,080,000 race branches. In addition to cross entropy, minimize squared errors in the within-group advantages. This matters when all plans are good and differ by little. The resulting manager helps order candidates before expensive search.
4. **Re-evaluate improved play.** Generate 150,000 games with the stronger manager and exploration. Branch 12 times after management. Average next-state probabilities, follow one branch and correct the frozen estimate using 0.65 times the downstream error. Project onto valid probability distributions. In this generation the old and new models scored 0.958170 and 0.955976 cross entropy respectively on the same held-out terminal labels. [improve.py](../derby_ml/improve.py) · [training manifest](../benchmarks/native/training.json)
5. **Predict race payouts.** [forecast.py](../derby_ml/forecast.py) generated 634,991 registered fields from 64,000 games and ran 192 track simulations for each field. It averaged duplicate fields before dividing the 237,366 distinct fields into training, validation and test sets. The model learns embeddings of the runner and start, turn and field size, star and stablemate order. It combines each runner with the mean across the field. A softmax predicts the winner. A separate exponential output minimizes a Poisson loss for the mean marked payout. This works because the expected loss is minimized at the mean, even for outcomes that do not follow a Poisson law. On [11,868 unseen fields](../benchmarks/native/payout.json), the selected colour returned an estimated 4.472 kr in marked payouts per krone against Sprint’s 4.385 kr, with a paired standard error of 0.0038 kr for the difference. Pace uses this model.
6. **Compare registrations.** [registration.py](../derby_ml/registration.py) collected sibling declarations, including entering no horses, in 48,000 games. A projection includes likely prizes, the betting pool, the fees, the possibility of cancellation and the rivals’ choices. Each set of four alternatives shares 40 draws. The model weights errors in the within-position differences by 300 and uses an independent split of whole games. Across [22,450 test positions](../benchmarks/native/registration.json) the predicted gain against Sprint’s registration choice was only 0.020 percentage points per decision. Relay also had to earn a measurable advantage in full games.
7. **Choose the move order.** [movement.py](../derby_ml/movement.py) selects one ordering decision uniformly in each eligible race of 120,000 games. For each order, [Zig](../native/movement.zig) computes public features, including the immediate movement outcomes weighted by remaining physical card counts. Two matched sets of 112 simulated continuations estimate the difference in game value between keeping the order and swapping it. For a difference d, train a shared two-option softmax on ((1+d)/2, (1−d)/2). Subtracting the probabilities recovers the predicted difference. On [46,689 decisions in 6,000 unseen games](../benchmarks/native/movement.json), the network improved the simulated value by 0.045 percentage points per sampled decision over moving the leading horse first. This small edge can recur many times in a game. The label uses the next market's estimate before the last race.

The optional [management teacher](../derby_ml/mentor.py) uses eight plans at each market of 40,000 games, 48 draws per plan and the actual BI trees to predict management replies. The networks see assets after the focal purchase and which managers can still contest the remaining shares. Each race gets its own weights. On [independent sibling groups](../benchmarks/native/mentor.json) the predicted best plan gained 0.223 points of estimated win share over the first proposal. This only tests the choice within the proposed group. The Tactician tournament tests the complete player.

The [league](../derby_ml/league.py) uses the TD learner for shared estimators and the backwards learner for race-specific estimators. With `--bot grand-v2` or `--bot counter-v2` training needs BI opponents, even though a trained Counter-v2 can play without them. The league tests a fresh candidate against the incumbent on identical deals, in the same seats and against unchanged opponents. Further rounds start from the selected weights and use new test IDs. For Sprint and its successors a round evolves the fast policy, averaging the last eight saved checkpoints. In a direct promotion test only the challenger's role gets the new weights. Both opponents retain the incumbent even when the players share a name. It promotes a candidate only if the paired lower confidence limit is positive, at least 30 pairs have different scores, and every pair finishes. The two-sided normal intervals apply a Bonferroni correction for the requested round count. Choose a new seed range for each new experiment. The script keeps candidates, hashes and the selected playable directory separate from the distribution. A round with no promotion is a valid result.

For a fixed fast player, `--bot rally-v3` keeps the opening, wager and movement controls identical during training and evaluation. Every perturbation changes only the 10 × 32 management weights. For a single training run, `./derby ml evolve --style rally-v3 --start derby_ml/models/sprint3.npy` uses the same controls. The underlying `Lineup.variants(seeds, choices, population)` accepts one row of three population indices per deal, in physical seat order. The population may contain up to 256 sets of management weights. The usual tournament interface rotates the roles on its own.

Fitting a better value function is only a proxy for winning. Replacing just the original value network with the second in the same Search player yielded +0.38 percentage points over 6,000 games, with a paired interval of −1.17 to +1.93 points. The league retained the incumbent. [Paired result](../benchmarks/native/league.json) · [Two more training rounds against Sprint](../benchmarks/native/rounds.json)

```sh
./derby ml league --out .build/gate --bot search --challenger derby_ml/models/second.npy --matches 6000 --workers 5
./derby ml league --bot rally-v3 --out .build/rally-league --rounds 2 --generations 1000 \
  --deals 128 --pairs 96 --matches 720000 --seed 618 --workers 5
./derby ml league --out .build/rounds --bot search --base derby_ml/models/second.npy --rounds 2 --seed 1347 --games 80000 --matches 3000 --workers 4 --opponents sprint --samples 12 --epochs 16
```

For experiments that use the optional real BI opponents, the following commands try asymmetric training, fine-tuning a network per race, or fitting from the last race backwards with repeated draws. Keep single-threaded BLAS during training and let Zig parallelize simulations. Large training data sets require several GB of RAM.

```sh
export VECLIB_MAXIMUM_THREADS=1 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
./derby ml versus --save .build/against.npz
./derby ml heads --data .build/against.npz
./derby ml backward --out .build/backward.npy
./derby ml backward --self-play --seed 902 --out .build/self.npy
./derby ml backward --collector specialist --base .build/backward.npy --seed 847 --games 120000 --samples 96 --epochs 56 --trace 0.1 --out .build/backward2.npy
./derby ml mentor --value .build/backward.npy --out .build/mentor.npy
./derby ml benchmark --seats specialist bi bi --candidate .build/heads.npy --versus --compare specialist --first 7200000 --games 3000
./derby ml benchmark --seats specialist bi bi --candidate .build/backward.npy --field --compare specialist --first 7300000 --games 3000
```

The asymmetric [backwards fit](../derby_ml/backward.py) records public states from 100,000 games against BI. At each race it checkpoints the last action before a card draw, or the last registration for a cancellation. Starting at race 10, it simulates 48 independent race outcomes and averages the payouts or the following race’s frozen estimates. A 20% contribution from the actual outcome helps correct for the faster in-race simulation policy. The race-specific features include a projection of contested Toto purchases, prize-adjusted leads and eligible runner strength. On [5,000 validation games](../benchmarks/native/backward.json), mean cross entropy across the nine boundaries improved from 0.92689 to 0.91502. The same validation games also select checkpoints, so assess playing strength on separate unseen deals.

By default the cheaper economic actor plays out the rest of each simulated race. With `--match-policy`, the frozen collector makes the same decisions it would at the table, including its movement policy. This is most practical for fast players. The network that makes those decisions is held fixed and the one that predicts the next market is fitted from the last race backwards. A saved dataset already contains the targets and cannot change its continuation policy on reload.

Training also accepts `--condition center` or `--condition whiten`. Each race estimates its mean and optional regularized covariance on training rows only. The elimination flag stays binary. The linear transform and mean are absorbed into the first weight matrix and bias, so deployment still uses the same native feature layout and inference code. A saved collection lets you compare those options on exactly the same targets.

With `--self-play`, the same procedure removes the focal-seat indicator and runs all three players without the reference bundle. On [5,000 validation games](../benchmarks/native/self.json), mean cross entropy improved from 0.91920 to 0.91546. Use `--collector` to gather training examples with a named search strategy. An existing nine-row table can serve as `--base` in the next iteration. Use an asymmetric base against BI and a symmetric base for self-play. To collect against two original checklist players with no BI dependency, use `./derby ml backward --checklist --games 120000 --samples 64 --seed 904 --trace 0.1 --epochs 48 --out .build/checklist.npy`. This switches the opponents for both training games and simulated responses.

A second fit used Specialist to collect 120,000 games against BI with the first race-specific network. On 6,000 validation games, average cross entropy fell from 0.87284 to 0.86524 and Brier score from 0.51866 to 0.51362. All nine stages had lower cross entropy. [Training report](../benchmarks/native/backward2.json)

The [Checklist-specific model](../benchmarks/native/checklist.json) used 120,000 games and 64 race samples per stage. It placed the fixed Checklist player in every opposing decision. This model powers Sweep.

To isolate a change in architecture from changes in the simulated games, use `--save` on a backward fit and then `--data` on another fit. The archive contains only public features, terminal scores, soft training labels and metadata. The validation partition stays fixed by game. Refitting on these labels keeps the original next-stage predictions. For a fresh fit with pooling in the bootstrap itself, omit `--data` and add `--coupled`. If the collector's predecessor also uses pooling, specify `--base-coupled` and its nine sets of weights.

```sh
./derby ml backward --self-play --games 5000 --samples 32 --seed 720 \
  --save .build/study.npz --out .build/local.npy
./derby ml backward --data .build/study.npz --seed 720 --coupled --out .build/pooled.npy
./derby benchmark --seats champion-v2 sprint sprint --compare champion-v2 \
  --candidate .build/pooled.npy --coupled --self-play --games 3000 --first 17200000000
```

In this experiment 24 hidden features stay local and eight are replaced by the mean activations of the two rivals. Each player gets the same transformation, so swapping the seat rows also swaps the predictions. The mixing matrix is symmetric, which lets backpropagation use the same operation. The regular network remains the default. Applied to the management teacher, the pooled variant gained 0.223 percentage points per choice over the training baseline. The original model gained 0.223 points as well. A development trial against two Stride players on 36,000 deals changed game win share by +0.05 points (two-setting adjusted interval −0.54 to +0.63).

With `--relative`, the first 20 activations stay local. For each of the remaining 12, the second layer sees the seat's activation minus the larger of its rivals' activations. These signed differences let a network distinguish a close two-player contest from two evenly matched trailers. At a tie, the gradient follows the next rival in cyclic seat order. Use `--base-relative` to identify a predecessor trained in this mode. A saved collection keeps the continuation labels fixed when changing the network.

### Learning from nearby positions

The [sibling trainer](../derby_ml/siblings.py) asks how a different earlier move would have changed the next market. At the first bet and each of the next eight management turns, it keeps the original move, two alternatives from a fast ranking and a randomly sampled alternative. The bet uses the fast wager and a pass when those are distinct from the original move. If fewer than four options exist, unused slots repeat the original choice. All four branches start from the same public decision, share the live draw stream through settlement of this race and then use fresh shared streams for the next race. The original game proceeds independently of those branches.

The label is the average result of those continuations, evaluated by a frozen successor model or by final settlement. For each group subtract the mean prediction error across the four branches. A penalty on the remaining squared errors focuses training on differences within the group. With `--advantage 0` only cross entropy remains. With `--coupled` the last eight second-layer inputs come from the mean hidden activations of the rivals. All groups from one game stay together. The first 5% of games are for testing, the next 5% for epoch selection and the rest for training. The saved data contains public features, choices, roles and labels. It contains no engine memory or secret deck state.

```sh
./derby ml siblings --collector dash --rival bi --first 13500000000 --games 42000 \
  --samples 96 --epochs 48 --seed 433 --advantage 32 \
  --save .build/sibling-groups.npz --out .build/siblings.npy
./derby ml siblings --data .build/sibling-groups.npz --advantage 0 --out .build/siblings-base.npy
./derby ml siblings --data .build/sibling-groups.npz --coupled --out .build/siblings-pooled.npy
```

The measured choice gain is relative to the frozen network on these four proposals. It uses the estimated value of the next market. A separate complete-game tournament is needed to evaluate a candidate player.

With `--full`, the target comes from a new game continuation to the last race for each draw and branch. All three original players act throughout. Reseeding happens just before the last registration or insurance move that can start the next race. The trainer drops a whole group if any continuation has no defined result. The previous network supplies only a testing baseline unless `--warm-start` is set. This example learns from two independent endings per branch and reuses the same outcomes for two more fits.

```sh
./derby ml siblings --collector sprint --rival self --full --games 60000 --samples 2 \
  --first 17100000000 --epochs 48 --seed 435 --condition center --relative --advantage 8 \
  --save .build/settled-groups.npz --out .build/settled.npy
./derby ml siblings --data .build/settled-groups.npz --warm-start --seed 435 \
  --condition center --relative --advantage 8 --out .build/settled-warm.npy
./derby ml siblings --data .build/settled-groups.npz --seed 435 \
  --condition center --relative --advantage 0 --out .build/settled-plain.npy
```

A warm start transforms the old weights to the new input coordinates without changing their predictions. The old model competes with each new epoch on the validation block. The test statistic `mean_choice_gain` compares the two networks’ picks using the same sampled outcomes and treats the deal as the sampling unit. In contrast, `estimated_regret` compares with the best sampled outcome among four branches. Taking this maximum over noisy estimates can substantially overstate the actual loss, especially with just two draws. Use new deals and fresh continuations to verify promising changes.

All 4,320,000 continuation paths settled. The test block contained 3,000 deals, each with nine groups of four alternatives. On each group the model selected one of the four next markets, compared with the pick from Sprint’s existing centered relative network. The final two columns measure the change in expected win share, in percentage points per choice. These intervals are separate 95% comparisons, with all nine markets from one deal kept together. The Brier scores use only the original trajectory and its actual settlement.

| Training | Brier | Gain in points | 95% interval |
|---|---:|---:|---:|
| Existing centered relative model | 0.578639 | 0 | |
| [From scratch, within-group penalty 8](../benchmarks/native/settled-refit.json) | 0.581493 | −0.348 | −0.550 to −0.146 |
| [From scratch, cross entropy alone](../benchmarks/native/settled-plain.json) | 0.580478 | −0.170 | −0.368 to +0.028 |
| [Fine-tuning, within-group penalty 8](../benchmarks/native/settled-warm.json) | 0.578956 | +0.015 | −0.078 to +0.107 |

The fine-tuner kept the existing network at four of the nine markets. The two-draw experiment gave no reason to replace the advisor. A full-game target avoids the error of a learned continuation, but with only two draws it has high sampling noise.

### Compressing the market policy

[Distillation](../derby_ml/distill.py) trains a single network to shortlist trades. It maps 320 public inputs through two 64-unit hidden layers to 128 scores. Four lookups price a plan's two actions, cash bucket and combination type. The backward pass adds the gradient of every use of a score, including repeated uses within one plan. This makes the expensive matrix operations independent of menu length.

On 60,000 games, 54,000 supplied training examples, 3,000 selected the epoch and 3,000 measured accuracy. The target mixes Cruise-v2's best plan with a soft distribution over its scores. These scores rank alternatives. They have no direct probability interpretation. The [training test](../benchmarks/native/planner.json) uses sampled menus. A [separate full-menu audit](../benchmarks/native/planner-audit.json) checked 7,451,966 plans across 53,998 decisions in 6,000 games. The top choice agreed with Cruise-v2 74.03% of the time. The shortlist contained Cruise-v2's choice 97.51% of the time with six plans and 99.79% with 24.

Express scores the 24 survivors with the full teacher. In [120,000 matched games](../benchmarks/native/express-cruise-cruise.json) against two Cruise players, 171 outcomes improved and 169 worsened. The estimated change in win share was +0.001 percentage points with a 95% interval of −0.029 to +0.031, inside the chosen ±0.25-point tolerance.

```sh
./derby ml distill --games 60000 --seed 1188 --epochs 36 --out .build/planner.npy
./derby ml distill --audit .build/planner.npy --games 6000 --seed 1188 --out .build/planner-audit.json
./derby ml opening --out .build/opening.npy
```

#### Predicting BI's management replies

```sh
./derby ml distill --teacher bi --games 150000 --seed 1189 --epochs 48 \
  --per-race --hard --out .build/replies.npy
./derby ml distill --teacher bi --audit .build/replies.npy --games 6000 \
  --seed 1189 --out .build/replies-audit.json
```

The [nine reply networks](../benchmarks/native/replies.json) train on the actual BI choice, competing against hard negatives and a sample of other legal plans. On [107,996 fresh decisions](../benchmarks/native/replies-audit.json), the top choice agreed with the original policy 54.10% of the time, versus 51.86% for [one shared model](../benchmarks/native/replies-shared-audit.json). The original choice appeared among the leading 12 in 95.79% of cases and among the leading 24 in 98.30%. This audit scored all 14,872,221 legal plans. It does not guarantee equally high recall on hypothetical replies explored during another player's search.

For Flash, I set two targets before the full-game test. Save at least 20% of total three-player CPU time against BI and keep the lower endpoint of the paired win-share interval above −1 percentage point. In [18,000 fresh deals](../benchmarks/native/flash-bi-bi.json), Flash earned 57.24% against Dash's 57.26%. The paired difference was −0.028 points (−0.776 to +0.721). The full matches took 1,129 versus 1,624 CPU seconds, including the two BI opponents, a reduction of 30.5%.

`Search.proxy=True` uses that predictor when the reply tree is absent. With a tree and `reply_width=12`, Flash rescores the shortlist with BI. In a separate 3,000-game development test of the same shortcut in Surge, the score fell from 61.80% to 60.13%. The adjusted interval for the change spanned −3.49 to +0.15 points. The larger player retains the full reply trees.

### Checking the probabilities

```sh
./derby ml calibrate --seats stride stride stride --first 9500000000 --games 18000 --estimators first second self
./derby ml calibrate --seats specialist bi bi --first 9600000000 --games 9000 --estimators second self backward
```

The [calibration check](../derby_ml/calibrate.py) freezes the actual players and records the public state before anyone manages at races 2 through 10. Several estimators score exactly the same states. Each cross entropy or Brier interval treats an entire game as one independent observation. Both losses are better when smaller. The reliability table groups focal forecasts in fixed ten-percentage-point bins. Its expected calibration error (ECE) averages the absolute difference between the bin’s mean probability and its actual win share, weighted by the number of predictions. The reported intervals estimate sampling variation for these policies.

On [18,000 unseen Stride games](../benchmarks/native/calibration-stride.json), the first, second and self-play estimators scored 0.95657, 0.95442 and 0.95553 cross entropy. The second model improved on the first at every race boundary. Its paired change across games was −0.00214 with a 95% interval from −0.00257 to −0.00172. Its focal ECE was 0.40 percentage points. The self-play model was trained on different opponents. Its better validation score in that setting did not carry over to Stride.

On [9,000 held-out games as Specialist against BI](../benchmarks/native/calibration-specialist.json), the second model predicted a mean 44.26% win share for the focal player, the asymmetric model predicted 48.45%, and the actual result was 54.17%. The asymmetric model lowered cross entropy by 0.02478 (95% interval 0.02271 to 0.02685 lower). It still underestimated Specialist’s edge, particularly at the earlier markets.

For a fixed lineup, `calibrate --fit` learns two parameters per race. A scale changes the sharpness of the three scores. An offset on the focal player’s score captures a systematic skill difference. The implementation uses explicit Newton steps with the softmax covariance as its Hessian. It fits on the first block, tests the correction on a disjoint second block, and saves the fitted parameters with the value model fingerprint. An advisor report uses a correction only at a nonterminal boundary. The actor is always the focal player in the advisor. Keep the continuation assumptions in mind when using estimates learned for another lineup.

```sh
./derby ml calibrate --seats specialist bi bi --games 9000 --first 9600000000 --test-first 9700000000 --fit backward --estimators backward second self --out .build/specialist.json
./derby ml advise --position data/bi-advice.txt --opponents bi --calibration .build/specialist.json --samples 1024 --top 4
```

On the [fresh block of 9,000 games](../benchmarks/native/adjusted-specialist.json), Specialist earned 53.25%. The original estimate averaged 48.47% and the corrected estimate averaged 54.20%. The probability bands’ weighted absolute error fell from 4.78 to 1.10 percentage points. Cross entropy fell from 0.86917 to 0.86285, a paired change of −0.00632 (95% interval −0.00883 to −0.00380). This measures the probabilities on the positions the policy reached. It does not measure how accurately the network ranks moves it never took. Applying the same correction to Grand-v2 in a 3,000-deal development test produced 57.47% against BI versus 58.87% without the correction. The paired change of −1.40 percentage points had a 95% interval of −2.93 to +0.13. No preset enables the correction automatically.

The advisor uses its own calibration because it continues the focal seat with Sprint. Each result below uses a second block of deals disjoint from the block used to fit corrections. The unit of observation is a game, with up to nine correlated market predictions.

| Continuation | Test games | Actual focal share | Mean prediction at the time | Mean absolute calibration gap across bins |
|---|---:|---:|---:|---:|
| [Sprint against Checklist](../benchmarks/native/advisor-checklist.json) | 30,000 | 87.17% | 86.97% | 0.37 points |
| [Sprint against BI](../benchmarks/native/advisor-bi.json) | 9,000 | 43.64% | 43.88% | 0.95 points |
| [Sprint against BI after refitting](../benchmarks/native/sprint-bi-calibration.json) | 12,000 | 42.80% | 43.20% | 0.52 points |
| [Sprint against BI with a centered relative network](../benchmarks/native/sprint-relative-bi-center-calibration.json) | 15,000 | 42.45% | 42.95% | 0.55 points |

The generic network predicted 63.16% for the Checklist matchup. The corresponding unadjusted specialist predicted 88.90%. Against BI the unadjusted backward2 network predicted 47.82%. The fitted offsets reduced held-out log loss for both specialist models. For [Sprint against itself](../benchmarks/native/advisor-sprint.json) the second shared network remained the best of those tested. The advisor checks hashes for both Sprint and the selected estimator before using a packaged correction. The browser names the estimator next to its estimates.

For BI, the newer [on-policy value model](../benchmarks/native/sprint-bi.json) learns from 200,000 Sprint games against two original BI players. Each recorded pre-draw position receives 128 resampled continuations. The [comparison](../benchmarks/native/sprint-bi-calibration.json) used 12,000 separate games to fit offsets and 12,000 more to score both methods. On the same held-out games the Brier score fell from 0.561229 to 0.560132 (paired 95% change −0.001500 to −0.000693). The point estimate improved at every stage. Log loss fell from 0.937019 to 0.935039. The focal calibration gap across ten probability bins fell from 1.08 points to 0.52. The original book still uses its own frozen estimator and offsets.

A [relative BI fit](../benchmarks/native/sprint-relative-bi-calibration.json) by itself gave mixed results. The [centered relative model](../benchmarks/native/sprint-relative-bi-center.json) used the same saved examples. We fitted its correction on 15,000 games, then compared it with the preceding calibrated model on [a different 15,000](../benchmarks/native/sprint-relative-bi-center-calibration.json). Brier fell from 0.564110 to 0.563748 (paired 95% change −0.000546 to −0.000178), and cross-entropy fell from 0.938603 to 0.937967. The squared error for the focal player also fell. Ten-bin calibration error increased from 0.37 to 0.55 percentage points on those games. The default uses the new fit for the lower overall prediction errors. Use `--calibration benchmarks/native/sprint-bi-calibration.json` for the preceding fit.

For a direct comparison, use `--against` with an earlier calibration profile or an unadjusted estimator name. The program checks that a stored profile has the same seats and fingerprints and rejects overlap between its fitting block and the proposed test block. Paired estimates of changes in cross-entropy, Brier score and focal mean squared error average the nine forecasts **within each game** before estimating uncertainty.

Against two Sprint opponents, the [on-policy self-play network](../benchmarks/native/sprint-self.json) used 165,000 games with zero management exploration. In the [new 60,000-game test](../benchmarks/native/sprint-sprint-calibration.json), the Brier score fell from 0.581495 to 0.580269. The 95% paired interval for the change was −0.001360 to −0.001092. Cross-entropy fell from 0.96659 to 0.96445. The additional rescaling gave 0.580272 Brier and slightly higher calibration error.

The [next fit](../benchmarks/native/sprint-relative.json) reuses the saved labels and compares each seat to its strongest rival on twelve hidden features. In a [separate 60,000 games](../benchmarks/native/sprint-relative-calibration.json), Brier fell from 0.580475 to 0.580345 (change −0.000206 to −0.000054 at 95%). The three largest gains came in races 8, 9 and 10. The adjusted version had similar Brier and higher focal calibration error. This became the control for the next pair of tests.

Against Checklist, the [matching network](../benchmarks/native/sprint-checklist.json) used 165,000 games between Sprint and two Checklist players. In [60,000 fresh games](../benchmarks/native/sprint-checklist-calibration.json), the Brier score fell from 0.206235 for the previously deployed calibrated estimate to 0.205418 (change −0.000973 to −0.000662 at 95%). It improved at all nine stages. Cross-entropy fell from 0.39152 to 0.38932. Further rescaling gave 0.205420 Brier and higher focal calibration error. The earlier calibrated model remains available as a fallback and via `--calibration benchmarks/native/advisor-checklist.json`.

The [relative network for Checklist](../benchmarks/native/sprint-relative-checklist.json) reused those 165,000 games and their targets. In [another 60,000 games](../benchmarks/native/sprint-relative-checklist-calibration.json), Brier fell from 0.207278 to 0.206977 (change −0.000369 to −0.000232 at 95%). The unadjusted version also improved cross-entropy, from 0.39287 to 0.39201. Its ten-bin calibration error increased slightly, from 0.180 to 0.188 percentage points.

#### Forecasting what the next market will look like

A network can estimate the value of the current board directly, or first simulate one round of purchases and price the resulting board. The [projector](../native/value.zig) starts with a copy of the financial state, with no future cards, game seed or recorded next actions. In turn order, Sprint makes the projected purchases. For the Checklist profile, Sprint acts for the focal seat and Checklist for its two rivals. The original game continues independently. This matters when an earlier purchase removes a runner from the next manager's menu.

The two new estimates use the same frozen targets and the same nine relative networks. Each normalizes the training inputs and folds the transformation into the first layer. One also uses the projected board. Lower Brier is better. Each row uses 96,000 new games, and every comparison uses the same games within a row. Intervals use one paired difference per game, averaging over markets before estimating uncertainty.

| Continuations | Original relative | Centered | Centered with projected purchases | 95% change from original for projection |
|---|---:|---:|---:|---:|
| [Three Sprint players](../benchmarks/native/sprint-projected-calibration.json) | 0.580685 | 0.580500 | 0.579941 | −0.000826 to −0.000663 |
| [Sprint and two Checklist players](../benchmarks/native/sprint-projected-checklist-calibration.json) | 0.205375 | 0.205315 | 0.204946 | −0.000490 to −0.000368 |

In a separate [conditioning comparison](../benchmarks/native/sprint-relative-conditioning.json) against Sprint, centering beat whitening on both average Brier and cross-entropy. The interactive default uses centering with no extra work at inference. Projecting purchases reduced forecast error further. On the 138-plan market with 128 draws and one worker, projecting all three management turns took about 150 ms of CPU versus 30 ms without projection. On a race-four betting menu of 625 tickets, it took 34 ms versus 8 ms. The projection started at 80 ms. Caching the last purchase prediction for each manager more than halved that time. The fast manager ignores how much cash the other managers hold, so tickets which change only the bettor's payout can often reuse the other managers' plans. The final valuation always uses actual cash balances. The trade-off depends on the number of distinct next boards. A better forecast on played positions does not establish a stronger move ranking.

```sh
./derby advise --position data/bi-advice.txt --estimator sprint-projected --samples 512 --top 6
./derby ml backward --self-play --base derby_ml/models/self.npy --collector sprint --exploration 0 \
  --seed 962 --games 165000 --samples 96 --trace .08 --epochs 48 \
  --save .build/sprint-data.npz --save-projection --out .build/sprint-self.npy
./derby ml backward --data .build/sprint-data.npz --relative --condition center --project \
  --seed 962 --epochs 48 --out .build/sprint-projected.npy
```

[Training the continuation on Rally-v3](../benchmarks/native/rally-self.json) used 180,000 self-play games. The branch simulations used Rally-v3's own wagering and movement policies. In [90,000 independent games](../benchmarks/native/rally-calibration.json) on the same matchup, the relative network trained on Sprint scored 0.578743 Brier and the Rally network scored 0.577792 (paired change −0.001122 to −0.000781 at 95%). It is available as `rally-self`. Selecting an estimator changes the leaf valuation only. The advisor's later decisions still use the configured continuation.



### Studying one decision at a time

To find out whether more accurate probabilities also lead to better purchases, give each network the entire legal menu and the same simulation budget. Price the proposals by playing the remaining game to settlement on new streams.

```sh
./derby ml study --phase manage --seats sprint sprint sprint \
  --estimators sprint-relative sprint-relative-center sprint-projected --draws 32 \
  --full sprint sprint sprint --races 2 3 4 5 6 7 8 9 --timings \
  --games 4800 --samples 512 --first 17060000000 --out .build/study-value-sprint.json
```

`--draws` is the number of one-race simulations used to choose each action. `--samples` is the independent full-game sample per distinct recommendation. The first estimator is the paired control. The whole-game continuation must use Sprint for the focal player and two matching Sprint, Checklist or BI opponents. The players who generated the positions can be different.

To check a newly fitted network before installing it, add `--candidate .build/settled.npy` to a study with `--estimators`. Each candidate gets the first listed estimator's feature layout, mixing mode, and search budget. For the settled model above, put `sprint-relative-center` first. The collector, opponents and players after the chosen action use their original weights. You can compare several candidates by repeating the flag. The report records each file stem and a digest of its weights. Supply the same candidate files to replay it with `--from-report`.

In the [4,800-position test](../benchmarks/native/study-value-sprint.json), every position had a choice and all 512-sample follow-ups settled. Against the original relative model, the centered estimator changed 1,263 recommendations and gained 0.263 percentage points in eventual win share (+0.200 to +0.326). The projected estimator changed 1,618 and gained 0.326 points (+0.259 to +0.393). The intervals account for the two comparisons with the original. Average CPU time per choice was 6.94 ms, 7.03 ms and 39.31 ms respectively. Only the focal player's first choice changed. These are one-move gains, so multiplying by the number of markets would overstate what we know about a whole game.

Against two Checklist players, [4,799 of 4,800 positions](../benchmarks/native/study-value-checklist.json) reached the chosen market and all sampled follow-ups settled. Centering alone changed 1,583 choices and produced essentially the same result as the original estimator (−0.060 to +0.060 points). Projecting purchases changed 1,924 choices and gained 0.142 points (+0.089 to +0.196). Per-decision CPU means were 6.25, 6.32 and 22.04 ms in the same order. Against the centered model directly, projected purchases gained 0.063 points against Sprint and 0.142 against Checklist. The centered model remains the faster interactive default.


The largest change came at the first management turn. In the 600 race-two positions, the original relative estimator borrowed to buy the jockey service 292 times. The centered estimate did so 110 times, the projected estimate 120. On the 184 deals where centering switched away from that purchase, the new choice gained an average 5.36 percentage points. This subgroup was identified after inspecting results, and the same company's value depends on how the opponents use star jockeys.

```sh
./derby ml study --phase manage --seats express bi bi \
  --policies bi sprint sprint-v2 cruise-v2 dash specialist grand-v2 ultra apex \
  --judge dash --plan 192 --first 13200000000 --games 2700 --samples 4096
./derby ml study --phase entry --seats sprint sprint sprint --races 8 9 10 \
  --policies sprint relay search --full sprint sprint sprint --games 180 --samples 512
```

[Study](../derby_ml/study.py) reaches one target decision per independent game, rotating the focal seat and cycling the requested races. Each policy recommends a move without seeing the future cards. Identical proposals share one evaluation. The judge prices distinct moves on the same fresh streams. A one-race judge uses the named player's rollout rules and value function. `--plan` gives the actor a new opportunity to search registration and wagers after seeing the other managers' responses. `--full` instead plays to settlement with the exact listed policies. The first listed policy is the baseline. Intervals account for simultaneous comparisons within a reported group. Per-race breakdowns are exploratory.

In [2,700 markets](../benchmarks/native/study-market.json) reached by Express against BI, the estimated gains over BI's own move averaged 0.57 points for Cruise-v2, 0.95 for Dash and 1.11 for Apex. In race ten, Apex gained 0.72 points over Dash. In races two and three the corresponding differences were −0.13 and +0.01 points. Decisions were priced with Dash's continuation and 4,096 samples. These are estimated local improvements at the visited positions. Adding them together would misstate how a different policy changes later positions.

```sh
./derby ml study --phase bet --seats cruise-v2 bi bi \
  --wager-budgets 1536 384 64 --policies sprint pace pioneer --judge grand-v2 \
  --first 13300000000 --games 6000 --samples 2048
```

The [wager study](../benchmarks/native/study-wagers.json) reached 5,910 bets with a choice. Another 75 deals skipped the target bet and 15 had only one legal action. At 1,536 draws, splitting the largest affordable stake gained an estimated 0.122 percentage points per decision over betting on one colour or passing (+0.110 to +0.135). Allowing every affordable stake gained 0.130 points (+0.117 to +0.143). The biggest effect came in race one at +1.02 points. The all-stakes gains in races two and three were +0.16 and +0.06 points.

More choices increase the risk of picking a ticket that got lucky on a small sample. With just 64 draws, all-stakes search in race ten scored 0.47 points below the single-colour shortlist at the same budget when checked on fresh cards. This motivated the learned opener, early splits and a larger simulation budget for the last wager.

A [7,200-position study](../benchmarks/native/study-early.json) then focused on the markets before races two through nine. Each race contributed 900 independent deals. A common judge used BI's actual management responses, searched the follow-up with 384 draws and evaluated decisions on 4,096 new draws. Against Dash, skipping the actual replies cost 0.178 points, using them throughout the search gained 0.076, and applying the latter to Surge's middle-race budget gained 0.214 (+0.188 to +0.239). Nested search of the acting player's own pre-race choices added little. The judge shares a value model with some candidates, so these results guide development. A separate tournament measures the resulting policy.

In the [last market](../benchmarks/native/study-final.json), 1,800 positions and 8,192 fresh draws each allowed comparison through actual settlement. Relative to Apex, Dash lost 0.701 points (−0.843 to −0.559) and Ultra lost 0.231 (−0.342 to −0.121). Resolving every BI market reply gained 0.097 points (−0.019 to +0.212). The intervals adjust for comparing multiple alternatives with the same baseline.

A separate [planning comparison](../benchmarks/native/study-planning.json) reached 1,798 of 1,800 target markets and evaluated each recommendation on 8,192 new draws. The judge modeled BI responses and selected the follow-ups with a 768-draw pilot. Adding a 64-draw joint pilot to Apex lost 0.190 points (−0.268 to −0.113). Increasing the pilot to 256 yielded +0.032 (−0.027 to +0.091), at 800 ms of mean CPU time per choice versus 106 ms. A smaller search using exact BI market responses throughout took 48.5 ms and scored 0.078 points below Apex (−0.188 to +0.032). This experiment measures the quality of management recommendations under a fixed judge. The full-game matches also include the player's own later decisions.

```sh
./derby ml study --from-report benchmarks/native/study-early.json --timings --out .build/repeat.json
./derby ml study --from-report benchmarks/native/study-final.json --games 60 --out .build/smoke.json
```

`--from-report` restores the saved policy definitions and judge, using the locally installed models. Compare the output fingerprints before attributing any discrepancy to sampling. With `--timings`, the time per move is measured on its calling CPU thread. Wall time varies with worker count and machine load.

### Finding where a player gains or loses

```sh
./derby ml attribute --seats pace sprint sprint --baseline sprint --games 600 --samples 32
./derby ml attribute --seats champion-v2 sprint sprint --baseline sprint --games 2400 --samples 80
```

[Decision attribution](../derby_ml/attribute.py) follows the challenger through each game. At every decision where it disagrees with the incumbent, branch twice on fresh shared draws. Take the new action on one branch and the old action on the other. The incumbent continues **both branches** to settlement, with the same two opponents. The original game continues under the challenger on its untouched stream.

The expected sum of those differences over a game is the performance difference between the two policies. Each difference measures the change in the incumbent's continuation value from a single decision. The intermediate values cancel in expectation along the challenger's path. This is the performance difference identity for a fixed pair of opponent policies. A negative contribution suggests a phase to investigate. Switching a whole phase can also change the states visited later, so test the combined player again.

The report compares the sum with the direct paired match result. They estimate the same quantity with different sampling error. Win shares split ties. Unresolved games score zero and the bounds show how much missing continuation values could change the estimate. All decisions in a game share one statistical unit. Phase and race intervals use a normal approximation with a Bonferroni correction across the 19 reported groups. Groups with few disagreements have little evidence, even when every observed effect is zero. Full search continuations can be costly.

On [2,400 games against two Sprint opponents](../benchmarks/native/credit-champion-v2.json), Champion-v2 disagreed with Sprint in 48,910 of 268,231 focal decisions. The 7,825,600 full branches estimated an improvement of 13.99 percentage points, compared with 14.92 in the actual paired games. Management contributed 5.63 points, wagers 3.73, move order 3.44 and card decisions 1.17. This motivated the learned move-order policy. The largest estimated contribution by race was 2.57 points in race ten.

## Measurements

### Simulation speed

On an Apple M4 Pro with 14 CPU cores and 48 GB RAM, using Zig 0.15.2 ReleaseFast, Python 3.14.10 and NumPy 2.5.5, the native position occupied 320 bytes. A slab of one million games therefore held 320 MB of raw states, in addition to the Python summaries, seeds, working memory and code. All one million games were live together after the first 50 decisions. A separate [ten-million-game stress test](../benchmarks/native/stress-ten-million.json) kept all ten million live through the same point with 3.2 GB of raw states. In that run, 9,999,727 games settled and 273 had no survivors. The stress test ran with training active.

| Policy for all seats | One worker, games/s | Ten workers, games/s | Ten-worker elapsed time for one million |
|---|---:|---:|---:|
| Checklist | [57,996](../benchmarks/native/single-checklist.json) | [530,138](../benchmarks/native/speed-checklist.json) | 1.886 s |
| Sprint | [5,100](../benchmarks/native/single-sprint.json) | [48,338](../benchmarks/native/speed-sprint.json) | 20.688 s |

The timer includes allocation, initialization, both advances and their summaries. It excludes compilation and seed creation. Single-worker samples used 200,000 and 20,000 games respectively. The one-million checklist run had 999,973 settlements and 27 games with no survivors. All one million Sprint games settled. These are throughputs for the indicated policies. A search player evaluates many simulated continuations per real move and is much slower. Tournament wall times include periods with other training jobs active.

For long tournaments, `--batch N` limits the results kept in memory at once and `--progress` reports completed batches. The default tournament cap is 250,000. Integer histograms of win shares in sixths preserve ties, seat totals and paired differences. SHA-256 digests cover the ordered results across batch boundaries. The separate `--speed` measurement keeps the entire specified batch alive together.

In a [100,000,002-game tournament](../benchmarks/native/streamed-hundred-million.json), four workers ran Checklist in every seat. There were 99,997,264 settlements and 2,738 games with no survivors. In batches of 250,000 the process peaked at [106,692,608 bytes of resident memory](../benchmarks/native/streamed-memory.txt) on macOS, about 102 MiB. This run took 3,660 seconds with concurrent training jobs active. The count is a multiple of three to complete the seat rotations.

### Playing strength

Each row uses one independent deal per ID. The challenger plays each physical seat equally often and both rivals use the listed policy. Ties split the point. Unresolved games score zero for everyone and are counted separately. All games in these rows settled. Intervals are approximate 95% normal intervals from the observed fractional game scores. The general ladder and first BI tests use IDs beginning at 8,000,000,000. Paired experiments use new IDs. To estimate a change, compare a challenger with the control in its own file.

| Challenger | Both rivals | Games | Win share | 95% interval |
|---|---|---:|---:|---:|
| [Sprint](../benchmarks/native/sprint-prior-prior.json) | Prior | 6,000 | 41.68% | 40.43–42.92% |
| [Sprint-v2](../benchmarks/native/sprint-v2-sprint-sprint.json) | Sprint | 120,000 | 34.51% | 34.24–34.77% |
| [Sprint-v3](../benchmarks/native/sprint-v3-sprint-v2-sprint-v2.json) | Sprint-v2 | 1,200,000 | 33.73% | 33.64–33.81% |
| [Rally](../benchmarks/native/rally-sprint-v3-sprint-v3.json) | Sprint-v3 | 180,000 | 35.03% | 34.81–35.25% |
| [Rally-v2](../benchmarks/native/rally-v2-rally-rally.json) | Rally | 180,000 | 35.96% | 35.74–36.19% |
| [Rally-v3](../benchmarks/native/rally-v3-rally-v2-rally-v2.json) | Rally-v2 | 180,000 | 35.21% | 34.98–35.43% |
| [Rally-v4](../benchmarks/native/rally-v4-rally-v3-rally-v3.json) | Rally-v3 | 900,000 | 33.69% | 33.59–33.78% |
| [Gambit](../benchmarks/native/gambit-sprint-v2-sprint-v2.json) | Sprint-v2 | 120,000 | 36.25% | 35.98–36.52% |
| [Gallop](../benchmarks/native/gallop-gambit-gambit.json) | Gambit | 150,000 | 37.69% | 37.44–37.93% |
| [Express-v2](../benchmarks/native/express-v2-gallop-gallop.json) | Gallop | 120,000 | 35.80% | 35.52–36.07% |
| [Focus-v2](../benchmarks/native/focus-v2-express-v2-express-v2.json) | Express-v2 | 60,000 | 35.49% | 35.11–35.87% |
| [Focus-v3](../benchmarks/native/focus-v3-focus-v2-focus-v2.json) | Focus-v2 | 36,000 | 35.75% | 35.25–36.24% |
| [Champion-v2](../benchmarks/native/champion-v2-focus-v2-focus-v2.json) | Focus-v2 | 9,000 | 36.61% | 35.61–37.60% |
| [Pace](../benchmarks/native/pace-sprint-sprint.json) | Sprint | 90,000 | 36.87% | 36.55–37.18% |
| [Relay](../benchmarks/native/relay-pace-pace.json) | Pace | 600,000 | 33.61% | 33.49–33.73% |
| [Tempo](../benchmarks/native/tempo-pace-pace.json) | Pace | 150,000 | 35.44% | 35.20–35.68% |
| [Stride](../benchmarks/native/stride-pace-pace.json) | Pace | 36,000 | 35.95% | 35.46–36.45% |
| [Cruise](../benchmarks/native/cruise-stride-stride.json) | Stride | 60,000 | 36.01% | 35.63–36.40% |
| [Tactician](../benchmarks/native/tactician-stride-stride.json) | Stride | 60,000 | 34.30% | 33.92–34.68% |
| [Cruise-v2](../benchmarks/native/cruise-v2-cruise-cruise.json) | Cruise | 45,000 | 34.21% | 33.77–34.64% |
| [Express](../benchmarks/native/express-cruise-cruise.json) | Cruise | 120,000 | 34.07% | 33.80–34.33% |
| [Search](../benchmarks/native/search-sprint-sprint.json) | Sprint | 6,000 | 40.43% | 39.19–41.67% |
| [Focus](../benchmarks/native/focus-sprint-sprint.json) | Sprint | 18,000 | 42.05% | 41.33–42.77% |
| [Blitz](../benchmarks/native/blitz-sprint-sprint.json) | Sprint | 18,000 | 42.10% | 41.38–42.82% |
| [Deep](../benchmarks/native/deep-search-search.json) | Search | 6,000 | 36.28% | 35.07–37.50% |
| [Champion](../benchmarks/native/champion-deep-deep.json) | Deep | 6,000 | 34.38% | 33.18–35.58% |
| [Champion-v2](../benchmarks/native/champion-v2-champion-champion.json) | Champion | 6,000 | 36.52% | 35.30–37.74% |
| [Champion](../benchmarks/native/champion-checklist-checklist.json) | Checklist | 6,000 | 92.70% | 92.04–93.36% |
| [Champion-v2](../benchmarks/native/champion-v2-checklist-checklist.json) | Checklist | 6,000 | 93.66% | 93.04–94.27% |
| [Sweep](../benchmarks/native/sweep-checklist-checklist.json) | Checklist | 6,000 | 96.18% | 95.70–96.67% |
| [Sprint](../benchmarks/native/sprint-bi-bi.json) | BI | 6,000 | 43.38% | 42.12–44.63% |
| [Pace](../benchmarks/native/pace-bi-bi.json) | BI | 9,000 | 45.04% | 44.02–46.07% |
| [Stride](../benchmarks/native/stride-bi-bi.json) | BI | 9,000 | 45.62% | 44.59–46.65% |
| [Tempo](../benchmarks/native/tempo-bi-bi.json) | BI | 9,000 | 46.11% | 45.08–47.14% |
| [Tactician](../benchmarks/native/tactician-bi-bi.json) | BI | 9,000 | 48.52% | 47.49–49.55% |
| [Cruise-v2](../benchmarks/native/cruise-v2-bi-bi.json) | BI | 12,000 | 50.31% | 49.42–51.21% |
| [Pioneer](../benchmarks/native/pioneer-bi-bi.json) | BI | 18,000 | 51.03% | 50.30–51.76% |
| [Counter](../benchmarks/native/counter-bi-bi.json) | BI | 6,000 | 52.64% | 51.38–53.91% |
| [Specialist](../benchmarks/native/specialist-bi-bi.json) | BI | 6,000 | 53.33% | 52.07–54.60% |
| [Elite](../benchmarks/native/elite-bi-bi.json) | BI | 6,000 | 55.40% | 54.14–56.66% |
| [Grand](../benchmarks/native/grand-bi-bi.json) | BI | 6,000 | 57.47% | 56.22–58.72% |
| [Dash](../benchmarks/native/dash-bi-bi.json) | BI | 12,000 | 57.40% | 56.52–58.29% |
| [Flash](../benchmarks/native/flash-bi-bi.json) | BI | 18,000 | 57.24% | 56.51–57.96% |
| [Counter-v2](../benchmarks/native/counter-v2-bi-bi.json) | BI | 6,000 | 56.52% | 55.26–57.77% |
| [Grand-v2](../benchmarks/native/backward-grand-bi-bi.json) | BI | 9,000 | 57.78% | 56.76–58.80% |
| [Ultra](../benchmarks/native/ultra-bi-bi.json) | BI | 15,000 | 59.98% | 59.20–60.77% |

Pace gained 3.40 percentage points over Sprint on matched deals against Sprint. Stride gained 2.82 points over Pace on matched deals against Pace. Relay’s gain from learned registration was smaller. An [initial 150,000-game test](../benchmarks/native/relay-pilot.json) showed a gain of 0.19 points. The larger, independent test estimated +0.32 points with a 95% interval of +0.23 to +0.41. Against BI, Pace’s gain over Sprint was inconclusive at +1.23 points (−0.02 to +2.48). Stride’s gain over Pace was +1.93 points (+0.65 to +3.22).

Sprint-v2 gained 1.20 points over Sprint on matched deals (+0.86 to +1.54). Tempo improved over Pace against two Pace players by 2.01 points (+1.70 to +2.31) and against two BI players by 1.87 points (+0.62 to +3.11). Cruise gained 2.60 points over Stride against two Stride players (+2.10 to +3.09).

Sprint-v3 uses the same ten 32-weight rows as Sprint-v2. An initial 120,000-game selection match was inconclusive. An independent 1,200,000-game comparison against two Sprint-v2 opponents found a gain of **0.384 points** over Sprint-v2 (95% interval +0.280 to +0.489). It changes only the weights. This is a small, measurable improvement at the same inference cost.

Rally changes the order rule in Sprint-v3. If two stablemates move together, it advances the trailing one first, keeping the order on ties. Bringing second place nearer to the line can raise the winning wager payout. On 180,000 fresh deals against two Sprint-v3 players it gained 1.82 percentage points (+1.54 to +2.11). Rally improved 36,381 outcomes and worsened 33,104. CPU time for the matches was 23.34 versus 23.48 seconds. The paired game results establish the value of the rule on average. Individual positions can strongly favor the other order.

Rally-v2 adds the existing Sprint opening book to Rally. It won 64,710 games outright and earned 35.96% in total against two Rally players. Playing a third Rally instead gave 33.39% on the same deals, a gain of 2.58 points (+2.31 to +2.84).

Rally-v3 uses the payout model after the opening. It moves the trailing runner first until one runner could cross the finish line. Only then does the movement network compare the two orders. A development sweep on 60,000 deals tested nine variants including using the movement network throughout the race. The selected combination earned 35.21% against two Rally-v2 players on 180,000 new deals, a gain of 1.92 points over the paired control (+1.69 to +2.16). CPU time for all three players rose from 23.57 to 26.66 seconds (+13.1%).

Rally-v4 changed only the first ticket. On 900,000 independent games against two Rally-v3 players, that earned 33.687% of the points. The paired Rally-v3 control earned 33.437%. The two lines finished with different scores on 165,770 deals, with 84,008 changes in Rally-v4's favor and 81,762 against. The paired improvement was 0.251 percentage points (95% interval +0.162 to +0.339). All games settled. Wall time includes a machine suspension. Use a separate uninterrupted run for throughput.

Gambit changed Sprint-v2's first bet and gained 2.88 points (+2.56 to +3.21) against two Sprint-v2 seats. Gallop gained 4.25 points (+3.93 to +4.57) against two copies of Gambit. Express-v2 gained another 2.47 points (+2.13 to +2.81) against two copies of Gallop. Focus-v2 improved on Express-v2 by 2.22 points (+1.72 to +2.73) against two Express-v2 seats. Pioneer combined the BI-specific opener with Express. It gained 0.55 points over Cruise-v2 in its BI test (−0.36 to +1.46), which leaves the benefit uncertain.

Focus-v3 was selected from six variants on 7,200 development games. It uses Sprint-v3, the Rally-v4 opening, a Rally-trained relative value model and extra simulations for a shortlist of purchases, bets and move orders. In the 36,000-game test against two Focus-v2 seats, the control scored 33.20%. The paired gain was 2.55 points (+1.87 to +3.22), with 8,147 better and 7,233 worse outcomes. All games settled. Average CPU time per complete three-player game increased from 14.5 to 25.3 ms. Several settings changed together, so this test measures the combined effect.

Champion-v2 gained 2.99 points (+1.62 to +4.35) when substituted for Focus-v2 on the same deals against two Focus-v2 seats. Across the 9,000 games, 2,101 results improved and 1,833 got worse. The other results were unchanged.

Tactician improved on Stride by 0.83 points against two Stride players (+0.36 to +1.30) and 1.51 points against two BI players (+0.19 to +2.82). Cruise-v2 gained 0.94 points over Cruise on the same deals against two Cruise players (+0.38 to +1.50).

Cruise-v2 gained 2.48 points on Tactician against BI (+1.31 to +3.66). Focus gained 2.23 points over Search against Sprint (+1.26 to +3.20). Adding a market search to Focus and changing its order budgets produced Blitz. Blitz scored 42.10%, but Focus scored 42.85% on the same deals. The paired change of −0.75 points (−1.70 to +0.20) gives no clear case for an upgrade.

Sweep won 5,771 games outright. On the same deals, Champion-v2 scored 93.97%. Sweep improved 339 results and worsened 206, a gain of 2.22 points (+1.46 to +2.98). This is a result against two predictable Checklist players.

Grand won 3,447 games outright and split two first places on IDs beginning at 8,200,000,000. On the same deals Specialist scored 54.99%. The paired gain was **2.48 percentage points** with a 95% interval of +0.80 to +4.15. Grand made the better finish by win share on 1,398 deals and did worse on 1,249. This compares two settings against fixed BI opponents.

Counter-v2 gained 2.73 points over Counter in its paired test against BI (+1.00 to +4.46). Grand-v2 won 5,200 games outright and split first once on IDs beginning at 8,300,000,000. The original opponents scored 20.80% and 21.42%. Grand scored 56.03% on those same deals, for a paired improvement of **1.76 percentage points** (+0.42 to +3.10). The recorded configuration used `grand` with `--field` and the newly fitted `backward.npy` as the candidate. The named `grand-v2` preset reproduces those settings.

In the direct self-play test against two copies of Champion, Champion-v2 scored 36.52% and the controls on the same deals scored 33.68%. The net change was +2.84 points (+1.21 to +4.47). Both the search budget and value model changed, so the test measures the combined player. Against the original checklist players, Champion-v2 won 5,619 games outright and split one first place. Champion earned 92.28% on the same deals. The paired improvement was 1.38 percentage points (+0.50 to +2.25).

With Grand-v2's search settings fixed, [a new backward model](../benchmarks/native/backward2-bi-bi.json) improved its score from 57.93% to 58.41% on the same deals. This gain of 0.47 points (−0.85 to +1.80) was inconclusive. The [fit](../benchmarks/native/backward2.json) did reduce validation log loss for all nine races. Dash uses these weights alongside a different prior and selective search. It gained 3.73 points over Specialist (+2.52 to +4.95) against two BI players. This test measures their combined effect.

Ultra won 8,995 of 15,000 games outright and split first place five times. Each of the BI players scored approximately 20.01%. Grand-v2 scored 58.17% on the matched deals. The paired improvement was 1.82 points (+0.79 to +2.84), with 3,231 better results and 2,959 worse. Every game in both arms settled.

Champion's interval against two Deep opponents includes one third. Elite's 55.40% compares with 54.83% for Specialist on its own matched test set, a paired change of +0.57 points with an interval of −1.16 to +2.29. The stronger settings cost more computation. Neither result alone justifies a claim that each new preset beats the previous one.

### Reproduce and check the rules

```sh
scripts/test-native
PYTHONPATH=. .venv/bin/python tests/verify_native_exact.py --out .build/exact-verification.json
scripts/evaluate-native
scripts/evaluate-native --speed
# Needs memory for ten million live positions and the summaries
scripts/evaluate-native --stress
# Requires the original pass-4 training bundle
scripts/evaluate-native --reference
scripts/evaluate-native --calibrate
# Optional differential test with the original Roc compiler
scripts/roc build --opt=speed --output=.build/derby src/Main.roc
PYTHONPATH=. .venv/bin/python tests/verify_native_transcripts.py --games 1200
```

Evaluation writes to `.build/results/` by default. Override `OUT`, `GAMES` (a multiple of three) and `WORKERS` to change the destination, tournament size or worker count. Each strength file includes a SHA-256 digest of the 11 result columns encoded as little-endian 32-bit integers. The training manifest hashes the complete NumPy files. Tournament model fingerprints hash the raw little-endian float32 parameters.

- [9,000 archived Roc games](../benchmarks/native/verification.json) produced zero differences in win shares, wealth truncated to kroner to match the original output, pot and status. Original traces recorded share counts before late trades, so those counts are excluded from this check.
- [1,200 additional native games](../benchmarks/native/transcripts.json) were translated into the original physical menus and replayed in the Roc trainer. For 1,199 settled games, every race recap, final wealth in sixths, pot and utility agreed. One game reached an unresolved entry fee in both engines.
- During development an invalid two-runner registration could duplicate a horse. That inflated early scores. The registration logic was fixed, the affected models were discarded and retrained, and policy actions are checked against the legal menu in regression tests. All reported results use the corrected engine.
