# Two rule choices can change the winner on reached game histories

The timing of interest on a cancelled race can change the winner **after all three players have made their final choices**, even if the first nine races ran normally. Consequently a solver using the existing evidence needs a named rule on this point to certify the payoff of every legal continuation. Neither example below establishes that equilibrium play visits that history or that selecting a different rule necessarily changes the opening equilibrium value.

## Interest on a cancelled Derby

Starting from shuffle seed 3696, the three stables receive Tristan, Rigoletto and Figaro. Seat 0 starts. The three fixed `horses` policies supply reproducible legal decisions and draw histories until the last entries. Races one through nine have normal finishes. Their winners are Tristan, Figaro, Orkan, Rapid, Comet, Comet, Caruso, Whispering and Isolde. In race ten only seat 1 registers Rapid. A single entrant cancels the race under historical Danish special provision 6. No payouts on personal bets or a winning Toto color arise. The as-laid strip produced a 130,000 kr. pot, with no shares in player hands. The model holds the treatment of this pot fixed across the two calculations. [Input](../data/edition-cancellation.game) · [Machine result](../benchmarks/edition_cancellation.json) · [Historical Danish rules](https://spilregler.dk/derby/)

| Stable | Cash before settlement | Debt | Board interest | Wealth if no scheduled interest | Wealth if interest accrues |
|---|---:|---:|---:|---:|---:|
| 0 | 4,000 | 40,000 | 5,000 | **10,000** | 5,000 |
| 1 | 4,700 | 18,000 | 2,000 | −2,300 | −4,300 |
| 2 | 1,400 | 24,000 | 3,000 | 9,400 | **6,400** |

All values are kr. The left-hand side and the three interest rows come from the model balances and the supplied Lånekasse photograph. Debt added through mechanical emergency borrowing offsets the same cash received in net wealth. No player has a forced-sale choice, and all three survive. Each paid estate equals the corresponding unpaid estate less that player's interest. The winning utility changes from (1,0,0) to (0,0,1). Seat 2 made the final registration decision. Declining guarantees a unique win under scheduled interest and attains the maximum primary utility of 1. Under the no-interest rule, the identical move guarantees a loss. The values of entering one or two eligible horses are unresolved under rational opposition. Even charging the 2,000 kr. entry fee to the sole entrant would reduce only seat 1's estate under the two profiles. Seat 1 can pay the fee and its interest in cash. This competing interpretation of the fee leaves both winners intact.

The 2023 photograph labels interest payable after each race. Its ten-race programme gives the Derby entry fee and eligibility. The historical Danish rules put interest in *Efter løbet* and specify cancellation for one entrant. They do not say whether that cancelled date counts as a race for the interest instruction. Historical Swedish materials distinguish cancellation before racing from abandonment after all horses exit. The latter has specific refund provisions. The source text for abandonment does not resolve interest in a pre-start cancellation. [Danish rules, first race §13 and special §§6–7](https://spilregler.dk/derby/) · [Alga historical booklet](https://algaspel.se/wp-content/uploads/2023/10/jagersro_se.pdf)

## Debt at terminal scoring

Seed 22 supplies a second independent fixture. Races one through ten finish normally. All three stables remain eligible. Economic net worth gives seat 0 a 25,600 kr. lead over seat 1. Revaluing the very same assets, cash and debts without subtracting outstanding principal gives seat 1 a 46,400 kr. lead over the joint runners-up. All intermediate interest payments remain as played. [Input](../data/edition-estate.game) · [Machine result](../benchmarks/edition_estate.json)

| Stable | Net estate | Unpaid principal | Gross estate |
|---|---:|---:|---:|
| 0 | **44,400** | 18,000 | 62,400 |
| 1 | 18,800 | 90,000 | **108,800** |
| 2 | −37,600 | 100,000 | 62,400 |

Debt deduction is the project's default and the natural economic meaning of wealth. Gross valuation is a sensitivity test of a literal list of assets. The historical Danish §16 and older Swedish *Vem vinner?* list horses, companies, bonds and money. Neither passage explicitly instructs the players to add back loan principal. Neither gives a target-edition worked example of an outstanding loan. A 2023 terminal-valuation paragraph or worked example would settle this reading. [Historical Danish](https://spilregler.dk/derby/) · [Historical Swedish, p. 4 in PDF order](https://algaspel.se/wp-content/uploads/2023/10/jagersro_se.pdf)

## What the sources establish

The player's confirmations settle zero payout on unmarked odds, the ordinary ten-percent share interest and final residual to the largest shareholder, and continuation by the other players with an unpaid bill after bankruptcy. The supplied 2023 photos give the interest brackets, setup, denominated markers, ten race programmes, principal horse-card evidence, all thirty Chance explanations and the physical Toto schedule. Setup expressly permits substituting the other Toto colour programme to vary play. It is an opening parameter visible to the players. Changing that parameter is unnecessary for either comparison. [2023 rule evidence register](RULES.md)

The Danish publisher describes the revised edition and displays product art. The Danish historical rules tell each stable to place markers on its panel. They specify movement order separately. A Swedish online guide contains turn-taking language, but describes a 26-Chance-card set. The Danish 2023 box has 30. The guide therefore cannot certify when Danish bets become binding. Targeted Danish and Swedish searches for interest and cancelled races returned historical sources or actual horse racing. The 2023 video was identified but no readable target-edition page, transcript or verifiable ruling on those cases was obtained. [Publisher](https://gameplaypublishing.com/derby/) · [Swedish guide](https://spelregler.info/jagersro-spelmanual/) · [Danish box](https://cdn.shopify.com/s/files/1/0633/9929/7245/files/202355_prod_3.jpg?v=1756123283) · [2023 Danish video](https://www.youtube.com/watch?v=dYgpVzTLKas) · [Additional searches](SOURCE_FOLLOWUP.md)

## Reproduction

Run from the project root using the pinned compiler. The second executable can also be any current build of Main. The Roc program reconstructs the shared prefix, checks that both profiles settle every prior cancellation identically and only accepts final cancellation results when the transaction engine returns fully settled states directly. The Python check independently reads the normal play history, checks the interest-table arithmetic and compares both compiled outputs to the recorded fixtures.

```sh
scripts/roc build --opt=speed --output=.build/edition-witness src/EditionWitness.roc
scripts/roc build --opt=speed --output=.build/edition-main src/Main.roc
.build/edition-witness cancel data/edition-cancellation.game
.build/edition-witness estate data/edition-estate.game
python3 tests/verify_edition_witness.py .build/edition-witness .build/edition-main
```

To replay the competing cancellation ruling through the ordinary game, append `cancel-income none` to the cancellation fixture and run `./derby play` on that file. The default is `cancel-income scheduled`. The independent check exercises both choices on exactly the same normal-play event history.

Both fixtures use a zero opening pot, the as-laid strip, strict zero on unmarked odds and the conditional rules in the [game profile](GAMEPLAY.md). A seed records one reachable trajectory of the model. The exactness here applies to the two terminal payoff evaluations for each recorded history. It does not attach a frequency or an optimal opening policy to either history.
