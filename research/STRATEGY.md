# Strategy findings

**The preferred move can change when only an asset owner changes.** In the final-race position below, accepting a fall is the unique winning action. Removing the rider’s Toto share changes her choice to ignoring the fall. This calculation requires her prepaid bets, her rivals’ wealth, and the colors on the syndicate strip. A race-win ranking cannot answer it. [Executable position](../data/jockey.final)

## An exact choice at the finish

Isolde (red) has a star jockey and has just drawn card 15. Isolde and Figaro (white) are on 31; Tristan (black) is on 30. It is Isolde's turn. Her stable owns the only issued syndicate share. The syndicate has 10,000 kr, with 10,000 kr scheduled on black and blue. Figaro's owner has 140,000 kr cash. The other two stables have zero cash. All three horses have one previous victory. No personal bet is outstanding. The remaining known queue and exact marked odds make both successors deterministic in this profile.

| Isolde's decision | Race winner | Final wealth of Isolde's owner | Tristan's owner | Figaro's owner | Game winner |
|---|---|---:|---:|---:|---|
| Accept the fall | Tristan | 239,000 | 106,000 | 154,000 | Isolde's owner |
| Ignore the fall | Isolde | 116,000 | 14,000 | 169,000 | Figaro's owner |

Accepting the fall lets black win at 20×. The additional 200,000 kr in the syndicate goes to Isolde's owner through the ordinary and residual distributions. With no share she loses under both actions and her secondary objective favors the larger personal prize. The test checks all six final amounts and both decisions. This position is conditional on an observed deck history and the specified jockey-payment and liquidation rules. Its reachability from the opening has not been established. [CLI regression](../tests/verify_cli.py)

## Entering the Derby

A stable sometimes guarantees a win by withdrawing an eligible horse. In a reached strict-odds game, Caruso was the sole entrant when seat 2 had to declare Tristan. Withdrawing secured the game with 10,200 kr. Entering produced 78,800 kr. for seat 2 on the recorded draws and let Caruso's owner win with 94,600 kr. The cancellation guarantee survives both tested coupon/interest conventions. [Entry advice and replay](ENTRY_POLICY.md)

## Horse and turn choices

In a three-horse track experiment, moving Figaro first against Caruso and Tristan gave Figaro a sampled win rate of 47.72%; moving last in the reversed order gave 39.88%. Figaro was competitive at its 2,000-kr price in this matchup. Against Rigel and Aldebaran it won less frequently, and finishing order changed the result again. Stable access to age-restricted races, sale value, prize money, injury exposure and forgoing a different purchase all affect the investment decision. No universal horse ordering has been established. [Ordered-lineup evidence](MATCHUPS.md)

For the complete starting order Figaro, Caruso, Tristan, exact partial enumeration of the racing model puts Figaro's win probability between 43.78% and 54.02%. Its lower bound exceeds either rival's upper bound. The certificate counts equally weighted physical deck permutations, keeps unresolved mass and assumes a solvent race without strategic jockey choices. [Counts, assumptions and independent verification](TRACK_BOUNDS.md)

Within one stable, changing which of two near-finish horses moves first can decide the whole game. A tested position splits the first two prizes between the same owner's horses in either order, but only a black winner pays the owner's already-placed marker. [Financial replay study](FINANCIAL_REPLAY.md)

## Shares, debt and purchases

With a 12,000-kr pot in the documented final-share contest, selling the share yields 12,000 kr of personal wealth and loses. Buying a share yields 9,600 kr and wins. Under that position's balances, orders and cancellation rules, the optimal action switches at a pot of precisely 11,000 kr. This threshold changes with the competitors' holdings. [Threshold proof and action enumeration](CANCELLED_MANAGEMENT.md)

A different pair of last-race positions keeps the pot at 100,000 kr and changes the share counts. With holdings (1,1,0), a purchase can raise the acting player's win probability from 1/2 to 1. With (2,1,0) the additional share can spend 6,000 kr without improving win probability, and a bond can collect a final coupon. Selling, borrowing and buying have to be evaluated in their legal order. Paying off a loan that blocks buying the private bank can have a different consequence from paying down an otherwise identical liability. [Investment experiment](INVESTMENTS.md) · [Credit and trading rules](ECONOMY.md)

Early in the game, asset denial affected an observed decision. In one reachable race-two position against a rival seeking Galopstald, buying it improved the first player’s winning utility over passing by 0.021 to 0.346 in the simultaneous 95% analysis. With the same holdings against the ordinary horse-buying policy, the stable-versus-trainer comparison included zero. The study covered 37,632 continuations across two positions, opposing policies and rules profiles. [Paired investment comparisons](EARLY_INVESTMENTS.md)

The numerator of an ordinary dividend depends on all owned shares and the pot immediately before that draw. A losing race bet, a winning race bet, the owner's prize and the syndicate's return can refer to the same winner. The supplied 400,000-kr observation is compatible with some trajectories. The frequency depends strongly on entries, ownership and the strip. [Ten-race pot study](TOTO_PATHS.md)

