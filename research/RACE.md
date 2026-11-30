# Evidence for the ordered-lineup race kernel

## Board, horses and order

The scanner dataset for four lanes agrees with every goal coordinate and every colored field in the player's reconstruction. There are 156 legal lane/field combinations when start and goal are included. Each curve spans five inner fields and 5, 7, 9 or 11 lane-specific fields. Uniformly subdividing the whole bend reproduces all 24,336 ordered comparisons against the independent simulator. Close inspection of the 2023 photograph shows two edges of a central colored stripe crossing all four lanes in a continuous straight line. The uniform-bend model splits those ties. For example, the front edges of age-two field 9 and age-five field 12 coincide on the physical first bend. The default PhotoAnchors model aligns both edges of that stripe and subdivides only the ordinary fields on either side; every half has 2, 3, 4 or 5 ordinary fields. Exact integer coordinates use 13,860 units per straight field. The two geometries disagree on the comparison of 28 unordered pairs of cells. Uniform subdivisions within a half-bend are still a reconstruction; further front-edge measurements could revise near ties. The simulator geometry remains selectable through simulator-bends. [Historical Danish rules](https://spilregler.dk/derby/) · [2023 board photograph](https://boardgamegeek.com/image/7708320/jagersro-second-edition) · [pinned lane data and ordering](https://github.com/PolygeneLubricants/derby-simulator/tree/3e3818daba523b987df6eef723de264a57d2cbc2/src/Derby.Engine.Race/Board/Lanes)

| Rule and edition | Evidence, interpretation and uncertainty | Implementation and test |
|---|---|---|
| Four single-age lanes, 2023 | User setup photograph and independent board agree. Shared start coordinate zero, goals 32/36/40/44. | Board, BoardEvidence |
| Blue and red fields, 2023 | Six of each per lane. All 48 match the independent tables. | BoardEvidence |
| Front edge and level, historical with 2023 simulator corroboration | Strict physical edge for overtaking, a level horse qualifies as caught. Resolve scoring ties by turn order. Distinguish physical leader from crash-adjusted placement. | BoardEvidence, RaceEvidence |
| Odds, 2023 | Reading inward from the finish, gross multipliers are 20, 10, 5, 4, 3 and 2. Seven or more fields short pays zero. A finish with no second active horse also pays zero, as confirmed by the player. | Board.odds; RaceEvidence |
| Twelve-round movement, historical and photographed 2023 cards | Same column for every contestant, restarting at column 1 after 12. Skips do not pause the shared index. | HorseData, RaceEvidence |
| Horse identities and movement | 17 physical 2023 cards match the C# stable. Swedish card faces independently confirm the other three. Photo table headings I–V denote prior wins. Rusch costs 4,000, Orkan 3,000, Whispering 5,000 in the Swedish deck. Their movement programmes match the independent simulator exactly. | HorseData program fingerprints and value |
| Horses and valuation beyond the visible card data | 2,000 and 10,000 price groups reach five times price at four wins and the legible Danish cards repeat that value at five. 3,000/4,000/5,000 groups grow by purchase price per win through five. The 15,000 group has an observed four-win value 75,000 and an unresolved Danish fifth-win inscription. Races open to previously winning five-year-olds restrict them to at most four wins. | HorseData.value; full-game schedule in Programme |
| Registered movement order, historical | Owner may determine which of their two runners moves first, including near the finish. A supplied fixed order commits to a sequence. Exactly one horse per owner removes that decision. | Race.start/step; Matchups restricts to three entries |
| Race termination, historical and simulator | First finisher ends the race immediately. All eliminated interrupts the race; no winner. A single survivor in a race that started with multiple entries still runs. A race with fewer than two initial entries is outside Race.start. | RaceEvidence; Matchups identifies abandoned/censored samples |

