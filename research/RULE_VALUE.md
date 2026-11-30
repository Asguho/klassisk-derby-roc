# How to evaluate a shortcut at a particular decision

Let B denote the conditional probability of winning after the named reference action, R the same probability after the rule's action, and O the highest value among all legal actions. All three use the same information, future opponent model and ordering of turns. Terminal ties receive their share of winning utility. We first compare winning probability, then expected final wealth for an exact tie.

We use **R ≥ B + 0.9 (O − B)** for the player-facing claim “retains 90% of the advantage”. A different interpretation, R ≥ 0.9 O, is easier when the player was already likely to win. At B = 0.80, R = 0.90 and O = 1.00, the latter passes while the former retains just half the improvement. Also report regret O − R in percentage points. If B = O, there is no opportunity to improve on the baseline in this position. A worse move still incurs regret. For a fixed set of weighted positions we use the ratio of the sums of the improvements, preserving regret even in cases where the reference was optimal.

## Check a move from an existing exact table

```sh
./derby actions data/played-final.game | scripts/check-rule-value 1
./derby actions data/played-final.game | scripts/check-rule-value 0
python3 tests/verify_rule_value.py
```

The first command certifies both 90% thresholds for moving Tristan first in the reached round-13 decision. The second reports that moving Caruso first falls below both thresholds. This is exact against rational public continuation under the replay profile. A table of estimated rollouts has sampling error and the command rejects it as input for a numerical certificate.

For interval-valued actions, test every rival A. The needed inequality is R − 0.9 A − 0.1 B ≥ 0. Group coefficients for repeated physical action IDs, insert lower interval endpoints for positive coefficients and upper endpoints for negative coefficients, and test the resulting lower bound. If all pass, this is a mathematical certificate. If some competitor's upper margin is negative, the target is impossible. Otherwise the bounds leave it unresolved. For the second target, omit the B term. The checker uses rational integers and reports bounds for the actual probability and the regret. Its tests compare every verdict against the corners of 648 small interval menus, including choices identical to the reference. [Checker](../scripts/check-rule-value) · [Verification](../tests/verify_rule_value.py)

## Why several good shortcuts do not automatically make a near-perfect policy

Against *fixed* opponent policies, let V* be the focal player's best-response value. Its expected loss under a candidate policy equals the expected sum, along the candidate's own paths, of V*(s) minus the best-response continuation value after its chosen action at s. This follows by telescoping consecutive V* values and taking conditional expectations. Consequently, error bounds at every reached decision, weighted by actual visit probabilities, can upper-bound full-game regret. Tests confined to selected late positions omit earlier decision errors and do not establish those visitation probabilities. If independently rational rivals also change how they respond, the fixed-opponent argument needs a new continuation analysis. A local certificate in the three-player game uses the actual multiplayer backward induction at that position.

## Coverage

* The final-tip study scores every tested move against its exact value and repeats the experiment on a fresh 8,192-position bank. [Study](SIMPLE_TIPS.md)
* The terminal betting study compares a short menu against every physical allocation under its stated opponent and exposure model. [Study](SIMPLE_BETTING.md)
* The final share study evaluates the best legal transaction in finite two-outcome suffixes. [Study](SIMPLE_TOTO.md)
* Management and insurance use paired complete-game continuations from a supplied state. Whole tournaments rotate seats and fix both opponents. These compare policies and test where a simple shortcut fails. [Management](SIMPLE_MANAGEMENT.md) · [Insurance](SIMPLE_INSURANCE.md) · [Tournament](SIMPLE_TOURNAMENT.md)

## Measured 90% target against a named ten-race benchmark

On the fresh checklist opening bank, define B as the cash policy, R as the hand-playable split-markers checklist, and O as protect-lead, which was selected as the strongest of the six original controls in a separate pilot. Here O is a benchmark and can be beaten. Treat both opponent pairs equally for the pooled result. On each held deal, pair all three focal policies and both opponent pairs before averaging. The observed gain over cash was 26.79 points for the checklist and 25.10 for protect-lead, or 106.72% of the latter. A number above 100% is possible against a fallible reference.

We tested the mean paired contrast R − 0.9 O − 0.1 B in each pair and their equal mixture. Its mean in percentage points was +4.61, +3.78 and +4.20 respectively. The simultaneous one-sided 95% lower limits were +0.55, −1.31 and +1.06 points. The data clear the 90% target for the equal mixture and the cash/horse pair. The second pair alone is inconclusive. This is an explicit quantitative comparison with the tested policy; an unrestricted best response or a multiplayer equilibrium could have higher value.

For reproducibility, each consecutive group of three held deals covers all seats. Under independent random blocks, a block-averaged contrast X is bounded in [−1,1]. Under the null E[X] ≤ m, each factor 1 + k(X−m)/(1+m) has expectation at most one. Multiply over independent blocks, mix the six preset values of k, and invert at family-adjusted 0.05/3 per contrast. Interval interpretation depends on the pseudorandom independent-block model. [Computation](../benchmarks/simple_policy_target.py) · [Results](../benchmarks/simple-policy-target.json)
