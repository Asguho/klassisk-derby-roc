# How much can one stable gain by changing its opening policy?

A stable commits to an adaptive policy before the first horse deal. All three stables may choose independently. The policy can react to public positions throughout all ten races. Opponents can see actions as the game proceeds. The other stables' chosen policy labels are private. The current experiment measures opening deviations among four such policies. A stable that can switch strategy only in a particular reached position has additional opportunities beyond this test.

| Policy | Purchase behaviour | Personal betting |
|---|---|---|
| Split markers | Prioritize an affordable Toto share. Retain 2,000 kr. when choosing a repayment. Check for a winning cancellation at final registration. | With sufficient cash, split the four markers between the first two priority colours. Give Figaro priority in the level all-two-year-old lineup. |
| Protect lead | Share priority, plus a search for certain final race entry and in-race decisions. | Screen all legal affordable allocations with eight fixed forecast draws, then simulate the shortlisted stakes. |
| Company then shares | In races 2–5 prefer the trainer, then the stable company, when it leaves one entry fee and neither company is already owned. Use Protect lead otherwise. | Protect lead's calculation. |
| Horses | Buy the first eligible affordable horse in inventory order. | Pass. |

The source specifies every remaining tie and compulsory response. The private forecast used by an adaptive bettor assumes both other players are share buyers regardless of their true policy labels. A player's access to the simulator for forecasting does not reveal the live game seed. The model begins with a zero syndicate balance, applies confirmed zero payout outside printed odds, uses the pictured syndicate strip, charged interest and coupons at cancellations, and absolute seat order for invoices, and records unresolved terminal rules as unknown utilities. The existing source register details the other economic and racing conventions. [Policies](../src/SimplePolicyStudy.roc) · [Tournament rules and tests](RULES.md) · [Earlier paired benchmarks](SIMPLE_TOURNAMENT.md)

## Discovery and independent validation

The hypothesis is that a jointly chosen profile will be harder to improve upon than a checklist selected against one fixed pair. The experiment can reject a proposed profile directly if changing one player's policy produces a statistically positive gain on held-out deals. A small upper bound on the maximum tested gain establishes approximate stability within the specified policy class under the seeded engine's opening distribution. Payouts and personal wealth remain dependent on the same realized race.

1. Evaluate all 64 ordered pure profiles on the same 96 discovery deals. Record utility in integer sixths for each seat, final wealth in sixths of a krone, and the race number of any unresolved continuation.
2. For each seat consider all 35 independent policy mixtures in quarter increments. For each of the 42,875 product profiles compute the winning utility gain of every pure deviation. Independently randomized deviations are convex combinations of pure deviations and cannot exceed the largest pure gain. For an unresolved history use each player's possible utility interval [0,1]. Cancel mass shared between the proposed and deviating policies before applying that interval.
3. Select a product profile that minimizes the largest upper regret across seats. Resolve discovery ties by fewer policies in support and then grid enumeration order. This step uses integer arithmetic in Roc. A separate NumPy tensor contraction verifies the minimum, the number of zero-regret candidates and the selected candidate's score. The win objective is primary. This selection procedure and its certificate do not establish a lexicographic equilibrium for exactly tied winning probabilities.
4. Before fitting, create and save 8,192 independently drawn OS-random 64-bit opening indices. The mixer is a permutation of the 64-bit words. Reuse each index across every unilateral deviation and across baseline policies, integrating all products with nonzero weight. Compute the complete sampling results for the frozen candidate at prespecified prefixes 512, 2,048 and 8,192. The raw data are deposited in atomic 32-deal chunks and can be replayed by index.
5. For each player and alternative j, let s = 1 − weight(j). Each paired utility gain lies in [−s,s], because the baseline mass assigned to j cancels. For a missing paired outcome preserve the worst and best compatible contributions. For a mean-null E[X] ≤ m, the product over independent deals of 1 + λ(X−m)/(m+s) is nonnegative with expectation at most one under that null, for 0 < λ < 1. Average six such products and invert Markov's inequality on the lower endpoint and on the negative upper endpoint; a zero scale yields the exact interval [0,0]. Allocate 0.05 across two tails, twelve deviations and three scheduled reports. Taking maxima gives simultaneous 95% upper bounds on restricted regret. A separate 95% Hoeffding family covers the three absolute winning probabilities at the three reports. The statistical guarantees concern the uniform-seed Roc engine under its specified rules and average over the opening deal.

