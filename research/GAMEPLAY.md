# Playing and replaying a conditional three-player game

Run `./derby play data/three-stables.game`. A game file may also be passed to `simulate` or `replay`. The first line sets the seed, opening Toto balance in kroner and the rule for a live runner-up on an unmarked space. A sole finisher gives zero gross betting return in every tournament profile. Use `strict` for the confirmed zero return on a live runner-up seven or more fields short. A positive numeric multiplier runs a counterfactual. The second line lists a fixed policy for each seat in order 0, 1, 2.

```text
game 2023 0 strict
policies cash shares horses
choose 1 bet 0 0
```

A single simulated path yields realized wealth and utility for the selected assumptions. The output reports wealth in sixths of a krone, preserving shares of residual balances. Utility is reported in sixths of a point. A unique winner receives 6 and a loser receives 0. Estimating a win probability requires multiple paths.

## Policy inputs and legal alternatives

- **cash** retains cash and repays debt when it can keep a 2,000 reserve. Optional card trades and personal bets normally pass.
- **shares** buys an available affordable Toto share per regular purchase and accepts qualifying special share purchases. Repayment uses the same reserve.
- **horses** buys the first affordable quoted horse in the market inventory. It passes discretionary in-race opportunities under the cash-preserving policy, subject to printed compulsory purchases.
- **adaptive** uses the share policy and chooses bets by sampling the race from the state available to the current bettor. This heuristic uses eight independent planning seeds. Its lookahead assumes later bettors pass and ranks provisional post-race wealth. Full ten-race trials can compare its actual winning utility.

Management, entry, jockey assignment, insurance and betting decisions can be overridden with one `choose RACE PHASE SEAT INDEX` line each. All indices start at zero. Available phases are `manage1`, `manage2`, `entry`, `jockey`, `insurance` and `bet`. Inspect the history from the previous run. Management menus list all legal single actions in order following index zero (pass). A second action is offered only following an actual first action and is recomputed at the new holdings. Entry menus contain lists of horse IDs, including an empty list. The jockey menu starts with no assignment and then lists that stable's chosen horses. Insurance index 1 purchases coverage. A bet's four destinations correspond to 100, 200, 500 and 1,000 kroner. Destination −1 leaves the marker unused. Participating colors are listed in the history. See `Betting.legal` for the enumeration order. Re-running the same file under the same build reproduces the deal, chosen actions, drawn card kinds and outcomes. Each race's events list shows card and decision traces. Identical printed copies are interchangeable. The history records each bankrupt seat and its race. Terminal results include the list of eliminated seats.

The race trace prints `CardMenu(K, seat, alternatives, chosen_index)` whenever a player chooses how to resolve an in-race effect. Use `choose RACE card-K SEAT INDEX` to replay or change that choice. These decisions include voluntary trades, tip acceptance, card-related liquidation and star-jockey exceptions. K starts at one in each race and counts all such decisions across seats. Horse order has its own round-based numbering. End-of-race forced sales use `choose RACE sale-K SEAT INDEX` and a menu listing every legal sale. Changing an earlier choice can change the later menus. An invalid or unused choice on a completed path is rejected.

## Selected game profile

Opening deals are uniform over 180 labelled horse/starter combinations. Regular management begins between races 1 and 2. Management and registration use the next starter's clockwise order. Bets are public when placed. Entry fees precede all personal betting, then each seat can purchase insurance with its remaining cash. This order follows the historical Danish printed checklist. Owners may choose zero to two eligible horses. The initial pair order uses increasing horse ID. An owner with two active entrants may override their order at that owner’s turn with `choose RACE order-ROUND SEAT 1`. Round numbers start at one. A swap changes the listed order until a later swap. The default in each subsequent round keeps the current order. In race 4 older horses skip round 1. In race 7 maidens start three fields ahead. No cards trigger from this initial setup. With fewer than two entries, cancellation occurs before fees, wagers and premiums. A cancellation counts as a scheduled start for sickness expiry. The optional game-profile line `cancel-income scheduled` applies debt interest and bond coupons when fewer than two horses register. This is the default. Select `cancel-income none` to skip both payments on a pre-start cancellation. The same selection feeds normal play, training and the public tournament search. In both cases the abandoned-race profile pays interest and coupons after a race that started. If all horses withdraw, stakes are refunded while entry fees are retained.

Trades use bank inventory and quoted prices. Public-bank reinsurance funds insured claims and the insurer contributes the historical surcharge. A star-jockey service commission is deducted from the prize. On a forced sale, the fixed policy liquidates the first legally sellable inventory slot. When the bill still cannot be paid, the transfer pays zero and the seat exits. Other seats continue, passing the starting turn clockwise among survivors. An exited seat has no future decisions and cannot win. The engine tracks cash and debt at exit for accounting. See [bankruptcy conventions](BANKRUPTCY.md). Owners, personal bets, accepted betting tips and Toto all settle against the same race result before interest. Horse values change after a win. New race setups reshuffle available cards independently, retaining a still-active sickness card. Active red tips are released after settlement. Final wealth uses net debt, historical ordinary Toto dividends and residuals to the largest shareholder(s), and excludes jockeys.

The photographed color strip is removable. This profile uses the rows physically aligned top to bottom in that photograph. Its printed stake amounts and colors are listed below.

| Race | Stake per selected color | Colors |
|---:|---:|---|
| 1 | 1,000 | all |
| 2 | 1,000 | black, white, yellow, red |
| 3 | 1,000 | blue, white, yellow, red |
| 4 | 2,000 | black, white, red |
| 5 | 3,000 | blue, black, yellow |
| 6 | 2,000 | black, white |
| 7 | 3,000 | red, blue |
| 8 | 5,000 | yellow, red |
| 9 | 10,000 | white, yellow |
| 10 | 10,000 | blue, black |

The historical prepaid stakes need no deduction from the current pot. The opening balance is a mandatory input. See the rule provenance register for edition differences and open cases.

If the winning color has no live personal bet, held tip or matching Toto bet, its multiplier cannot affect a payment. Finished races report the applicable multiplier, including zero. Abandoned races follow their separate refund rule.

Use `toto-strip as-laid` to select the aligned rows above explicitly. The optional line `toto-strip upright` rotates only the photographed color strip through 180 degrees. Race ten then covers all colors and the physical stake column stays fixed. `toto-strip historical` selects the independently photographed earlier Danish chart for a comparison. Its chart covers every color for races 7–10. Neither alternate is certified as the obligatory 2023 chart. [Historical Danish chart](https://boardgamegeek.com/image/2009227/jagersro)

For a management or cancelled-final input, an optional `exited 2` row identifies an already bankrupt seat by its zero-based seat number. Supply its frozen cash and debt in the usual seat row, with zero shares. Only surviving seats may occur in the management order. A replay from an opening determines eliminations from the payments and sales it actually reaches.
