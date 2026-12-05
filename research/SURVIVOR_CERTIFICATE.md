# Certifying the last surviving stable over several races

When both rivals have been eliminated, the surviving player controls every remaining entry. Entering zero horses cancels a race before fees and stakes. Successive cancellations therefore give a deterministic route through the remaining calendar, including coupons, interest, emergency loans, forced sales, removal of sickness, and final asset and syndicate settlement. The player can guarantee a winning probability of one whenever a legal management and liquidation sequence leaves them eligible at the end. An insolvent terminal statement alone would be insufficient, because a supposedly safe player can still default. [Witness implementation](../src/SurvivorCertificate.roc) · [Cancellation transitions](../engine/Game.roc)

We tested management pass first, then immediate maximum affordable repayment, then selling the highest quoted sellable title when cash is below principal and repaying to the lowest affordable debt bracket. We enter no horses and take the first legal forced sale if needed. Each success proves the full primary vector is the unit vector for the surviving seat; another strategy cannot exceed one. Expected wealth is reported only for the witness. For each successful position the same primary value also holds under the alternative rule that cancellation has no scheduled interest or coupons, since passing and entering no horses then leaves eligibility intact. The evidence-profile results below pay both interest and coupons. [Terminal scoring](../engine/FinancialRaceEnd.roc)

## A reproducible three-race decision

In the ordinary horses-policy game with seed 8576223552944185715 and zero opening pot, seats 2 and 0 go bankrupt during the seventh race. Seat 1 can guarantee victory through races eight, nine and ten. All numbers are kroner.

| Upcoming race | First management action | Second management action | Entry |
| --- | --- | --- | --- |
| 8, Grand Prix | Sell Caruso | Repay to 80,000 debt | None |
| 9, maiden | Sell Orkan | Pass | None |
| 10, Derby | Sell Figaro | Repay to 90,000 debt | None |

The normal full-game CLI verifies the winning vector (0,1,0) and wealth (−98,800, −97,200, −91,200). The last seat's higher nominal wealth cannot win after its earlier exit. Passing at all three management opportunities and entering no horses instead causes the last survivor to default at the final cancellation. The eligibility rule for an all-bankrupt table is unresolved. The model consequently cannot rank the pass-only line's winning probability until that rule is supplied. [Ten-race replay input](../data/sole-survivor-three-races.game)

## Reachability and coverage

The first cohort follows all three ordinary horses policies from the normal opening. For integer i from 0 through 8,191 use seed Matchups.mix(i), zero opening Toto and zero outside-board payout. Examine every settled boundary after races one through nine. Multiple boundaries from a single opening are correlated and are counted individually. A success certifies a conditional position reachable by legal actions and positive-probability draws. The frequency of these positions under optimal opening policies remains unknown.

| Next race | Sole-survivor boundaries | Pass proves victory | Further credit/sale witnesses | Unresolved by three plans |
| --- | ---: | ---: | ---: | ---: |
| 1–7 | 0 | 0 | 0 | 0 |
| 8 | 14 | 8 | 2 | 4 |
| 9 | 39 | 30 | 1 | 8 |
| 10 | 181 | 171 | 1 | 9 |
| Total | 234 | 209 | 4 | 21 |

At least one proof occurred in 173 distinct openings among 185 containing a sole-survivor boundary. Twelve of all 8,192 simulations stopped by race nine at a frontier or no-survivor state. Runtime was 20.56 s wall, 20.39 s user, 0.06 s system, peak 10,292 KiB for the release binary on this worker. [Position-level results](../benchmarks/results/survivor-cert-horses.csv) · [Timing](../benchmarks/results/survivor-cert-horses.time)

To reproduce, run:

```sh
scripts/roc test src/OvernightTests.roc
scripts/roc build --opt=speed --output=.build/survivor-cert src/SurvivorBench.roc
.build/survivor-cert 0 8192 'horses horses horses'
./derby play data/sole-survivor-three-races.game
```

## Exhaustive management, forced-sale and extinction checks

