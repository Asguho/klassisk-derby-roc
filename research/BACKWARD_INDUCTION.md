# Backward induction over management turns

This study builds a model that answers, for any position in a three-player game: which of my legal management plans (at most two actions of different types) gives me the best chance of winning, if the two other players also play to win? It replaces the per-state rollout solver of [MANAGEMENT_SOLVER.md](MANAGEMENT_SOLVER.md) with approximate backward induction from race 10 back to race 2.

Rules used throughout (commit eea498d):
- **Toto strip:** race 1 bets Blue and Black, race 10 every colour. The pot starts at 0, and only the syndicate's stake times the odds goes in, when the winning colour is on the strip.
- **Insurance:** a seat insures whenever it has a runner and can pay the 500 kr. premium. The Insurer's owner always insures, for free.
- **Star jockey:** a seat that owns one puts it on the runner that most raises its chance of winning that race.
- **Other decisions:** entries, bets and in-race choices follow the `checklist` rules for every seat.
- **Profile:** `cancel-income scheduled`, `invoice-order absolute`, strict odds.

Each seat maximises its own win probability. Ties split 1/k.

## How it works

**Stages.** A stage ("cell") is `rR_mM`: race R (2–10) with M seats still to manage this race. M = 0 is the state after the last manager, before entries and the race. Each of the 36 cells has a gradient-boosted tree model that predicts every seat's chance of winning the game. The prediction uses 196 features computed from that seat's point of view (pass 3 used 190, pass 1 used 187):
- for each seat (itself, then the next and previous seat clockwise), 48 values: cash, debt and interest, shares, marked wealth, who would win if the game ended now, companies, bonds, star jockey, horses by age, wins, sickness, eligibility for every remaining race, entry fee, turn position and place in this race's remaining order;
- race-wide values: pot, stakes left, horses in the bank;
- for each horse: who owns it, relative to this seat, and its wins;
- derived features:
  - each seat's chance of winning the coming race and race 10, from multinomial-logit horse strengths fitted to 2.7 million sampled races ([RaceRatings.roc](../src/RaceRatings.roc));
  - who leads after the coming race's first two prizes;
  - each seat's share of the Toto pot if it were paid out now.

**Choosing.** At its turn a seat lists every distinct plan of up to two actions. It takes the one whose next-cell prediction is best for itself.

**Labels.** Cells are fitted backwards, race 10 to 2 and M = 0 to 3 within a race, so every label uses only models that are already fitted:
- **M = 0:** the mean, over 32 simulated races (8 in pass 1), of the next race's model, or the final result after race 10.
- **M > 0 (passes 3 and 4):** the remaining seats play the models' choices, then 24 simulated races and the next race's models score the result. No model ever scores its own best choice, which removes the "winner's curse" that inflated the last mover's values and deflated the first mover's. Pass 1 used the model's own value of the best successor.

**Training positions.** Training positions come from self-play with uniform exploration on 1 turn in 8, stored as one-line snapshots. Each seat draws its behaviour uniformly from a list:

| Position set | Behaviour list | Games |
|---|---|---|
| p1 | checklist, solver, shares, horses, cash, random | 60,000 |
| p2 | BI (pass-1 models) ×3, checklist, solver, random | 60,000 |
| p3 | BI (pass-3 models) ×3, checklist, solver, fees, random | 60,000 |

A behaviour listed three times means about half the seats in a game play the models.

| Pass | Positions per cell |
|---|---|
| 1 | about 60,000, all from p1 |
| 3 | 80,000: all 60,000 p1 games and 20,000 p2 games |
| 4 | 100,000: all 60,000 p3 games and 40,000 p2 games |

Pass 2 was stopped and is not used.

**Code.**
- [Backward.roc](../src/Backward.roc): the `derby bi FILE` command, with the modes `bi-states`, `bi-label`, `bi-play`, `bi-rollout`, `bi-advice` and `bi-race-samples`.
- [StateFeatures.roc](../src/StateFeatures.roc): the features.
- [ValueModel.roc](../src/ValueModel.roc): the tree evaluator.
- [backward_induction.py](../benchmarks/backward_induction.py): the driver.
- [bi_fit.py](../benchmarks/bi_fit.py): fitting with scikit-learn, with an exact text export.
- [race_ratings.py](../benchmarks/race_ratings.py): the horse strengths.

