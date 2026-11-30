# Reachable opening configurations and forced credit

Condition on all three players entering their assigned two-year-olds in race one. The initial deal has 5 × 4 × 3 ordered horse assignments and three possible starting seats. Each stable has 2,000 kr. cash and 2,000 kr. debt, and pays its 200 kr. entry fee. Three distinct colors participate. Before any horse moves, each of the four markers can be unused or assigned to one of those colors. All 256 allocations fit the remaining 1,800 kr. A stable can also buy insurance for 500 kr., leaving 1,300 kr. for 112 affordable allocations. Buying insurance and placing stakes affect only that stable's ability to fund its other opening expenditures.

The Roc enumerator counted the local legal allocations using `Betting.legal`. It independently reduced them to tuples of remaining cash, insurance status, and stake total on each color and compared the number of unique tuples. All 368 were distinct. Each denomination exceeds the sum of the smaller ones, so the stake on each color uniquely identifies its marker subset. Multiplying independent seat dimensions avoids materializing the joint population.

| Configuration immediately before movement | Number |
|---|---:|
| Ordered initial assignments and starting seats | 180 |
| Per seat, no insurance | 256 |
| Per seat, insured | 112 |
| Joint states with all seats uninsured, all deals | 3,019,898,880 |
| Joint states allowing optional insurance, all deals | **8,970,485,760** |
| Projection retaining just deal, cash and insurance | 3,951,360 |

These are labelled, reachable configurations within the adopted entry and optional insurance profile. Omitting other possible initial declarations gives a lower bound on raw states across the profile. The cash-and-insurance projection loses information about which color will pay, so it is unsuitable as a full-game cache key. Factoring the representation or certifying action comparisons can reduce the search work needed from this population.

The coarser projection suffices to share the physical and immediate charge transition at the first red draw for each dealt lineup. All markers have already been paid for. `RaceFinance.apply_card` sees cash, coverage, ownership, lineup and deck. The destination colors of personal markers enter `FinancialRaceEnd` at settlement. The 3,951,360 keys are thus a lossless representation of these first-event transition inputs, a factor of about 2,270 fewer than the complete labelled positions. The solver must retain the destinations separately. Later public decisions can respond to them, and settlement values need them. Reusing a transition computation is valid even where merging policies or continuation values would be unsound.

## The first random event is always economic

Figaro, Tristan and Isolde move four fields on their first printed turn and encounter red. Caruso moves one and Rigoletto moves three. Both land on ordinary fields. Since three distinct runners are selected from a set with only two ordinary starters, **every one of the 180 openings draws a chance card in round one before any galop card**. Running the actual deterministic race transitions from each deal gives 108 first-slot draws, 54 second-slot draws and 18 third-slot draws. Thus the respective probabilities are 3/5, 3/10 and 1/10, with 1.5 ordinary printed movements through the first random event on average.

Chance cards 1, 9 and 19 each charge every stable 2,000 kr. under the opening holdings. They are respectively track repairs, insurance fees and stable fees. Card 28 charges 3,000 kr. for training per owned horse. The companies are still in the bank, each player owns exactly one horse and no player has 2,000 kr. after entering. Consequently **at least 4/30 of openings force all three stables to borrow at the first draw** regardless of their chosen affordable stakes or insurance. Conditional on cards 1, 9 or 19, every stable borrows the next 2,000-kr. step, reaching 4,000 kr. principal. Exhaustive application of all thirty cards at homogeneous remaining cash 1,800 and 0 found exactly these four cards causing immediate simultaneous borrowing before any optional decisions.

On card 28, keeping at least 1,000 kr. in cash permits a stable to cover the charge with that same step. At 900 kr., the 2,100 kr. shortfall takes principal from 2,000 directly to 8,000 because 4,000 principal is insufficient. There are 64 uninsured allocations and 16 insured allocations retaining at least 1,000 kr. The remaining 288 insured-or-uninsured alternatives require the higher debt when this card arrives first. The frequency with which players choose these alternatives depends on their strategies. The posted stakes can change the later financing even before a horse has travelled five fields. If debt is unchanged before post-race interest, the two principals owe 400 or 1,000 kr. respectively under the physical loan chart.

```sh
scripts/roc test src/OpeningGrowth.roc
scripts/roc run src/FinanceStudy.roc opening
```

The saved output is in `benchmarks/opening-state-counts.json`. This result is conditional on the physical fee, premium, first-round card profile and loan table documented in `RULES.md`.
