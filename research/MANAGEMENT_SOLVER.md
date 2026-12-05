# What to spend your two management actions on

> Superseded by [BACKWARD_INDUCTION.md](BACKWARD_INDUCTION.md), which uses the current rules (race-10-all Toto strip, every runner insured, star placed by race-win chance) and models all three seats playing to win. The numbers below were produced under the earlier rules.

This study answers one question for the standard three-player game: at each management turn (races 2–10, at most two actions of different types), which plan gives your seat the best chance of winning? It combines a per-state rollout solver, a large self-play labelling run, a fitted rule list and seat-rotated tournaments. All numbers use the standard profile `game SEED 0 strict`, `toto-strip as-laid`, `cancel-income scheduled`, `invoice-order absolute`. [Summary data](../benchmarks/management-solver.json)

## The advice

At the start of your turn, play the first line that applies. "Rivals' horses" counts the horses the two other active seats own together, sick ones included. Each seat starts with one, so 3 or more means a rival has added a horse.

**Races 2–7, rivals own 3 or more horses**
1. If the loan is not what makes a cover horse affordable, borrow one step and buy the **Trainer**, else the **Stable**.
2. Otherwise borrow one step and buy the cover horse: a 3-year-old through race 6 keeping 1,000 kr., else a 4-year-old through race 8 keeping 1,500 kr., unless you already own a sound horse of that age.
3. Otherwise buy the Stable, else the Insurer, else the Trainer (cheapest first).

**Races 2–7, rivals own fewer than 3 horses:** line 2 only.

**Race 8:** borrow for the 4-year-old as in line 2; else buy a 4-year-old keeping 1,500 kr.; else, if rivals own 3 or more horses, borrow and buy the Trainer or Stable.

**Races 9–10:** if you do not own a sound horse with a win, buy one (only previous winners start in race 10); else, if rivals own 3 or more horses, borrow and buy the Trainer or Stable; else sell a share you do not need to keep share control.

If nothing applies, play the `checklist` turn: buy the cheapest cover horse, else a share, then repay down to 2,000 kr. After a purchase, the second action repays down to a 2,000 kr. reserve. The horse rules prefer, from the round-1 fit, Figaro then Caruso (2yo), Rusch then Comet (3yo), Rose Room then Solitude (4yo) and Pollux (5yo). "Buy a winner" takes the first winner in that list, so a younger winner comes first. Round 2 confirmed Figaro, Rusch and Rose Room/Solitude ahead of their age groups but not the second choices or Pollux.

The rules are the `solver` policy in the main engine (`policies solver ...`), defined in [SolverRules.roc](../engine/SolverRules.roc) and [Macros.roc](../engine/Macros.roc).

## How much it gains

Paired, seat-rotated tournaments, 30,000 games per opponent field on fresh seeds (indices 100,000–129,999), solver against checklist in the same seat with the same opponents and seeds. Win shares count split wins 1/k. [Tournament data](../benchmarks/management-solver/tournament-v2/tournament.json)

| Opponents | solver | checklist | Gain, pp [95% CI] | Mean final wealth, kr. |
|---|---|---|---|---|
| checklist, checklist (training field) | 61.4% | 32.9% | +28.5 [27.7, 29.2] | 197,948 vs 98,954 |
| protect-lead, protect-lead (held out) | 59.9% | 48.7% | +11.2 [10.6, 11.9] | 82,919 vs 65,043 |
| adaptive, adaptive (held out) | 61.5% | 50.3% | +11.2 [10.5, 11.8] | 85,591 vs 67,806 |
| adaptive, checklist | 53.8% | 37.6% | +16.1 [15.4, 16.9] | 162,675 vs 113,214 |
| shares, cash | 82.76% | 68.25% | +14.5 [13.9, 15.1] | 113,084 vs 83,587 |
| cash, shares | 82.8% | 68.2% | +14.6 [14.0, 15.2] | 112,430 vs 82,354 |
| horses, horses | 96.5% | 85.2% | +11.3 [10.8, 11.7] | 313,027 vs 196,038 |
| solver, solver | 33.6% | 16.4% | +17.2 [16.6, 17.9] | 146,193 vs 102,549 |

The gain differs by at most 1.2 pp between seats, within per-seat sampling error. In the last row all three seats follow the advice and each wins about a third; a seat that switches back to checklist falls to 16.4%. Against the strongest earlier fixed policies (protect-lead and adaptive betting) the advice still adds 11 pp. 12 of the 480,000 games ended at a rule frontier, all in the checklist arm; they score 0, and counting them as wins changes no rounded number.

## With the corrected Toto strip

The player reports the colour strip the other way round from the photograph: race 1 covers blue and black, and race 10 covers every colour. That is `toto-strip upright`. The labelling, fit and tournaments above used `as-laid`. The final rules were re-tested under `upright` on the same fresh seeds (30,000 games per field). [Data](../benchmarks/management-solver/tournament-v2-upright/tournament.json)

