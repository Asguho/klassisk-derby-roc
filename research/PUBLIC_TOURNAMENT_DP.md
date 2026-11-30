# Public multiplayer backward induction across the race schedule

The native solver accepts a public training transcript and values every legal action at its current decision. It follows management, registration, bets, insurance, jockey assignments, cards, order decisions, forced sales and subsequent scheduled races to three-player terminal settlement. It assumes the public sequential rules and economic conventions of the selected game profile. If the physical game uses concealed betting, these values apply to the public variant.

```sh
scripts/roc build --opt=speed --output=.build/tournament-bound src/TournamentBoundBench.roc
.build/tournament-bound data/decision-live-exact.game 48 100000
scripts/roc test src/TournamentBound.roc
python3 tests/verify_tournament_bound.py .build/tournament-bound
python3 benchmarks/tournament_bounds.py .build/tournament-bound benchmarks/tournament-bounds.json --deep
```

The numeric arguments are a maximum number of branching events on a path and a total search-node budget. Add `no-memo` to disable caching for differential tests. The optional `flat-market` mode enumerates a complete regular management turn at each public management node. Legal first and second choices are reconstructed in physical menu order after evaluating each distinct full successor world. Compiled final-cancellation subproblems have their own finite search charged to the same node budget. Deterministic movement and single-action transitions have a separate counter. A node's depth and budget count search work after replay.

## Proof of the enclosures

1. **Public history.** The simulator's seed resolves chance only during replay to the decision. The search erases its seed and overrides. Before the simulator can draw, it branches on every available card with its actual conditional count from the unknown part or exposed bottom queue. It preserves the resulting world, both deck posteriors, held cards and public race state. This permits the correlated stake, prize, Toto and insurance transfers of a single outcome to reach the same settlement.
2. **Terminal and unresolved branches.** Terminal primary values divide six integer utility points between eligible winners. Wealth is also stored in sixths of a krone. An unresolved branch gets primary bounds from zero to one for each seat and unknown wealth. An undefined transition, empty race deck or 10,000-event simulator guard gets the same treatment. Utility bounds also permit an all-bankrupt ending to award zero to all three seats. The official treatment of that ending remains unresolved.
3. **Chance.** Use the integer grid 13,974,537,376,800, divisible by six. At each draw, sum child endpoints times branch multiplicities, divide by their total and round lower bounds down and upper bounds up. At most 30 outcomes contribute. Terminal wealth originates from signed 64-bit sixths. Even a 30-fold sum of extreme such endpoints after scaling is within signed 128-bit arithmetic. No division can discard unvisited probability mass.
4. **Decisions.** Each acting seat prefers its own win probability, then its own expected wealth, then the earliest physical menu index. A candidate can be removed for strict primary separation, or when the primary intervals touch and its rival's lower wealth exceeds its upper wealth. Equality at both boundaries also suffices for the earlier action. Unknown wealth cannot decide a tie. Taking the union over remaining actions encloses all seats. The actor's lower primary bound is at least the largest action lower bound. Total win credit is at most one, so each seat's upper bound is at most one minus both rivals' lower bounds. This last step can certify all three primary values when a single player guarantees a win and the wealth tie-break remains unresolved.
5. **Linear elimination.** The greatest lower primary endpoint, then the greatest known lower wealth among equal primary endpoints, then earliest index provides a single witness. Its comparisons dominate every pairwise elimination comparison. An unknown-wealth lower endpoint is ranked last for this particular witness selection. With a strict primary win its wealth is irrelevant. Tests exhaustively compare this procedure with the quadratic test on ordered triples selected from eight overlapping and point-valued intervals, across all three seats.
6. **Memoization.** The secure equality test compares the complete public state, including deck order, financial state and movement counter, before accepting a hit. The hash indexes at most 8,192 slots. Different states that hash to the same slot can evict each other, but their answers cannot be exchanged. The final-cancellation cache has another 2,048 slots. Only a proven forced cancellation can populate this cache. When no card is held and the race has not started, the final cancellation never inspects the remaining red deck. Its order is erased from this comparison. Every other field remains in the equality check. Both caches store only point-valued win and wealth vectors. Those points remain valid under another branch/depth allowance. Only internal subproblems use the caches. At a race boundary with one active player, a valid withdrawal-and-settlement continuation proves a primary win for that seat because it controls all remaining decisions. Search still values the other continuations for the secondary wealth objective.

## Reached game decisions

The source transcript is seed 24, opening pot zero, printed strip, strict board odds. For each row, replay only the specified count of its `answer` lines. Later answers recorded in the fixture are never consumed. The benchmark records the node budget, time, all action bounds, cuts and both opponents' win bounds for each prefix. [Recorded results](../benchmarks/tournament-bounds.json)

| Answers replayed | Decision | Result |
|---:|---|---|
| 165 | Race 9, movement order in round 11 | Search crosses into race 10 on alternative branches. A 10,000-node run leaves the primary interval wide. |
| 169 | Race 10, seat 2's first management action | Seat 2 can guarantee a win by finishing management. Multiple purchases also retain this guarantee when followed by rational registration. Full expected-wealth ranking remains open. |
| 172 | Race 10, seat 2 selects entrants | Entering zero horses gives seat 2 a certain terminal win. Each of the five single-horse choices also preserves a certain win in this position because nobody else has registered a horse. |
| 190 | Race 10, optional sale | Both actions have the same exact primary utility and expected wealth at this node. Physical menu ordering selects pass. |
| 191 | Race 10, movement order in round 11 | Both ordering choices give seat 2 exactly 246173/247520; deterministic tie-breaking chooses Caruso first. |
| 192 | Race 10, movement order in round 12 | Tristan first gives seat 2 exactly 246173/247520. Caruso first gives 183887/185640. |
| 193 | Race 10, movement order in round 13 | Tristan first gives seat 2 exactly 14111/14560. Caruso first gives 4291/18720. This matches the existing independent financial-action solver. |

At prefix 169 these are guarantees conditional on subsequent rational decisions. They do not rank the available horses globally. At prefix 172 each two-horse entry starts a played final. Exploring one registration or a race in isolation would miss the guarantee offered by the other branches at the earlier management decision. The exact late-race values depend on the already observed deck history. No full opening-game action is certified by this experiment.

## Work saved by memoization

At the reached optional sale with 190 answers, full-state memoization reduces visits from 459,559 to 109,953. Both runs agree on every action's complete utility and expected-wealth vector. CPU time was 4.78 and 1.47 seconds in this run. The corresponding cumulative maximum resident sizes recorded by the benchmark were approximately 24 and 33 MiB. At 189 answers a one-million-node search still leaves the movement-order choice open.

## Limits and next experiment

The active-turn budget is split across the remaining legal public actions; chance branches are traversed in deck order. A budget spent proving that a losing player has many equivalent choices can leave subsequent chance branches completely unexplored. Search effort and primary interval width are separately recorded. The next useful comparison is to allocate work by probability mass and unresolved lexicographic comparisons at the parent, retaining valid bounds for every other public action. Earlier red-card queue equivalences and any identification of distinct horse or company holdings still need separate proofs before they can be used in the full tournament.
