# Comparing every horse at its initial price

Which horse most often wins a three-runner race when opponents and move order are balanced? The open-field experiment weights every ordered lineup of three distinct horses equally. The peer experiment selects both rivals from the horse's own age. Age-two peer results reuse the exact 60-lineup opening census. The trials use the Roc race engine's solvent track projection, fresh decks, field zero, no star jockeys or handicaps, and one horse per stable. Each race follows the actual repeating horse programmes and shared Galop deck. Forced liquidation, subsequent asset appreciation, race eligibility, strategic changes of order and the final Toto account can change the value of a purchase.

## Results

| Age | Horse | Color | Initial kr. | Open win % | Peer win % |
|---:|---|---|---:|---:|---:|
| 2 | Figaro | White | 2,000 | 36.83 | 44.38 |
| 2 | Caruso | Blue | 2,000 | 27.81 | 32.41 |
| 2 | Rigoletto | Yellow | 2,000 | 25.37 | 30.10 |
| 2 | Isolde | Red | 2,000 | 25.34 | 30.40 |
| 2 | Tristan | Black | 2,000 | 23.66 | 29.37 |
| 3 | Rusch | Red | 4,000 | 32.97 | 37.33 |
| 3 | Comet | Yellow | 4,000 | 31.30 | 37.43 |
| 3 | Vitesse | White | 3,000 | 28.32 | 33.03 |
| 3 | Orkan | Blue | 3,000 | 27.82 | 32.05 |
| 3 | Rapid | Black | 3,000 | 22.22 | 26.84 |
| 4 | Rose Room | Red | 5,000 | 39.63 | 41.73 |
| 4 | Solitude | White | 5,000 | 38.21 | 40.63 |
| 4 | Sweet Sue | Yellow | 5,000 | 32.10 | 32.94 |
| 4 | Avalon | Blue | 5,000 | 26.41 | 26.32 |
| 4 | Whispering | Black | 5,000 | 26.38 | 25.04 |
| 5 | Aldebaran | White | 15,000 | 52.16 | 40.53 |
| 5 | Rigel | Yellow | 15,000 | 47.50 | 39.22 |
| 5 | Cassiopeja | Blue | 10,000 | 43.10 | 30.34 |
| 5 | Pollux | Red | 10,000 | 42.63 | 33.22 |
| 5 | Castor | Black | 10,000 | 36.90 | 23.36 |

Across the open field, mean winning chances by color are white 38.88%, red 35.14%, yellow 34.07%, blue 31.29% and black 27.29%. Each color contains one horse of each age. By age the open means are 27.80%, 28.53%, 32.55% and 44.46% for ages two through five. By initial price the open means are 27.80% (2,000 kr.), 26.12% (3,000), 32.13% (4,000), 32.55% (5,000), 40.88% (10,000) and 49.83% (15,000). Price groups differ in horse composition, age, and programme. None of these averages incorporates the actual upcoming field or payout if a color wins.

Figaro and Castor win at almost the same rate in the open-field benchmark, despite initial prices of 2,000 and 10,000 kr. Among the 10,000 kr. five-year-olds, Cassiopeja leads in the full field while Pollux leads among peers. In a first pass with 2,048 trials per ordered peer lineup, Rusch scored 37.41% and Comet 37.32%. Extending the same random streams to 16,384 per lineup reversed their order by about one tenth of a percentage point. Their comparison remains unresolved at the reported precision.

## Design and validation

There are 6,840 open lineups, with 256 trials for each, and 180 older peer lineups with 16,384 trials each, totaling 4,700,160 simulated races. Each horse appears in 262,656 open trials and each older horse in 589,824 peer trials. All sampled races had a winner, and no simulation reached its event budget. Ordered lineups, seeds and integer win counts are saved in the [trial counts](../benchmarks/horse-comparison-orders.csv); the age-two peer rows use [exact counts](../benchmarks/opening-census/resolved.csv). The peer pilot is a prefix of the extended study.

For equal sampling per ordered lineup, each horse's win fraction estimates its equally weighted average over positions and opponents. Assuming independent pseudo-random trials, Hoeffding's inequality with a union bound over 35 estimated table cells gives simultaneous 95% half-widths of 100 × sqrt(log(2 × 35 / 0.05) / (2n)) percentage points. Open cells have at most 0.38 pp of sampling error at this confidence level, older peer cells 0.25 pp. This does not measure rule uncertainty. The independent open-arm draws restricted to age-two peers recover every exact age-two mean within 0.75 percentage points on 9,216 trials per horse.

To reproduce the trials and render the twenty-horse table from the repository, run the commands below. The report verifies that every expected ordered lineup appears exactly once per applicable study and conserves all probability mass.

```sh
python3 benchmarks/horse_comparison.py .build/derby-r6 benchmarks/horse-comparison-orders.csv
python3 benchmarks/report_horse_comparison.py /tmp/derby-horse-report
```

## Race strength and the buying decision

In one reached race-two position seat 0 had Tristan, 8,000 kr. and no debt. Under the three fixed continuation policies, Rusch had the highest sample winning utility among ten affordable horse purchases in a 512-trial screening run. A separate 512-seed comparison estimated +9.18 percentage points for buying Rusch versus ending management. Its 95% interval was −0.36 to +18.22 percentage points. This comparison supports further testing and leaves the optimal purchase unresolved. [Reached position](../data/horse-purchase-race2.training) · [Screening results](../benchmarks/horse-purchase-race2.csv) · [Independent comparison](../benchmarks/horse-purchase-confirmation.json)

For the pictured race-three lineup, the exact conditional probabilities with Tristan, Rigoletto and Caruso moving in that order every round are 39.95%, 30.79% and 29.26%, respectively. Swapping the first two for the entire race gives Rigoletto 39.45%, Tristan 30.80% and Caruso 29.75%. These results assume no star jockey or financial intervention changes the race. They do not value a stable owner's option to reconsider its horse order each round.
