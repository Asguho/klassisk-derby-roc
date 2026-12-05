# What does assigning a star jockey buy?

**In the race-three field Tristan, Rigoletto, Caruso, assigning the only star to Caruso increases his race-winning probability from 29.25550% to 33.05470%, a gain of 3.79919 percentage points.** Tristan remains the most likely winner at 37.66299%. If you already own the jockey service, the extra expected gross race-three prize from assigning your rider to Caruso is about 76 kr. Buying a rider for this race alone costs 5,000 kr. and uses a regular buying action. Later assignments, resale, the horse's new win record and wagers also matter to the purchase decision. [Exact starred counts](../benchmarks/star-assignment/race3-Caruso-exact.json) · [Unstarred counts](../benchmarks/opening-census/resolved.csv)

## What the rider actually changes

The recovered 2023 Galop text explicitly names the star on two cards. On **15, Styrt**, the rider's owner may ignore the fall. Otherwise the horse waits until all active rivals have caught or passed it, and ranks last while still fallen. In this study the rider always ignores it. On **18, Protest**, the horse automatically escapes disqualification in the finishing stretch. No ordinary movement bonus appears in the 2023 card transcription or the historical Danish and Swedish rules examined. Card 17's extra field applies to every jockey. Card 20 still makes a ridden horse lame and returns it to the bank. The photographed movement programme continues to determine ordinary moves. The target edition's full jockey reference remains unverified. The older Swedish rider card has a broader description of avoiding bad riding and overdriving, without specifying extra fields. [2023 card transcriptions](../data/simulator-card-text.json) · [Historical Danish rules](https://spilregler.dk/derby/) · [Historical Swedish rider certificate](https://cdn.steamusercontent.com/ugc/1016066330811785042/2A3473EA95650862679DC850236B357F06A71DB8/) · [Roc card effects](../engine/Galop.roc)

A stable can own one 5,000-kr. rider and assign it to one horse before a race. It stays with that horse for the race and may be assigned elsewhere for the next race. A/S Jockey-tjenesten is a **separate 2,000-kr. company** that collects star-prize commissions across all stables. The model contains five physical riders. With three stables limited to one each, the two rivals cannot exhaust the stock. They can buy a unique horse or the jockey-service company before your next purchase. In the historical final scoring profile the rider itself contributes no final asset value if still held; a legal prior sale can recover cash. [Inventory and scoring conventions](ECONOMY.md) · [Market implementation](../engine/Market.roc)

## The same horse in two starting positions

Each row compares a fixed lineup with only the named horse's star assignment changed. All columns refer to the race itself. The samples use 32,768 matched initial Galop permutations per lineup. The confidence intervals cover all 18 estimated changes in race-winning probability simultaneously at 95% under independent trial sampling.

| Race and ordered field | Ridden horse | Race win, unstarred → star | Gain in percentage points | Expected extra gross place prize | Change in owner's prize if service commission goes elsewhere |
|---|---|---:|---:|---:|---:|
| 3 · Tristan, Rigoletto, Caruso | Caruso | 29.26% → 33.05% | +3.80, exact | +76 kr. | −223 kr. |
| 6 · Rusch, Comet, Vitesse | Rusch | 40.23% → 47.82% | +7.59 [6.91, 8.26] | +1,607 kr. | −1,498 kr. |
| 6 · Vitesse, Comet, Rusch | Rusch | 31.44% → 36.19% | +4.75 [4.26, 5.23] | +1,055 kr. | −1,634 kr. |
| 8 · Rose Room, Sweet Sue, Whispering | Rose Room | 50.19% → 58.52% | +8.33 [7.61, 9.05] | +2,807 kr. | −2,685 kr. |
| 8 · Whispering, Sweet Sue, Rose Room | Rose Room | 37.47% → 42.38% | +4.91 [4.39, 5.43] | +1,728 kr. | −2,870 kr. |
| 10 · Caruso, Rusch, Rose Room | Rusch | 34.34% → 39.91% | +5.58 [4.93, 6.21] | +5,304 kr. | −4,678 kr. |

Race six admits only three-year-olds and pays 25,000 kr. for first, 10,000 for second and 5,000 for third. Race eight admits four-year-olds and pays 40,000, 15,000 and 10,000 in a three-runner field. Race ten pays 100,000 for first and all three horses in that illustrative lineup must already have won a previous race. The prize changes in the table include all paid places. A protected horse can earn a placing even if a different runner wins. [Printed programme transcription](../engine/Programme.roc) · [All 18 assignments](../benchmarks/star-assignment/results.csv)

