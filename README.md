# Klassisk Derby

## Play, train and evaluate with Zig and Python

The Zig engine runs the three-player, ten-race game in memory. The Python package includes trained players, a move advisor, a browser game, a tournament runner and the NumPy training code. The default installation works without Roc or the original backward-induction (BI) model.

On an Apple M4 Pro, the engine kept [ten million games live](benchmarks/native/stress-ten-million.json) in a single batch using 320 bytes per position. A [paired decision test](benchmarks/native/ten-million-pairs.json) held twenty million continuations of a saved final race and checked every outcome against direct play. Ten workers ran [530,138 checklist games/s](benchmarks/native/speed-checklist.json) or [48,338 Sprint games/s](benchmarks/native/speed-sprint.json) in separate one-million-game runs. Search players spend more time on each move.

Against **two original pass-4 BI players**, [Ultra scored 59.98%](benchmarks/native/ultra-bi-bi.json) over 15,000 games. Its two rivals each scored about 20%. Three equal players average 33.33%. Ultra gained 1.82 percentage points over Grand-v2 on the same deals. [Counter-v2 scored 56.52%](benchmarks/native/counter-v2-bi-bi.json) in its own 6,000-game test and can play without the original model. Against **two simpler checklist players**, [Sweep won 5,771 of 6,000 games (96.18%)](benchmarks/native/sweep-checklist-checklist.json). Ties split the point.

Run these commands from the repository root on macOS or Linux. The launcher compiles Zig on first use.

```sh
uv venv
uv pip install -r native/requirements.txt
./derby serve
```

Open the printed local address to play seat 0. The distributed browser defaults to Champion-v2. Choose the next opponents in the header. At a sampled decision, use the full-game comparison to check the four leading moves on 2,048 fresh draws each. **Check all choices** tests the whole menu and reports a 95% upper bound on the possible loss under the displayed policies. A large bound means the simulations could not separate the options. Save the game or download a position from the review panel, then resume with `./derby serve --resume saved.game`. For a terminal-only tour, try these commands.

```sh
./derby play --seed 42 --seats champion sprint sprint
./derby advise --seed 42 --forecast --top 3
./derby advise --position data/bi-advice.txt --samples 512 --top 4 --confirm 4096
./derby advise --position data/bi-advice.txt --certify 2500000 --tolerance 0.01 --top 6
./derby advise --position data/decision-live-exact.game --exact 10000
./derby benchmark --seats search sprint sprint --games 3000
./derby ml calibrate --seats stride stride stride --games 6000
./derby ml attribute --seats pace sprint sprint --baseline sprint --games 600
./derby benchmark --speed checklist --games 1000000 --workers 10
./derby ml test
```

Run `./derby bots` to see the installed players, or `./derby bots --all` to see which files other players need. For fast play try `rally-v4` or `express-v2`. Both learn how to bet and which stablemate should move first. Express-v2 also learns management and registration. For quick search try `focus-v3`. It [gained 2.55 percentage points](benchmarks/native/focus-v3-focus-v2-focus-v2.json) against two Focus-v2 players on 36,000 matched deals. Use `champion-v2` for deeper general play or `sweep` against two Checklist players. To run BI or search its actual responses with `grand-v2` or `ultra`, supply the original [pass-4 bundle](research/BACKWARD_INDUCTION.md). It is excluded from Git.

To train a new set of bots, run `./derby ml train .build/trained`. Add `--self-play` for symmetric race models and Rally-v4, `--checklist` for Checklist training or `--reference` for BI. Use `--all` for the whole distribution and `--resume` to skip completed stages of an unchanged run. To test successive generations on independent paired deals, run `./derby ml league --out .build/league --rounds 3`. For successive generations of the fast policy, use `./derby ml league --bot rally-v4 --rounds 3 --matches 120000 --out .build/sprint-league`. Training and promotion use separate output directories and preserve the distributed players.

To compare challengers, use the same deals and seat rotations for both players. This example tests one new player against two copies of its predecessor, then switches the new player back to its predecessor for the control games. Rerunning the command reuses completed batches.