For the positions where the first three plans fail, the second solver enumerates every management sequence, including stopping early, and every forced-sale choice after cancellation. It merges management sequences only if the entire post-management phase, after retiring its action-type mask, agrees. If the registration menu admits any pair, the played race remains open. Zero- and one-horse registrations both cancel before charges and share the same successor. A single solvent terminal path suffices for a proof of victory. Exhausting the entire search tree with neither a solvent terminal nor a possible race proves that all three stables must exit. A budget cutoff retains the unsettled branch. This search uses the interest-and-coupons profile. [Roc exhaustive search](../src/SurvivorSearch.roc) · [Replayable research command](../src/SurvivorSearchBench.roc)

The 8,192-opening study's 21 residual positions yielded a further winning position, twelve forced all-bankrupt positions and eight open positions. Five open positions exhausted the cancellation tree with at least one played-race frontier. The other three also reached their 50,000-node budget. In one guaranteed win the survivor chooses the order of four forced sales in the ninth race and sells a horse to reduce tenth-race debt. [Individual search results](../benchmarks/results/survivor-search-horses.jsonl)

**A reachable whole-game payoff is missing.** At seed 15366560389291439319, seats 0 and 2 exit in race seven. Starting before race eight management, the remaining seat has no legal strategy that avoids its own eventual exit. All 4,208 searched nodes finish without an eligible player, and no pair of eligible horses can legally be registered anywhere in the tree. The ordinary default chronology exits seat 1 in race nine. The physical ruling that other players continue when one exits gives no terminal utility when the last also exits. If cancelled races instead pay no scheduled interest or coupons, passing through the remaining calendar from this same public position keeps seat 1 eligible and gives it a certain win. The payoff ambiguity thus affects reachable subgames even when every future strategic choice is considered. Whether earlier equilibrium play visits them is open. [Normal opening replay](../data/sole-survivor-forced-void.game) · [Exhaustive search checkpoint](../benchmarks/results/survivor-search-horses.jsonl)

The independent holdout uses indices 8,192–40,959. Of 951 sole-survivor boundaries in 732 openings, the three constructive plans verified 857 wins. At seed 10108099484113415605 both rivals exit in race six. Seat 2 can pass and decline entry for races seven through ten, ending at −92,500 and earning unit win utility. The ordinary full-game replay confirms this four-race suffix. On the 94 holdout residuals the exhaustive search proved 48 unavoidable all-bankrupt positions, left 30 open after exhausting the cancellation tree, and left 16 open at the 50,000-node cap. All 46 open positions admitted a played race. The search made 1,042,198 counted visits. Across both cohorts there are **1,071 exact primary winning vectors, 60 forced all-bankrupt outcomes awaiting a utility rule, and 54 open positions**, out of 1,185 reached boundaries. [Four-race winning replay](../data/sole-survivor-four-races.game) · [Holdout positions](../benchmarks/results/survivor-cert-horses-holdout.csv) · [Holdout searches](../benchmarks/results/survivor-search-horses-holdout.jsonl)

```sh
scripts/roc test src/OvernightTests.roc
scripts/roc build --output=.build/survivor-search src/SurvivorSearchBench.roc
.build/survivor-search 15366560389291439319 8 50000
python3 benchmarks/survivor_search.py benchmarks/results/survivor-cert-horses.csv
.build/survivor-cert 8192 32768 'horses horses horses'
```

An independent verifier replayed the same opening to race-eight management and then traversed every ordinary interactive menu without merging. This includes separate sale orders, syntactically different trades with equivalent results, entry of each eligible singleton, and entering no horses. It examined **9,889 public decision nodes** and reached **5,084 complete histories**, every one of them ending with no surviving stable. Zero histories started a played race or reached a solvent terminal. Reproduce with `scripts/roc run src/SurvivorAudit.roc 15366560389291439319 8`. [Independent verifier](../src/SurvivorAudit.roc) · [Audit output](../benchmarks/results/survivor-forced-void-audit.json)
