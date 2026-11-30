# Public decision search at a cancelled final race

The tournament solver can close a subtree when race ten cannot attract two starters. Every player optimizes their own probability of winning the game, then their own final wealth. The first action in the public menu decides a remaining exact tie. This choice of tertiary rule matters because a player indifferent between two outcomes may determine which opponent wins.

## Applicability and settlement

During management let H be the number of healthy eligible horses owned by players, B the number at the bank and A the number of remaining stables with a regular buying action. The maximum possible field has at most H + min(B, A) horses. Each addition from the bank consumes a buying action. Selling an eligible horse never increases the total number of candidate starters. The test is conservative because some stables cannot afford a purchase. When the upper bound is one or zero, all registrations cancel before fees.

After management some owners may already have withdrawn. Add the number of horses actually registered so far to the sum of the largest remaining legal entry menus' horse counts. If this sum is below two, every remaining action reaches the same financial subgame. This second test can settle positions even when the initial management test fails.

The public shortcut uses the scheduled interest and coupon profile and excludes expired jockeys from scoring. It releases held illness at the end of registration via the same recovery IDs as the game. The sick horse remains unavailable throughout regular trading. The subsequent liquidation and settlement run through FinancialRaceEnd, including a stable's elimination when its bill cannot be paid. Detection of an all-eliminated unresolved terminal suppresses any certificate for that search. The profile and coverage are conditional on the edition questions listed in the rules ledger.

## Preservation of the public strategy

1. The same seat controls both regular actions, with a pass available before either action and no intervening information. Listing pass first, then each first action followed by pass and its second-action menu, reproduces recursive maximization including the tertiary rule.
2. Retire action categories only after the acting stable has finished. Two plans with the same cash, debt and physical holdings install the same world. The bank counter-entry is the negative cash change. Keep the first plan in public menu order.
3. A contiguous group of equal-quote jockey slots is interchangeable. A manager with a jockey sees only sales of jockeys; one without sees only purchases. Once that action type is spent, the only possible subsequent jockey action has the opposite type. Distinct asset choices outside the block retain their ordering.
4. The same contiguous-block reduction applies to shares when all subsequent managers start without shares. Such a manager may buy one share and subsequently sell it. A later initial shareholder could see both purchase and sale actions within the block and reversing their priority could break a tie. All share slots are kept distinct in that case.
5. For the final manager only, contiguous healthy, freely tradable horses with exactly equal quotes are interchangeable. Missing starters cannot be restored, and only the full-price mark and sale value remain in the terminal continuations. All later forced-sale menus contain sales only, ordered by the public physical slots. A permutation inside any allowed block preserves the order of distinct classes. Duplicate actions with the same continuation can be replaced by their first representative.
6. At a budget cut each unresolved seat retains the full admissible range of utilities. A rival action can be removed only when its upper bound is below the acting seat's achievable lower bound. A probability tie must retain alternatives until the wealth and tertiary comparison resolve it.

The existing standalone class-ranked cancelled-market experiment remains available for its own tie convention. The public solver calls the same recursive settlement with public menu ordering and the stricter equivalences above.

## Reproduction

From the project directory run

```sh
scripts/roc test src/PublicCancelled.roc
scripts/roc build --opt=speed --output=.build/public-cancel-audit src/PublicCancelledBench.roc
python tests/verify_public_cancelled.py .build/public-cancel-audit --output benchmarks/public-cancellation.jsonl
```

The independent traversal explores TrainingPlay menus directly, including every regular action, every registration and every forced sale, without using the market solver to select outcomes. It checks all three win utilities, all three wealth values and the actual first public action. The physical reference removes only duplicate plans with exactly identical physical holdings. The low-budget runs must enclose the exhaustive value. Timings include constructing the prefix. 'verify' also pays for the exhaustive traversal.

The withdrawal fixture starts with the seeded deal and all stables decline entry for nine races. The pulse fixture plays the actual opening race then all stables decline entry for eight races. Earlier managers in the final phase pass to reach the one- and two-manager fixtures. Both are legal public histories. The illness fixture changes a withdrawal boundary to create a debtor at the credit limit with a sick 15,000 kr. horse. It is a controlled regression fixture. In entry fixtures, stables follow the cash policy through nine races and earlier registrants withdraw in the final. Positive-probability reached histories establish conditional subgames. Their equilibrium values do not estimate the likelihood of those histories under optimal play.

