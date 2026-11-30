# Ordered race experiments

## Design and reproduction

A run starts with one runner per stable, no star jockeys, no handicap, the stated movement order, and two independently shuffled decks. Galop and Chance cards use the shared race and deck transitions. Red card 7 stays out until next race start. The owner declines the optional tips. Solvency, lineups and racing rights are conditional throughout. The replay records the drawing slot, physical card ID, round, and positions before and after every turn, card or jockey event. A later economic consumer would need to process them in order and stop or branch if a financial or strategic choice changes racing. No wealth or complete-game win probability is inferred from the race outcomes.

The study sampled 30,000 races per condition. The first experiment permuted two trios in all six orders. The second held Figaro/Rigel/Aldebaran fixed and changed one rule interpretation at a time. A follow-up permuted a third trio with intermediate-priced opposition. All 810,000 trials terminated within the 10,000-event safety budget. The simulator would count any that exceeded it in an explicit event-budget outcome. An empirical absence of these outcomes gives no proof of finite duration.

The seed and sample count for each condition are in benchmarks/matchup-summary.csv. Seeded SplitMix64 uses rejection sampling on the unknown prefix of each physical deck and deterministic bottom-queue draws. Race and Chance use separate streams. The compressed JSON Lines file retains each sparse joint empirical distribution of winner, color, round, runner-up, runner-up field and gross odds, surviving placement order and the identities removed through lameness or protest. A null gross multiplier records an unverified payout. Wall times exclude compilation. On this x86-64 host the 27 optimized runs took 20.44 s total wall time, 19.76 s CPU, with peak measured resident size 10,808 KiB.

```sh
./scripts/roc build --opt=speed --output=/tmp/derby-research src/Main.roc
python benchmarks/matchups.py /tmp/derby-research --output /tmp/derby-study
./derby replay data/figaro.match
python tests/verify_matchups.py
```

An input file uses the header `SEED COUNT [PROFILE [ROUND SLOT]]` and three runner lines, in order. ROUND and SLOT start at one. Runner input is a name or `name|field|previous movement|star`, with a 0/1 jockey bit. Appending two optional lines specifies the known bottom queue for Galop and Chance respectively, front first. A dash means empty. Unlisted cards form the uniform unknown prefix. The CLI accepts zero initial held cards in this format. A past jockey choice cannot be reconstructed from an arbitrary snapshot; this sampler fixes the policy to ignore falls when a star is present. For a seed replay, COUNT must be 1.

## H1 — distance between events

The baseline is an engine that dispatches one turn slot at a time. To test whether deterministic movement admits long event-free runs, count immediate positive ordinary movements between successive draws, including the run from start to first draw. Bonus movement is a draw's consequence and does not enter this count. The 18 base orderings generated 7,278,193 draws. The mean was **1.97 ordinary movements per draw**, 12.49% had zero, 40.39% had exactly one, and the maximum observed was 14. These samples support skipping turn dispatches, with a limited gain against the remaining draw tree. While calculating positions, caching a forced run cannot remove uncertainty at its end.

## H5 and H6 — Figaro, price and turn order

A hypothesis was that a cheap early mover could outrun an expensive late mover. A falsifying comparison included both 15,000 kr. horses, with Figaro moving first. The table keeps every other feature of the matchup fixed within a reversal. Intervals are marginal 95% Wilson intervals for Figaro's race-winning frequency, computed over 30,000 distinct seeded trials per ordering. Rule uncertainty is separate from sampling error.

| Movement order | First runner wins | Second wins | Third wins | Figaro 95% interval |
|---|---:|---:|---:|---:|
| Figaro, Caruso, Tristan | 47.72% | 30.71% | 21.57% | 47.16–48.29% |
| Tristan, Caruso, Figaro | 31.62% | 28.50% | 39.88% | 39.33–40.44% |
| Figaro, Rigel, Aldebaran | 25.24% | 41.74% | 33.02% | 24.75–25.73% |
| Aldebaran, Rigel, Figaro | 45.69% | 37.81% | 16.49% | 16.08–16.92% |
| Figaro, Rose Room, Castor | 38.76% | 36.71% | 24.52% | 38.21–39.32% |
| Castor, Rose Room, Figaro | 39.15% | 34.46% | 26.39% | 25.89–26.89% |

Figaro wins more often than either of its fellow 2-year-olds across all six permutations of the tested first trio. Against the two 15,000 kr. horses, Figaro ranks third even with first move. This motivated the follow-up with Castor (10,000 kr.) and Rose Room (5,000 kr.). Moving first in that trio makes Figaro the most frequent winner, while reversing the order places it last. These outcomes concern the chance of winning a particular race. They leave open the complete economic value of a purchase, the opportunity to enter age-restricted races and competitor denial.

Across the 18 base lineups, **10.93–26.82%** of samples ended without a verified payout multiplier, due to an unmarked runner-up field or a missing runner-up. Replacing the unknown result by an average could discard a material share of the betting and Toto payouts. The stored joint records retain those outcomes.

## Rule sensitivity

The mixed trio in Figaro/Rigel/Aldebaran order has base Figaro frequency 25.24%. Across nine single-switch profiles it ranged from 24.89% (extra pre-finish draw for a winning bonus) to 26.27% (effective movement alone triggers the compulsory draw). Geometry changed to full-bend uniform interpolation gave 25.08%. These differences have independent sampling uncertainty. Inspecting many switches increases the chance of an apparently exceptional result. The two bend models also disagree on mathematical ties even where their observed winner frequencies overlap.

Disabling bonus-landing encounters reduced Chance draws from 177,126 to 152,271 over 30,000 races and changed the number of draws with zero intervening ordinary moves from 47,371 to 18,195. Similar observed race win rates across profiles need not imply small changes to income or debt. That observation directs the next investigation to conditional economic card exposure.

## Exact differential check

The fixture data/half-finish.match puts Figaro and Caruso one field from the line, Tristan two fields away. The unseen Galop prefix is a uniformly shuffled pair containing a +2 and a lameness card. The other 18 cards form a specified known bottom queue. Conditional on these positions and observations, Figaro wins on +2 and the runner-up multiplier is 20. On lameness Caruso necessarily draws +2 on the next turn, and Tristan's position gives multiplier 10. The exact joint probabilities are 1/2 each by enumeration.

The bound command expanded two draws and four nodes, resolved all probability mass, and independently returned weights 1,1 with denominator 2. On the same state, the simulation observed 15,072 Figaro wins and 14,928 Caruso wins. The Figaro estimate is 50.24%, 0.83 binomial standard errors above the known value. Both the location of the runner-up and its odds matched in every sampled outcome. Deterministic replay comparisons and physical deck ordering are checked through the public CLI in tests/verify_matchups.py.
