# What the backward-induction model does

This report covers the pass-4 model from [BACKWARD_INDUCTION.md](BACKWARD_INDUCTION.md): what it buys, sells, borrows and enters in every race, and which decisions it does not make at all.

The data comes from fully traced games: 3,000 games per setup, seats rotated, on evaluation seeds the model never trained on. The setups are:
- BI against two checklist players;
- BI against two "solver" players;
- BI in all three seats (self-play, 9,000 BI seat-games).

Every number below is from these games unless it says otherwise. The summaries are in `benchmarks/backward/report/*.json`. The reproduce commands are at the end.

| Setup | BI win share | BI final wealth, median | Opponents' final wealth, median |
|---|---|---|---|
| BI vs checklist ×2 | 86.0% | 285,300 kr. | 106,900 kr. |
| BI vs solver ×2 | 71.1% | 267,500 kr. | 153,700 kr. |
| BI ×3 | 33.3% each | 198,100 kr. | (same) |

## Which decisions are the model's

The model chooses only the **management turn**: up to two actions before each of races 2–10, each from a different category (buy, sell, borrow, repay). It scores every distinct plan with its fitted win-chance model and takes the best one.

Everything else follows fixed rules, the same for every seat (`Backward.config`, `Game.preparer`, `Game.select_entries`):

| Decision | Rule used |
|---|---|
| Entries | The largest roster the seat can pay the fee for, at most two horses. If three or more are eligible, the two lowest horse ids. In race 10 only: withdraw everything when that cancels the race and the cancellation gives the seat a sure win. |
| Star jockey | A star jockey is a management purchase (5,000 kr., at most one per stable, kept across races). With one runner the star rides it. With two runners it rides whichever placement gives the seat the best chance that one of its horses wins (256 simulated races). |
| Insurance | Insure whenever the seat has a runner (or owns the Insurer) and has 500 kr. left after fees and bets, or owns the Insurer. |
| Bets | Checklist bet: the largest affordable chip (1,000 when the budget allows) goes on the colour of the first runner in field order, whoever owns it (Figaro first when every runner is a plain 2yo on the same start square). The remaining chips go on the second colour. At most 1,800, keeping 200 back in races 1–9. No bet with fewer than two colours or under 100 kr., and none in race 10 when the seat leads every rival by more than 34,200 kr. |
| In-race cards | Checklist: on red chance cards 10–12, take the extra trade only when a share is affordable, and buy the share. On red card 13 (a forced purchase) buy the cheapest affordable horse; on red card 14 (a free 3yo) take the first one. Otherwise pass. A star jockey always ignores the fall on blue galop card 15. |