| Opponents | solver | checklist | Gain, pp [95% CI] | Median final pot, kr. | Median winner wealth, kr. |
|---|---|---|---|---|---|
| checklist, checklist | 59.0% | 33.4% | +25.6 [24.9, 26.4] | 188,000 | 273,100 |
| protect-lead, protect-lead | 59.2% | 50.0% | +9.2 [8.5, 9.8] | 50,100 | 93,000 |
| adaptive, adaptive | 60.6% | 51.3% | +9.2 [8.6, 9.9] | 53,000 | 94,200 |
| adaptive, checklist | 51.0% | 37.5% | +13.5 [12.8, 14.3] | 115,000 | 228,300 |
| shares, cash | 83.6% | 69.8% | +13.8 [13.2, 14.4] | 60,000 | 115,800 |
| horses, horses | 97.9% | 90.8% | +7.1 [6.8, 7.5] | 210,500 | 399,400 |
| solver, solver | 33.8% | 17.1% | +16.7 [16.0, 17.3] | 200,000 | 268,950 |

Pots and winners' wealth are from the solver seat's games. With every seat following the rules the median pot rises from 37,550 to 200,000 kr. A screen-only re-solve of 2,267 positions from 84 checklist ×3 games under `upright` gave the same ranking of plans. Gains in pp against the checklist choice, races 2–4 / 5–7 / 8–10: borrow and buy Trainer or Stable +14.2 / +4.6 / −0.8; borrow for the classic cover horse +8.8 / +12.6 / +22.5; buy a share +2.9 / +0.6 / −1.4; pass +0.2 / −1.7 / −2.3. A refit on that sample put borrow-and-buy-a-company, borrow-for-a-cover-horse and buy-a-fee-company first, as in round 1. Removing the late share sale changed the tournament result by +0.3 to −2.2 pp depending on the field, so the rules are unchanged. A full relabelling under `upright` has not been run.

## Why the rules look like this

**Fee companies earn per rival horse.** The Trainer collects 3,000 kr. per rival horse on card 28 and the Stable 2,000 kr. on card 19. Against opponents who buy horses, owning one early is among the largest per-decision gains in the data: +16.0 pp paying cash and +17.3 pp borrowing at race 2, falling to about zero by race 8 (−0.6 and +0.2). Against share-buying opponents the purchase loses. Ungated v1 rules gained +6.0 pp against adaptive opponents (30,000 games; +6.1 on the first 12,000). On the same 12,000 seeds, never buying a company gave +9.6 pp, buying only once rivals own 2 or more horses +10.2 pp, and 3 or more +11.5 pp. Where both are possible, borrowing for the company beats paying cash by 1.6 pp (se 0.10, 6,672 training states).

**Horses keep their value.** Final wealth counts horses at their marked value, so a horse bought for cash costs nothing at scoring; with the agency's half price it is a gain. What it costs is the cash it ties up and its entry fees, and it can win prizes and appreciate. One loan step costs 10–15% of the step per race in the usual range (0–12,000 kr. debt) and 8–17% overall. Borrowing so that you hold the 3-year-old for race 6 (25,000 kr. first prize) and the 4-year-old for race 8 (40,000 kr.) gains +8 to +16 pp per decision from race 4 on, in the states where the loan makes the difference. In races 9–10 only a horse with a win can start in race 10 (100,000 kr. first prize); buying one gains +11 pp at race 9 and +18 pp at race 10 where available.

**What pays and what does not.** Per-decision gain in pp against the checklist choice, block A, round-1 training states (10,427 of 14,578; held-out openings and already-decided states excluded). Each cell averages, over states where the plan applied, its 128-trial win estimate minus the checklist plan's estimate on the same trials. [Full table](../benchmarks/management-solver/fit-r1.json)

| Plan (then the standard second action) | Race 2 | 4 | 6 | 8 | 10 |
|---|---|---|---|---|---|
| Borrow, buy Trainer/Stable | +17.3 | +9.1 | +5.1 | +0.2 | +0.8 |
| Buy Trainer/Stable | +16.0 | +8.3 | +3.5 | −0.6 | −0.9 |
| Borrow for the classic cover horse | +2.1 | +8.2 | +11.8 | +16.4 | – |
| Buy a horse with a win | – | −1.6 | +1.0 | +6.3 | +17.8 |
| Buy a 4-year-old | +6.4 | +5.0 | +2.4 | +2.8 | – |
| Buy a share keeping entry-fee cash | +5.2 | +1.1 | 0.0 | −2.1 | 0.0 |
| Pass (no action) | +1.8 | −0.6 | −1.1 | −1.9 | +0.5 |
| Repay to a 2,000 kr. reserve | +0.7 | −1.7 | −2.0 | −3.5 | −2.5 |
| Buy the private bank | – | −6.0 | −4.5 | −4.1 | −0.9 |
| Buy the 25,000 kr. bond | −1.2 | −2.9 | −2.8 | −2.3 | −1.8 |

