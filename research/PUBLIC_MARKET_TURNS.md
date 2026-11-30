# Exact reuse of management continuations

During one regular management turn the same player can make two consecutive public decisions. If two legal sequences induce the identical full successor state, every subsequent chance distribution, menu, and terminal payoff agrees under the engine's Markov tie convention. This holds for a loan followed by a purchase and a purchase followed by a loan only when both sequences are independently legal and produce the same state. A player short of cash can have only one legal order.

The native enumerator uses the public gameplay menu, applies each actual first action, obtains its own second-action menu and applies each legal second action. Stopping after one action and passing immediately stay available. Every endpoint must equal the original state with only the world and the management cursor changed. The check covers deck, held cards, runner order, log, phase, outstanding effects and frame fields. Endpoints are bucketed by the actor's cash and debt. Within a bucket the entire economic world, including all three stables, horse ownership and status, bank ledger, companies, physical shares, jockeys and prices, must compare equal. Exact equality handles hash collisions. Even two individually interchangeable physical certificates are kept distinct when the world records different owners for their specific slots. [Roc enumeration](../src/PublicMarketPlans.roc)

The optional solver visits each distinct endpoint once and restores every original action label. It evaluates the actor's second choices in physical menu order, then the first choices in their original order. This preserves both the wealth tiebreaker and the earliest-index convention among equal choices. Its cutoff uses a conservative continuation depth for endpoints shared by one- and two-ply paths. An unresolved endpoint retains a certified interval. The difference from passing is reported as an outward interval per first action. The denominator applies to both win probabilities and expected wealth. The value −1 for the first or second action indicates that its index is unresolved or that the turn ends with no further choice. [Implementation](../src/PublicMarketSolve.roc)

The 43 management decisions along the played seed-24 history generated 4,932 legal paths and 2,865 distinct resulting worlds within their respective decisions. Reusing the world removes 41.91% of successor evaluations in this sample. At the reached race-ten seat-2 management turn, 566 legal paths end at 283 different worlds, with 36 different paths leading to the most common world. These counts measure structural duplication. They do not imply that the whole-game search runs 41.91% faster. [Per-position census](../benchmarks/public-market-census.json)

Reproduce the reduced solver on a saved public management position with the pinned Roc compiler.

```sh
scripts/roc build --output=.build/public-market-advice src/PublicMarketBench.roc
.build/public-market-advice data/public-cancel-natural12.training 100 1000000
python benchmarks/public_market_turns.py
```

The reached seed-12 final starts with three managers still to act. For every one of 22 first actions, the reduced solver reproduced the full public solver's exact vector of probabilities and expected estates. It required 28,781 visits against 61,524 in the public-menu search, at the same one-million-node cap. The 155 legal management paths led to 95 physically different worlds. A second test constructs a different final from nine legal withdrawals and compares every action's estates, winning probabilities and root tie selection. [Seed-12 inputs and ordinary solver's action values](../benchmarks/public-market-natural12-actions.json) · [Independent reached-final regression](../benchmarks/public-market-turns.json)