Sources for horses include the player's 2023 photographs, [the independent horse collection](https://github.com/PolygeneLubricants/derby-simulator/blob/3e3818daba523b987df6eef723de264a57d2cbc2/src/Derby.Engine.Race/Horses/HorseCollection.cs) and the [Swedish component image collection](https://steamcommunity.com/sharedfiles/filedetails/?id=522943897). Current Danish prices for the three unseen cards are corroborated historical values.

## Galop cards and timing

Numbering follows the supplied 2023 list and the verified sequence in the simulator's 2023 Traditional deck definition. Its card descriptions are secondary transcriptions. No full 2023 rulebook page with the corresponding twenty clarifications was supplied. Each entry has a dispatch test in Galop. RaceEvidence tests movement, held-card transitions, catches, elimination, ranking and odds in context. [2023 deck transcription](https://github.com/PolygeneLubricants/derby-simulator/blob/3e3818daba523b987df6eef723de264a57d2cbc2/src/Derby.Engine.Race/Ruleset/Variations/Derby2023/Derby2023GallopDeck.cs)

| Number | Field draw | Pre-finish draw | Confidence |
|---|---|---|---|
| 1–5 | Advance two | Add two to pending movement | High effect, medium timing |
| 6 | Advance four | Add four | Same |
| 7 | Advance five | Add five | Same |
| 8 | End turn normally | Cap this movement at two | Medium-high |
| 9 | Hold through race, move four on subsequent rounds, suppress blue landings | Use printed programme capped at four; retain through race | Medium, see stretch test |
| 10 | Nonleader repeats latest movement | Finish | Medium; replay distance interpretation differs |
| 11 | End turn normally | Skip one round | Medium; duration option |
| 12–14 | Skip next round | Skip one round | Medium; duration and card return options |
| 15 | Remain until all active rivals catch or pass. Rank last while still affected. Star jockey may decline | Same | Medium; held until release. Zero followers means effect already satisfied |
| 16 | Nonleader advances to last own field strictly behind leader | Finish | Medium-high |
| 17 | Advance one | Add one | Medium-high |
| 18 | End turn normally | Eliminate unless protected by star jockey | Medium-high |
| 19 | Hold until a following horse catches or passes; release immediately when none behind | Leader ends current turn; nonleader finishes | Medium; following identity option |
| 20 | Eliminate as lame; return title to bank and resolve insurance in the economy | Same | High card effect. Race retains distinct Lame status |

Historical bottom-of-deck return when a card expires is implemented by Deck. Galop 9, 15, 19 and temporarily effective skip cards are held, conditional on their effects. Immediate cards re-enter at the bottom before a further draw. Simultaneous releases of waits are put back in slot order. Exact ordering in that rare case needs the 2023 text. The trace keeps all card numbers, while the conditional solver can combine exchangeable copies 1–5 and 12–14. The two classes are indistinguishable throughout draw, holding and return when applied consistently to the entire deck.

## Named sensitivity profiles

The base profile draws before a horse can finish using its normal or steady movement; the independent simulator tests the printed programme only. The base chains encounters after card-induced landings, resolves bonus-to-goal moves directly, repeats the immediately preceding distance, releases waits when any of the original following group catches or exits, returns a skip card when its skipped turn passes, and counts the ongoing pre-finish turn as one skipped round. Exact official choices among these interpretations are open. The C# simulator's README explicitly identifies these interpretation problems. Its history records that the newer rulebook still requires pre-finish draws while steady. [README](https://github.com/PolygeneLubricants/derby-simulator/tree/3e3818daba523b987df6eef723de264a57d2cbc2#rule-interpretations) · [author's correction after buying the newer edition](https://github.com/PolygeneLubricants/derby-simulator/commit/1beeffca3ef3c64817e15bd24996764c805044e0)

Each named switch is independently selectable in a seed file. printed-stretch uses programme distance to trigger the draw. effective-stretch uses just the actual distance. no-chain suppresses encounters following bonus movement. extra-finish-draw intercepts a bonus that could reach the line; the next draw modifies that pending distance. named-follower waits for the initially closest horse. programme-repeat uses the shared column value for card 10. extra-stretch-skip also skips the following turn. release-skip-early immediately returns an ordinary skip card. The profile holds its other rules fixed. Pending per-turn moves are part of the race state so that forced compression preserves the distinction between a pre-finish card and a blue landing.