**Which horse.** Paired comparisons of buying one horse against another of the same age in the same state (round-1 training states, pairwise cluster-bootstrap CIs in fit-r1.json). On average against each other horse of its age: Figaro +4.5 pp, Rusch +2.1, Rose Room +3.6, Solitude +3.2; Tristan −2.5, Rapid −2.0, Whispering −5.6.

## Ablations

Gain over checklist in pp, seat-rotated, indices 0–11,999 (12,000 games per field). The v1 row is the 30,000-game run on indices 0–29,999; on the first 12,000 it gives +28.9, +6.1, +5.6, +7.4 and +11.8.

| Rule set | vs checklist ×2 | vs adaptive ×2 | vs protect-lead ×2 | vs shares+cash | vs horses ×2 |
|---|---|---|---|---|---|
| v1: always allow companies | +28.7 | +6.0 | +5.4 | +7.5 | +12.1 |
| Company if rivals own ≥ 2 horses | +28.6 | +10.2 | +9.9 | +11.0 | +11.8 |
| **Company if rivals own ≥ 3 horses (final)** | +26.6 | +11.5 | +11.6 | +14.1 | +11.8 |
| Company if rivals own ≥ 4 horses | +23.9 | +10.3 | +10.4 | +14.7 | +11.7 |
| Company if rivals own ≥ 5 horses | +21.1 | +9.8 | +9.9 | +14.6 | +11.3 |
| Never buy a company | +6.9 | +9.6 | +9.7 | +14.7 | +5.9 |

Ablations of the ungated v1 rules on the same seeds:

| v1 variant | vs checklist ×2 | vs adaptive ×2 |
|---|---|---|
| v1 companies only, no horse rules | +12.7 | −13.1 |
| v1 without borrowing | +14.0 | −6.9 |
| v1 race 2–7 rules only | +27.2 | +4.9 |

The threshold was chosen on indices 0–11,999; the headline table uses fresh seeds.

## Method

1. **Continuation policy.** `checklist` is a byte-identical port into the main engine of SimplePolicyStudy's `trial-both` arm (cheapest 3-year-old through race 6 and 4-year-old through race 8, split-markers betting and the race-10 entry certificate; [OVERNIGHT_POLICY.md](OVERNIGHT_POLICY.md)). In its own field it beats every other fast policy, by 3.9 pp (trial-four) to 28.7 pp (horses) over 6,000 games, and costs 0.47 ms per game.
2. **Per-state solver.** `derby solve-management FILE` enumerates every legal 0-, 1- and 2-action plan, merges plans with identical end states (share and jockey copies collapsed) and plays every distinct successor to the end of race 10 on 128 trials (block A). A quarter of the states also shortlist up to 40 plans (best − 2.5 SE, at least 8) for 512 more trials, choose among the top 12 plus the policy plan and pass on 1,024 fresh trials (block B), and estimate the chosen plan, the policy plan, the checklist plan and pass on 512 further fresh trials (block C). The blocks use disjoint seeds, so the reported gain of the chosen plan is unbiased. Card draws are reseeded at each race from the trial seed. Pairing still helps less than usual: the paired/unpaired standard-error ratio is about 0.85–0.95 in round 1.
3. **Calibration.** On 53 states compared with a 4,096-trial truth run, the online choice lost 0.53 pp on average (95% CI 0.13–0.93) against the truth-best plan. The truth-best plan beat the checklist choice by 10.2 pp, and the online choice's truth gain was 9.6 pp. Block-C and truth gains differed by −0.19 pp on average (95% CI −1.03 to +0.66). The plan's 0.5 pp acceptance limit was not met by the adopted schedule; a schedule with 256 block-A trials and a narrower 24/8 shortlist reached 0.47 pp (95% CI 0.10–0.84). Round 1 kept 128 trials and spent the time on more states.
4. **Round 1.** 540 self-play games of checklist ×3 (game indices 1,000,000,000–1,000,000,539), every seat at every turn: 14,578 states, 0 errors, about 3.8 h wall and 34 CPU-hours on 14 parallel jobs. The online choice beat the checklist choice by 13.8 pp per decision on average; it agreed with checklist in 0.9% of states and used both actions in 90%.
5. **Rules.** A cost-sensitive decision list over 16 executable macros, fitted on block-A gains with game-grouped cross-validation, with 45 of 180 openings held out completely. Held-out gain +5.8 pp per decision [5.3, 6.4] over the checklist choice; the fitted tree captured 40% (95% CI 35–45%) of the online solver's gain. The company gate was then chosen in tournaments.
6. **Round 2.** 252 games in which the focal seat played the ungated v1 rules and continued with them (policy iteration, 10% exploration): 2,267 states, 2,161 of them before any exploratory move. The engine played exactly the plan the fitted Python tree predicts in all 2,161. Every v1 rule group kept a positive gain over checklist (+1.4, +0.4 and +0.5 pp per decision for races 2–7, 8 and 9–10). Under the final gated rules the round-2 gains are +1.3 (rivals with 3+ horses) and +1.3 (otherwise) for races 2–7, +0.4 for race 8 and +0.3 for races 9–10, overall +1.0 against +1.1 for v1. The run stopped after its first wave because solver continuations cost twice as much per state; a refit on it captured 25% (16–37%) of the online gain.