## How strong it is

All results are seat-rotated tournaments on fresh seeds (3,000,000,000 and up), 3,000 games per row unless marked. "BI" is the fitted policy.

| BI against | Pass 1 | Pass 3 | **Pass 4** |
|---|---|---|---|
| checklist ×2 | 78.6% | 84.1% | **85.1%** [83.9, 86.4] |
| solver ×2 (the fitted rules of MANAGEMENT_SOLVER.md) | 62.0% | 69.6% | **69.6%** [67.9, 71.2] |
| "fees" ×2 (buy Trainer, then Stable, then Insurer; otherwise checklist) | 70.3% | 73.0% | **76.1%** [74.6, 77.6] |
| BI ×2 (all three seats identical) | 33.1% | 32.9% | 34.6% [32.9, 36.3] |
| A checklist seat against BI ×2 wins | 6.8% | 5.3% (1,500 games) | **5.0%** |

The passes differ as follows:
- **Pass 1:** the original labels, which scored a turn by the model's own best choice; 1,000 trees of 31 leaves.
- **Pass 3:** play-out labels, turn position, the engine's real entry field, larger trees (up to 600 trees of 127 leaves, early stopping).
- **Pass 4:** adds the top-two-prize lead and Toto share features, and trains on the p3 and p2 positions above. That is the recommended model.

Passes with different feature sets cannot share a game, so they are compared through common opponents on the same seeds. On those comparisons pass 3 is clearly better than pass 1, while pass 4 is level with or slightly ahead of pass 3.

**The passes have converged.** Pass 5 has the same features as pass 4. It was trained on 60,000 further games from pass-4 play, plus the p3 and p2 positions, 110,000 per cell. Because the features match, it can play pass 4 directly:

| Game (3,000 per row) | Seat in focus wins |
|---|---|
| Pass 5 against pass 4 ×2 | 33.4% [31.7, 35.1] |
| Pass 4 against pass 5 ×2 | 32.6% [31.0, 34.3] |
| Pass 5 against checklist ×2 | 84.4% [83.1, 85.7] |
| Pass 5 against solver ×2 | 70.2% [68.6, 71.8] |

Neither model beats the other, so another round of self-play no longer improves the policy, and pass 4 stays the reference model.

Two search variants were tried:
- **Pass 1:** simulating the model's top 6 plans with 32 races each won 35.9% [33.4, 38.3] against plain pass-1 BI ×2 over 1,500 games. That is a small gain.
- **Pass 3:** a full search of every plan before race 10, plus a top-8 lookahead before race 9, won 33.9% [31.5, 36.3] against pass-3 BI ×2. That is no measurable gain.

Plain BI is therefore the default. `lookahead N` in the advice tool gives the same kind of check for a single position.

**Accuracy.** Each model was checked against games finished by the models themselves, on held-out positions, with 128 simulated games per position (96 for the r9 row). Two held-out sets were used:
- 3,000 games of the pass-1 behaviour mix;
- 2,000 games of pass-3 self-play with 1 turn in 8 explored. These are the positions good play reaches.

Below, "excess RMSE" is the error left after removing the simulation noise, in percentage points. "Bias" is the average error in the choosing seat's own prediction.

The pass-3 trial is race 10 fitted with the pass-3 methods (`benchmarks/backward/gate10`).

| Cell | Pass 1, mixed set | Pass 3 trial, mixed set | Pass 4, mixed set | Pass 3 trial, self-play set | **Pass 4, self-play set** |
|---|---|---|---|---|---|
| r10_m0 | 6.8 | 5.5 | 6.0 | 5.0 | **3.4** |
| r10_m1 | 11.8, bias +2.5 | 10.0, bias +0.2 | 11.7, bias +0.1 | 6.4, bias +2.5 | **4.2**, bias +0.7 |
| r10_m2 | 12.6, bias −0.4 | 9.1, bias −0.4 | 10.7, bias +0.1 | 7.1, bias +2.7 | **4.7**, bias +0.3 |
| r10_m3 | 12.7, bias −5.7 | 9.3, bias +0.4 | 10.7, bias −0.5 | 6.7, bias +1.9 | **4.9**, bias +0.2 |
| r9_m0..m3 | | | | | **3.3–3.9**, bias within ±0.5 |

