# Simple racing decisions for three stables

**For a solvent race between two or three distinct two-year-olds, pick Figaro if he is running. Otherwise pick the first mover.** This identifies the single most likely race winner in every ordered starting lineup tested exactly. **At the last registration of the game, count the entries before paying to run.** If declining guarantees cancellation and makes you the sole winner on settlement, take that guarantee. In a new holdout against two fixed opponents this second rule raised ten-race winning utility by 1.56 percentage points.

## Put the rules to work

| When you decide | Action | When to change the decision |
|---|---|---|
| Before entering | Check the programme’s age and win restrictions, sick horses, entry fee per horse, who has already entered and who can still enter. Races 3, 5 and 9 admit maidens. Race 10 requires a previous win. | A first victory opens the final Derby and closes future maiden races. A runner's value and the eligibility of your other horses matter to the stable. |
| At a two-year-old starting grid | For two or three starters at field zero, use Figaro if present, otherwise the first horse in actual movement order, as your race favorite. | Use a matchup-specific calculation for handicaps, older entrants, four or more runners, star jockeys, or live positions. Betting also depends on the runner-up's field and the other stables’ wealth. |
| Setting up race 4 or 7 | In race 4, only three-year-olds move in round one. In race 7, place each maiden at field 3 and each previous winner at zero before comparing horses. | Compare cards from the new fields. The bonus can change which runner is favored and which cards arrive first. |
| Making a late entry | Count already registered horses, your proposed entries and the maximum that later stables could register. Below two total, the race must cancel. Compute the three final estates including shares, residual Toto, assets, debt and applicable income. | If cancellation makes a rival the winner, look for an entry that leaves you a path to victory. If both choices guarantee a win, expected final wealth decides the tie. |
| Reordering two runners or using a star jockey | At a possible finish, compare the resulting winner, runner-up odds, prizes, bets and syndicate payout for all three stables. First place stops the race immediately. | A rival’s syndicate stake can make the larger movement better or worse. A star jockey’s permission to ignore a fall is optional. Use the exact live table when the remaining state is tractable. |

## How reliable is the two-year-old rule?

We compared each choice with the largest exact winner numerator in the 20 two-horse and 60 three-horse ordered lineups. The other players remain in the game even if they own no entrant. The inputs fix one runner per participating stable, unchanged order, fresh decks, no star jockey, no handicap and solvency throughout. We count a race abandonment as zero for each horse. The averages weight each possible ordered lineup equally.

| Starting field | Chosen favorite | Correct lineups | Mean chance the chosen horse wins | Worst gap to best horse |
|---|---|---:|---:|---:|
| Two horses | First mover | 16 / 20 | 52.93% | 10.05 pp |
| Two horses | Figaro, else first mover | 20 / 20 | 54.73% | 0 |
| Three horses | First mover | 36 / 60 | 39.29% | 12.23 pp |
| Three horses | Figaro only if first or second, else first mover | 48 / 60 | 41.35% | 9.74 pp |
| Three horses | Figaro, else first mover | 60 / 60 | 43.00% | 0 |

Figaro still leads the exact probabilities from third in all twelve lineups where he starts there. When Figaro is absent, the first mover is the unique favorite in all 24 trios and 12 duels. Overall, the rule selected the most likely horse in every lineup even though its picks lost a majority of the equally weighted three-horse races. A color's chance of winning alone also leaves the gross betting payout undetermined. [Exact trio counts](../benchmarks/opening-census/resolved.csv) · [Exact duels](DUEL.md) · [Aggregation](../benchmarks/simple_racing.py)

## A controlled test of the race-seven head start

We tested whether starting a maiden three fields ahead makes it the favorite. We selected one mixed-age trio (Figaro, Rigel, Rusch) and one peer trio (Isolde, Tristan, Caruso), and ran all six starting orders for each. The control starts all three at zero. Each intervention starts exactly one horse on field 3, preserving the other positions, movement programmes, decks, order and seed stream. This isolates the racing effect of maiden status. Prior wins also affect the real game's financial state and horse values.

Each condition used 32,768 native Roc race samples. All 1,572,864 completed within the event budget. The table averages equally across the six starting orders for that named trio.

| Horse | Win chance from zero | Win chance with sole head start | Gain across individual starting orders |
|---|---:|---:|---:|
| Figaro | 28.27% | 38.70% | 9.37–11.73 pp |
| Rigel | 46.42% | 61.79% | 13.63–16.30 pp |
| Rusch | 25.31% | 41.27% | 15.13–16.89 pp |
| Isolde | 32.60% | 51.28% | 15.52–21.51 pp |
| Tristan | 32.25% | 45.52% | 11.45–15.29 pp |
| Caruso | 35.16% | 48.14% | 11.37–14.61 pp |

The bonus increased the maiden's sample winning rate in all 36 comparisons. It changed the sampled favorite in 18. In the order Figaro, Rigel, Rusch, giving the start to Figaro moved him from 32.93% to 42.29%, ahead of Rigel's 39.01%. Giving it to Rusch raised him from 22.30% to 37.49%, close to Rigel's 38.83%. The second comparison leaves their ranking uncertain.