The complete age-two duel census also gives exact measures of runner-up positions. In the explicit terminal betting projection with equal nonbet wealth, all four markers and a 2× unmarked payout, the first public bettor backs the less frequent winner in every one of the twenty ordered two-runner lineups. Both responding bettors back the favorite. Changing the initial wealth lead produces different, sometimes diversified, strategies. Full financial play still charges the actual Chance cards. [Duel betting study](DUEL_BETTING.md)

## Betting and cash-dependent cards

A bettor with a lead can decline a positive-expected-return bet when losing it would forfeit a game win. A bettor behind can take the identical bet. Spending 1,000 just before the cash-halving card can also save 1,000 in tax, so applying all bet returns to a single precomputed financial trajectory can misprice the allocation. The exact kernel advisor enumerates all affordable allocations where the supplied outcome law is invariant; the full financial search posts candidate stakes and processes later cards against the new balances. [Betting and information structure](BETTING.md) · [Cash-dependent comparison](ADAPTIVE_BETTING.md)

## Approximate full-game policy

After implementing bankruptcy continuation, we repeated the three 512-seed holdout runs below. Every trajectory finished for each policy. Seat 0 earned mean terminal win utility **1905/3072 (62.01%)** with adaptive betting, **1443/3072 (46.97%)** with shares and **825/3072 (26.86%)** with cash preservation. The opponents used the same cash and horse policies throughout. These empirical values include tied winners at their utility shares. The run outputs include uncertainty intervals. [Holdout results with exits](../benchmarks/bankruptcy-policy-holdout.json)

With both zero returns confirmed, we repeated the 512 held seeds starting at 290000, using the same seat-1 cash policy and seat-2 horse policy. For seat 0, adaptive betting earned 1,821 sixths of win utility with 16 bankrupt trajectories unresolved. Buying shares with no discretionary bets earned 1,377 sixths with 16 unresolved. Cash preservation earned 789 sixths with 14 unresolved. The reported simultaneous 95% bands for seat 0 within each run are 0.524–0.693, 0.379–0.548 and 0.188–0.353 respectively (rounded outward). These results compare fixed opponents under the tournament conventions. To reproduce, run `trials` with first line `512`, second line `game 290000 0 strict` and third line `policies adaptive cash horses`, replacing the first policy for each comparison. [Run outputs](../benchmarks/confirmed-odds-policies.json)

### Earlier sensitivity profile

The four prespecified candidate policies were cash preservation, horse acquisition, share acquisition, and share acquisition with adaptive betting. The last screens every affordable personal bet on eight common planning trajectories, then replays shortlisted bets with their actual cash effects. Management and other card choices use stated fixed policies. Races 1–9 use current marked liquidation as a continuation estimate. The holdout evaluates final game-winning utility under the entire ten-race profile.

In 128 selection games per candidate against the cash and horse policies in seats 1 and 2, adaptive betting had the largest observed lower score for seat 0 (unresolved runs assigned zero in the selection score). On a disjoint set of 512 games:

| Seat 0 policy | Resolved utility in sixths, out of 3,072 | Unresolved games | 95% interval for win utility |
|---|---:|---:|---|
| Adaptive | 2,007 | 15 | 0.585–0.751 |
| Shares | 1,395 | 16 | 0.386–0.554 |
| Cash | 789 | 14 | 0.188–0.353 |

These runs use an initial pot of zero, the photographed strip as laid, and a hypothetical 2× payout on an unmarked band. Each row uses simultaneous bounds across its three seats, includes unresolved utility in [0,1], and uses the usual independent-trial interpretation of pseudorandom seeds. Replacing 2× with 1× on a different 512-seed sensitivity block gave the adaptive policy an interval of 0.562–0.720. With strict odds on those same 512 seeds, 373 games reached a consequential unmarked payout and three reached unresolved bankruptcy, for 376 unresolved games. The resulting 95% interval for the acting seat was 0.135–1.000. This prevents the favorable 2× result from establishing an official winning probability. [Recorded runs](../benchmarks/policy-trials.jsonl) · [Reproduction](../benchmarks/policies.py)

A separate 256-seed block tested all-adaptive play and six unilateral switches. The seat utility totals in sixths under all-adaptive play were (501,585,450) out of 1,536. Switching just seat 0 to shares or cash produced 363 and 387 for that seat. The corresponding pairs for seats 1 and 2 were (303,330) and (324,318). There was one unresolved game under the seat-0 share deviation. These are tests of six named alternatives. They give no upper bound on a player's gain from an arbitrary contingent strategy. The symmetry of aggregate seat utilities would likewise give no such certificate. [Deviation results](../benchmarks/unilateral.jsonl)

The current-state management advisor can roll out a legal pair of distinct action types across the actual remaining races against fixed opponents. Its output discloses how many plans it evaluated, how many it omitted and how wide the simultaneous intervals are. Small sample budgets often leave wide intervals. [Advisor protocol](MANAGEMENT_ADVICE.md)
