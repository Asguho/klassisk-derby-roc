# Independent review of race-suffix expansion

The suffix reader initializes a conditional public position, a uniformly shuffled unknown prefix of galop cards and an ordered known bottom queue. The review tests the race outcome distribution up to the next boundary accepted by `Suffix`. Intrinsic boundaries include an economic event or a star-jockey choice. They retain unresolved mass. The tested conditional positions were constructed to stress the transition code. Reachability of every position from a full official initial game has not been established.

## Protocol

Run `scripts/check-suffix` to build the Roc executable and run both checks. To reuse an existing executable pass its path. With seed 20231127 the first oracle generates 40 positions with three distinct horses, varying lanes, shared rounds, cursors, previous movements, jockeys and zero to five unseen cards. Four additional cases target the mandatory finishing draw, duplicate-effect cards, and a known queue. The queue outside the unknown prefix is fixed separately in each case.

For each of the *n*! permutations of the physically distinct unknown cards, move that permutation ahead of the existing queue, set the unknown section to empty, and invoke the Roc race. Every such input yields one unit-weight terminal event or intrinsic frontier. Integer summation in Python gives independent expected masses for all event keys in the original position. The oracle separately runs the branch-expanding Roc solver with (a) all card identities and (b) grouped copies of cards 1–5 and 12–14, checks the complete terminal histogram, complete frontier histogram, status and denominator against those masses, and checks mass conservation on every call. This independently tests chance expansion and grouping while sharing the Roc mechanics for a determined race trajectory. A rule interpretation error common to those trajectories can pass this test.

The oracle also takes smaller draw and node budgets. The mass already delivered to an event cannot exceed its exhaustive mass, and the remaining frontier mass must suffice to cover its shortfall. Intrinsic frontier mass already encountered at a cutoff cannot exceed its exhaustive intrinsic frontier mass. A zero-node budget tests the all-unknown interval. A zero-draw budget still permits forced transitions.

| Check | Result |
|---|---:|
| Conditional positions | 44 |
| Exhaustively replayed physical permutations | 1,067 |
| Total executable invocations | 1,507 |
| Budget/depth histogram enclosure checks | 352 |
| Positions with multiple terminal event keys | 16 |
| Positions with no intrinsic frontier | 25 |
| Positions retaining an intrinsic frontier | 19 |

Across the exhaustive replays, 428 permutations reached a chance/economic boundary, and 52 reached a jockey decision. These are counts from deliberately selected cases. They do not estimate event rates in a game. All checks passed with zero probability-mass discrepancies.

## Arithmetic review

The weight representation stores base-10⁹ limbs in U64 and takes U32 multipliers and divisors. For multiplication, the carry from one limb is less than or equal to *m* − 1 for a positive multiplier *m*. A limb product plus carry is at most 10⁹ × (2³² − 1) − 1, below 2⁶⁴. For long division the carried remainder is below the divisor, so the largest numerator bound is the same. Adding two limbs plus carry is at most 2 × 10⁹ − 1.

In an initially unknown section of length *n*, every unseen physical permutation has weight one. Along a path which has drawn *j* unknown cards, all suffix orderings of the *n* − *j* physically distinct unseen cards are still possible. A grouped branch's incoming integer weight is divisible by (*n* − *j*)!, hence by the branch denominator while cards remain. Drawing one of *c* identical-effect cards multiplies the per-physical-card share by *c*. Deterministic draws from the bottom have denominator one. This proof depends on drawing unknown cards before known returns and on preserving the queue and held-card effects. A later reshuffle introduces a new denominator and needs its own weighting argument.

An additional generator compared 80 Roc big-integer cases to Python integers with seed 2903. Cases include zero, maximal U32 operands, nonintegral and zero divisors, carry chains over 20 large factors, exact multiplication/division round trips and decimal rendering. Roc passed the 80 generated expectations and five existing module expectations. Three subtraction tests added for chance-history certification subsequently brought the combined count to 88.
