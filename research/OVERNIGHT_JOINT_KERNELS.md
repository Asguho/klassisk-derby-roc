# Joint track kernels and three-player betting

The fresh-grid experiments here use the default photo-anchored board geometry, printed horse programmes, initial shared programme index zero, specified movement order, no handicap and no star. A player may own several runners. The track projection assumes every entrant stays solvent and no financial decision changes the lineup. It retains the winner, color, finish round, scoring order, runner-up field, gross payout, lame horses and disqualifications in a single outcome. Different records with the same winner can have different payouts and different horse ownership consequences. Whole-game values require the financial transitions and all three stables' decisions. [Race evidence](RACE.md) · [Financial replay](FINANCIAL_REPLAY.md)

## Exact transition reuse

Each live node has a mechanical ID and an inventory word. The ID preserves the absolute round and each horse's elimination cause alongside the existing race key. It distinguishes the pre-finish and ordinary draw contexts, actor, already proposed move, relevant previous move, skip, wait and steady-speed effects. The lineup and rules stay fixed during a solve. The detailed terminal description is itself interned. Every ID is assigned after a full key equality comparison by Roc's dictionary.

For a fixed mechanical ID the next movement after a named legal card is independent of the unseen inventory. The simulation uses the real Race transitions to compute fourteen possible successors once. It restores all physical cards other than retained copies to make that row, while the actual posterior inventory controls which edges are legal and how much mass they carry. This remains valid until the first draw from the known return queue. The draw layer with n unknown cards carries m units of permutation mass. If a card kind has c copies, its successor receives (m/n)c. Each concrete physical prefix represents an (n!)-sized block of shuffles, proving the division integral. Each root uses precisely 20! = 2,432,902,008,176,640,000 units. Every exported packet verifies conservation against its unresolved remainder. [Joint factorization](../src/JointTrackKernel.roc) · [Deck and race key](../src/TrackDP.roc)

The width guard retains terminal masses accumulated before the guard. The remainder includes all discarded work. A separate calculation may condition on the first named card. Multiplying each child's lower bounds by the physical multiplicity of that card yields lower bounds on the original event masses after adding the disjoint branches. Taking the larger of two independently established lower bounds on the same event remains valid. Subtracting all such bounds from 20! accounts for exactly the unresolved upper budget. No omitted probability is redistributed.

The three-runner census also replays the original return queue of every surviving age-two prefix. It checks the surviving mass against the forward enumeration and leaves deterministic cycles unresolved. For mixed ages, the separate queue solver uses a viable-suffix test which counts possible further ordinary blue squares and adverse pre-finish cards. Nonsteady horses only move forward. A steady horse can encounter a pre-finish check upon a printed six while its effective move is four. This can make even a +1 card survive, so cards 9 and 17 are included in the conservative count. A blue field consumed by a nonterminal ordinary draw and a distinct adverse pre-finish card consumed by a nonterminal stretch draw each pay for one surviving step. The default direct-bonus rule, maximum printed move of six and the location of the last blue field five spaces before the finish are part of this bound. The exact successor membership test refines the count. Replaying only the viable histories restores all held and queued identities, absolute rounds and elimination causes. Any output that reaches the end of the fresh deck without a width cut must independently agree on the total surviving mass before a correction is accepted. [Detailed queue replay](../src/JointGridStudy.roc) · [Mixed-age viability](../src/JointQueues.roc) · [Earlier age-two proof](FACTORED_TRACK.md)

## Validation and measured cost

| Fresh ordered grid | Exact joint cells compared | Ordinary DP CPU seconds | Factored DP CPU seconds | Ordinary peak KiB | Factored peak KiB |
|---|---:|---:|---:|---:|---:|
| Rusch, Rose Room | 204 | 11.49 | 1.31 | 221,936 | 49,788 |
| Figaro, Tristan | 157 | 9.06 | 1.03 | 187,884 | 35,036 |

Both algorithms traversed the same 7,032,134 and 5,406,654 arcs respectively and agreed on every terminal weight. All 4,101 cells across all 20 ordered age-two duels matched the previously independently verified archives. The older archive recorded an unknown multiplier for unmarked fields and absent runners. The comparison maps those two cases to the player's confirmed zero return. A separate returned-queue check on Figaro, Caruso, Rigoletto found 6,543,360 physical shuffled orders surviving to recycling. Its 9,088 distinct kind-prefix tails produced 24 joint outcome corrections and reproduced the archived, independently computed winner corrections. [Timing measurements](../benchmarks/joint-track/comparison.json) · [Independent age-two oracle](../tests/verify_duel_exact.py) · [Returned-queue reference](../benchmarks/opening-census/Figaro-Caruso-Rigoletto-tail.json)

