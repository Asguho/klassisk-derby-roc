# Opening lineup and move order

Each of the 60 ordered age-two trios was played from field zero under the solvent base track profile. All four winner/abandonment masses are exact integer counts over 20! physical Galop permutations. Chance effects are marginalized under the fixed solvency and participation condition. The opening setup assigns a two-year-old to each player. The table assumes all three players enter their assigned horses without switching them, one runner per stable, with no star jockeys.

## How much does the starting slot matter?

A row averages the twelve ordered opponent pairs for that horse and slot. Every unordered matchup has all six permutations in the census. The last column counts lineups in which this horse has maximal winning probability, among the 36 containing it.

| Horse | First | Second | Third | Most likely winner, of 36 appearances |
|---|---:|---:|---:|---:|
| Figaro | 48.39% | 43.81% | 40.96% | 36 |
| Caruso | 37.94% | 31.97% | 27.33% | 6 |
| Tristan | 36.47% | 28.88% | 22.76% | 6 |
| Isolde | 37.05% | 29.90% | 24.24% | 6 |
| Rigoletto | 36.61% | 29.55% | 24.13% | 6 |

Averaged over the full deal, the first, second and third slots win 39.29%, 32.82%, 27.88% respectively. A forecaster always selecting the most likely winner in each observed matchup predicts 43.00% correctly, compared with 39.29% for always selecting the first horse. This forecast ignores payment multipliers and cannot identify a winning-probability-optimal bet. A named player is equally likely to occupy each starting slot under the random deal. Her unconditional race win probability is therefore one third when all three enter and no race is abandoned. Seat-conditional race results provide no direct proof concerning management or betting policies.

Moving a focal horse from the third slot to the first, while preserving the order of its two opponents, increases its winning probability in 60 of 60 comparisons, decreases it in 0 and leaves it equal in 0. The smallest change is +6.90 percentage points for Figaro against Isolde followed by Rigoletto (41.75% to 48.65%). The largest is +17.94 points for Tristan against Isolde followed by Rigoletto (24.02% to 41.96%).

The least likely individual winner is Tristan at 20.18% in the order Isolde, Figaro, Tristan. The most likely is Figaro at 49.94% in Figaro, Rigoletto, Tristan. Swapping only the opponents while keeping the focal horse in its original slot can change its probability by as much as 3.88 points.

Figaro has the highest win probability in 36 of its 36 opening trios. In the 24 lineups drawn from the other four horses, the first mover is most likely to win in 24. Its inexpensive initial price is shared by all five two-year-olds, and the opening deal gives the horse to its owner. These results test track strength; additional purchases, entry decisions, prizes, bets, syndicate exposure and the opportunity to sell a horse determine its economic value.

![Mean winning chance and range across opponents](figures/opening-order.png)

## Computational evidence

A total of 14,808,115,432 weighted Galop arcs across the 60 prefix calculations used 2,446.7 aggregate worker CPU seconds, including queue corrections. The largest live prefix frontier held 18,783,681 state–inventory pairs for Figaro, Rigoletto, Caruso. The largest measured worker RSS was 1,040,952 KiB. Actual ordered returned queues were needed in 6 lineups. Across all 60 equiprobable lineups these tails account for 269,425,440/(60 × 20!) of the probability mass. All known-queue continuations completed with zero detected cycles.

Every lineup, integer mass and resource measurement is saved in benchmarks/opening-census/resolved.csv. The companion deal-seats.csv lists the three labelled stable win masses for each of the 180 original assignments and starting-player selections. Mathematical scope, the independent Figaro/Caruso/Tristan verification, tail feasibility bound, and production commands are documented in FACTORED_TRACK.md. Run python benchmarks/opening_analysis.py after finishing the census to reproduce this report and figure.