So the answer to "does it always enter all its horses?" is: **in races 1–9 it always enters the largest roster it can pay the fee for, up to two (the two lowest ids). In race 10 it withdraws everything in about 14% of games against checklist players, when that cancels the race and gives it a sure win.** Neither rule is optimised. The details are in [Entries](#entries).

## Race by race

Share of BI's management turns that contain each action, against two checklist players (a turn has up to two actions, so the shares add up to more than 100%). The last column is BI's debt after its turn (median).

| Race | Most common actions | Most common whole plans | Debt after |
|---|---|---|---|
| 2 | borrow 92%, Trainer 40%, a 3yo 29%, Stable 18%, sell the 2yo 9% | Trainer + borrow 39%, 3yo + borrow 22%, Stable + borrow 17% | 8,000 |
| 3 | borrow 61%, a 3yo 58%, sell the 2yo 28%, Trainer 25%, Stable 10% | 3yo + borrow 32%, 3yo + sell the 2yo 20%, Trainer + borrow 17% | 12,000 |
| 4 | borrow 61%, a 3yo 32%, Trainer 19%, repay 16%, a 5yo 14%, Insurer 13%, sell the 2yo 13% | 3yo + borrow 16%, Trainer + borrow 14%, 4yo + borrow 8% | 18,000 |
| 5 | borrow 38%, repay 35%, a share 30%, a 5yo 24%, Insurer 15% | share + repay 13%, 5yo + repay 9%, share + borrow 8% | 18,000 |
| 6 | a share 57%, repay 35%, borrow 30%, a 3yo 13% | share + repay 22%, share + borrow 16%, share alone 11% | 12,000 |
| 7 | repay 36%, a share 35%, a 4yo 28%, sell the 3yo 25%, a 5yo 21% | share + repay 16%, 4yo + repay 11%, 4yo + sell the 3yo 8% | 4,000 |
| 8 | a 4yo 75%, repay 44%, borrow 16%, a share 12% | 4yo + repay 34%, 4yo alone 20%, 4yo + borrow 11% | 2,000 |
| 9 | a 5yo 50%, repay 31%, a share 24%, borrow 14% | 5yo alone 14%, 5yo + repay 14%, share + repay 11% | 0 |
| 10 | sell a horse 50% (the 3yo 18%, the 4yo or 5yo 12% each), a bond 23%, borrow 14%, a share 14%, repay 13%, a 2yo 10%, Agency 9% | pass 8%, sell the 3yo + bond 5%, sell the 4yo + bond 4% | 0 |

In self-play the plan is the same but contested:
- **Fee companies are shared out.** Each BI seat ends up owning each of Trainer, Stable and Insurer about a third of the time (33% each at its race-10 turn), against 95% Trainer when the opponents are checklist players, who never buy companies.
- **Shares come earlier.** 34% of race-4 turns buy one, against 5% against checklist players.
- **It carries more debt.** The median is 24,000 kr. after race 6 and still 12,000 after race 8, against 12,000 and 2,000.
- **Race 10 is a fight over runners.** The most common actions are selling the 4yo (23%), repaying (22%), buying a 2yo (19%; a previous winner in 17%) and selling the 5yo (16%). It buys a star jockey in 11% of race-10 turns.

## Horses bought

BI buys 4–5 horses per game; the median is 4 against checklist players and in self-play. It never trades with players; all horses come from the bank at their value, (1 + wins) × list price, or half that with the Horse Agency.

The horses it buys, per game, against two checklist players:

| Horse | Age | List price | Bought per game | When | Target race |
|---|---|---|---|---|---|
| Rusch | 3yo | 4,000 | 1.28 | races 2–4 (83%) | race 6 (3yo only, 25k first prize) and race 4 |
| Rose Room | 4yo | 5,000 | 0.93 | races 7–8 (70%), some 4–6 | race 8 (4yo only, 40k) |
| Rigel | 5yo | 15,000 | 0.81 | races 4–5 and 7, some 9 | races 5, 7 and 9 |
| Aldebaran | 5yo | 15,000 | 0.40 | race 9 (90%) | race 9 (maidens) and race 10 |
| Solitude | 4yo | 5,000 | 0.34 | race 8 (84%) | race 8, as the second 4yo |
| Orkan | 3yo | 3,000 | 0.12 | races 2–6 (87%) | race 6, as a second 3yo next to its own Rusch (81% of Orkan buys) |
| Figaro | 2yo | 2,000 | 0.11 | mostly races 9–10, once it has won | race 10 |

A horse can be counted more than once per game: it is often sold and bought back later.

The choice of horses follows race strength. Each horse has a strength rating per race, fitted from 2.7 million simulated races (`src/RaceRatings.roc`):
- **Rusch** is the strongest 3yo in races 4 and 6.
- **Rose Room** is the strongest 4yo in race 8, with Solitude second.
- **Aldebaran and Rigel** are the two strongest horses in races 2, 3, 5, 7, 9 and 10, at about twice the average weight. Race 4 is the exception: Pollux and Castor are stronger there and Rigel is only average. Among race-7 maidens Rigel is the strongest.

Checklist players buy different horses: Avalon (0.61 per game), Whispering (0.56), Rapid (0.42) and Orkan (0.41). Two of these, Whispering and Rapid, are among the weakest horses of their age.

What it buys by age and race, against checklist players:
- **3yo:** 881 in race 2, 1,756 in race 3, 955 in race 4. That is about one Rusch per game, bought before race 4.
- **4yo:** 855 in race 7, 2,252 in race 8.
- **5yo:** 420 in race 4, 710 in race 5, 624 in race 7, 1,514 in race 9.
- **Race 10:** mostly 2yo and 3yo horses that have already won (628 of 739 race-10 purchases were previous winners). Race 10 is open only to previous winners.

### Horses sold

Selling a horse returns its full current value, the same value it would count for at the end, so a sale costs no wealth. It sells horses that cannot run in the coming races:
- **The opening 2yo in races 2–4,** usually after it has won race 1. A 2yo with a win cannot run races 3, 5 or 9 (maiden races) or races 4, 6 and 8 (age limits), so after race 2 its next possible race is race 7. Of the race-2 and race-3 sales, 97% were winners.
- **The 3yo in race 7,** after race 6 is over, usually to pay for the 4yo.
- **Horses it cannot use in race 10.** 4yo horses are sold in races 9–10 (223 and 368 sales), 5yo horses almost only in race 10 (364). In race 10 it sells non-winners, which cannot run (669 of 1,487 race-10 sales), and more often previous winners beyond the two it can enter (818). It sells a horse in half its race-10 turns and buys a bond in 23%; 15% do both.

My reading of why: the sale removes exposure to the chance cards that charge per horse owned (cards 9, 19, 28). A bond pays 10% after the race. The code does not record reasons; this is inferred from the rules.

## Companies

Bought per game against checklist players (self-play in brackets):

| Company | Price | Per game | Mostly bought in |
|---|---|---|---|
| Trainer | 10,000 | 0.97 (0.34) | races 2–4 |
| Stable | 6,000 | 0.45 (0.34) | races 2–4 |
| Insurer | 10,000 | 0.45 (0.34) | races 3–5 |
| Horse Agency | 50,000 | 0.15 (0.11) | race 10 |
| Private Bank | 25,000 | 0.09 (0.11) | race 10 |
| Jockey service | 2,000 | 0.004 (0.07) | race 10 |

- **Trainer and Stable** collect 3,000 and 2,000 kr. per rival horse on chance cards 28 and 19.
- **Insurer** collects 500 kr. from each rival that insures in a race, and 2,000 kr. per rival horse on card 9. In return it pays the bank 20% of every insured claim.
- **Horse Agency and Private Bank** are bought late, when BI has the cash and nothing better to do with it.

## Shares and the Toto

- **When it buys:** shares from race 5, most in race 6. Against checklist players it buys 0.30 shares per race-5 turn, 0.57 in race 6 and 0.35 in race 7. In self-play it starts a race earlier.
- **How many it ends with:** the median is 3 shares, and three or four in 63% of games against checklist players.
- **The pot:** the median final pot is 150,000 kr. against checklist players and 163,000 in self-play.

## Debt

It borrows one step in most early turns, up to a median of 18,000 kr. in races 4–5, then repays as the prizes come in:
- against checklist players the median is debt-free by race 9;
- in self-play the median debt is still 4,000 kr. after race 9.

## Entries

The entry rule is fixed (see the first table). Against checklist players:
- **The maximum allowed, nearly always.** In races 2–9 it enters the maximum allowed in 89–100% of races. Most of the rest are races where it owns no eligible horse.
- **It often owns a horse that cannot start.** That is the entry rules at work, not a choice: the age limits in races 6 and 8, maiden-only races 5 and 9, previous winners only in race 10, plus horses that are sick. Share of races where BI owns at least one horse that is not eligible: 66% in race 5, 76% in race 6, 98% in race 8, 98% in race 9, 57% in race 10.
- **Two lowest ids, not the two best.** With three or more eligible horses it enters the two lowest ids, which is often not the two strongest. This happens in 28% of race-7 starts against checklist players. In 95% of those (808 of 851) it leaves out a horse rated stronger than one it entered, typically Rose Room or Rigel left at home while Rusch and a cheaper horse run. The models were trained with this rule, so they value positions knowing it, but **entering the strongest two would be a free improvement** for a human player.
- **Race 10 withdrawals.** It enters nothing in 14% of race 10s although it has eligible horses (0.2% in self-play). Against checklist players race 10 is cancelled in 437 of 3,000 games. BI's own withdrawal causes 422 of these, and BI wins all 422 (434 of all 437). When BI is far enough ahead, it withdraws its horses, the race is cancelled and nobody can catch up.

## Star jockey, insurance, bets

- **Star jockey:** bought almost only for race 10. Against checklist players every purchase is for race 10; against solver players 4 of 303 are for race 9; in self-play 58 of 1,011 come earlier (53 for race 9):
  - 4.4% of games against checklist players, 10% against solver players, 11% of seats in self-play;
  - whenever it owns one and has a runner, the star rides.
- **Insurance:** when it has a runner, BI insured 65% of the time in race 2 (cash is tight then), 86% in race 3, and 94–100% from race 4 on (against checklist players).
- **Bets:** 1,600 kr. in race 1 every time (all its cash after the 200 kept back). From race 2 on usually 1,800 kr.: about 70% of race-2 bets, 85% of race-3 bets and 93–100% in races 4–9. In race 10 against checklist players the median bet is 0, because BI usually leads by more than 34,200 kr.

## Races won

The share of each scheduled race that a BI horse wins, against checklist players:

| Race | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 |
|---|---|---|---|---|---|---|---|---|---|---|
| BI wins | 34% | 31% | 41% | 47% | 42% | 45% | 57% | 49% | 55% | 50% |

Race 10 was cancelled in 14.6% of these games, almost always by BI's withdrawal, so BI won 59% of the race 10s that were run.

In self-play every seat wins a third of every race.

## Limits

- **Only management is optimised.** The entry rule (two lowest ids), bets and in-race choices are fixed rules, so the win shares assume everyone plays them.
- **Single-model data.** All numbers come from the pass-4 model on one seed range. Shares within about ±2 percentage points are within sampling noise at this size.
- **Reasons are inferred.** The "why" lines come from the rules and the race-strength ratings. The model only reports which plan scores best.

## Reproduce

```sh
scripts/roc build --opt=speed --output=.build/derby src/Main.roc
for s in "bi checklist checklist" "bi solver solver" "bi bi bi"; do
  .venv/bin/python benchmarks/bi_report.py collect --models benchmarks/backward/pass4/bundle.txt \
    --seats ${=s} --count 3000 --out /tmp/$(echo $s | tr ' ' -).jsonl.gz
done
python3 benchmarks/bi_report.py analyse /tmp/bi-checklist-checklist.jsonl.gz --out benchmarks/backward/report/bi-checklist-checklist.json
python3 benchmarks/bi_report.py analyse /tmp/bi-checklist-checklist.jsonl.gz --focal checklist --out benchmarks/backward/report/opp-checklist.json
```

Games 3,000,700,000 onwards. Traced games log every entry, star, bet, insurance choice and race result (`bi-play … trace` now records the game log); tracing does not change the games.
