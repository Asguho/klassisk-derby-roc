# How many horse victory records can the schedule admit?

**Question.** How much does the programme restrict the distribution of wins before considering money, ownership or speed? Compare with 30,045,015 unrestricted labelled vectors of 20 nonnegative counts summing to at most ten, by stars and bars.

Start all horses at zero. Each race either gives no victory or gives one victory to a horse whose current count and age meet the printed entry conditions. Transitions that require a purchase, an eligible opponent or feasible motion are retained even when impossible in the complete game. This relaxation yields a rigorous upper bound for the complete game's named victory records.

Permute only the five names within each age. All five are interchangeable in **this projection**, as eligibility depends only on age and on whether the count is zero. Represent the sorted counts in four adjacent five-digit groups. The number of labelled records represented by each group is five factorial divided by the product of the factorials of its count multiplicities. The groups' counts multiply. In the complete game, horse identity changes value, speed, color, legal bets, and ownership. These orbits alone cannot be used as a general game memoization key.

| Race | Shapes | Labelled records |
|---:|---:|---:|
| 1 | 2 | 6 |
| 2 | 10 | 111 |
| 3 | 30 | 996 |
| 4 | 98 | 7,326 |
| 5 | 228 | 37,841 |
| 6 | 436 | 140,787 |
| 7 | 1,251 | 643,360 |
| 8 | 2,306 | 2,117,655 |
| 9 | 4,604 | 7,025,020 |
| 10 | 10,731 | 23,325,785 |

The largest permitted count in each age class is 4, 5, 5, 4 respectively. Knowing individual maxima alone loses the coupled constraint of at most one winner per race. Programme eligibility eliminates 22.4% of the labelled vectors of the unrestricted baseline. The compressed calculation visits only 10,731 shapes at depth ten. Ownership and participation are the next restrictions to measure.

The Roc calculation uses a base-six key whose representation is injective on the programme projection. The independent verifier updates individual names in explicit tuples and sorts afterward. Both return identical counts at every boundary. In three local uncached compiler-and-test runs, wall time was 0.356, 0.432, 0.216 seconds, user CPU 0.315, 0.374, 0.191 seconds, system CPU 0.043, 0.060, 0.033 seconds. Peak observed child RSS was 74,232 KiB. Compiling and running the imported programme tests is included in those figures.

Reproduce with `roc test --no-cache src/WinRecords.roc`, `roc test src/WinReachability.roc`, and `python tests/verify_win_records.py`.