```sh
./derby benchmark --seats rally-v4 rally-v3 rally-v3 --compare rally-v3 \
  --games 60000 --first 19000000000 --batch 1500 --checkpoint .build/blocks
```

For larger runs, [split a tournament across workers and merge the results](research/NATIVE.md#resuming-or-splitting-a-long-tournament). For fast, low-memory streaming, omit `--checkpoint`. Each saved batch uses disk space proportional to its game count.

The last advisor example replays a saved final race. Moving Tristan first gives the acting player an exact win share of 14111/14560. Moving Caruso first gives 4291/18720. In larger positions the advisor estimates the win share of every legal alternative, then optionally tests the finalists on fresh full games. With `--certify`, it compares the entire menu and reports a 95% upper bound on the win share the suggested move could cost under the chosen continuation.

[Engine, training and experiments](research/NATIVE.md) · [Measured tournaments and checks](benchmarks/native/) · [Rebuild the original BI opponent](research/BACKWARD_INDUCTION.md)

## Original Roc game and exact solvers

This project implements three-player racing, ownership, debt, betting and settlement across the ten-race programme and searches for strategies that maximize the probability of finishing richest. It can play a complete ten-race trajectory under named rules profiles, solve specific endgames exactly, and return bounds when the search encounters an unresolved rule, decision or computation. **The equilibrium from the 2023 Danish opening deal remains open.**

All 60 ordered opening race lineups now have exact winner distributions under the solvent, one-runner-per-stable track profile. The financial game includes additional public decisions and red-card consequences. [Lineup census and move-order analysis](research/OPENING_LINEUPS.md)

Start with the [coverage and findings](research/STATUS.md), the [rule provenance register](research/RULES.md) and the [strategic results](research/STRATEGY.md). The [release verification](research/VERIFICATION.md) records the independent checks. When using a number from this project, retain the position, information structure, opponents, rules profile and uncertainty attached to it.

Bankrupt stables leave after exhausting credit and permitted sales. The failed bill remains unpaid while surviving stables play on. The fixed 256-game cohort now finishes every game. Three previously blocked replays involved loan interest, and one involved a mid-race stable fee. [Rules and conventions](research/BANKRUPTCY.md) · [Paired results](benchmarks/bankruptcy-cohort.json)

For decisions at the table, use the [short strategy guide](research/SIMPLE_PLAY.md) and [how its 90% target is tested](research/RULE_VALUE.md).

## Play against the BI model and review your decisions

Build and start the local web server, then open the printed address:

```sh
scripts/roc build --opt=speed --output=.build/derby-web src/Server.roc
.build/derby-web 8080        # optional second argument: another model bundle
```

You play seat 0 against two computer stables. They manage with the backward-induction model and follow the checklist everywhere else, which is the setting the model was trained in. At every decision the page ranks each option by your estimated chance of winning the game.
- **Management:** read straight from the model.
- **Everything else** (entries, star jockey, bets, insurance, card choices): each option is replayed over the same simulated rest-of-race, then scored by the model at the next race.

The review panel lists every decision you took and how many percentage points of win chance it cost against the best option. The model file `benchmarks/backward/pass4/bundle.txt` is not in git; [backward induction](research/BACKWARD_INDUCTION.md) explains how to rebuild it.

## Solve a public position

Run `./derby solve-public data/decision-live-exact.game 100 12000` for a three-seat backward-induction search from the transcript. Each returned action has three lower and upper win-probability numerators with a common denominator. A point value for the actor may establish the value of a move while another move ties it. The solver also distinguishes an exact expected wealth from unresolved wealth. The game seed reconstructs the position and the solver then expands the public deck probabilities through subsequent races. [Search and tie rules](research/PUBLIC_TOURNAMENT_DP.md) · [Overnight research log](research/OVERNIGHT.md)

For a management and buying table, run `./derby solve-market data/public-cancel-natural12.training 100 1000000`. The output gives a win interval for each legal first action, its change from passing, its selected second action when certifiable, and expected-wealth bounds. In this example all 22 first actions preserve the same certain win under optimal follow-up. Selling Tristan and buying a Toto share wins the wealth tiebreaker. [Management solver and differential](research/PUBLIC_MARKET_TURNS.md)

## Play ten races in a browser

The full game is in `game-web/`. Serve the directory over HTTP or open the private hosted Site. Select **Start new game** to manage seat 0 against two computer stables. The browser executes the same Roc engine as the native trainer, saves each move on the device, and settles the tournament after race ten. The game log records decisions, winners, gross betting odds and changes to the Toto balance. **Compare moves** evaluates legal choices without advancing the deal. Estimates use the three specified continuation policies. [Local play](game-web/README.txt) · [WebAssembly build](ports/browser/README.md)

## Play with a move table

Open `practice/index.html` in the release to practice decisions about entry, movement, betting and stable management. Pick a move before revealing the probabilities, the change versus the reference move, and the expected final wealth. The examples include a star jockey for whom accepting a fall wins the tournament.

To play all ten races on Linux x86-64, run the commands below from the extracted directory. The first creates or resumes a game with two automatic opponents. Enter `table` at a decision to compare every legal move, `hint` to see the engine's recommendation, or `best` to play it. In positions with overlapping sampling intervals, the highest sample average can change on another run.

```sh
./derby train my-stable.game
./derby --human actions data/played-final.game
./derby --csv actions data/played-final.game > moves.csv
```

For pass-and-play use `./derby train my-stable.game --seat all`. For an exact practice position in the full trainer, copy `data/decision-live-exact.game` to your own save and open it with `--seat 2`. [Trainer guide and table definitions](research/ACTION_TABLES.md)

## Run

On x86-64 Linux, extract the release archive, enter the `klassisk-derby` directory, and run `./derby --human advise data/jockey.final` directly. The included native CLI runs offline. To regenerate it or run the developer tests from a source checkout, install the verified compiler and platform once. Python 3, curl, GNU tar, zstd and bash are used by the installation and verification scripts.

```sh
scripts/toolchain-install
scripts/toolchain-smoke
./derby validate
./derby --human advise data/jockey.final
./derby --human advise data/tip.financial
./derby play data/three-stables.game
```

The pinned compiler is Roc 0.1.0 at commit `ee835686f9eae076bee7422c26e7cf8deb20aa0e`. Archive hashes and platform pins are in [toolchain/lock.json](toolchain/lock.json). For large experiments use an optimized binary.

```sh
mkdir -p .build
scripts/roc build --opt=speed --output=.build/derby src/Main.roc
.build/derby financial data/start.financial
.build/derby certify data/start.financial
scripts/solver-benchmark --binary .build/derby --verify
```

Three replay-derived examples use public information from actual tenth races in the implemented tournament. To inspect a guaranteed win by declining to enter Tristan, use `./derby --human advise data/entry-registration.game`. The exact decision to move Tristan before Caruso in a different race can be reproduced with `./derby --human advise data/played-final.game`. The comparable commands for `data/played-exact.game` and `data/played-ninths.game` return exact distributions from two other histories. [Explanation and benchmarks](research/REACHED_RACE.md)

The default output is JSON. The shell launcher's `--human` flag renders recommendations and probabilities in the terminal. A zero-width certified interval is exact for the supplied model. A fixed-policy sampling interval and a deterministic optimality interval have different interpretations.

| Command | Input and result |
|---|---|
| `play FILE`, `simulate FILE`, `replay FILE` | A game profile specifies a seed, opening pot, unmarked-odds convention and policies. Its trace records the deal, actions, cards and settlements. A strict run can finish at a named rule frontier. See [gameplay and overrides](research/GAMEPLAY.md). |
| `simulate FILE`, `replay FILE` with a matchup file | Sample a specified horse order, or replay one conditional track trajectory. The output includes the joint outcome. See [matchups](research/MATCHUPS.md). |
| `solve FILE`, `advise FILE` | Dispatch an economic continuation, forced-cancellation management state or terminal betting kernel to its solver. An opening game file returns the unresolved equilibrium status. |
| `bound FILE` | Integer permutation counts for a partial race. Every unresolved draw or decision keeps its probability mass. |
| `finale FILE` | Blue-card final-race continuation with full terminal payments and rational jockey decisions. An unresolved red draw contributes an interval. |
| `financial FILE` | Joint red and blue draws, economic and jockey choices, emergency finance, actual race prizes, personal betting, Toto payments, and final wealth. Uses interval backward induction and memoization. |
| `entry-advice FILE` | Check a public race-ten declaration for a guaranteed game win. `protect-lead` can execute that registration policy during a full game. [Example and proof](research/ENTRY_POLICY.md) |
| `duel-bets FILE` | Solve three public betting decisions against exact two-runner track kernels and specified conditional nonbet wealth. [Assumptions and results](research/DUEL_BETTING.md) |
| `played-final FILE` | Replay to a specified step inside a played final race. Search all legal future choices with fresh conditional probabilities. The optional `verify` flag also runs an arbitrary-precision exhaustive search. |
| `duel FILE` | Solve a two-runner racing projection. Optional joint outcomes give order, finish round, odds, removals and runner-up position. [Duel results](research/DUEL.md) |
| `played-boundary POT DEPTH WIDTH` | Bound a conditional played two-race continuation with fixed policies using a bounded number of retained economic states. |
| `track-factor FILE` | Enumerate joint movement and deck-count states by reusing a graph of race transitions. |
| `economic-bound DEPTH WIDTH FILE` | Certify economic winning and losing mass in a supported full-deck three-runner final using counted subsets of both decks. [Scope and benchmarks](research/ECONOMIC_BOUNDS.md) |
| `envelope CASH0 CASH1 CASH2 POT CAP` | Check a conservative wealth certificate for the prescribed three-stable holdings and Figaro–Rigoletto final. [Holdings, credit and assumptions](research/FULL_RACE_ENVELOPE.md) |
| `certify FILE` | Search for disjoint, completely forced continuations and sum their exact probabilities to obtain policy-independent win bounds. The header node field is the candidate count and depth is the per-candidate work limit. |
| `prebet FILE` | Public betting immediately before a final race with fresh decks, one runner per seat, and insurance already fixed. Posts every candidate stake before searching the stochastic game. |
| `cancelled FILE` | Enumerate the remaining players’ management plans when cancellation of the final race is certified. |
| `sample-final FILE` | Estimate a financial continuation under three fixed decision policies. |
| `trials FILE` | First line gives trial count, remaining lines are a game profile. Reports utility intervals including unresolved samples, frontier causes and endogenous pre-liquidation pot totals. |
| `settle B0 B1 B2 POT S0 S1 S2` | Apply the historical final Toto distribution to three already-valued net estates. Returns whole-game tie utilities and wealth in sixths of a krone. |
| `programme`, `openings` | Print the ten-race schedule or the 180 equally weighted conditional deals and starter choices. |
| `validate`, `benchmark` | Run regression, differential and CLI checks, or the reproducible terminal-betting benchmark. |

## Enter a position

The examples in [data](data) are executable inputs. The suffix files begin with `round slot draw-depth node-budget grouped|physical [observed-galop-id]`. Rounds and slots are one-based. Two lines give the unseen physical galop IDs and then the known bottom queue, top first. Use `-` for an empty line of cards. These must partition 1–20. The following lines specify `horse name|field|last distance|star`, in movement order. This text interface accepts active runners without earlier held galop modifiers at the input boundary. An optional observed card conditions on the next legal draw. Internally the race engine also tracks waiting, steady speed, skips and held cards.

For a final financial state, put `---` on a line after three runners. Supply `toto POT COLORS...` and three `seat CASH DEBT SHARES INSURED PRIOR_WINS CHIP100 CHIP200 CHIP500 CHIP1000` lines in the same order. Cash already reflects entry fees, premiums and posted stakes. Chip destinations are lowercase English colors or `-`. Optional rows describe companies (jockey service, stable, insurer, trainer, private bank, horse agency), bonds (small, large), reserve horses (`reserve id owner wins`) and pending `tip seat color`. An owner is 0, 1, 2 or `-` for the bank. Unlisted assets reside at the bank. The profile credits star service via the public bank, uses a bank-paid lameness claim, accrues coupons and interest on abandonment and applies historical Toto liquidation. The full game runner exposes other named conventions. [Worked final decisions](research/STRATEGY.md)

A third section supplies the unknown and known-bottom physical Chance cards. Include every ID 1–30 exactly once across these rows and any outstanding tips. `sample-final` also reads `seed count event-budget policy0 policy1 policy2` in this section. Its policy names are `cash`, `shares` and `first`. For `prebet` a fourth section lists the seats still to commit, in public order. Each of these must have four unused markers. The analysis charges their cash immediately, so later half-cash, grant and liquidity effects see the actual chosen stake.

Terminal betting kernels are a separate input format. They require joint outcome probabilities and conditional wealths that remain valid under the proposed commitments. For example, a kernel precomputed before staking may become invalid when card 2 subsequently taxes cash. Use the financial solver when the choices change the kernel. See [solver modes, input format and certificate interpretation](research/BETTING.md).

## Repository

The Roc sources are split into two local packages and the applications that use them:
- **[engine](engine)** holds the rules, the game state and the step-by-step game (`TrainingPlay`: every decision a player can take, and `apply`). It also holds the built-in rule players such as the checklist, because the game code still calls them directly.
- **[bi](bi)** holds the backward-induction model at play time (`Advisor`: loading a bundle, win-chance values, plan ranking), with its features and race ratings.
- **[src](src)** holds the CLI (`Main.roc`), the web server (`Server.roc`, `PlaySession.roc`, page in [web](web)) and the research studies. An app names the packages in its header (`engine: "../engine/main.roc"`); modules use `import engine.Game`. A module that imports a package cannot be tested on its own, so `src/ModuleTests.roc` is the test root for modules no app reaches.

Market and ledger modules supply ownership and payments to the race simulator, sampling policies and solvers. Python scripts extract evidence, independently verify small games, time native Roc executables, and render JSON. Measurements, raw distributions and reproduction scripts are under [benchmarks](benchmarks). Research experiments record conditional states and failures alongside results. The independent simulator’s license and attributed, uncorrected card text are in [data](data).

For tournament play use the `finish-aware` policy in any seat to try certified late-race changes to `adaptive`. The reported 2,016 paired trials place limits on how often this small search changes outcomes. [Policy study](research/FINISH_POLICY.md)

For the best management plan from any position against two players who also play to win, see [backward induction](research/BACKWARD_INDUCTION.md): `derby bi data/bi-advice.txt` ranks every plan by your modelled win chance, and the fitted policy wins 85% against two checklist players and 70% against two `solver` players.

For what to spend the two management actions on in general, see the [management solver study](research/MANAGEMENT_SOLVER.md): its fitted rules, played as `policies solver ...`, beat the checklist rule by 11–29 percentage points across eight opponent fields, and `solve-management FILE` searches every plan for a concrete position. For advice from a management position in races 2–10, use `./derby --human advise data/management-advice.txt`. The input carries actual holdings, remaining managers, already-used action types, previous wins, illness state, pot and named rollout policies. The output lists alternative plans, sampling intervals and the number of unevaluated plans. `./derby reachable data/reachable.game` replays nine races and solves a reachable final-management position; `./derby two-race 10000 1000000` solves the separate late-race-nine experiment. `track-bound data/opening.track` searches the explicitly solvent, fixed-lineup race projection.

Use `invoice-order absolute` or `invoice-order drawer` in a tournament file to select the priority for global red-card invoices. The default absolute seat priority can change which stable first requires liquidation. [Counterexamples and reproduction](research/SEAT_SYMMETRY.md)
