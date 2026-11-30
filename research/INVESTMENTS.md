# Final-race investment experiment

## Question and controls

Can one additional 6,000-kr Toto share always dominate another purchase late in the game? H11 predicts strong value when a share changes the largest shareholder. H9 predicts a cost to using the sole purchase on a share that leaves control unchanged.

The experiment uses a specified public subgame in race ten. Player 0's Caruso has just drawn Chance 10 on field 29. Tristan (seat 1) and Figaro (seat 2) are both on 31, in that movement order. Each runner has one prior victory, no star, and no insurance. The next unknown Galop cards are +2 and stretch disqualification in uniform unknown order. The remaining physical deck is in a known bottom queue. The black and blue colors are selected for the final syndicate stake. No personal markers are active. All bank assets are available except these three runners and the already-issued shares. The full earlier history reaching these conditional states has not been reconstructed.

Caruso may pass or perform one legal transaction immediately. The shared RaceFinance, Economy and Market transitions enumerate those choices. FinanceSearch expands the remaining physical draws with exact probabilities. FinancialRaceEnd handles prizes, wins, syndicate receipts, coupons, interest and liquidation, then Scoring computes the vector of win probabilities. The same outcome pays all exposures. Two future finishes occur with probability one half each.

| Finish | Seat 0 prize | Seat 1 prize | Seat 2 prize | Gross Toto credit |
|---|---:|---:|---:|---:|
| Black wins, white runner-up one field from finish | 10,000 | 100,000 | 25,000 | 200,000 |
| Black disqualified, white wins, blue runner-up three fields from finish | 25,000 | 0 | 100,000 | 0 |

The terminal pot is the specified starting pot plus the realized receipt. The setup varies the pot before the last draw, relative share ownership and personal cash. Unchanged rule choices include historical bank trades at face, a coupon after the tenth race even on a bond bought through the card, signed loan principal at final scoring, holder rounding and the largest-shareholder residual. Decisions maximize winning probability then expected wealth. The CSV lists all tied best representative actions. An independent Fraction-based script computes every economically distinct action in this suffix and verifies the optimum, pass and share values for every scenario.

## Results

With cash (50k,20k,0) and pre-finish pot 100k, different portfolios result in different decisions.

| Shares before buying | Pass P(win) / E(wealth) | Buy one share P(win) / E(wealth) | Best choice P(win) / E(wealth) |
|---|---:|---:|---:|
| (0,1,0) | 0 / 71,500 | 1/2 / 165,500 | Share, 1/2 / 165,500 |
| (1,1,0) | 1/2 / 171,500 | 1 / 245,500 | Share, 1 / 245,500 |
| (2,1,0) | 1 / 251,500 | 1 / 245,500 | 50k bond, 1 / 256,500 |
| (0,3,0) | 0 / 71,500 | 0 / 85,500 | Share, 0 / 85,500 |

A current largest holder (2,1,0) receives the entire residual either way. Increasing that holding here transfers its own money from residual to dividend without increasing total receipts. It spends 6,000 for no final payout gain. The bond still returns a 5,000 coupon. At (1,1,0) buying transfers control away from a two-way tie. At (0,3,0), winning remains impossible for the lower-cash configuration throughout this pot grid, even though the dividend can improve expected wealth. The result does not identify a universal buying threshold.

With pot 0 and holdings (0,3,0), an extra share earns 10% of the 200k receipt in the black-win branch only. Expected terminal benefit is 10k less the 6k purchase cost, compared with 5k income from the bond. At a pre-finish pot of 10k the two purchases tie on both objectives. Buying a share can also matter at a current balance of zero because final winnings accrue after purchase.

For the specified deterministic final distribution with no intervening dividend, the marginal payout before paying for a share is P/2 when moving (0,1,0) to (1,1,0), and 0.4P moving (1,1,0) to (2,1,0), for P divisible by 1,000 and above the dividend threshold. It is zero moving (2,1,0) to (3,1,0). Minority status without a tie normally earns 0.1P. These formulas describe a last opportunity with fixed rival holdings. Earlier, intermediate dividends shrink the pot and rival decisions can change control.

The full action enumeration in this experiment considers 39 or 41 pass/transaction labels. Treating same-price fungible shares and star jockeys as interchangeable leaves 29 or 30. For the differential fixture, all original physical labels map to a retained action with the same vector value. The threshold for success was agreement on both objectives, including exact ties, between exhaustive physical choices and representative choices. In all 32 scenarios the independently enumerated economic choices reproduce the Roc optimum exactly.

## Reproduce

Run the following from the project root after installing the pinned compiler.

```sh
scripts/roc test src/InvestmentStudy.roc
python3 benchmarks/economy.py
python3 tests/verify_investment.py
```

The benchmark passes the pot offset as a runtime argument to the native speed build. A first attempt with compile-time constants folded the benchmark into a static string. Its timings were discarded. Elapsed time, CPU and sampled peak RSS (Linux process high-water mark) exclude compilation. Result files include exact rational columns for win probability and mean wealth. [All 32 positions](../benchmarks/final-investment.csv) · [Investment timing](../benchmarks/final-investment-timing.csv) · [Management branching](../benchmarks/management-growth.csv) · [Management timing](../benchmarks/management-growth-timing.csv)

Earlier company value still needs the joint distribution of owned horses, card exposure, financing and management opportunities across previous races. The present fixtures have no further stable or training payments and cannot test whether buying Galopstald early is strongest.
