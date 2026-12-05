# Two-race continuation with a played Derby

The ninth-race finish produces two different final-race lineups. Starting each final at field zero with all 50 physical cards, the search certifies part of the probability that each seat wins the ten-race game. The probabilities in this report condition on the specified race-nine position, named rule options and fixed policies for all three players. A history attaining the entire position from the initial deal has yet to be demonstrated. The earlier study covers a different position where the Derby must be cancelled and the final management choices can be optimized exactly. [Earlier exact subgame](TWO_RACES.md) · [Financial assumptions](ECONOMY.md)

## Position and boundary transition

Three two-year-old maidens start the thirteenth round in the order Figaro (seat 0, white, field 31), Rigoletto (seat 1, yellow, 31) and Caruso (seat 2, blue, 30). The remaining unknown Galop prefix contains one extra-two, one extra-four and one stretch disqualification. The 17 other physical Galop cards have a known bottom order. At the start of this suffix, all three seats hold 10,000 kr cash and 2,000 kr debt. Seat 2 also owns Aldebaran, white, with one previous victory and a current value of 30,000 kr. Seats 0 and 2 each own one Toto share. The pot is 10,000 kr. There are no private companies, jockeys, insurance or bonds. Entry fees and personal wagers have already been paid. Seat 2 has a 500-kr marker on white, seat 1 a 100-kr marker on yellow. The race-nine Toto row selects white and yellow.

Each of the six prefix permutations has probability 1/6. The engine settles race nine with the observed runner-up field and coalesces identical persistent financial states. It increments the winner's race record. The final management and entry stages run through the same public transitions as the ten-race simulator. Seat order is 1, 2, 0. All three use the Cash policy and repay to zero, pass on other transactions, enter their eligible horses, pay the 2,000-kr fees, leave their own wager markers unused and decline insurance. The initial race-ten state contains a newly shuffled full 20-card Galop deck and 30-card Chance deck with empty returned queues. No sickness or stake carries across this particular finish.

| Race-nine winner | Exact probability | Pot at final start | Final starting order |
|---|---:|---:|---|
| Figaro | 2/3 | 210,000 kr | Aldebaran (seat 2), Figaro (seat 0) |
| Rigoletto after Figaro is disqualified | 1/3 | 110,000 kr | Rigoletto (seat 1), Aldebaran (seat 2) |

The race-ten schedule selects blue and black. Neither is in either lineup, and nobody has bought a private bet or a tip. Strict odds can therefore settle every reached finish without supplying an unprinted multiplier. Final financial consequences still depend jointly on the winner, prizes, card effects, horse ownership, appreciation, syndicate distributions and forced borrowing or sales. While racing, PreserveCash declines optional card offers and makes the cheapest mandatory purchase, using menu order for remaining ties. Forced terminal sales choose the first legal sale. Unresolved rules, insolvency without a legal continuation or work-limit exits receive an explicit unresolved mass. Tied winners divide their utility. [Roc search and tests](../src/PlayedBoundary.roc) · [Final settlement](../engine/FinancialRaceEnd.roc)

## Certificate

For each final lineup, begin with integer mass M = 10³⁰. At a draw from a state with lower mass m, an outcome with multiplicity k out of n receives floor(mk/n). This is a lower bound by induction. The engine executes each card and advances forced moves and fixed decisions to the next draw or terminal settlement. The width limit discards unsettled states. The draw horizon leaves any active race unresolved. A 200-step forced-advance guard and 45-step terminal liquidation guard have the same conservative treatment. Width and horizon reduce evidence available for a certificate without altering the value attributed to any verified terminal.

An awarded terminal sends each seat its utility in sixths times the reached mass. If a final has paid mass P and certified numerator Lᵢ, its bounds are Lᵢ/(6M) and [Lᵢ + 6(M − P)]/(6M). This accounts for every missing path and each integer-rounding remainder. Combining the two bounds with integer weights four and two yields a common denominator of 36M. Summing the three awarded lower numerators reproduces six times the joint settled mass. Full integer certificates for each lineup and aggregate are in the JSON checkpoints.

Each unknown card of a given effect retains its sampling multiplicity. In this fixed final policy 16 red physical copies may share one effect. Cards 3 and 6 depend on owned companies, of which none exist or can be acquired under these decisions. Card 4 is inactive in race ten. The policy passes on 5, 10–12, 17, 20–25 and 29–30, or these cards have no eligible target. All other red effects retain their identity, including sickness, forced purchases and cash transfers. Fresh decks and a maximum of 19 random draws across both decks imply that a returned card cannot be redrawn during this bounded expansion. Known bottom queues may therefore be erased only in this calculation. The remaining unknown counts and held cards are retained. The table uses hash buckets for speed and checks equality of the complete normalized state before merging any two cells. [State normalization](../src/PlayedBoundaryKey.roc)

