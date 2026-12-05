# Should the stable insure Caruso and Rusch in race three?

**I would pay the 500 kr. in the pictured position.** Caruso runs and Rusch stays home. A lame Caruso pays 10,000 kr. If Caruso's owner draws the sickness card, each horse that stable owns outside the race at that instant pays 2,000 kr. Cover leaves seat 0 with 3,300 kr. In a reconstruction of the screen, claims averaged 1,493 kr., or **993 kr. above the premium**. The sampled increase in the chance of winning the ten-race game was **0.10 percentage points**, with a paired 95% interval from **−0.94 to +1.14 points**. The cash case for the purchase is clearer than its effect on who wins. [Raw confirmation](../benchmarks/insurance/base-confirm.json)

## What the screen establishes

| Stable | Cash | Debt | Shares | Titles in the reconstruction |
|---|---:|---:|---:|---|
| 0, human | 3,800 | 12,000 | 0 | Caruso, Rusch, A/S Jockey-tjenesten |
| 1 | 2,700 | 0 | 1 | Isolde |
| 2 | 1,600 | 8,000 | 0 | Tristan, Rigoletto, Figaro, Orkan |

The Toto pot is 40,000 kr. The race-three field is Tristan, Rigoletto, Caruso, all on field zero. The model gives Figaro one win for race two and Isolde one earlier win, consistent with her apparent 4,000 kr. valuation. These win records, seat 1's debt and seat 2's additional horses depend on the reading of the screen. The baseline has no committed personal bets, no retained Chance card, no star jockeys, and all remaining titles at the bank. Owning the jockey-service company does not assign a star jockey to Caruso. Stable order is 2, 0, 1. The computer with two runners keeps its current order each round. A paid premium lasts for this race.

The displayed deal number and the prior human choices could not be recovered uniquely. The reading 2641676031 actually deals Isolde, Figaro and Caruso to seats 0, 1 and 2. Screening 3,736 decimal strings within two digit substitutions gave 115 candidates under an assumed conventional starting ownership and an order consistent with the field. Among those, three default-play runs gave Isolde at gross odds 20 in race one; none followed that with Figaro at 20 in race two. The search did not enumerate prior human bets, registrations and purchases. A 40,000 pot after two races in this app requires both prescribed bets to return 20,000, absent another source of contributions. The numerical recommendation conditions on the reconstructed information. [Reconstruction](../src/InsuranceStudy.roc) · [Toto terms](../engine/Toto.roc)

## What 500 kr. buys

For a stable paying the bank, let L count insured lameness events and S count the stable's insured nonparticipating horses affected by sickness in this race. The **expected direct cash change** from the insurance contract is

`10,000 × E[L] + 2,000 × E[S] − 500 kr.`

Under one entrant, a 5% chance of lameness covers the entire premium even before counting sickness. With several horses count expected claims, not the probability of at least one claim. Both insured and uninsured stables lose a lame horse to the bank. Its price does not change the fixed benefit. Disqualification pays zero. The sickness card affects the drawing stable's horses **outside** the current race. The number of such horses can change during the race. An idle stable has no animal to draw either card. The global 2,000 kr. insurance-fees card charges per owned horse regardless of the stable's own certificate. [Sickness resolution](../engine/Chance.roc) · [Lameness resolution](../engine/RaceFinance.roc) · [Premium and claim ledger](../engine/Ledger.roc)

With the historical reinsurance terms selected in the app, the bank pays the insured stable and the insurer pays the bank 20% of that claim. When your stable owns the insurer, the self-paid premium nets to zero and the corresponding net receipts are 8,000 and 1,600 kr. If a rival owns it, that rival receives the 500 kr. and bears the reinsurance charge. Cash gaps, compulsory borrowing, share-purchase opportunities and the rival's receipts can change the ranking of the estates. A direct-claim threshold alone cannot optimize final winning utility.

## Matched continuations through race ten

Each pair starts at the same insurance decision with the same future random stream. The only changed decision is whether seat 0 buys cover. The model resolves further legal moves with the browser's Cash, Shares and Horses policies, including later management choices and insurance decisions. Policy decisions can diverge as cash and asset availability change. One race may also consume a different number of draws after the two continuations diverge. The random stream need not produce the same sequence of outcomes across the two branches.

