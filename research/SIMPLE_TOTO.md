# What one extra Toto share does to the scoreboard

**Count how many shares you would have relative to both opponents after the transaction.** If a last share breaks a tie or creates one, calculate the leftover pot as well as the ordinary 10% dividend. If you already lead outright and will still lead, the extra share cannot add a krone to your total final payout. If selling a surplus share leaves you the sole leader, the sale adds 6,000 kr. to your final wealth without reducing your final payout. These two statements hold even with rounding. They assume the other holdings stay fixed and no ordinary distribution or further purchase intervenes. Earlier in a game, rivals may catch you and cards 26–27 can pay the extra share before liquidation.

## Quick table at a 40,000-kr final pot

You are the first number in each share count. The table compares buying a bank share for 6,000 kr. with passing. Other assets and horse outcomes are fixed.

| Shares before | What buying does | Extra pot paid to you | Change in your own net wealth | Change in your lead over seat 1 |
|---|---|---:|---:|---:|
| 0 / 0 / 0 | You become the only holder | +40,000 | +34,000 | +34,000 |
| 0 / 1 / 0 | You catch the leader | +20,000 | +14,000 | +34,000 |
| 1 / 1 / 0 | You break the tie | +16,000 | +10,000 | +26,000 |
| 0 / 2 / 0 | The same opponent stays in front | +4,000 | −2,000 | +2,000 |
| 2 / 1 / 0 | You stay the sole leader | 0 | −6,000 | −6,000 |
| 0 / 1 / 1 | You create a three-way tie | +13,333⅓ | +7,333⅓ | +14,000 |

**A share can win the game while making you poorer.** Suppose the pre-Toto estates are (49,000, 10,000, 0) and the shares are (0,2,0). Without the purchase you lose 49,000 to 50,000. After buying, you win 47,000 to 46,000. The 4,000 dividend you picked up came out of your closest rival’s residual. Check the third player's total as well. The change in score against another minority holder is only your own net increase. [Engine settlement](../engine/Toto.roc) · [Terminal objective](../engine/Scoring.roc)

For a final pot divisible by 1,000 and at least 10,000, a purchase that leaves the buyer below a **single** leader moves 10% of the pot from that leader to the buyer. It improves personal wealth above 60,000 kr. and improves the gap to the leader above **30,000 kr.** Either condition says how a score moves. Whether someone crosses either rival's wealth depends on their starting margins. If **two other players share the lead** and remain tied, each pays half of the displaced residual. Their individual gap thresholds are 40,000 kr. The exact procedure below also handles holdings close to ties or too many shares issued for the proposed buy to be legal.

## Exact pencil calculation at the last opportunity

1. In a particular finish, take the balance **after** all scheduled receipts and earlier distributions. At 10,000 or more, set each ordinary payment to 10% of the balance times that player's share count, rounded down to the nearest 100 kr. Below 10,000 the ordinary payment is zero.
2. Subtract these payments from the pot. Give the remainder to the largest positive holder, split equally among tied largest holders. If there are no shares, nobody collects. A zero pot distributes zero. The engine rejects negative pot inputs.
3. Add players' cash, marked horses, companies and bonds and subtract debt. Add their respective Toto payouts. A share expires at settlement and carries **no 6,000-kr resale value** then. For the buy scenario, deduct its 6,000-kr cost once. For a sale, add the sale proceeds.
4. Compare your score to **both** surviving rivals and repeat for every plausible finish. Weight wins by those finishes' probabilities, including the proper fractions for ties. This preserves the correlation between the winner's prize and the same color's syndicate return. In a final race with only two possible finishes, these calculations amount to two rows on paper.

The invariance for a sole leader follows immediately. That player's total is the pot less the two rivals' ordinary payouts. Neither rival's share count changes with the leader's purchase or sale, so their payouts remain the same. At a tied lead the residual is divided among the tied participants, so breaking a tie can change payouts substantially. If all ten shares are held, there is no bank share available to buy. If exactly one remains and a rival could buy after you pass, evaluate that continuation separately. Preventing a purchase has a value only if it changes a rival's eventual action or payoff.

The article and engine use a historical rounding/low-pot profile for final settlement. Per-share rounding can give different results with irregular balances. An option suppresses the residual below 10,000 altogether. For example a sole holder of a 9,900-kr pot receives 9,900 in the default and zero in the alternative. Recheck a close final score with the table rule your group uses. [Rules and source confidence](ECONOMY.md) · [Financial assumptions](RULES.md)

## How much to pay to deny a rival

A final bank share is available at (3,3,3). At a 100,000-kr pot, if **you** buy, your final payments net of the purchase are 34,000 versus 30,000 and 30,000. If **seat 1** buys instead, you get 30,000 versus their 34,000 and seat 2’s 30,000. Your relative position against seat 1 changes by 8,000 across those two paths. If they would pass, the reference changes again to 33,333⅓ each. At 40,000, buying the same last share yields 10,000 after cost versus their 12,000. Do not assume an opponent will take the share if buying hurts them. When all ten shares will be issued, ownership of four can command much less extra cash than ownership of two in a thinly subscribed syndicate.

## Comparing a minority share with a bond