For 144 cell probabilities, a simultaneous 95% Hoeffding band has half-width 1.15 pp under independent trial draws within a condition. This allows the shared seeds across conditions. All 36 measured gains exceed the 2.30 pp error allowance for a difference. Both top rankings clear this allowance in 32 comparisons, comprising 16 confirmed favorite changes and 16 confirmed retentions at that family confidence. The conclusion covers only these two trios with exactly one maiden. [Per-condition counts and seeds](../benchmarks/simple-racing.csv) · [Experiment](../benchmarks/simple_racing.py)

## Registration and the ten-race objective

Entering a horse in race one can be worthwhile without being a reliable general rule. In the reached opening with Isolde, 2,000 kr. borrowed cash and a 200 kr. entry, 2,048 paired continuations gave 23.46% game-winning utility on entry and 22.02% on passing. Expected final wealth was 11,369 kr. and 8,231 kr., respectively. The paired change in winning utility was +1.44 pp, with a simultaneous 95% interval of −6.36 to +9.25 pp under the cash, shares and horses continuation policies. The uncertainty supports either side of the primary comparison. [Opening action table](../benchmarks/opening-entry-table.json)

The final entry has a stronger test. Suppose Caruso is already declared, no player acts after you, and your only possible entrant is Tristan. In the recorded deal, an empty declaration produced settled estates of −6,300 kr., −5,400 kr. and **10,200 kr. for you**. Declining was primary-optimal with game-winning utility one. On the same recorded draws, entering let Caruso win. Your estate rose to **78,800 kr.**, but Caruso's owner reached **94,600 kr.** This establishes a losing continuation on entry; the complete entry-action value remains bounded. [Exact withdrawal certificate](../data/entry-registration.game) · [Replay](../data/entry-win-strict.game)

We tested the cancellation rule in **768 fresh paired tournaments**, sampling the protected seat uniformly and holding its cash and horses opponents fixed. Games used the confirmed-odds profile, a zero opening pot, the same opening and random seed within each pair, and the same finish-aware policy until registration changed. All 1,536 games reached a terminal result.

| Policy | Mean game-winning utility | Changed last entries | Losses converted to sole wins |
|---|---:|---:|---:|
| Finish-aware baseline | 62.70% | — | — |
| Withhold an entrant when that guarantees a unique game win | 64.26% | 64 / 768 | 12 / 768 |

All 52 other changed entries remained wins. Every unchanged pair retained the same decisions and terminal utility. The measured gain was **+1.56 pp**, with a conservative 95% interval of **+0.81 to +2.71 pp** for the stated seat and policy mixture. To allow fractional gains from ties, the lower endpoint bounds the probability of converting a loss to a full win, and the upper endpoint bounds the probability of any strictly positive change. We used one-sided exact binomial limits with 2.5% error per endpoint under independent sampled openings. Between those probabilities lies mean gain because the intervention gives utility one whenever used and leaves the baseline unchanged otherwise. Strategic opponents could change their behavior earlier in response to this policy. [768 public sample rows](../benchmarks/simple-registration.csv) · [Tournament driver](../benchmarks/simple_registration.py)

## Two exact switches near the finish

* **Move Tristan first in the reached round-13 Derby.** Caruso and Tristan both stand on field 30. Caruso's printed move is one, Tristan's is four. Their stable can improve game-winning probability from **22.92% to 96.92%**, a difference of **73.99 pp** on the unrounded values. Mean final wealth moves the other way, from 171,882 kr. to 171,511 kr. A rival owns four Toto shares. Both your finishing chances and the rival's payout depend on the order. [Reached live decision](../data/decision-live-exact.game)
* **Accept the fall in the constructed Isolde endgame.** Her owner has the only Toto share and the syndicate has 10,000 kr. on black. Waiting lets black Tristan win at 20× and leaves Isolde's owner first with 239,000 kr. Avoiding the fall lets Isolde win the race, but her owner finishes at 116,000 kr. behind Figaro's owner at 169,000 kr. The two game-winning probabilities are exactly **100% and 0%** for the supplied known card queue. Reachability from the initial deal has yet to be established for this fixture. [Position](../data/jockey.final) · [Settlement by seat](STRATEGY.md)

## Reproduction

The scripts aggregate native Roc outputs. The two-year-old comparisons use integer fractions of the full exact probability mass. The counterfactual handicap and policy studies use seeded sampling. Rebuild the pinned Roc binary or substitute a compatible native release.

```sh
python3 benchmarks/simple_racing.py
python3 benchmarks/simple_racing.py --run .build/derby-r6 --csv /tmp/race-seven.csv
python3 benchmarks/simple_registration.py .build/derby-r6 --output /tmp/final-registration.csv
./derby actions data/entry-registration.game
./derby actions data/decision-live-exact.game
./derby actions data/jockey.final
```