## Measured results

Fifteen boundaries passed all four checks, including the exhaustive oracle, physical reference and seven-node enclosures. The results include reached positions with one, two and three remaining managers, reached entry subgames and the synthetic illness liquidation. CPU and memory measurements appear in `benchmarks/public-cancellation.jsonl`. Wall times depend on concurrent workers. The largest independently traversed fixture was a three-manager final reached with the ordinary cash policy.

| Reached final boundary | Exhaustive leaves | Physical distinct-plan leaves | Public symmetry leaves | Public nodes | Public CPU seconds |
|---|---:|---:|---:|---:|---:|
| Opening race played, then eight withdrawals, seed 1 | 100,620 | 32,407 | 11,295 | 11,808 | 0.371 |
| Cash policy throughout nine races, seed 12 | 327,002 | 109,782 | 17,664 | 19,325 | 0.415 |

In the second game seat 0 can win after every one of its 22 legal first actions if it continues optimally and both opponents optimize. Selling Tristan and buying a share raises its final wealth to −5,000 kr. Passing yields −9,000 kr. Selling is selected on the wealth tiebreak. Absolute negative wealth is compatible with winning because the other two stables finish poorer.

Of the first 32 cash-policy seeds, five qualified for the management shortcut with all three seats still to act. Their exact optimal first plans included pass, borrowing to buy a share, selling to repay debt and selling to buy a share. Across those five positions, changing just the first public action while continuing optimally never changed its acting seat's win utility. These are seeded cash-policy continuations with endogenous outcomes. They are neither randomly sampled Nash histories nor a frequency estimate for human games.

Final registration produced a different coverage pattern. After one voluntary final withdrawal, 19 of 32 two-seat suffixes qualified. After two such withdrawals, all 32 last-seat suffixes qualified. Each count conditions on those withdrawals and on cash policies for the preceding nine races.

### A purchase that changes the winner

The pulse seed-4 fixture plays race one then all entrants sit out races two to nine. At the start of final management, cancellation is already forced, but a share is still contested and seat 1 has insufficient cash to buy it immediately. The exact first-action table for seat 1 has nine rows.

| First regular action | Legal first moves in group | Win probability with optimal continuation | Own final wealth |
|---|---:|---:|---:|
| Sell Rigoletto | 1 | 1 | 2,700 kr |
| Borrow 4,000 kr | 1 | 1 | 2,200 kr |
| Pass | 1 | 0 | −1,300 kr |
| Buy Caruso, Isolde, Orkan, Rapid or Vitesse | 5 | 0 | −1,300 kr |
| Buy Jockey-tjenesten | 1 | 0 | −1,300 kr |

Both winning first actions finance a subsequent purchase of a Toto share. The sale avoids an additional 500 kr of interest. Since all waiting, registration and financial choices were expanded or proved equivalent, this is a decision that genuinely alters the winner against independently optimizing opponents. Across 32 pulse seeds, the exact win utility gained by replacing a first-manager pass with its best complete plan was zero in 31 cases and one in this case. This experiment has no distant race risk after the selected boundary and gives no percentage guarantee for a general purchasing strategy.

The two playable transcripts are `data/public-cancel-natural12.training` and `data/public-cancel-pulse4.training`. The five natural position tables, with transcripts, are in `benchmarks/public-cancellation-actions.jsonl`. The seed-4 first menu and both winning second menus are recorded in `benchmarks/public-cancellation-pulse4-*.json`. Each row contains exact bounds for all three seats.

```sh
python benchmarks/public_cancellation_coverage.py .build/public-cancel-audit benchmarks/public-cancellation-coverage.csv
python benchmarks/public_cancellation_pass.py .build/public-cancel-audit benchmarks/public-cancellation-pass.jsonl
python benchmarks/public_cancellation_actions.py .build/derby-r6 .build/tournament-bound-v4 benchmarks/public-cancellation-coverage.csv benchmarks/public-cancellation-actions.jsonl
.build/tournament-bound-v4 data/public-cancel-pulse4.training 64 3000000
```
