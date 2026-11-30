# Early purchase opportunity, financing and a rival bidder

## Design

Does A/S Galopstald give better whole-game winning chances than A/S Trænertjenesten, A/S Galopforsikringen, a first Toto share, a second horse, A/S Jockey-tjenesten or passing? H9 predicts that the limited buying action changes the opportunity cost. H10 predicts that stable rents and the lower price put Galopstald ahead. The alternative hypothesis is that higher training charges, asset denial, or keeping enough cash for the next race reverse the order.

The experiment started from two **realized opening histories**. A scan of increasing opening seeds selected the first two qualifying after the first race. Seat 0 had to manage first in race two, be able to afford the 6,000-kr stable and be able to reach a 10,000-kr company with at most one regular loan. Seat 1 had to be able to reach the stable. We required that the tested companies and first shares were still for sale and focal cash at most 22,000. We examined only predecision variables to select the positions. The prefix played with three cash policies, initial syndicate zero, the strip as pictured, and the named fallback multiplier 2. Both realized first-race syndicate payouts are from printed odds (5 and 20). The full game, including observed cards, debt, ownership and held effects, is retained at the intervention. These selected positions describe owners with an early opportunity. They do not estimate how often one arises.

| Opening seed | Stables' opening horses (0,1,2) | Seat 0 cash / debt | Seat 1 cash / debt | Post-race-one pot |
|---|---|---|---|---:|
| 79 | Tristan, Figaro, Caruso | 8,100 / 8,000 | 7,200 / 8,000 | 5,000 |
| 194 | Tristan, Isolde, Figaro | 10,000 / 2,000 | 2,700 / 4,000 | 20,000 |

Each intervention spends exactly one purchase opportunity or passes. An unaffordable company requires borrowing **before** buying. This is necessary for trainer and insurer in position 79. Each raises debt by 4,000, leaving 2,100 liquid, the same liquidity as the unfinanced stable or first share. In 194 the same two companies leave no cash. The ensuing fixed entry policy can enter no horse for seat 0 in race two, even though an eligible horse is owned. Buying the stable or first share leaves 4,000. The three-year-old intervention buys the first available three-year-old by catalog order. The other options cover one 2,000-kr jockey-services company and the pass baseline. A share purchase prevents buying any of these other assets in that phase.

After the intervention, the focal player uses the fixed Shares policy, seat 1 the Horses policy, and seat 2 the Cash policy. The **contest** version alters only seat 1's race-two regular management opportunity. It acquires the stable if affordable in at most two legal actions and available. Otherwise it uses its normal Horses policy. If seat 0 buys the stable, the two rival profiles give the same continuation for a fixed seed. If seat 0 passes, buys a different company, a horse or share, the contesting rival obtains the stable. This tests denial against an explicitly willing opponent. These policies, including their entry, emergency borrowing, betting and liquidation choices, are fully implemented in Game and RaceFinance. The continuation is fixed thereafter, without a best-response claim.

## Outcomes and uncertainty

All alternatives used the same seed at the start of race two for each trial. Choices can change how many draws occur and therefore which subsequent cards match up across alternatives. Pilot samples used seeds 50,000–50,063 before mixing. The independent holdout used 990,000–991,023, and its first 256 seeds were also run under strict odds. Each seed is mixed once through Matchups.mix. No investment strategy was tuned on the held-out results. Counting the seven interventions, two opening states and two opponent policies gives 37,632 simulated continuations, including pilot and rule sensitivity.

The intervals below are empirical bounds on average terminal **winning utility** with every unresolved game assigned 0 or 1 respectively. They include draws with prescribed shared winning utility when the model produces a final tie. Each cell has 1,024 holdout games. They are sampling results and still carry sampling uncertainty.

| Position and rival | Pass | Stable | Trainer | Insurer | First share |
|---|---|---|---|---|---|
| 79, ordinary Horses | .482–.534 | .605–.657 | .630–.686 | .586–.634 | .500–.546 |
| 79, seeks stable | .442–.451 | .605–.657 | .546–.554 | .516–.524 | .456–.464 |
| 194, ordinary Horses | .583–.726 | .647–.790 | .693–.814 | .659–.768 | .652–.795 |
| 194, seeks stable | .625–.654 | .647–.790 | .746–.779 | .703–.729 | .681–.707 |

The 2× unmarked-odds profile and the rest of the named Game rules apply to this table. The Frontier rate over all seven arms ranged from 0.8% to 25.1% in the 2× profile, and from 45.7% to 61.7% in the 256-seed strict-odds runs. No arm gets a win or a loss by default at a frontier. Using only completed games would change the denominator differently for different actions.

For each declared pair of actions, the runner records a lower and upper paired difference on each seed, allowing either outcome for each unresolved game. The Python analysis then forms two one-sided empirical Bernstein bounds on those endpoint means with a Bonferroni allowance for 160 endpoints across all 80 reported comparisons. The 95% coverage interpretation assumes independent random continuations across distinct pseudorandom seeds. The two action outcomes on the *same* seed may be dependent. For an endpoint with sample variance s², sample size n and tail probability α, the penalty used is sqrt(2 s² log(2/α) / n) + 14 log(2/α) / (3(n−1)), since a paired difference can range from −1 to +1. [Empirical Bernstein bounds](https://arxiv.org/abs/0907.3740)

In position 79 against the rival seeking the stable, buying it improves seat 0's winning utility relative to passing by between **0.021 and 0.346** in the simultaneous 95% analysis, and relative to buying a first share by between **0.010 and 0.331**. These are the only comparisons in the family whose intervals exclude zero. Against the ordinary Horses rival, the interval for stable minus trainer spans −0.192 to +0.140. The data do not resolve a general stable-versus-trainer ranking. In position 194 even the missed entry caused by spending the last krone does not make buying trainer uniformly worse in the observed sampling ranges. Under strict odds the rules frontiers prevent useful discrimination across these purchases.

For a single fee draw on a fixed lineup, making a formerly public company private both avoids the owner's fee and collects those of others. This changes the owner's net cash by the per-horse fee times the total number of **owned** horses, until other holdings, liquidity or legal choices change. Trainer fees (3,000 per horse) are higher than stable fees (2,000). That conditional mechanism is one reason a blanket recommendation to buy the cheaper company fails to follow from its purchase price. The simulations include the different physical card identities and downstream cash/entry effects.

## Reproduce

```sh
scripts/roc test src/EarlyInvestment.roc
python3 benchmarks/early_investment.py
```

The simulator and commitments are in Roc. Python launches the native speed build, records measurements and computes the statistical summaries. The samples retain one row per seed and arm, including rival acquisition, remaining liquid cash, loan increment and frontier race. Pilot data are separate rows. The terminal-only expected wealth field in the aggregate CSV is descriptive and omits unresolved games. [All seven arms](../benchmarks/early-investment.csv) · [Paired contrasts and confidence bounds](../benchmarks/early-investment-contrasts.csv) · [Raw samples](../benchmarks/early-investment-samples.csv.gz) · [Timing](../benchmarks/early-investment-timing.csv)