## Simulator audit

The pinned repository has an MIT license, copyright Andreas Ryding Lund Christiansen (2023); the included license covers the factual reference fixture extracted from its lane files. The Roc state transitions were written independently. The examined tree separates a mutable C# race engine from single/batch/odds CLI commands and player statistics, has two separately selectable decks, functional tests for both variations and hand-arranged effects, and a static ranking report. It has no economic balance sheet, horse purchase values, Toto ledger or payout mapping. Its chance resolver maps the 2023 cards to no race effects; this cannot value a complete game. The C# BaseDeck discards and reshuffles on exhaustion, including cards whose written effect should still be held. Its crash scoring modifier expires with the current round, and star-jockey text in the card definitions is absent from the fall/protest resolver. The Roc profile keeps the crash and the held card until the release criterion holds, and offers the star-jockey choice as an event. [Source tree](https://github.com/PolygeneLubricants/derby-simulator/tree/3e3818daba523b987df6eef723de264a57d2cbc2) · [MIT license](https://github.com/PolygeneLubricants/derby-simulator/blob/3e3818daba523b987df6eef723de264a57d2cbc2/LICENSE)

Relevant history includes a6d758e (curve representation), c42c0b9 (home-stretch caps), aa4c289 and 1beeffc (elimination order), 4230360 (split editions), and 772ee63 (static rankings). The 2023 Traditional deck moves lameness from chance to galop, removes a setback, and changes the repeat-movement card. Game engine tests that come from the Drechsler variation alone cannot establish the corresponding 2023 result. [Commit history](https://github.com/PolygeneLubricants/derby-simulator/commits/3e3818daba523b987df6eef723de264a57d2cbc2/)

## Level runners and second-place payees

The historical Danish text orders level horses by turn in the game. The earlier Swedish rules refer to the horse that would next move. The physical target ruling is outstanding. The base profile compares level finishers in starting order. The named `next-placement` variant rotates that order to the slot immediately after the winner, exclusively when awarding places at termination. Winner movement, Galop leadership and overtaking decisions retain the same rule as the base. Mid-turn effects are a separate source question. [Historical Danish rules](https://spilregler.dk/derby/) · [Earlier Swedish rules](https://algaspel.se/wp-content/uploads/2023/10/jagersro_se.pdf)

For an exact example, place Figaro at 30, Caruso at 31 and Tristan at 30 in this order on the age-two lane. Let Caruso finish on its current turn. The base awards second to Figaro. Under next-placement Tristan would have moved next and receives second. Both runner-up fields pay printed gross odds 10. In race one the award shifts 400 kr. between the two stable owners through the different second- and third-place prizes of 1,000 and 600 kr. The RaceEvidence regression fixes this result.

A paired 100,000-race experiment for each of two ordered lineups used the identical shuffled Galop/Chance sequences in each scoring interpretation. With three runners, the only change possible is when the middle slot wins and the other two are tied. Every changed result therefore transfers second place from the first slot to the third. This gives an exact count of differences within the paired sample from the change in runner-up frequencies. The winner, gross odds, round and elimination margins agreed on both sides.

| Ordered lineup | Second-place payee changes | Marginal 95% Wilson interval |
|---|---:|---:|
| Figaro, Caruso, Tristan | 2,607/100,000 (2.607%) | 2.51–2.71% |
| Figaro, Rose Room, Castor | 1,740/100,000 (1.740%) | 1.66–1.82% |

Reproduce with `python benchmarks/level_placement.py /path/to/optimized/derby`. The stored output includes both payee counts and both seeds. These figures estimate scoring sensitivity in the specified solvent fields; player win probabilities also depend on economic holdings and the other nine races.
