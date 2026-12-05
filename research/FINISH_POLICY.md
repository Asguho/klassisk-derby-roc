# A certified late-race option in tournament play

A profile may set any seat to `finish-aware`. For example, the lines `game 156 0 strict` and `policies finish-aware cash horses` play an entire tournament with the first seat using it. The profile follows `adaptive` for management, entry, jockey assignment, insurance, regular betting and ordinary in-race choices. A focal player searches when race ten is running, a horse is within six fields of its goal, and the player has two or more actions available. The largest printed programme move is six. A finishing card can move a horse farther, so the gate deliberately leaves some opportunities to the baseline. [Policy](../engine/FinishPolicy.roc) · [Tournament integration](../engine/Game.roc)

The engine evaluates every legal root action under sequential three-seat max-n with public card inventories, current bets, the observed racing and financial positions, the selected Toto strip and actual remaining balance. It uses six strategic or random events of lookahead and up to 256 visited search nodes per choice. Deterministic progress between events uses the normal game transitions. Post-race payments and asset sales use the shared final tournament payoff. The secondary comparison uses expected wealth, followed by menu order for a complete tie. Unknown payouts and unresolved creditors produce utility intervals. The chooser changes an action only when the solver can eliminate every competing action under those intervals. Explicit player instructions and recorded actions have priority over the chooser. The actual seed is absent from its inputs. [Search and certificate](../engine/FinanceSearch.roc) · [Financial payoff](../engine/TournamentSettlement.roc) · [Replay](../engine/FinancialReplay.roc)

A seat can consequently take a locally certified action and still have an uncertain full-game winning chance. The certificate assumes rational subsequent players. A fixed opponent that systematically chooses differently can change the value of the focal action. The tournament experiment below measures what the policy actually does against specified opponents.

## A decision that changes in a played game

Run `./derby play data/finish-aware-replay.game`. This explicitly selected demonstration uses an earlier recorded tournament from opening seed 24. The file supplies the focal seat's observed management and betting choices and earlier in-race card responses. Seat 2 can choose its order freely in the tenth race. The two other seats use `shares` and `cash`. Changing only `finish-aware` to `adaptive` gives a paired comparison with the same prior choices, bets and initial random seed. This example was identified separately from the unrestricted policy experiment. [Replay file](../data/finish-aware-replay.game) · [Public checkpoint and deeper search](REACHED_RACE.md)

Seat 2 reaches the round-13 decision with Caruso and Tristan on field 30. A separate 127-node search of each legal action under the policy's six-event limit encloses its winning chance as follows.

| First horse | Lower | Upper |
|---|---:|---:|
| Caruso | 41/1092 (3.75%) | 181/420 (43.10%) |
| Tristan | 2621/4368 (60.00%) | 1669/1680 (99.35%) |

The positive gap certifies Tristan first despite unresolved odds. On the played path, the policy runs five searches totaling 1,280 nodes. It reverses the current order in rounds 13 and 14. Caruso eventually wins under both policies with printed multiplier 10 and a final Toto balance of 118,000 kr. Final wealth in both games is 120,600 kr., −800 kr. and 177,200 kr. respectively. This single realization illustrates the difference between choosing an action on its conditional winning chance and observing one outcome after choosing it.

## Paired policy experiment

The hypothesis was that occasional certified actions could improve whole-game outcomes, but opportunities might be scarce for a share-buying focal player. The baseline and challenger share the same opening and random seed within each pair. The focal seat rotates through the three positions. Its next clockwise opponent uses `cash` and the other uses `horses`. All tournaments start with pot zero and use the photographed strip as laid. Even-numbered cases use strict printed odds. Odd-numbered cases use a sensitivity assumption of gross multiplier two on a consequential unmarked or absent runner-up. No paired comparison changes the convention. These parameters and the six-field gate were fixed before the unrestricted holdout. A separate six-seed pilot checked the measurement path. [Experiment driver](../scripts/finish-policy-study)

The scripts reject a pair if there was no policy departure yet anything in its realized history or estate differs. Each missing terminal utility contributes the full interval [0,1]. Paired utility differences lie in [−1,1]. For each odds profile separately, the reported 95% interval adds √(2 log(40)/n) to each side of the empirical difference interval, using independent-seed sampling as the statistical model. This contains the Hoeffding uncertainty of both endpoints. The interval includes unresolved games even when both searches hit the same frontier. [Summary calculations](../scripts/finish-policy-summary)

### Results

In **2,016 held-out pairs**, 874 tournaments played race ten. The chooser searched 222 decisions across 118 games and visited 56,505 nodes. It certified the baseline's action twice. It changed zero unrestricted decisions. The two policies consequently produced identical histories at every observed step. Exactly 1,279 pairs reached terminal scoring. The other 737 pairs retain their unresolved outcomes.

| Odds convention | Pairs | Race ten played | Terminal pairs | Games searched | Decisions searched | Certified | Focal utility sum in terminal pairs |
|---|---:|---:|---:|---:|---:|---:|---:|
| Strict | 1,008 | 218 | 302 | 27 | 43 | 0 | 1,305/6 |
| Hypothetical gross 2 | 1,008 | 656 | 977 | 91 | 179 | 2 | 3,930/6 |

Canceled final races can still reach tournament scoring. The observed difference in focal winning probability among terminal pairs was zero in both profiles. Including unresolved games gives empirical difference intervals [−70.04, +70.04] percentage points under strict odds and [−3.08, +3.08] under gross two. The conservative marginal 95% intervals are ±78.60 and ±11.63 percentage points respectively. The 96 first seed pairs were also run on the development backend and matched the optimized binary on all outcomes and search counts. [Per-seed data](../benchmarks/finish-policy.csv.gz) · [Computed results](../benchmarks/finish-policy.json)

The optimized binary consumed 49.07 CPU seconds for the baseline and 51.58 CPU seconds for the challenger over all tournaments, including fresh process startup and replay logging. Summed process wall times were 53.47 and 55.66 seconds. Compiler build time is excluded. The runtime measurements share the machine with other work and the order of paired binary invocations alternates. Reproduce with `scripts/roc build --opt=speed --output=/tmp/finish-derby src/Main.roc`, `scripts/finish-policy-study /tmp/finish-derby` and `scripts/finish-policy-summary benchmarks/finish-policy.csv.gz`.

The conditional seed-24 example demonstrates that the implemented decision can matter when the same owner controls two eligible winners. Under unrestricted play the focal player spends purchase opportunities on shares, and qualifying late choices were rare. Merely playing the final gave 118/874 chances to try the policy in at least one live decision. Most searches that did run could not separate the alternatives. The separate seed-24 intervention and the held-out matchups answer different questions. A candidate future experiment would compare a larger search budget and a horse-buying management policy factorially on a fresh seed block, measuring how often an eligible choice occurs separately from whether the search can certify it.