Two numbered workers checkpoint all 380 ordered two-runner grids and up to 6,840 ordered three-runner grids, prioritizing the age-restricted two-, three- and four-year-old contests. The three-runner job also includes five-year-olds and mixed-age lineups. A lower-priority sidecar adds queue corrections and runs exact betting continuations. All three use the same one logical CPU. When the environment is suspended, the last durable packet identifies completed work. A produced bound can require deeper partitioning. The progress files identify the coverage achieved. [Duels](../benchmarks/joint-track/progress.json) · [Three runners](../benchmarks/joint-grid/progress.json) · [Betting](../benchmarks/joint-continuations/progress.json)

## Betting decisions under rational replies

The public sequential betting solver takes 1–3 participating colors, three bankrolls and mutually exclusive weighted rows containing the winning color, gross multiplier and pre-bet final wealth of each stable. A cancelled race refunds all stakes under this experiment's convention. Rows may encode premiums, horse losses or Toto proceeds when the supplied terminal wealth law is valid for every candidate bet. Cash-sensitive red cards, forced sales, changes to the weights, or later strategic responses invalidate a fixed-base reduction unless independently accounted for. The separate game solver is needed in those cases.

For every affordable allocation by seat 0, the solver reports the optimizing responses of seats 1 and 2 and all three terminal win utilities and expected wealths. It optimizes each acting seat's own win probability, using expected final wealth to resolve ties and the first allocation in enumeration order for any remaining tie. Tied winners split a point. Sixths represent utility exactly and signed 128-bit integers accumulate weighted wins and wealth. Choosing among the root actions implements the same backward induction at the first seat. Independent exhaustive enumeration with high integer masses, unequal wealth, refunds and tied outcomes agreed on all 32 root decisions in one- and three-color test games. The census also compares its recommendation with the available independently checked two-color archive. [Roc solver](../src/JointBetStudy.roc) · [Independent test](../tests/verify_joint_bet.py)

For a concrete color effect, Rusch and Rose Room are both red. With equal fixed pre-bet terminal wealth of 100,000 kr. and 1,800 kr. available per bettor, there are 16 affordable marker subsets per player and precisely 4,096 profiles. With the confirmed payouts, the first bettor optimally passes and both followers stake all 1,800 kr. on red. Their probabilities of winning the game in this conditional betting experiment are 40.996%, 29.502% and 29.502% respectively. The first bettor benefits on zero-return outcomes while the other two split the utility when their identical positive bets succeed. When all three tie, the utility is one-third each. A different financial lead, conditional wealth law or betting order can change that decision. [All root decisions with optimal replies](../benchmarks/joint-continuations/bets/Rusch--Rose_Room.json.gz)

## Reproduction

Run these commands in the repository root with its pinned compiler and platform. The census scripts reject a mismatching binary digest when resuming previously measured checkpoints. Keep each validated binary when transferring a live run. All saved kernel and betting tables are readable as gzipped JSON.

```sh
scripts/roc build --opt=speed --output=.build/joint-track src/JointTrackBench.roc
scripts/roc build --opt=speed --output=.build/joint-grid src/JointGridBench.roc
scripts/roc build --opt=speed --output=.build/joint-queue src/JointQueueBench.roc
scripts/roc build --opt=speed --output=.build/joint-bets src/JointBetBench.roc
.build/joint-track Rusch 'Rose Room' 20 1200000
.build/joint-grid Figaro Caruso Tristan 20 14000000
.build/joint-queue Figaro Caruso Rigoletto
python tests/verify_joint_bet.py
python benchmarks/joint_track_census.py
python benchmarks/joint_grid_census.py
python benchmarks/joint_followup.py --once
python benchmarks/joint_bet_advice.py benchmarks/joint-track/results/Rusch--Rose_Room.json.gz
```

Use `--cash A B C` for available marker budgets and `--wealth A B C` for fixed terminal wealths. The optional `--wealth-file FILE` accepts a JSON array of records with `outcome` exactly matching a kernel event and `wealth` containing three integers. The exporter verifies complete coverage. The per-root difference from the optimum for seat 0 is the difference of the respective win numerators divided by the printed win denominator. [Exporter](../benchmarks/joint_bet_advice.py)
