# Bankruptcy in three-player Klassisk Derby

**When a stable has reached its loan limit, sold its assets and still cannot pay, the other two players continue and the bill remains unpaid.** The player confirmed this for the target game. The unpaid bill gives its recipient no entitlement to an immediate bank-funded substitute payment. Details of the estate, mid-race pieces and multiple defaults still require a target-edition ruling.

## Evidence and its scope

| Authority | What it establishes |
|---|---|
| Player ruling for the target edition | The precise question was, “When a player reaches the loan limit, sells everything and still cannot pay, do the other two players continue, and what happens to the unpaid bill?” The answer was, “The other players continue and the bill remains unpaid”. |
| Target loan-board photo | The last ordinary principal balance is 100,000 kr. It has an 11,000 kr. interest charge per race. The lender's rule on a private-bank owner remaining debt-free requires separate handling. |
| Historical Danish rules and earlier official Swedish booklet | Both describe forced sales and departure if the player still cannot discharge the obligation. The Danish web transcription literally introduces this case as “over” 100,000, although it then prohibits further borrowing. The physical ladder ends at 100,000 and the Swedish print gives that balance as the limit. The historical paragraphs deal with the individual player. [Danish special provisions](https://spilregler.dk/derby/) · [Swedish historical booklet](https://algaspel.se/wp-content/uploads/2023/10/jagersro_se.pdf) |
| Target Chance page 10 and historical return rules | Sickness and stable-tip cards explicitly have a duration. Some sale opportunities exclude sick or participating horses. H15 normally returns an expired card to the bottom. These rules describe normal play and make the timing of a bankruptcy during a race consequential. [Chance provenance](CHANCE.md) · [Historical return rule](https://spilregler.dk/derby/) |

## Remaining conventions

| Event | Consequence fixed by the ruling or the preceding rules | Detail to identify when comparing implementations |
|---|---|---|
| A player can sell enough | Continue paying without eliminating that player. | Choice of sale and order of multiple obligations can change which assets and cash remain. Existing separate transfers already posted on the ledger remain distinct from the failing transfer. |
| The first unaffordable transfer | The two remaining seats continue and the bill remains unpaid. | The implemented economic convention can treat the transfer as indivisible. Applying leftover cash pro rata, tracking a future receivable or cancelling other transfers on the same card are separate questions. |
| Remaining estate | Permitted forced sales precede exit. | Determine whether a locked racing horse, sick horse or otherwise non-saleable title goes to the bank, remains unavailable, or survives until its restriction expires. Distinguish the estate's cash and principal balances recorded for audit from wealth eligible to win. |
| Mid-race exit | The other players continue the game. | Decide who owns already-registered entrants, whether they withdraw immediately, which running order applies afterwards and what happens if none remain. A player leaving is distinct from all horses withdrawing after the race begins. The latter historically refunds ordinary bets and retains entry fees. |
| Cards and escrow | A card held by a horse or player remains part of its physical deck. A stake already moved to escrow has a recorded source. | Track the release order of held Galop cards, outstanding Chance sickness and protected race-end tips. Dropping a held card, duplicating its return, or silently paying a forfeited stake to a surviving seat changes subsequent play. The target ruling does not specify refunds, forfeiture or transfer of the right to a tip. |
| Future turns and income | Both remaining players retain their own decisions. | Starter rotation, incoming receivables on already-issued invoices, future company remittances, shares and Toto residue can differ according to when titles are made available. |
| Further failures and scoring | An exited player no longer chooses actions under the historical exit rule. | If a second seat fails, the timing of a sole survivor's victory and its final-wealth tie-break are unresolved. If all seats fail through a shared obligation, neither printed evidence nor the player's answer supplies a recipient for the winning point. A strict evaluator can leave the case unresolved. Assigning one third to all players or awarding the last processed seat amounts to a new convention. |

## Continuation profile used for implementation

The economic and race implementations adopt the following conventions to turn the confirmed rule into executable transitions. These choices are model assumptions wherever the table above leaves an issue open.

- Keep previous transfers and the proceeds of completed compulsory sales. At the first transfer the player cannot meet, post zero against that invoice. Mark the seat eliminated. Skip remaining quoted transfers involving the eliminated player. Later obligations on a company refer to its new owner. Keep cash and debt in the accounting record and exclude both from the winner comparison.
- During a live race, a horse currently racing or sick is ineligible for a compulsory sale. A healthy, idle horse is eligible. Once the race finishes, a healthy former runner can be sold to meet a post-race bill. A sick horse remains restricted until its condition expires.
- With no eligible sale left, the debtor can fail while still owning valuable horses. On exit, restricted titles revert to the bank without sale proceeds. A still-running horse withdraws immediately and a sick horse retains its condition. The remaining slots keep their order and waiting conditions are reevaluated. One remaining runner continues toward the finish. Withdrawal of every runner abandons the race. This treatment of an asset-rich debtor is the model's interpretation of “sells everything” as selling everything eligible at the time of the bill.
- A withdrawn runner returns its held blue cards in ascending card ID, processing simultaneous withdrawals by slot order. Settle pending card effects with transfers to or from an eliminated seat skipped. Hold a departed stable’s accepted tip until normal tip settlement and transfer the escrow to the bank. Preserving the deck inventory and escrow balances is required in all cases. The chosen re-entry order and forfeiture destination are explicit conventions.
- At final settlement rank surviving seats only. A sole survivor wins even with negative wealth. With no surviving seat the model reports an unresolved final result. No winning probability should be imputed by the order in which a global bill happened to be posted.

The holdout study calculates a narrower, explicitly conditional consequence. When an archived frontier identifies a single exiting player, assigning that seat zero leaves one unit of winning utility to the other two together. It does not allocate that unit between them or establish the balance sheet after the exit. [Holdout bounds](EXIT_SENSITIVITY.md)


## Reached final settlements

The exact final-state evaluator reproduced the replayed wealth and utility vectors for all four previously blocked games. The seed and final race event count determine each public checkpoint. Run `played-final` with first line `checkpoint STEPS 0 100 verify`, second line `game SEED 0 strict` and third line `policies cash shares horses`. This checks settlement once the race result is known. [Four checkpoints and results](../benchmarks/bankruptcy-terminal.json)
