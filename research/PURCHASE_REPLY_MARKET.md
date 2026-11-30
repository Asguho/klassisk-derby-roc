# Rival purchases after a race-two acquisition

The first manager in this reached game can pay cash for a second horse, a company, a star jockey or a Toto share. The experiment gives each rival a chance to buy what remains. Its outcome is each player's eventual share of the win after race ten. Tied winners split that win equally.

Opening seed 194 dealt seat 0 Tristan, seat 1 Isolde and seat 2 Figaro. Isolde won the first race. Before the first management action of race two, seat 0 has 10,000 kr. and owes 2,000 kr. Seat 1 owns Isolde and Caruso, has 2,700 kr. and owes 4,000 kr. Seat 2 owns Figaro and Orkan, has 4,200 kr. and owes 4,000 kr. The Toto balance is 20,000 kr. and no player owns a share. Seat 0 acts first, then seat 1, then seat 2. This state precedes the repayment in the earlier horse-purchase study. [Replay](../data/purchase-replies-race2.training) · [Earlier comparison](HORSE_PURCHASES.md)

Every seat can pass or buy Rusch (4,000 kr.), Rapid (3,000 kr.), Vitesse (3,000 kr.), Galopstald (6,000 kr.), Trænertjenesten (10,000 kr.), a star jockey (5,000 kr.) or a share (6,000 kr.) if still available. An unaffordable purchase may be financed with one legal borrowing action, taken first. Buying directly ends that player's regular management phase. Unique titles disappear from later menus. For jockeys and shares the rule buys the first available physical copy. Seat 0 can buy all seven items. Neither rival can afford the trainer even after borrowing one row. Other purchases, sales, voluntary extra loans and repayments during this management phase fall outside the experiment.

For each possible pair of earlier actions, the Roc program assigns seat 2 the feasible action with its highest observed terminal winning utility on 96 common seeds. Seat 1 evaluates the resulting candidate replies on 192 new seeds and chooses its own best. Seat 0 evaluates the induced responses to its eight actions on another 256 seeds. In an exact sample tie the buyer's own total final wealth on resolved games breaks the tie, then the printed menu order. The study follows fixed shares, horses and cash policies, respectively, throughout the subsequent nine races, using the existing engine and its strict odds profile.

The final comparison uses 768 further seeds paired across actions and response policies. Both rivals passing is a counterfactual limited to the current management phase. At the fitted focal action, the final sample also tests deviations by each rival, holding its modelled continuation fixed. Simultaneous 95% intervals for paired differences allocate error across 40 comparisons and two bounding methods. They treat the seed generator as sampling independent continuations from this state. If the engine reaches its unresolved all-stables-bankrupt settlement, each seat receives a utility interval of [0,1]. Training ranks the lower endpoint; the holdout retains the entire interval. Multiple uses of a seed are paired observations and the number of simulated branches is not an independent sample size.

## Results

The restricted menu generated 312 legal purchase triples, eight seat-1 decision states and 52 seat-2 decision states. The simulator ran 62,720 continuations including repeated identical branches used for verification. The independently selected line was **seat 0 buys Galopstald, then each rival buys a Toto share**. On the untouched holdout its three winning utilities were **58.20%, 14.71%, 27.08%**.

| Seat 0 purchase | Fitted seat 1 → seat 2 replies | Seat 0 win with replies | Seat 0 win if both pass | Change vs buying Galopstald with replies, pp (simultaneous 95%) |
|---|---|---:|---:|---:|
| Pass | Share → share | 46.09% | 68.23% | −12.11 [−21.76, −2.29] |
| Rusch | Stable → share | 56.84% | 74.22–74.35% | −1.37 [−12.47, +10.01] |
| Rapid | Stable → share | 54.30% | 74.22% | −3.91 [−14.64, +7.24] |
| Vitesse | Stable → share | 50.91% | 68.10% | −7.29 [−19.22, +4.59] |
| Galopstald | Share → share | 58.20% | 75.78% | 0 |
| Trænertjenesten | Share → stable | 58.07% | 77.47% | −0.13 [−11.72, +11.34] |
| Star jockey | Share → share | 30.73% | 53.97% | −27.47 [−36.39, −18.27] |
| Toto share | Stable → share | 55.99% | 71.74% | −2.21 [−13.13, +9.09] |

Allowing the rivals to purchase reduced seat 0's winning chances for **every** focal action, by 15.76–23.24 percentage points on these seeds. Every simultaneous interval for this paired change excludes zero. For Rusch it is [−26.88, −7.35] pp, and for Galopstald [−27.68, −7.41] pp. The single unvalued holdout lies in the Rusch/pass/pass counterfactual. One additional seat-2 training continuation was unvalued. Every observed fitted line and every held-out rival deviation reached a scored terminal.

**The horse comparison remains close.** Rusch gained 2.54 pp over Rapid and 5.92 pp over Vitesse. Simultaneous paired intervals for those gains were [−7.99, +13.01] and [−4.25, +16.15] pp. After any of these horses was bought, the trained rivals bought the stable and a share. They did not switch to buying a substitute horse. The measured penalty from rivals acting therefore includes losing access to the stable and pressure from Toto ownership. This experiment does not identify a separate premium for denying Rusch to an opponent. Buying Galopstald instead of passing or buying a rider improved the holdout result with intervals above zero. Its numerical lead over the trainer, Rusch, Rapid, Vitesse and a share remains unresolved.

**Rival deviations.** After Galopstald, seat 1's share yielded 14.71% against the learned seat-2 replies. The closest alternative was Rapid at 8.59%; its paired change from buying a share was −6.12 pp [−14.28, +2.01]. After Galopstald/share, seat 2's share yielded 27.08%, followed by Rusch at 21.61%, a change of −5.47 pp [−14.75, +4.00]. All other observed deviations also lowered that rival's sample winning utility. The maximum interval endpoints allow gains up to 2.02 pp for seat 1 or 4.00 pp for seat 2, conditional on their tested decision states and continuation rules. Off-path rival replies were selected from smaller samples. The data support a market-response comparison in one early position; they leave open both exact optimal replies and later strategic deviations.

## Reproduce

From the project root, build the Roc experiment and run the Python verification/summary driver. The final run passed all 992 transitive Roc tests. The driver independently recomputes every empirical choice from integer payoff sums, verifies probability mass or an explicit frontier, checks unique titles and compares the selected path against an independent rerun on the entire holdout.

```sh
scripts/roc test src/PurchaseReplyStudy.roc
scripts/roc build --opt=speed --output=.build/purchase-replies-final src/PurchaseReplyStudy.roc
python3 benchmarks/purchase_reply_market.py .build/purchase-replies-final
```

[Independent summary and simultaneous intervals](../benchmarks/purchase_reply_market_results.json) · [Raw outcomes and branch fits](../benchmarks/purchase_reply_market_raw.json.gz) · [Roc calculator](../src/PurchaseReplyStudy.roc) · [Verification driver](../benchmarks/purchase_reply_market.py)