| Position | Paired futures | Decline | Cover | Change in game win probability, 95% interval | Mean direct net claim |
|---|---:|---:|---:|---:|---:|
| Screen reconstruction, pilot | 1,024 | 12.89% | 13.28% | +0.39 pp [−2.35, +3.16] | +879 kr. |
| Screen reconstruction, fresh confirmation | 8,192 | 14.81% | 14.92% | +0.10 pp [−0.94, +1.14] | +993 kr. |
| Reached race three, seed 480 | 4,096 | 34.11% | 34.81% | +0.71 pp [−1.16, +2.59] | +1,046 kr. |
| Reached race one, seat 2, seed 2023 | 8,192 | 26.86% | 30.07% | +3.21 pp [+1.09, +5.32] | +1,012 kr. |
| Reached race one, seat 0 sits out, seed 2023 | 8,192 | 25.30% | 23.83% | −1.48 pp [−2.91, −0.05] | −500 kr. |

In the confirmation, 1,141 lameness claims and 412 sick-horse claims occurred across 8,192 insured futures. Caruso went lame in 13.93%. A one-sided 95% Hoeffding lower bound on that frequency is 12.57%, already above the 5% direct-cash threshold. Of the pairs, 325 improved the human player's final utility, 317 decreased it, and 7,550 left it equal. The mean difference in final net wealth was +1,831 kr. [All counts](../benchmarks/insurance/base-confirm.json)

Seed 480 reaches the same ordered trio, with the same two horses owned by the human and only Caruso racing. The human has 1,900 kr. and 4,000 kr. debt, with a 20,000 kr. pot and no company. In the reached opening at seed 2023, seats 2, 0 and 1 enter Caruso, Figaro and Isolde. Seat 2 has 1,800 kr. and one horse when deciding. Its paired result is a counterexample to always declining early when low on cash. A preliminary 128-pair scan at another seed block had estimated the opposite sign here. [Reached race-three transcript](../data/insurance-reached-r3.training) · [Reached opening transcript](../data/insurance-reached-r1.training)

## Sensitivity and practical use

Moving the prior sickness card to the known bottom of the red deck at race start removed all sickness claims in 2,048 continuations. Lameness alone still produced 1,499 kr. gross per insured race. The other comparisons commit all four markers to Blue before the insurance decision, rotate the nonparticipating stable to first, or give seat 0 the horse-buying continuation policy. Each uses the original 3,800 kr. post-bet cash and the same 2,048 streams. At all of these settings the estimated first-race claims covered the premium. The local tournament-utility intervals cross zero. These four settings do not exhaust the hidden state of the photographed game. [Sensitivity results](../benchmarks/insurance/summary.csv)

**Table rule.** With a runner on the track, look first at lameness exposure, then count the stablemates sitting out. Buy if the likely claims justify 500 kr. and the premium leaves the stable able to make its next important payment. With no runner, normally keep the 500 kr. At the reached seed-2023 opening where seat 0 keeps Figaro out, buying coverage generated zero claims in 8,192 trials, reduced mean final wealth by 2,238 kr. and reduced estimated winning utility by 1.48 points. [Spectator transcript](../data/insurance-spectator.training) An idle stable cannot claim even if it owns many horses. A player with no current runner can still be affected by global cards, including the cash-dependent repair assessment, so this shortcut is not a general proof of tournament dominance. When a narrow final wealth lead or a scarce purchase makes 500 kr. decisive, compare the complete-game actions in that position.

## Reproduction and uncertainty

```sh
scripts/roc build --opt=speed --output=/tmp/derby-insurance-study src/InsuranceStudy.roc
python benchmarks/insurance/study.py --engine /tmp/derby-insurance-study
```

The Roc study delegates both tournament branches to TrainingPlay.continuation. A separate observer reads each incurred claim's existing draw and owner before advancing the common training transition. It only instruments the current race. Each raw file includes the complete paired difference histogram, unresolved count, sum of wealth and sum of tie-adjusted utility. All pairs finished through race ten. The ordinary native actions command independently reproduced all four focal wealth and utility sums in the 4,096 reached race-three pairs. The pilot and confirmation use distinct seed blocks. The four sensitivity comparisons reuse a subset of the confirmation streams. [Roc experiment](../src/InsuranceStudy.roc) · [Summarizer](../benchmarks/insurance/study.py)

For each trial let D be the difference of the seat's winning utilities in [−1,1]. To test E[D] ≤ m, average the seven products over independent trials of `1 + f(D−m)/(1+abs(m))` with fixed f in {0.01, 0.02, 0.05, 0.1, 0.2, 0.4, 0.8}. Each factor is nonnegative with expectation at most one under the null; the mixture also has expectation at most one. Values at least 40 reject with one-sided error at most 1/40. Apply the same test to −D and invert for a two-sided 95% interval, rounding endpoints outward. Coverage is per named contrast under the independent-random-stream interpretation of the Monte Carlo generator. It excludes uncertainty about the rules, state reconstruction and future policy.
