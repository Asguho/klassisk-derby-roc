# When to take the late 1,000-kr stable tip

If a tip can flip the final standings, write down who wins the **whole game** after the next horse crosses, and again if it must wait. If a second horse can also be held up, include that second draw. Count each remaining card according to its physical multiplicity. Take the tip when its additional winning outcomes outweigh the wins its cost gives away. Count a two-way tie as half a win and a three-way tie as a third. Between equal winning probabilities, prefer the higher expected final wealth.

For example, suppose there are only two possible finishes left, neither followed by another transaction. In the favorite's finish you already lead both opponents by 2,000 kr. In the other finish you trail the leader by 300 kr. A 100-kr personal marker on the second color at a gross multiplier of five changes the two margins to +1,900 and +100. You now win in both. This example illustrates the same financial principle with a smaller regular marker. If the initial lead were only 50 kr, staking 100 would exchange one winning outcome for the other, and their relative probabilities would decide the bet.

## How many possible finishes need attention?

The comparison concerns a solvable late red-card choice between paying 1,000 kr on a specified color or passing. All three horses are near the age-two finish. Unknown galop cards contain finishing and waiting effects. Remaining deck order is sampled without replacement. The acting player has an earlier marker potentially outstanding, and the capacity to pay is guaranteed. The settlement includes the other horses’ prizes, changes in marked value, and the realized syndicate return, including any residual. The same joint outcomes score taking and passing.

The shortcut expands all legal possibilities for the first zero, one, two or three upcoming random draws, weighting them by their exact conditional probability. Beyond this, assume a +2 card at the next draw whenever it is available, otherwise use the first available card in printed-number order. Deterministic moves still use the actual rules. This approximates a finish after early waiting effects. It requires more arithmetic than simply naming a favorite. A separate oracle follows **every** draw to the finish and checks each action against the production financial search.

We tested the four fixed cutoffs on 1,024 new states, IDs 1024–2047, from the pre-existing calibration generator. Two-draw lookahead was the shortest of the four reaching 90% of available improvement over always passing. We then fixed that choice and tested it on 8,192 different states, IDs 60000–68191. Half the states target wealth gaps that can switch the winner, one quarter wider wealth gaps and one quarter exact tie boundaries. These are designed conditional positions. Their frequency in freely played games is unknown.

| Rule | Winning utility, first 1,024 | Share of improvement over pass | Mean regret, replication |
|---|---:|---:|---:|
| Pass every time | 46.21% | 0% | 14.64 pp |
| Always take the tip | 51.81% | 36.18% | 10.15 pp |
| Always assume earliest finish | 57.69% | 74.19% | 3.97 pp |
| Account for the first draw | 59.30% | 84.58% | 2.39 pp |
| Account for the first two draws | 61.49% | 98.70% | 0.1903 pp |
| Account for the first three draws | 61.69% | 100% | 0.00285 pp |
| Exhaust all remaining draws | 61.69% | 100% | 0 pp |

In the replication, passing earned 46.299%, the two-draw rule 60.749% and optimal play 60.940%. Thus the rule retained 98.700% of the available improvement over passing. It chose a strictly worse win probability in 86 of 8,192 states. Its worst error cost 25 percentage points. The third-draw refinement appeared perfect on the first bank, then made two primary errors on the second, including a 20-point error. Higher expected wealth selected the same action as always taking on the first bank.

For the preselected two-draw rule, the margin against the target in each state is the rule's utility minus 90% of optimal utility minus 10% of pass utility. It lies between −1 and +0.1. The empirical Bernstein lower bound computed separately in three strata and pooled at their design weights is +0.666 percentage points, with one-sided 95% coverage if pseudorandom states are treated as independent within strata. This certifies the target statistically for this state generator. Each constituent action value and the finite-bank regrets are exact for its subgame. Neither result bounds error at an arbitrary game position.

## Reproduce

Build the Roc study and recompute each bank from the repository root.

```sh
scripts/roc build --opt=speed --output=.build/simple-tip src/SimpleTipStudy.roc
.build/simple-tip 1024 1024 > benchmarks/simple-tips.csv
.build/simple-tip 60000 8192 | gzip -n > benchmarks/simple-tips-replication.csv.gz
python3 benchmarks/simple_tips.py
```

The source of the tests and the terminal oracle are [Calibration.roc](../src/Calibration.roc). Both share the physical transition implementation. The exact terminal checks establish the decision values under that implementation. [Two-draw shortcut](../src/SimpleTipStudy.roc) · [Holdout totals](../benchmarks/simple-tips-replication.json)
