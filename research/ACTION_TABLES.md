# Playing with an action table

The table answers a local question. Given what the players can observe at this turn, what chance does each legal move give the acting stable of finishing richest after race ten? A move that improves expected wealth can decrease the chance of winning. In one reached final race, moving Caruso first is worth about 371 kr. more on average, but moving Tristan first raises the chance of winning by 73.99 percentage points. [Exact position and proof](DECISION_CERTIFICATES.md)

## Play

Open `practice/index.html` from the release in a browser. Choose an exercise, inspect the public position, then pick a move to reveal its effect on the tournament. The early registration exercise uses paired simulations. Final-race, management and betting exercises show their model and exactness status. The browser can also import Roc action tables. Integer endpoints preserve exact comparisons in certified examples. Refreshing the tab restores your exercise and checked answer when browser storage is available. An imported table stays available on reload if it fits in that storage. Search larger move lists by horse, color or transaction. After revealing a decision you can sort the results and page through 12 moves at a time. Exporting the current table includes every legal move regardless of the current search. The CSV includes numeric probability bounds, change in percentage points and exact integer endpoints where available. Practice history has its own CSV export.

To play an entire game, use the native release on Linux x86-64 with Bash and Python 3.

```sh
./derby train my-game.training --seed 3 --analysis-seed 11813 --samples 16
./derby train my-game.training
```

The first command creates a game in which seat 0 begins with Isolde. The second resumes that saved game. Omit the seeds to start a different deal. Use a fresh filename to start over. The trainer plays the two other seats automatically. Use `--seat all` for three people sharing the screen. To play a specific seat, give its number from 0 to 2.

| At the prompt | Effect |
|---|---|
| A move number | Show its winning chance and difference from the reference, play it and save |
| `hint` | Show the analyzed recommendation and reference action |
| `table` | Show every legal action, including actions with equal results |
| `best` | Play the engine's recommended action when one is available |
| `play 4` | Play move 4 immediately without computing forecasts |
| `list`, `find blue` | List all move numbers or filter their labels |
| `state` | Inspect the public position, including the stables and known deck information |
| `undo` | Rewind the most recent human move and the automatic replies that followed it |
| `quit` | Leave the saved game at this decision |

Live management shows the next action, then offers a second action of a different type if one is legal. A separate management-state table compares complete ordered plans, including passing. Different purchases or sequences can lead to the same successor and still appear as separate rows. Betting labels show the destination of each marker used. Automatic forced moves and decisions with a single legal action advance to the next choice. A saved transcript stores numbered answers to successive decisions. Future moves and unknown deck order are excluded from the information used to evaluate the current menu.

## Export and read a table

```sh
./derby actions my-game.training > current-turn.json
./derby --csv actions my-game.training > current-turn.csv
./derby --human actions data/decision-live-exact.game
./derby --csv actions data/management-advice.txt > management.csv
```

Each row has a stable ID within that decision, a label, winning probability or bounds, and change in percentage points versus the explicitly identified reference action. The reference is usually passing when that is legal, or the first available move. Read the reference label printed with the table. An increase from 40% to 55% is +15 percentage points. The reference's own change is zero, even when its value is uncertain. A tied first place contributes the acting seat's share of the win. Expected final wealth breaks exact probability ties. Approximate comparisons can leave the tie unresolved.

- **Exact or certified.** The engine evaluates rational public replies in the supported final-race subgames. An exact table gives the conditional values for the supplied model. A certificate can prove a best move even if some continuations remain bounded. Raw rational numerators and denominators are available in exact JSON. Separate betting-kernel inputs select public sequential replies or a specified best-response model. [Proof and model scopes](DECISION_CERTIFICATES.md)
- **Estimated.** The live trainer replays the public history, then evaluates every alternative against the same set of fresh simulation seeds. All three stables follow the stated policies after the first action. Statistical intervals apply to those continuation policies. An empirical first place can coexist with uncertainty about the ordering. The default 16 samples per action keeps ordinary feedback interactive for smaller menus. Large betting menus can still take time. Increase the sample count when creating a game for a more precise comparison. [Statistics, unresolved trials and audit](DECISION_TABLE_STATISTICS.md)
- **Bounded or unresolved.** The table gives intervals when a solver exhausts its budget or cannot value some paths. Unresolved rollout outcomes retain their possible probability mass. In those cases the point field can be empty. Disjoint bounds can certify an ordering. Broad or overlapping bounds can leave the optimum unknown. If gameplay itself reaches an unresolved rule, the trainer reports that event.

The full equilibrium table across all opening deals remains open. Earlier live decisions use a fixed continuation policy for each player. The exact conditional subgames and the fixed-policy trainer answer different strategic questions. For rules assumptions, see the [source register](RULES.md) and [bankruptcy ruling](BANKRUPTCY.md).

## A complete opening decision

With seed 3, seat 0 starts with Isolde, 2,000 kr. in cash and 2,000 kr. in debt. One entry costs 200 kr. The reference is to enter no horses. Across 2,048 paired simulated futures per action with analysis seed 11813, the result was as follows.

| Race-one entry | Estimated tournament win probability | Change versus skipping | Simultaneous 95% interval for change |
|---|---:|---:|---:|
| Enter no horses | 22.02% | 0 pp | 0 pp |
| Enter Isolde | 23.46% | +1.44 pp | −6.36 to +9.25 pp |

All futures reached scoring under the three continuation policies `cash`, `shares`, and `horses`, by seat. Entering did better on 381 paired futures and worse on 352. The interval includes gains and losses, so this sample leaves the better move unresolved. The 95% statement covers the full action table at this one position. [Reproducible input](../data/opening-entry-analysis.training) · [Recorded values](../benchmarks/opening-entry-table.json)

The companion spreadsheet contains four sortable tables, with 669 rows in total. To rebuild it, run `python3 benchmarks/export_action_examples.py .build/derby-r6 /tmp/derby-tables` and `python3 benchmarks/action_workbook.py /tmp/derby-tables derby-move-tables.xlsx`. The workbook generator uses the optional Python package XlsxWriter.
