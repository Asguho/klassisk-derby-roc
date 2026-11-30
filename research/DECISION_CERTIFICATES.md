# Certified decision tables

`./derby actions FILE` gives one row per legal choice in the current menu. The numerator and denominator strings are signed decimal integers. Divide the win numerators by `win_denominator` for probability and apply the same division to the delta numerators, then multiply by 100 for percentage points. Divide the wealth numerators by `wealth_denominator` for kroner. Every row describes the acting seat. Exact rankings use these integers before any decimal conversion.

## Observed race-ten decision

The live trainer and the replay solver reach the same race-ten decision by two different inputs. The trainer consumes 193 public answers to entry, management, bets, powers and card decisions, including the answers in the earlier nine races. The checkpoint starts from the same game profile and replays the named policies through event 47 of the tenth race. Both stop when seat 2 may move either Caruso or Tristan first in round 13, with both horses on field 30. Conditional on the observed history, remaining draws use the public deck posterior. [Live training transcript](../data/decision-live-exact.game) · [Checkpoint](../data/played-final.game)

| First horse | Probability seat 2 wins the tournament | Difference from Caruso | Expected final wealth |
| --- | ---: | ---: | ---: |
| Caruso | 4,291 / 18,720 | 0 pp | 171,881.95 kr. |
| Tristan | 14,111 / 14,560 | +73.9942 pp | 171,510.82 kr. |

Both action tables settle every continuation relevant to the decision in 4,854 financial search nodes, including the comparison root. Seat 2 maximizes its win probability by moving Tristan first. Its expected wealth falls by approximately 371.14 kr. The continuation assumes public sequential choices where each actor maximizes its own win probability, then its own expected wealth. This certificate applies to the specified profile of game rules. The configured policies generate the checkpoint history.

Run `./derby actions data/decision-live-exact.game` for the trainer and `./derby actions data/played-final.game` for the replay. The trainer tries at most 8,192 financial search nodes with depth 30 at a final in-race decision. Individual terminal settlements allow up to 10,000 post-race liquidation nodes. At a final forced sale the trainer searches up to 8,192 liquidation nodes across all current legal sale alternatives. If it cannot certify a move it uses its specified fixed-policy rollout comparison. Earlier live decisions currently use rollouts. The checkpoint accepts an explicit node and depth allowance and can return unresolved intervals.

## What certifies an action

Each action carries a win interval and, where available, an expected wealth interval for the acting seat. A lower win bound strictly above a rival's upper bound proves the first action better. Where those two endpoints coincide, the rival can at best tie on primary utility. In that case a strictly greater lower wealth bound certifies the first choice. Equal facing wealth endpoints also suffice when the chosen action has the lower index under the declared final tie convention. A reported recommendation must defeat every other legal choice by these comparisons. An unresolved overlap can leave the recommended ID null. A node-cut action retains its interval. The difference to the reference lies between the action's lower bound minus the reference's upper bound and its upper bound minus the reference's lower bound. Comparing the reference with itself gives exactly zero.

The search for a universal winner takes at most two linear passes through the menu. A universal winner defeats the incumbent when encountered and every later challenger loses to it. The second pass tests the incumbent against every row, so inconclusive pairwise comparisons cannot create a false certificate. For completed rows the lower index selects among actions with identical utility and wealth. `exact-conditional` requires point values for both primary utility and secondary wealth on every row; `certified-conditional` can identify the move while some numerical values remain unresolved. The exact integer endpoints govern both statuses.

## Other inputs

- Galop-only final suffix files expose both star-jockey fall decisions. Unexpanded chance-card, depth and budget frontiers carry full utility intervals. [Example](../data/jockey.final)
- Two-deck financial files expose public decisions including chance cards, nested transactions and forced sales. A pure chance event or terminal state produces an empty menu. These files use their own posted/settled tip convention in the payoff callback. Replay and live training use tournament settlement with the actual outstanding tips and bets.
- Terminal kernels enumerate every root marker allocation. The `best-response` mode evaluates each root action against two never-bet opponents. Public `sequential` mode evaluates rational contingent replies by both later bettors. The observed three-color test has 256 legal root allocations. Kernel rows must give the joint winner, odds and base wealth conditional on the lineup and under every proposed stake. The table rejects simultaneous kernels without a selected opponent strategy where a single action value would be ambiguous. [Kernel formats and equilibrium methods](BETTING.md)