## The 90% question

A separate, one-sided test asks whether the candidate retains at least 90% of the **winning probability** attainable by any unilateral change among these four policies. For each seat and each pure deviation, compute the paired margin V(incumbent) − 0.9 V(deviation). Cancel common policy mass and bound unresolved outcomes conservatively. Invert the same nonnegative product test over the resulting interval, spending 0.05 across 12 comparisons and three prespecified reports. Nonnegative lower limits for every deviation certify the 90% criterion for that seat under the seeded model with the two opponent mixtures held fixed. This denominator is the best of the four policies. A claim about 90% of perfect play against unrestricted rational opponents would require bounds on all legal contingent deviations. [Direct comparison](../benchmarks/policy_retention.py)

## Reproduction

Run these commands from the checkout. A single driver holds a lock. Restarting resumes complete seed chunks. The manifest accompanies every report, so a checkout containing the data replays the same holdouts.

```sh
scripts/roc build --output=.build/overnight-policy src/SimplePolicyStudy.roc
scripts/roc build --output=.build/overnight-policy-fit src/PolicyClassFit.roc
scripts/roc test src/PolicyClassFit.roc
python3 tests/verify_policy_class.py
nice -n 8 python3 -u benchmarks/policy_class.py --until 8192
```

The new Roc tests cover the grid size and cancellation at uncertain frontiers. The differential harness checks a matching-pennies game that requires two seats to mix, a wholly unresolved game with a known minimax-regret grid choice, 72 full seeded paths against the existing single-seat scan, and exact interval coverage over every success count of 18 small Bernoulli experiments. The raw CSV columns are opening index, three utility numerators, three wealth numerators and frontier race. A nonzero frontier leaves six empty payoff columns. Each completed row's three utility numerators sum to six. [Roc fit](../src/PolicyClassFit.roc) · [Driver and statistical verifier](../benchmarks/policy_class.py) · [Differential fixtures](../tests/verify_policy_class.py) · [Report and checkpoint directory](../benchmarks/overnight-policy)

## Five challengers focused on purchases

The initial restricted class contains a horse-first policy whose betting also differs from its rivals. A separate comparison holds the Split markers checklist fixed and changes only regular management. Seats A, B and C may each deviate individually against both incumbent opponents. The two reference lines are the incumbent and the same seat using an unchanged Split markers policy. The latter isolates the changed purchasing rule even if a seat's incumbent uses different betting.

- **Trial three** secures one sound three-year-old through race six if a legal purchase leaves the 1,000-kr. entry fee in cash. Choose the least expensive qualifying horse, resolving equal costs by public inventory order.
- **Trial four** does the same through race eight for one sound four-year-old, retaining 1,500 kr.
- **Trial both** tries the three-year-old rule first, then the four-year-old rule. Qualifying ownership suppresses another purchase of that age.
- **Star early** buys an available star through race five if the current entry fee remains in cash.
- **Fund share** borrows one ordinary debt step for a syndicate share if it is the first management action, the share was just unaffordable and the ensuing legal purchase leaves the current entry fee in cash. The second action then uses the baseline share-buying rule.

Whenever a test fails the seat uses Split markers. Its ordinary share preference, split personal bets and final-round withdrawal check continue unchanged. The challengers have a separate random opening manifest and separate simultaneous 95% intervals for 30 comparisons (five policies, three seats, two reference lines) at three prespecified sample sizes of 256, 1,024 and 4,096. They can refute the usefulness of the incumbent outside the four-policy menu. They also measure general age-coverage rules under specified opponents, leaving individual-horse selections and all other purchase rules open. [Implementation](../src/BuyChallenger.roc) · [Study driver](../benchmarks/policy_buy_challengers.py)

To run both studies in increasing sample sizes on one simulation worker:

```sh
benchmarks/run_overnight_policy.sh
```