**Notes on the table**
- **The pass-1 column has no saved file.** It was measured interactively; the other columns are in `gate10/validate*.json`, `pass4-validate10*.json` and `tour4/validate-bi.json`.
- **Pass 4 trades accuracy between the sets.** It is the most accurate on positions good play reaches, but less accurate than the pass-3 trial on the old mixed positions, which it no longer trains on.
- **Earlier races were not checked this way,** because finishing a game by the models costs about 0.2 s per simulated game.

## What the policy does

The full race-by-race report (horses bought and sold, companies, entries, star jockeys, insurance, bets) is in [BACKWARD_POLICY.md](BACKWARD_POLICY.md).

Components of BI's turns by race, from 900 pass-4 games (a turn has up to two components):

| Race | Against BI ×2 | Against checklist ×2 |
|---|---|---|
| 2 | borrow 87%, buy a 3yo 36%, Stable 22%, Trainer 16%, sell the 2yo 13%, Insurer 10% | borrow 91%, Trainer 41%, buy a 3yo 30%, Stable 20% |
| 3 | borrow 62%, sell the 2yo 32%, buy a 3yo 31%, Trainer 14%, buy a 5yo 13% | borrow 60%, buy a 3yo 56%, sell the 2yo 29%, Trainer 28%, Stable 10% |
| 4 | borrow 60%, buy a share 33%, buy a 3yo 20%, sell the 2yo 20%, buy a 5yo 19% | borrow 59%, buy a 3yo 34%, Trainer 18%, repay 18%, buy a 5yo 15% |
| 5 | buy a share 62%, borrow 48%, repay 24%, buy a 5yo 17% | borrow 37%, repay 35%, buy a share 31%, buy a 5yo 24%, Insurer 15% |
| 6 | buy a share 67%, borrow 42%, repay 24%, buy a 3yo 16% | buy a share 56%, repay 37%, borrow 28%, buy a 3yo 15% |
| 7 | buy a share 39%, sell the 3yo 39%, buy a 4yo 30%, repay 25%, buy a 5yo 22% | repay 35%, buy a share 34%, buy a 4yo 28%, sell the 3yo 27%, buy a 5yo 23% |
| 8 | buy a 4yo 64%, repay 31%, borrow 24%, sell the 3yo 18% | buy a 4yo 73%, repay 41%, borrow 15% |
| 9 | buy a 5yo 42%, repay 40%, sell the 4yo 18%, buy a 2yo 14% | buy a 5yo 51%, repay 30%, buy a share 22% |
| 10 | spread out: repay 23%, sell the 4yo 21%, buy a 2yo 18%, sell the 5yo 16% | buy a bond 22%, sell the 3yo 21%, repay 15%, buy a share 13%, Agency 12% |

In short:
- Borrow early for a classic horse or a fee company.
- Against opponents who buy horses, take the Trainer early. The Stable is bought about as often against either kind of opponent, around 20% of race-2 turns.
- Buy shares in races 4–7.
- Buy the 4yo before race 8 and the 5yo before race 9.
- Repay as the prizes come in.

Why:
- **Fee companies.** The Trainer and Stable collect 3,000 and 2,000 kr. per rival horse on chance cards 28 and 19. The Insurer collects 500 kr. per race from each rival seat that insures (at most 1,000 kr.) and pays 2,000 kr. per rival horse on card 9.
- **Classic horses.** A 3-year-old is for race 6 (25k), a 4-year-old for race 8 (40k) and a 5-year-old for the maiden race 9. The 3-year-old is sold after race 6.
- **Shares.** All 10 normally sell, about three per player. Each share then pays a tenth of the final pot, typically about 15–17k for a 6k price, so nobody can let the others take them.
- **Star jockeys** are bought only at the end: in about 10% of race-10 turns against BI ×2 (4% against checklist ×2) and in under 1% of race-9 turns, never earlier. They change only two Galop cards, cost 5,000 kr., give 20% of the prize to the jockey service and count nothing at the end. So they pay only when a few points of race-10 win chance decide the 100k prize.

Typical results in pass-4 games (3,000 per row):
- **Final pot:** 149,000–171,000 kr. at the median.
- **Final wealth with BI ×3:** each seat about 195,000–201,000 kr. at the median; the winner about 276,000.
- **Final wealth against checklist ×2:** BI about 284,000 kr.; the winner about 293,000.

