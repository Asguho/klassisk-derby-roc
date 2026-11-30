# How many histories can a fresh galop deck forget?

Given a uniform shuffle of twenty physical cards, how costly is counting occurrences of cards 12–14 in the first *k* draws? The observable in this experiment is exactly two of those three cards. It concerns a prescribed number of draws before another shuffle. In-play conditions may stop a race before *k* draws, so conditioning on a race actually reaching its *k*-th draw can change this probability. H3 concerns a complete race; this subproblem isolates the cost of maintaining the unseen portion of a single deck.

## Experiment

The baseline walks identity-labelled histories without caching. The second representation gives one digit to cards 1–5, another to 12–14, and separate digits to each of the twelve remaining cards. The third keeps two counts, marked and unmarked, sufficient for this observable. We tested tree traversal and memoization for all three. The success criteria were identical path weights and agreement with independent counts of evaluated states. A tree run whose exact size exceeded 40 million evaluations was skipped. All memoized horizons from the test grid ran through completion.

Each Roc state key encodes the remaining counts in mixed radix. A digit whose starting count is *c* has radix *c* + 1. Uniqueness of mixed-radix expansion makes this mapping injective. The memo table uses the complete integer as its key. Roc's dictionary compares keys for equality. Caches are local to a horizon, and the number of removed cards determines the remaining depth. A transition for a kind with *c* remaining physical copies carries weight *c*. Terminal leaves count one successful identity order or zero. Multiplication by *c* on every edge recovers exactly the mass of labelled permutations. No total or intermediate count exceeds 20!, which fits in U64.

The two-count projection preserves this payoff because all unmarked identities are indistinguishable to the terminal event, and the chance of drawing a marked card given previous draws depends only on the two counts. A winner, an elimination or a runner-up position can depend on which unmarked card was drawn and when it was drawn. A returned-card queue can also distinguish two histories with identical remaining counts once it reaches the top. For instance, returning cards 6 then 7 versus 7 then 6 gives different first draws from that queue. This experiment certifies a counting reduction for the fresh unknown section.

## Results

The independent exact probability is C(3,2) × C(17,k−2) / C(20,k), interpreting an impossible choice as zero. The verification harness checked that value, the total mass (20)ₖ, and all evaluated state counts at every sampled horizon. At k = 6 all six implementations returned 5,140,800 / 27,907,200. At k = 8 the answer was 1,497,000,960 / 5,079,110,400.

| Depth and representation | Evaluated nodes | Cache hits | Outgoing edges traversed | Wall s | Sampled peak KiB |
|---|---:|---:|---:|---:|---:|
| 6, physical tree | 29,891,201 | 0 | 29,891,200 | 0.725 | 4,944 |
| 6, physical memo | 60,460 | 272,821 | 333,280 | 0.045 | 17,224 |
| 6, effect tree | 3,067,969 | 0 | 3,067,968 | 0.108 | 4,944 |
| 6, effect memo | 9,631 | 37,130 | 46,760 | 0.010 | 11,128 |
| 6, two-count memo | 22 | 12 | 33 | 0.003 | — |
| 20, physical memo | 1,048,576 | 9,437,185 | 10,485,760 | 1.292 | 84,868 |
| 20, effect memo | 98,304 | 647,169 | 745,472 | 0.072 | 19,276 |
| 20, two-count memo | 72 | 51 | 122 | 0.002 | — |

At full depth, the effect pool has 6 × 4 × 2¹² = 98,304 possible remaining count vectors. The two-count model has 18 × 4 = 72. The physical identities have 2²⁰ possible remaining subsets. All are reached by the respective searches. Terminal evaluation at depth 20 is trivial for this particular observable. Traversing the full graph here measures memory and full-cache throughput. Peak memory sampled every 2 ms can miss short processes; table entries for very short runs are omitted. The measurements are one run per configuration and include process startup. Machine and compiler details are in `TOOLCHAIN.md`.

Reproduce with `python3 benchmarks/deck_graph.py > /tmp/deck-graph.csv`. The complete output, including CPU time, is in `benchmarks/deck-graph-linux-x64.csv`. The Python verifier derives node counts independently by counting bounded compositions (memo) or interleavings of identical cards (tree). Both the enumerator and the dynamic program run in Roc.

The next informative comparison is to include the ordered queue only when there is a positive-probability continuation past the unknown section before a shuffle or absorbing state. Such reachability needs a proof or a per-state bound from the race transitions. Counts for the unseen cards alone do not give it.