## Limits

- The opponents are fixed policies. The everyone-plays-solver field shows no unilateral gain from returning to checklist, but this is not an equilibrium certificate.
- The rules capture well under half of the per-state online gain. Plans that sell a horse make up about 47% of the online gain (any sale: 50%) and are not in the rule list: for example selling a 3-year-old to buy a 4-year-old before race 8, or a 3- or 4-year-old for a 5-year-old before race 9. Use `solve-management` on the actual position for those.
- Company value depends on opponents buying horses, the card fee schedule and the rule that horses count at marked value. Bilateral trades between players are excluded, as elsewhere in this repository.
- Results hold under strict odds and the stated cancellation and invoice conventions. The rules were fitted under the `as-laid` strip; under the `upright` strip the player reports, they still gain in every field (section above), but they were not refitted on a full `upright` run.

## Use it on your own position

Write the position as an advice file (format in [MANAGEMENT_ADVICE.md](MANAGEMENT_ADVICE.md)) and add two lines at the top. The `policies` row is the continuation model for every seat, including your later turns:

```
schedule 128 40 512 12 1024 512 1 reseed
analysis 1
advice 9 1 202311 128 0 strict
policies solver solver solver
...
```

```sh
scripts/roc build --opt=speed --output=.build/derby src/Main.roc
.build/derby solve-management my-position.txt
```

The output is one JSON line: every distinct successor with its per-trial results, the chosen plan (`online.best`) and the block-C trials for the chosen plan, the policy plan, the checklist plan and pass. On `data/management-advice.txt` with strict odds and `policies solver solver solver` it takes a few seconds and recommends selling Avalon and buying Pollux: 25.0%, against 19.1% for the checklist plan and 15.2% for passing.

## Reproduce

Exact regeneration of the round-1 and round-2 shards needs the source state recorded by hash in each `raw-*/manifest.json`: Macros.roc and SolverRules.roc changed after round 1. Round 1 used binary sha256 prefix 8b8cd0dbbde8a508 and round 2 2d1b7c2050aef638.

```sh
scripts/roc build --opt=speed --output=.build/derby src/Main.roc
scripts/roc build --opt=speed --output=.build/policy-study src/SimplePolicyStudy.roc
python3 benchmarks/management_solver.py calibrate --profile benchmarks/management-solver/checklist.profile --schedule "128 40 512 12 1024 512 4 reseed"
python3 benchmarks/management_solver.py label --round 1 --first 1000000000 --games 540 --chunk 6 --schedule "128 40 512 12 1024 512 4 reseed" --profile benchmarks/management-solver/checklist.profile
python3 benchmarks/management_solver.py label --round 2 --first 1100000000 --games 252 --chunk 18 --focal-rotate --explore 10 --schedule "128 40 512 12 1024 512 4 reseed" --profile benchmarks/management-solver/solver.profile
python3 benchmarks/management_solver_fit.py fit benchmarks/management-solver/raw-8b8cd0dbbde8a508 --run r1 --out benchmarks/management-solver/fit-r1.json
python3 benchmarks/management_solver_report.py benchmarks/management-solver/raw-8b8cd0dbbde8a508 --run r1 --out benchmarks/management-solver/online-r1.json
python3 benchmarks/management_solver.py tournament --binary .build/policy-study --start 100000 --count 30000 --out benchmarks/management-solver/tournament-v2 \
  --field primary checklist checklist --field held-out protect-lead protect-lead --field held-out adaptive adaptive \
  --field stress shares cash --field stress cash shares --field stress horses horses --field self solver solver --field mixed adaptive checklist
```

`calibrate` exits non-zero because its 0.5 pp gate fails at 0.53 pp, but it still writes calibration.json. Round 2 was launched for 900 games and stopped after the first 252. Tests: `scripts/roc test src/ModuleTests.roc`, `scripts/roc test engine/Game.roc`, `python3 -m unittest tests/test_management_solver.py tests/test_management_solver_fit.py`.
