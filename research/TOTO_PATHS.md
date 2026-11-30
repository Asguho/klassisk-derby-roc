# The final Toto balance depends on participation and the color strip

**Hypothesis.** A syndicate pot near 400,000 kroner can arise from prescribed winning bets. The late races have large stakes. More entries can avert cancellations, and a strip that covers more colors can produce more gross winnings. Share purchases can also reduce the later balance through ordinary distributions on Chance 26–27. A lower final pot alone does not measure a shareholder's total return.

**Design.** Start each game with zero in the pot. Three identical seat policies choose cash preservation, share accumulation or horse acquisition. All three abstain from ordinary private bets, so changing the unprinted multiplier affects syndicate returns and potentially subsequent distributions and management. Use the same 512 held seeds per cell. First vary the unprinted gross multiplier while holding the photographed color strip in its displayed orientation. Next hold that multiplier at two and vary strip orientation or apply the earlier Danish chart. All other profile terms, including bankruptcies returning frontiers, are fixed. The reported balance is immediately before final distribution.

| Policy | Unmarked gross odds | Strip | Finished / 512 | Mean on finished paths | Median on finished paths | Highest finished balance | Finished at ≥400,000 |
|---|---:|---|---:|---:|---:|---:|---:|
| Cash | 0 | As laid | 510 | 49,098 | 25,000 | 325,000 | 0 |
| Cash | 2 | As laid | 510 | 52,820 | 30,000 | 327,000 | 0 |
| Cash | 20 | As laid | 510 | 86,314 | 40,000 | 488,000 | 2 |
| Shares | 2 | As laid | 511 | 44,539 | 25,000 | 406,800 | 1 |
| Horses | 0 | As laid | 379 | 166,522 | 132,000 | 563,000 | 17 |
| Horses | 2 | As laid | 379 | 170,797 | 134,000 | 563,000 | 18 |
| Horses | 20 | As laid | 379 | 209,267 | 185,000 | 595,000 | 37 |
| Horses | 2 | Upright | 379 | 253,071 | 254,000 | 606,000 | 56 |
| Horses | 2 | Historical | 379 | 298,393 | 307,000 | 670,000 | 82 |

With horse purchases, rotating only the strip increased the mean finished balance by 82,274 kroner. In both cells the same 379 seeds finished. With an identical multiplier and the as-laid strip, a 400,000 pot was observed in 18 finished horse-policy paths and one finished share-policy path. Assignment of player value depends on which shareholders held how many shares when any ordinary or terminal distributions took place.

**Effect of unresolved paths.** The finite test corpus contains bankruptcy frontiers, including 133/512 for the horse policy at multiplier two. Treating these as losses or excluding them could distort strategy comparisons. In these experimental profiles, pot additions come only from prescribed betting successes, and one winning color per race contributes at most 20 times its printed stake. Total printed stakes across ten races sum to 38,000. Thus any continuation satisfying those terms has a pre-liquidation pot in [0,760,000]. The observed mean *across all 512 seeds* lies between 126,430 and 323,852 for the horse-policy/as-laid profile. Corresponding bounds are 52,613–55,582 for the cash policy and 44,452–45,936 for the share policy. These are identification bounds for a fixed trial corpus. Sampling variability in a population of fresh games is additional.

**Result.** Horse-policy totals can exceed 400,000 under all three chosen unprinted-multiplier conventions. Published chart choice and purchasing policy materially change the balance distribution. The corpus does not establish a general value of buying shares early or an equilibrium expected pot. The useful next comparison is a matched buy-or-pass decision at the same solvent management state, including ordinary and final dividends and the opponent who can buy the share if it remains available.

Reproduce using `scripts/toto-study`. It builds the Roc tournament once and runs 7,680 trajectories. Every row with status, races completed, pre-liquidation syndicate balance and shares sold is preserved in compressed CSV. The summary covers all fifteen cells. [Full summary](../benchmarks/toto/summary.json) · [Tournament profile](GAMEPLAY.md) · [Danish historical Toto table](https://boardgamegeek.com/image/2009227/jagersro)

![Share of completed games reaching each final syndicate balance for three purchase policies and three color strips](../benchmarks/toto/balance.png)

The dotted line marks 400,000 kroner. Each curve describes completed paths only. Render with `python benchmarks/toto_plot.py` after generating the study CSVs.
