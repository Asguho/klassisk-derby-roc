# Release verification

The release was built from Roc source on x86-64 Linux with the pinned nightly and basic-cli platform. Both the default native build used by the test driver and the optimized release build completed with zero errors and zero warnings. Python 3 provides the independent test oracles and the optional human-readable output renderer. The compiled application performs game transitions and strategy search in Roc.

From a source checkout, run `scripts/toolchain-install` and `./derby validate`. The current compiler reports 1,044 passing expectations through the main application entry point, including transitive library expectations. Running isolated evidence, experiment and proof modules exercises additional expectations. Counts from these separate invocations overlap.

| Independent or end-to-end check | Release result |
|---|---|
| Large integer mass arithmetic | 80 generated cases using seed 2903 |
| Late race differential | 44 positions, 1,067 physical permutations, 352 bounds, 1,507 CLI invocations |
| Betting equilibrium, best response and deviations | 48 generated kernels and 14,467 reference terminal profiles across five modes |
| Track memoization | 36 posterior fixtures, an ordered-bottom-queue witness, and independent integer verification of the starting-lineup certificate |
| Full financial search | 20 small positions produced matching point values under all five search methods |
| Terminal investment search | 32 payoff distributions checked against independent optima |
| User-facing examples | Initial deals, all ten entry fees, liquidation, jockey alternatives, stake effects and seed replay exercised through the CLI |

The 512-game holdout, strict-odds sensitivity and 256-game unilateral-deviation experiments were repeated using the optimized release binary. The archived JSONL rows include measured execution times, the exact seeds, unresolved outcomes and the raw utilities. They evaluate specified opponent policies. [Results and interpretation](STRATEGY.md)

The optimized release and replay tests also check public registration, including explicit entry overrides and a guaranteed winner under either cancellation-income convention. Additional release checks compare two reachable complete financial continuations between a bounded solver and an arbitrary-precision exhaustive game tree, verify a primary-optimal horse order despite unknown payouts, and show that an unprinted payout changes the optimal value at the same public state. A post-registration full-race economic certificate received a separately implemented audit of credit, waits, repeated-card termination and wealth extrema. The duel, three-bettor mixed equilibrium, whole-game cyclic permutation and late-entry experiments include their own reference checks. The 60-lineup and 20-duel race counts are saved with their denominators and work measurements. A separate three-horse implementation reproduced all winner masses in the first complete ordered trio. An independent two-horse implementation checked all 4,101 joint-outcome cells in the duels. The original 1,003-test release was retained separately. [Reached outcomes](REACHED_RACE.md) · [Bound audit](BOUND_AUDIT.md) · [Complete-race audit](ENVELOPE_AUDIT.md) · [Symmetry](SEAT_SYMMETRY.md)

The archive can be regenerated with the following commands after installing the pinned dependencies.

```sh
mkdir -p .build
scripts/roc build --opt=speed --output=.build/derby-release src/Main.roc
scripts/package /tmp/klassisk-derby-roc.tar.gz
```

The package includes the standalone executable, source, lock file, attribution notices, test inputs, generated benchmarks and research records. An extracted copy was tested with no local Roc installation, using the wrapper and packaged fixtures for the jockey decision, financial suffix, tenth-race registration and a complete ten-race replay.

## Trainer and move tables (r6)

The release passed 1,081 checks in the main Roc test graph and all suites in `scripts/test`. The independent action-table verifier checked 1,561 betting allocations, 409 distinct listed management plans in one position, a 193-answer exact replay, and a 67-decision game to terminal scoring. The browser exercises were tested in desktop and phone-sized Chromium for outcome grading, exact and estimated JSON import and CSV export. The workbook was read back and all 669 rows matched the source Roc tables in move ID, label and win probability. [Trainer](ACTION_TABLES.md) · [Conditional search](DECISION_CERTIFICATES.md) · [Statistical method](DECISION_TABLE_STATISTICS.md)

## Browser trainer (r7)

In the previous release, checking an imported 409-action management decision rendered 409 result rows. On a 375-pixel viewport the next-exercise button appeared 38,089 pixels below the top of the comparison, and the opening result required horizontal scrolling. A refresh returned the player to the first exercise.

The updated trainer places the next-exercise control above large tables, shows up to 12 results at once, and uses labelled values for each move at narrow widths. The browser tests cover all six built-in exercises, importing the full management table, filtering, sorting, pagination, numeric CSV export, restoring a checked exercise and preserving the history count. Independent fractions reproduce all nine betting allocations and all four final management choices in the two new exercises.

To repeat the tests with Python Playwright and Chromium installed, run `scripts/check-practice practice/index.html bin/derby-linux-x64` from the unpacked release. Layout checks use Chromium viewports from 320 to 1280 pixels wide. The managed Chromium installation blocks local file navigation, so the test harness serves the released HTML at an isolated local origin and checks for external requests.

## Full ten-race browser game

The browser worker instantiates the Roc WebAssembly engine on a saved public transcript. A native differential run compared 729 decisions from five complete games and an additional game through the production web controller. The latter included 43 human choices and 80 computer choices. All six reached the same terminal wealth, utility and Toto balances as the independent whole-game replay. Tests cover all 60 race results, including cancellations, a race with no finisher, and a winning horse bet paying zero. Separate controller tests check save/restore, undo, comparison, duplicate clicks and conflicting saves. [Controller verification](../tests/verify_game_web.mjs) · [Worker verification](../tests/verify_web_worker.mjs)