## Using it for your own game

Write your position in the format of [data/bi-advice.txt](../data/bi-advice.txt) and run:

    derby bi data/bi-advice.txt

The output lists every plan with your predicted win chance and every seat's. With `lookahead N`, the top 12 plans are also scored by letting the later managers reply by the model and simulating the coming race N times, which is useful in race 10. The `models` line points to the bundle of the latest pass (`benchmarks/backward/pass4/bundle.txt`). Bundles are not committed (pass 4 is 142 MB of text); the reproduce section rebuilds them. One advice query takes about a second.

## Reproduce

    scripts/roc build --opt=speed --output=.build/derby src/Main.roc
    uv venv .venv --python python3.14 && uv pip install --python .venv/bin/python numpy scikit-learn
    python3 benchmarks/backward_induction.py states --out benchmarks/backward/states-p1 --games 60000
    FIT="--sims 32 --sims-play 24 --fit-args --max-iter 600 --learning-rate 0.1 --max-leaf-nodes 127 --min-samples-leaf 40 --no-refit"
    python3 benchmarks/backward_induction.py states --out benchmarks/backward/states-p1 --games 60000
    python3 benchmarks/backward_induction.py fit --states benchmarks/backward/states-p1 --out benchmarks/backward/pass1 --seed 1 $FIT
    python3 benchmarks/backward_induction.py states --out benchmarks/backward/states-p2 --first 1100000000 --games 60000 \
        --behaviours bi bi bi checklist solver random --models benchmarks/backward/pass1/bundle.txt
    # cat each cell's file from states-p1, states-p2 into states-p12, then
    python3 benchmarks/backward_induction.py fit --states benchmarks/backward/states-p12 --out benchmarks/backward/pass3 --seed 3003 --max-states 80000 $FIT
    python3 benchmarks/backward_induction.py states --out benchmarks/backward/states-p3 --first 1200000000 --games 60000 \
        --behaviours bi bi bi checklist solver fees random --models benchmarks/backward/pass3/bundle.txt
    # cat each cell's file from states-p3, states-p2 (newest first) into states-p4, then
    python3 benchmarks/backward_induction.py fit --states benchmarks/backward/states-p4 --out benchmarks/backward/pass4 --seed 4004 --max-states 100000 $FIT
    python3 benchmarks/backward_induction.py play --models benchmarks/backward/pass4/bundle.txt --seats bi checklist checklist --count 3000 --out out.json
    python3 benchmarks/backward_induction.py validate --states HOLDOUT --models benchmarks/backward/pass4/bundle.txt --races 9 10 --per-cell 400 --trials 128 --out v.json
    python3 benchmarks/backward_induction.py traces --models benchmarks/backward/pass4/bundle.txt --seats bi bi bi --focal bi --count 900 --out t.json

These commands follow the published order (pass 1, pass 3 on p1 and p2, p3 from pass-3 play, pass 4) with the current code. Pass 1 was originally fitted with older code and settings (8 races per label, model-scored labels, 1,000 trees of 31 leaves), so a rerun gives a stronger pass 1 than the one in the tables. The bundles are tied to the feature set they were fitted with, so use the same build to fit and to play.

To regenerate the horse strengths:
1. For each race R from 2 to 10, write a file whose only line is `bi-race-samples R 300000 R`.
2. Run `.build/derby bi FILE > DIR/sR.txt` on each file.
3. Run `.venv/bin/python benchmarks/race_ratings.py DIR`. It rewrites `src/RaceRatings.roc`.

## Limits

- **Only management is optimised.** Bets, entries and in-race choices are the fixed checklist rules for everyone, so the values are win chances under those rules.
- **The models are approximations.** At races 9–10 the prediction error on self-play positions is about 3.3–5.1 pp excess RMSE, after removing simulation noise. Earlier races were not measured that way. All errors are measured against the models' own play, not against an exact solution, which does not exist for the full game.
- **"Best for each seat" is one particular equilibrium.** Each seat picks its own best reply given the models of the later seats. Against opponents who play very differently, for example a human who hoards shares, the advice is still good, but the predicted win chance can be off.
- **Snapshots rebuild the deck as fresh**, apart from a held illness card, which is what the engine's deck is between races anyway. The bank's running delta and the last drawer are not kept.