## Measurements

The hypothesis was that collapsing the 16 policy-equivalent red cards would allow a fixed count of retained states to settle more probability mass. Raw and pooled runs at width 512 and 15 draws settled 0.8494% and 8.2679%, respectively. At width 2,048 the corresponding fractions were 2.4420% and 14.9413%. At fixed width 512, increasing depth from 12 to 19 increased coverage from 8.2616% to just 8.2679%. The width budget had already discarded most of the outstanding mass. [Ablation checkpoints](../benchmarks/played-boundary-controls.json)

| Width per lineup | Draw horizon | Covered probability | Generated arcs | Wall s | CPU s | Peak MiB |
|---:|---:|---:|---:|---:|---:|---:|
| 32 | 15 | 1.7880% | 10,917 | 0.09 | 0.09 | 13.7 |
| 128 | 15 | 4.3727% | 42,051 | 0.32 | 0.31 | 15.8 |
| 512 | 15 | 8.2679% | 156,404 | 1.84 | 1.83 | 31.6 |
| 2,048 | 15 | 14.9413% | 598,255 | 4.69 | 4.69 | 91.7 |
| 8,192 | 19 | 24.7005% | 2,552,836 | 37.17 | 23.25 | 221.1 |
| 32,768 | 19 | 36.7596% | 9,805,227 | 127.72 | 115.55 | 865.8 |
| 65,536 | 19 | 43.4299% | 18,868,621 | 396.08 | 267.60 | 1,549.8 |

These rows rank survivors by unexpanded probability mass. In a separate ablation, we weighted mass by progress, giving compulsory stretch draws the largest multiplier. Relative to mass alone, coverage improved from 8.27% to 10.53% at width 512, 14.94% to 17.49% at width 2,048 and 24.70% to 27.67% at width 8,192. The largest comparison generated 2.40 million arcs against 2.55 million with mass ordering. The ranking only controls which unsettled branches to retain. More accurate coverage per CPU second at the tested budgets does not establish optimality of the ranking for other lineups. [Ordering experiment](../benchmarks/played-boundary-ordering.json)

At width 65,536 the resulting seat bounds, rounded outwards, are **[0.0636593, 0.6293607]**, **[0.0406168, 0.6063183]** and **[0.3300224, 0.8957238]**. The calculation expanded 1,759,566 draw states. It settled 36.2095% of the Aldebaran–Figaro world and 57.8707% of the Rigoletto–Aldebaran world. The largest intermediate draw layer held 574,413 distinct successor states before the width limit. Neither world reached an unresolved rule or step guard among expanded branches. The outstanding width, horizon and rounding mass allows considerable uncertainty about all three seats. A further experiment could allocate an adaptive budget across the two observed lineups using their exact 4:2 weighting and measured marginal coverage. [Largest integer certificate](../benchmarks/played-boundary-65536.json)

## Sampling check

A separate replay kept the card identities and returned queues throughout the final. It sampled the race-nine boundary with weights 4/6 and 2/6 before sampling the entire race-ten continuation. Of 65,536 trials at seed 183041, 43,349 entered the Figaro boundary. All reached financial settlement within the 10,000-step replay budget. The run took 4.17 s wall and 4.13 s CPU. The probabilities and expected-wealth means below describe the chosen policies. The simultaneous 95% intervals apply the Hoeffding bound to bounded seat utilities with a three-seat union bound, under the usual independent-trial interpretation of the seeded pseudorandom streams.

| Seat | Estimated win probability | Simultaneous 95% interval | Mean terminal wealth (kr) |
|---:|---:|---|---:|
| 0 | 0.21580 | [0.20975, 0.22185] | 135,622 |
| 1 | 0.08427 | [0.07822, 0.09032] | 35,776 |
| 2 | 0.69994 | [0.69389, 0.70599] | 212,434 |

The benchmark independently checks probability conservation, each integer endpoint and consistency of the sampled intervals with the deterministic bounds. Roc tests compare the race-nine kernel with all six physical prefix permutations. They also compare a two-draw late-race calculation against exhaustive physical-card expansion with complete queues and width pruning disabled. This checks the reductions independently of simulation. Unilateral deviations in final management, entry, betting or card responses require another calculation. The opening-deal equilibrium remains open. [Replay checkpoint](../benchmarks/played-boundary-mc.json)

```sh
scripts/roc test src/ModuleTests.roc
./derby played-boundary 10000 15 512
python3 benchmarks/played_boundary.py --verify-checkpoints
python3 benchmarks/played_boundary.py
python3 benchmarks/played_boundary.py --full
```

The default run rebuilds the Roc benchmark, measures the smaller widths and reruns the physical replay. The full run also measures the large-width and alternative-ordering cases. Checkpoints are written after each large width.