If buying leaves you below the largest shareholder, a share pays one extra ordinary dividend and reduces the leaders’ residual by exactly that amount. Assume the big bond can be bought and pays its last 5,000-kr coupon. If **every possible final pot is at least 110,000 kr.** and no earlier ordinary distribution is pending, the share pays at least 11,000 gross in every finish. After its 6,000 price it earns at least the bond coupon, while every other player’s payout stays the same or falls. This proves the share weakly dominates the bond for winning chance and expected wealth. Rounding the entire holder’s entitlement to 100 kr. preserves the bound because the increase in the rounded payout is at least the increase rounded down. If both actions have the same winning probability, selling or passing also yields no more personal money in this case. The current balance is a valid lower bound in the particular two-finish experiment below. Earlier dividend cards can bring it down. Other interesting investments or later purchase opportunities may change the choice.

## Can a human rule keep 90% of the available gain?

The test fixes the actual Chance-10 endgame described in the investment experiment. Two equally likely finishes award different prizes, horse appreciation and a correlated 200,000 or zero Toto receipt. The actor can make one legal transaction; all players survive, the bond is available, and no further red card or rival share purchase can intervene. The third player holds a horse but zero shares. Five cash pairs × five initial pots × 55 possible share pairs with an unsold share give 1,375 cells. A second equally weighted grid changes all five cash pairs and all five initial pots. Those holdings and cash levels stress a known race continuation, not an estimate of how often people reach it from the opening. [Roc experiment](../src/SimpleTotoBench.roc) · [Shared exact race subgame](../src/InvestmentStudy.roc)

The original share-count rule buys to reach a tie or take the lead (including the first share), sells when still sole leader after selling, and otherwise buys the 50,000-kr bond. After the first grid revealed missed minority purchases at large pots, the refined rule adds one condition: **if you would still trail, buy the share instead of the bond when the guaranteed final pot is at least 110,000**. This condition follows from the dominance proof above. The challenge grid was constructed before evaluating that revised rule there. The wealth-only comparison selects the action with the largest expected final wealth, breaking wealth ties in fixed action order.

| Result | First grid | Separate challenge grid |
|---|---:|---:|
| Pass, average game-winning utility | 56.36% | 50.51% |
| Highest possible average | 63.33% | 59.13% |
| Share-count rule, average | 62.56% | 58.29% |
| Refined rule, average | **62.93%** | **58.73%** |
| Wealth-only rule, average | 62.75% | 58.29% |
| Share-count rule, improvement kept over pass | 341/383 = 89.03% | 214/237 = 90.30% |
| Refined rule, improvement kept over pass | **361/383 = 94.26%** | **226/237 = 95.36%** |
| Wealth-only rule, improvement kept over pass | 351/383 = 91.64% | 214/237 = 90.30% |

All probabilities on these finite grids come from complete search and independent rational verification. There is no sampling interval within the grids. Improvement kept is the difference between the rule and pass divided by the difference between the exact best and pass, after averaging each over the same 1,375 positions. It does not establish an opening win rate. The refined rule matched the best chance in 1,364 positions on *each* grid and matched both win chance and the expected-wealth tie-break in 1,182/1,375 and 1,188/1,375 respectively. Its 11 losing comparisons per grid each cost 50 percentage points. A different distribution concentrated near those cash thresholds would give much worse average results. [First grid with every decision](../benchmarks/simple-toto.csv) · [Separate challenge grid](../benchmarks/simple-toto-challenge.csv) · [Independent audit](../benchmarks/simple_toto.py)

**When to check the arithmetic.** In the challenge grid, all eleven misses had a rule-selected action that lost in *both* possible finishes. When the default gives you no path to win, check the share, sale and bond in each finish before committing. That test triggers in 296/1,375 first-grid positions (21.5%) and 383/1,375 challenge positions (27.9%). Rechecking only those positions recovered every lost win on both grids. The trigger itself does not certify other families of positions. For example, with cash of 74,500/29,300/0, shares of 0/1/0 and a current pot of 8,700, buying a share to catch the leader gives you 144,350 expected final wealth but zero wins. The bond gives you 101,000 expected final wealth and wins in the white-horse finish. In that finish your post-prize estate gains a 5,000 coupon, whereas buying uses 6,000 to divide the still-small pot. In the black-horse finish the 200,000 syndicate credit comes alongside the rival’s 100,000 first prize. The extra wealth in that losing finish cannot substitute for a win. This is an observed failure of the rule even though it cleared the 90% aggregate target.

The independent verifier additionally checks 2,420 fixed-pot comparisons across all 220 legal triples of share counts admitting one bank purchase. The two grids each needed about 7.2 CPU seconds in the native Roc speed build, excluding compilation. Wall times were 11.4 and 14.9 seconds when run concurrently, with about 8 MiB peak RSS per process. A different deck state, unpaid obligations, another transaction, or a shortage of bonds requires reevaluating the menu.

## Reproduce

From the project root, these commands reproduce the concrete 40,000-kr minority example.

```sh
./derby settle 49000 10000 0 40000 0 2 0
./derby settle 43000 10000 0 40000 1 2 0
```

The winning-utility vectors in sixths are (0,6,0) and (6,0,0). Final wealth is likewise reported in sixths of a krone. See the [two-outcome investment experiment](INVESTMENTS.md) for a complete last-transaction search where the prescribed Toto bet adds 200,000 kr. to one possible finish and zero to the other.


To rebuild the decision grid and audit its action values:

```sh
scripts/roc build --opt=speed --output=/tmp/derby-toto-control src/SimpleTotoBench.roc
/tmp/derby-toto-control grid > benchmarks/simple-toto.csv
/tmp/derby-toto-control challenge > benchmarks/simple-toto-challenge.csv
python3 benchmarks/simple_toto.py
```
