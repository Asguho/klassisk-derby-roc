# Opening three-runner track kernels

The lineup is fixed, ordered, one unstarred two-year-old per stable. Runners start on zero with the printed programmes and fresh shuffled decks. The output gives probabilities of the track winner under the documented base rules, conditional on financial solvency and no change of entrants. A player may place bets, own Toto shares or finish the game with more money despite their horse losing. This projection has no terminal game utilities.

## First full three-runner result

| Winner, in turn order | Exact permutation units | Probability |
|---|---:|---:|
| Figaro | 1,170,340,435,729,005,120 | 48.10470918% |
| Caruso | 739,933,961,926,622,400 | 30.41363604% |
| Tristan | 522,627,610,521,012,480 | 21.48165478% |
| Abandoned | 0 | 0% |

The common denominator is 20!, or 2,432,902,008,176,640,000. All Galop randomness was resolved. At depth 19 the live frontier was empty. A full fresh permutation can only eliminate two runners, since one card can cause lameness and one can disqualify. The earlier 30,000-race sample returned 47.72%, 30.71%, and 21.57% for this order. The exact Figaro result is inside that sample's 95% Wilson interval of 47.16–48.29%.

## Factoring the graph

The baseline kept a representative complete race state for each reachable combination of track position and unseen-card inventory. The same mechanical transition was repeated for many distinct inventories. TrackFactor interns each mechanical state and caches its row of 14 canonical Galop continuations, using the existing Race module for card effects, deterministic movements and waiting states. A second cache stores the legal card weights for each remaining inventory. A reachable layer now stores one 64-bit composite identifier and one integer mass per combination. Full-key equality resolves hash collisions. Movements always use the actual ordered horse programmes. The physical state contains each held effect, runner position, turn and programme slot, draw context and previous movement if observable at this draw.

Conditional on a specific next card, the mechanical outcome before the next Galop does not depend on the unseen multiset or the order of queued cards. To build a row the solver restores all physical cards except those held; an unavailable held card cannot be a legal edge in the current posterior. The actual inventory determines whether to use the row entry and with what conditional weight. All 20 physical cards are initially uniformly permuted. At a layer with n unseen cards, mass m and a card type with c copies, the edge contributes (m/n)c units to its successor. Mass is checked for divisibility by n. Once the unseen prefix ends, the general computation stops and counts the unresolved probability. This avoids implicitly treating a returned deck as freshly shuffled.

| Experiment on Figaro, Caruso, Tristan | Result | CPU seconds | Peak RSS |
|---|---|---:|---:|
| Four draws, factored | 24,822 arcs, 454 cached rows, same integer counts as uncut representative-state DP | 0.024 | 15,596 KiB |
| Limit of 6 million states per next layer | 94.33% of all permutation mass resolved | 9.63 | 362,396 KiB |
| Full unsplit computation | 215,222,493 arcs, 28,570 cached rows, 6,453,396 peak states | 29.38 | 416,312 KiB |
| Independent first-card strata | 14 independent solves, exact weighted recombination | 77.07 total | 270,020 KiB per worker maximum |
| Independently written C++ audit | All four outcome masses and residual match Roc exactly | 48.13 | 635,784 KiB |

The earlier 80,000-state-per-first-card stratified bound had certified Figaro as most likely using 124.36 CPU seconds and 87.27% resolved mass. The later exact values lie inside every certified interval. Factoring the mechanical rows made an exact unsplit result cheaper in CPU time than that earlier partial result.

The compiled verification program in tests/verify_opening_projection.cpp implements the physical three-runner base profile independently and uses a distinct mixed-radix posterior representation. It reads the three horse names and computes the integer masses without consulting Roc. It is an audit tool. All production strategy and enumeration code is Roc. Its output is archived in benchmarks/factored/independent-audit.json.

## Resolving the actual returned queue

Some ordered age-two triples can use up the shuffled Galop deck before any winner finishes. For Figaro, Caruso, Rigoletto this occurs on 6,543,360 of 20! permutations, about 2.69 parts per trillion. Ignoring this tail would turn an otherwise complete computation into a bound.

For an active age-two horse, every future nonterminating Galop draw before the queue either occurs at an ordinary blue field or consumes one of the nine physical adverse pre-finish cards {8,11,12,13,14,15,18,19,20}. Positive moves prevent revisiting an ordinary blue field. A steady horse draws no ordinary Galop. An unblocked horse's next natural blue encounter depends only on its own position and programme phase, because no other runner's action moves that horse. A possible skip is applied before projecting this move. A waiting horse can conservatively reach any subsequent blue, and a runner already at a blue draw counts its current field. Summing these field counts and the remaining adverse-card counts gives an upper bound on draws that can leave a live race. If this bound is less than the unseen count, no continuation can reach the returned queue.

The tail solver memoizes a 14-bit mask of cards admitting any queue-reaching continuation, then enumerates only paths passing those tests. For these paths it maintains the complete ordered deck and held inventory. After the unseen prefix, each subsequent draw is deterministic. It runs until a winner, abandonment, or recurrence of the exact track and queue state. Any cycle is reported separately. The tail is accepted only when its complete physical permutation count equals the independently measured residual of the factored prefix. For the example above 11,727 viability evaluations reduced the work to 9,088 complete canonical card sequences with an actual returned queue. Their winners in order have exact masses 3,294,720, 944,640 and 2,304,000, with zero abandoned or cycling. The tail took 0.064 CPU seconds.

## Complete census and reproduction

There are 5 × 4 × 3 = 60 ordered three-runner age-two lineups. The 180 equiprobable labelled setup deals (including start seat) project onto them three times each when all three enter in the prescribed starting order with their assigned horse. Management, entries and starting assets affect the subsequent economic game. The aggregation in benchmarks/opening-census/resolved.csv includes all 60 exact rows, with one status, four terminal masses and zero unresolved mass per row. Before completion the same script records the full denominator for any pending lineup. The final conditional strategy and order comparisons are in OPENING_LINEUPS.md. Input cases and resource measurements are checkpointed separately. A memory-limited case can be refined by partitioning its first draw.

```sh
./scripts/roc build --opt=speed --output=/tmp/derby-research src/Main.roc
/tmp/derby-research track-factor data/opening.factor
python benchmarks/opening_census.py /tmp/derby-research --jobs 2
python benchmarks/opening_tail.py /tmp/derby-research
python benchmarks/opening_summary.py
python tests/verify_factor.py /tmp/derby-research --independent
c++ -O3 -std=c++17 tests/verify_opening_projection.cpp -o /tmp/opening-audit
/tmp/opening-audit Figaro Caruso Tristan
```

A factor input starts with HORIZON MAX_LAYER, followed on separate lines by three names in order and an optional observed list of Galop effect IDs. This returns exact or bounded prefix masses. A header of `complete MAX_LAYER` includes queue closure for a fresh age-two triple. A header of `tail` requests only the correction for the known returned queue. A cap is a resource guard; the missing mass always remains explicit. Timings depend on host contention. The report's first-run measurements are in benchmarks/factored; the census records the separate timed reruns.
