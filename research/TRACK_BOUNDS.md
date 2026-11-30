# Certified bounds for a complete race from the starting grid

## Objective and projection

This computation starts all three horses on field zero and retains the exact dependent Galop deck. Each player has one runner, all financial obligations can be met without changing the lineup, and any star jockey ignores a fall when offered. The default fixture has no star jockey. The observable is the identity of the race winner or abandonment. Under these conditions a red landing still calls the same race transition, but all thirty possible red economic effects have the same successor after projecting to racing. Illness and sales target horses outside the race. Conditioning on solvency is essential. An economic game with personal bets, horse valuations, prizes, Toto or bankruptcy cannot discard the ordered Chance events.

Given this objective, TrackDP advances ordinary turns and red events to the next physical Galop draw or race termination. It retains the ordered bottom queue and effects of held cards. It never samples. With an initially unknown prefix of length k, k! equally likely physical orders give an integer common denominator. An outgoing card of multiplicity m has mass m/k; a known bottom card has probability one. Every incoming mass before the next draw is divisible by the number of unseen cards because each represented draw history admits every permutation of its remaining physical cards. Twenty factorial fits in U64.

## Exact merging

One layer contains all retained states after the same number of Galop draws. The tables store full structural keys and check equality on lookup. Hash collisions do not equate distinct keys. The three fixed runner slots retain live status, lane position, persistent effects, and an initial target for named waits. The shared programme index modulo twelve, cursor, pending movement and draw context stay in the key. Among active horses only the actor at an ordinary blue field can consult its previous movement before another landing overwrites it. Race winner probabilities can also forget the location and cause of elimination of an inactive runner. Restoring finishing time, insurance receipts or the rest of the placement order would require preserving additional information in the value or key.

Identical physical +2 cards have one group of multiplicity five; ordinary skip cards have one group of multiplicity three. The same transformation applies to held IDs and the entire known bottom. Apart from these two groups, the unknown deck uses one bit per distinct card. Mixed-radix packing assigns disjoint field ranges to every tracked runner component. Possible collisions in the underlying Dict are resolved by list equality.

If the remaining horizon is d and k unknown cards remain, **d ≤ k** proves the known bottom queue cannot be drawn during any retained continuation, even if additional cards return to the bottom. Unknown counts plus the live race effects suffice through that horizon. A representative can keep its own actual queue while its key ignores queue order. Once d > k, queue order is included in the key again. Changing or extending the horizon starts a new computation. Merging histories that happened to show the same unknown counts without this condition can change which horse wins.

PhysicalTree keeps physical IDs and separate draw histories. GroupedTree combines identical copies only. Queue adds state merging with complete known queues. Prefix also applies the horizon theorem. Each method uses the same Race and Deck transitions.

## Bounded width and posterior certificates

Parameter D is the maximum draw depth and W bounds the number of surviving nonterminal states per layer. The engine sums the weights of equivalent successors before ranking them by probability mass. For cells outside the width budget it counts the actual discarded mass as unresolved. The retained probabilities are never renormalized. The lower bound for a horse is the mass of terminal outcomes already won. Its upper bound adds only unresolved mass in which that horse is still active. Slots can only be eliminated within this race; an eliminated horse cannot regain the lead. This argument is valid if a deterministic portion after exhaustion were to recur indefinitely: a remaining horizon truncates expansion and labels the remainder unresolved.

A width-limited result may have small differences in coverage across representations or budgets because their admitted sets differ. A reported lower/upper bound stays valid under every such ordering. One can take the maximum lower bound and minimum upper bound across independently certified studies of the same profile.

## Independent checks and performance

The starting lineup was Figaro, Caruso, Tristan in that order. At depth four with width 120,000, no method dropped a single cell; all four returned **identical integer** per-player masses and 2.5353% of the space had already terminated.

| Representation | Draw arcs | Peak successor cells | Merges |
|---|---:|---:|---:|
| PhysicalTree | 123,520 | 113,332 | 0 |
| GroupedTree | 28,469 | 25,308 | 0 |
| Queue | 28,457 | 25,251 | 46 |
| Prefix | 24,822 | 17,722 | 4,263 |