Both protections contribute. For Rusch going first in race six, disqualification immunity alone added an estimated 3.26 points. Ignoring the fall added another 4.33 points compared to the rider who always accepts it. For Rose Room going first in race eight those changes were 3.90 and 4.43 points. Card encounters depend on the opponent and turn order. In the Caruso matchup, identical permutation pairs included 1,276 wins gained and 28 wins lost with the rider: altered timing sometimes lets a rival take the winning draw. [Race-three observations](../benchmarks/star-assignment/lineup-0.json) · [Race-six observations](../benchmarks/star-assignment/lineup-1.json) · [Race-eight observations](../benchmarks/star-assignment/lineup-3.json)

## When to spend the buying action

The app diverts 20% of every prize earned by a ridden horse to the jockey service. If the service belongs to another owner or the bank, a race-prize-only comparison favors assignment when the new expected gross prize exceeds **125% of the old gross prize**. For Rusch in the first race-six lineup, expected gross prizes go from 13,918 to 15,526 kr. The outside commission exceeds the gross increase. If your stable owns the service, it receives both parts and keeps the whole 1,607-kr. change. If a rival owns the company the commission also improves that rival's estate. Historical company text establishes the rate; the payer remains an edition assumption. The optional bank-funded commission profile leaves the rider's owner the full prize regardless of service ownership. [Ledger](../engine/Ledger.roc) · [Rule register](RULES.md)

A rider deserves a buying action when enough eligible starts remain, the horse's win advances its value or Derby eligibility, and your personal or Toto position rewards the same outcome. Financing and any different purchase that rivals could take before your next turn belong in the same comparison. With one runner and no future starts, the extra gross prize alone in the pictured early race is small. The present experiments measure the marginal racing effect of **assigning an already available rider**; the probability of ultimately beating both rivals after purchasing one also depends on the continuation from the actual market position.

## Experiment and checks

For each physical Galop permutation, seven Roc runs use the same order and fresh start: no rider, or a rider on each of the three horses under each of two legal fall decisions (always accept or always ignore). The Fisher–Yates shuffle uses rejection-sampled uniform indices. Cards follow the existing returned-queue and holding rules. The study calls the production Roc engine for every move, card, fall choice, finish, placement and prize. Chance draws have no immediate mechanical effect in this projection, which conditions on unchanged racing rights, solvency and fixed runner order. The runner-up and prize dependencies are retained. Every sampled race terminated within the 10,000-step resource guard. A guard failure aborts the experiment.

The exact Caruso computation uses the separate factored solver with that rider fixed throughout and a deterministic fall choice. It resolved all 20! initial card permutations in 229,382,211 weighted transitions with zero remaining mass. The starred Caruso win count was 804,188,361,545,856,000, compared with the prior unstarred count of 711,757,683,375,971,760. Both use denominator 2,432,902,008,176,640,000. The paired Monte Carlo estimate was +3.809 points, with interval [3.33, 4.28]. The other lineups' results are estimates. [Factorization](FACTORED_TRACK.md) · [Roc experiment](../src/StarAssignmentStudy.roc)

The paired contrast equals the probability of gaining a win minus the probability of losing one. For each of those marginal Bernoulli probabilities, invert the one-sided fixed-sample Chernoff bounds on each tail with error 0.05 / (4 × 18). Subtract the upper bound on losses from the lower bound on gains for the lower endpoint and reverse them for the upper endpoint. The union bound covers all 18 contrasts, including the shared datasets across assignments, under the random-stream interpretation. The intervals cover race win differences. The prize columns report sample means. [Interval computation](../benchmarks/star-assignment/report.py)

```sh
scripts/roc test src/StarAssignmentStudy.roc
scripts/roc build --opt=speed --output=/tmp/derby-star-study src/StarAssignmentStudy.roc
for i in 0 1 2 3 4 5; do
  /tmp/derby-star-study "$i" 32768 84300917 > "benchmarks/star-assignment/lineup-$i.json"
done
/tmp/derby-star-study exact 0 2 > benchmarks/star-assignment/race3-Caruso-exact.json
python benchmarks/star-assignment/report.py
```
