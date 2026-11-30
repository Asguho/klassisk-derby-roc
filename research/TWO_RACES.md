# Exact backward induction across the ninth-to-tenth race boundary

## Conditional position

Races one through eight have left every horse without a victory. Race nine now has three maiden two-year-olds. At the beginning of the thirteenth shared round Figaro (white, player 0) and Tristan (black, player 1) stand on 31 and Caruso (blue, player 2) stands on 30. They act in this order. Players each have 0 kr cash and 2,000 kr debt after fees and bets. Player 1 has used the 100 marker on black and player 2 the 500 marker on white. The syndicate is at 10,000 kr with no issued shares. The pictured ninth-race row selects white and yellow for 10,000 kr. There are no other private assets, jockeys or insurance. The unknown part of the Galop deck contains one +2, one +4 and the finishing disqualification. All 17 others are in a specified known bottom queue. Chance cards cannot be reached before this race ends.

This is a conditional state model. We have not demonstrated a play history from setup producing this whole board, deck, asset and debt configuration. No conclusion about its probability under optimal play follows. The calculation includes two race numbers. The ninth is already near its finish, and after that finish only one horse worldwide has a prior victory. Consequently no sequence of ownership transfers can produce two eligible starters in race ten. All three players still have a full management phase and can buy, sell, borrow and repay. The profile cancels before charging entries, pays interest/coupons on cancellation, excludes jockeys from terminal wealth, uses historical Toto liquidation, and allows regular trading with the bank. Public sequential managers act in order 1, 2, 0. Tertiary selection among equally preferred continuations uses the documented action-class ordering in Cancelled.roc.

## Method and verification

TwoRaceStudy expands actual RaceFinance decisions at the mandatory Galop draws, keeping integer path mass on the six possible orders of the three unknown cards. At each finish, FinancialRaceEnd settles the actual race-nine programme, marks the winner, credits the personal and syndicate bets at the same odds, collects interest and processes any emergency borrowing. The resulting Market.World key retains every player, title, debt, win, pot and signed public-bank change. Four draw paths map onto two equal-by-value persistent states. Each unique state is solved once via Cancelled.visit. Draws' weights are then applied to the vector for the whole continuation. Expired race-specific data may be forgotten because all blue cards are collected and the canceled final race makes no draws. No winner probabilities are inferred from the distribution of terminal wealth.

Two tests compare the lazy race tree to exhaustive evaluation of all six shuffled prefixes, then compare raw physical and grouped two-action sequences in a last-manager continuation at *both* boundaries. The full native run includes all three managers, with optional exhaustive physical-plan comparison. [Source](../src/TwoRaceStudy.roc) · [Checkpoint](../benchmarks/two-race.json)

## Values

| Race-nine winner | Probability | Post-race pot | Final wealth of players 0, 1, 2 (kr) | Winner |
|---|---:|---:|---|---|
| Figaro | 2/3 | 210,000 | 80,800 / 73,800 / 78,800 | Player 0 |
| Tristan, following Figaro's disqualification | 1/3 | 10,000 | −400 / 21,800 / 9,800 | Player 1 |

The final win probability vector is **(2/3, 1/3, 0)**. The expected wealth vector is **(161,200/3, 169,400/3, 55,800) kr**. Player 1 has the highest expected final wealth and player 0 has the highest probability of winning. In the 210,000-kr state, all three managers repay to zero and buy a share, producing a three-way split of the pot. In the 10,000-kr state, player 1 buys the sole share and both rivals choose a different second-race management plan. The smaller pot cannot be substituted for the larger one or averaged with it before solving the observable managerial choices.

The grouped run visited 6 race-nine nodes, then 106,684 and 29,965 final-management nodes. It evaluated 104,495 and 27,724 terminal states. The proven final-race cancellation reductions removed 504,127 and 52,097 equivalent management plans. No evaluated state encountered a rules frontier or exhausted its node budget. These counts concern this conditional subgame.

```sh
scripts/roc test src/TwoRaceStudy.roc
python3 benchmarks/two_race.py
python3 benchmarks/two_race.py --raw
```

The native checkpoint reports wall time, CPU, peak RSS and per-world policy sequences. A smaller budget yields explicit lower and upper probability bounds when branches remain unresolved. The guaranteed cancellation, three-card prefix and absence of another racing decision are material scope conditions. Earlier games with two surviving eligible winners require a race-ten continuation solving the subsequent race as well as management.

The raw comparison completed all 2,414,364 nodes in the 10,000-kr boundary world. It reproduced the grouped result for every player's win utility and final wealth, including the selected action sequence. In the 210,000-kr world, it reached its 20,000,000-node budget with 19,928,296 terminal evaluations. Those raw bounds still enclose the grouped answer. The two-world raw comparison took 278.77 s wall and 254.13 s CPU with peak RSS 11,676 KiB. The exact grouped comparison on the same build took 2.33 s wall. The additional raw run therefore validates one complete three-manager continuation independently of the class reduction and provides a measured lower bound on physical-plan search effort in the other. [Raw comparison checkpoint](../benchmarks/two-race-raw.json)