At depth twenty, Prefix resolved 2.85%, 13.19%, 36.84% and 51.80% for widths 100, 1,000, 10,000 and 30,000 respectively. The width-30,000 run generated 2,658,318 arcs and merged 329,963 successor states. It peaked at 174,709 pending successor cells before cutting to its width budget, using 189,108 KiB measured RSS. CPU time was 14.47 s, wall time 19.12 s on the shared host. These baseline timings precede an optimization to skip unnecessary wait scans and leader comparisons. The full per-run numbers are in benchmarks/track-bounds.csv.

A differential script generated 36 independently chosen posteriors, positions, shared columns and jockey assignments. All compressed methods returned the same winner masses as physical exhaustive enumeration. For depths up to the unknown prefix length it then shuffled the known queue and obtained the same values. A specific contrary example has one unseen skip card and two candidates for the first bottom card. Swapping a +2 with lameness makes no difference at depth one and changes the winner by depth three. This checks both sides of the horizon rule.

## First-draw strata

Condition on each of the 14 distinct possible first Galop effects. Each stratum has an independently expandable state and exact local denominator 19!. Multiply the three conditional masses by the first card multiplicity and sum across strata to recover counts out of 20!. Each worker keeps its own width budget. Workers persist individual JSON results so interrupted budgets can be resumed. A different executable hash triggers recomputation. The amount of computed terminal mass rises because stratum partitioning supplies more total memory and work; sequential and parallel expansion of the very same set of strata have identical mathematical values.

At width 30,000 per stratum, 27,216,504 arcs resolved **76.5390%** of initial permutations. The certified percentage intervals were 39.87–58.91 for Figaro, 22.49–42.96 for Caruso and 14.17–35.40 for Tristan (outward-rounded, with exact counts in JSON). They already separate Figaro from Tristan. Empirical frequencies from independent seeded sampling, 47.72%, 30.71% and 21.57%, lie inside the respective bounds.

At width 80,000 per stratum, the DP generated **63,961,815** arcs, resolving **87.270813%** of the initial distribution. The remaining 309,688,642,931,391,360 permutation units remain explicitly open. The maximum worker used 408,840 KiB of memory and the aggregate CPU cost was 124.36 s. Exact numerators, all over 2,432,902,008,176,640,000, are preserved in benchmarks/track-strata/80000/summary.json.

| Horse | Proven winning mass | Maximum possible winning mass | Certified probability, outward-rounded |
|---|---:|---:|---:|
| Figaro | 1,065,239,045,793,894,960 | 1,314,068,471,222,243,760 | 43.78–54.02% |
| Caruso | 635,266,965,452,076,720 | 901,072,621,001,513,520 | 26.11–37.04% |
| Tristan | 422,707,353,999,276,960 | 698,173,084,405,159,200 | 17.37–28.70% |

**Figaro is provably the most likely race winner from this complete starting grid under the stated track profile.** Its lower bound exceeds the upper bound of either rival. The gap against the larger rival bound is greater than 6.74 percentage points. This certificate does not require closing all unfinished branches. Neither a best personal wager nor a best horse purchase follows from it; both depend on joint payouts and the three players' economic states.

```sh
./scripts/roc build --opt=speed --output=/tmp/derby-research src/Main.roc
./derby track-bound data/opening.track
./derby track-bound data/half-finish.track
python tests/verify_track_dp.py /tmp/derby-research
python benchmarks/track_bounds.py /tmp/derby-research --output /tmp/track-bounds.csv
python benchmarks/track_strata.py /tmp/derby-research --width 80000 --jobs 3 --output /tmp/derby-strata
```

The track-bound input prepends `D W physical|grouped|queue|prefix [FIRST_GALOP]` to a matchup file. Sampling seed and count are parsed for compatibility and have no effect on this deterministic calculation. A conditioned first Galop must be a canonical card ID in each grouped mode. D then counts draws after that first card; `branch_weight/branch_total` specifies its probability. All counts in a conditioned output use the local denominator.
