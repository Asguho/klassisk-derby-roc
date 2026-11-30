# Controlled galop interventions and an exact late-race symmetry

## Experimental design

H4 proposes that a short course magnifies the effect of a movement bonus. H7 proposes that an early wait costs less than a late one. Comparing raw outcomes after naturally drawn cards confounds both questions with the horse's programme, position, standings and deck history.

Hold the programmes fixed at Figaro, Caruso and Tristan. Place the drawing horse on the blue field at position 6 (early) or five fields from the goal (late). Place the two others one and two fields behind, respectively. Condition on a blue field draw, before slots two and three take their turns. Balance the twelve possible movement columns exactly by cycling through all of them. Use a fresh uniformly shuffled Galop deck conditional on the specified draw. Compare physical card 1 (+2), 12 (skip), 15 (fall) or 19 (wait for a follower) to physical card 8, which does nothing when drawn on a field. Preserve all downstream effects, including removing or holding the actual card drawn. Use the same pseudo-random stream for both arms of each pair. Record per-race winners, missed movement opportunities before the initial restriction clears, subsequent card draws, lameness and unresolved falls when the race ends.

The age-two course and programmes describe a real trio. Moving these same three programmes to the age-five course is a laboratory intervention to isolate course geometry. The experiment does not imply that a two-year-old can enter that lane. No sample is weighted by its probability of reaching the specified input state in an actual game. The ordinary and conditioned trial counts are in benchmarks/race-effects.json. Reproduce them with `./derby race-effects 30000` (the argument must be a multiple of 12). Each cell contains 30,000 trials, balanced evenly over the twelve columns. This gives 600,000 main continuations. The separate deck-order test adds 60,000 continuations.

## Effects on the drawing horse

The table reports changes in the chance of Figaro winning, in percentage points relative to the card-8 control, for the stated positions and fixed order.

| Substitute card | Early, 32-field lane | Early, 44-field lane | Late, either lane |
|---|---:|---:|---:|
| +2 | +14.39 | +9.62 | +22.80 |
| Skip a round | −11.34 | −10.78 | −20.55 |
| Fall | −1.43 | −0.40 | −0.31 |
| Wait for a follower | −0.08 | +0.22 | +2.29 |

For the +2 card the paired Monte Carlo standard errors were approximately 0.35–0.40 percentage points across these cells. The early result supports a larger bonus effect on the shorter course with these programmes and positions. Even on one course, the late bonus produced a larger change than the early bonus. It would be unsafe to assign an age-wide card value from these estimates.

The age-two ordinary skip cost 2.67 programme fields early and 2.59 late on average. Its loss in winning probability was almost twice as large late despite the similar distance cost. The fall illustrates the importance of relative position. With two close followers it cost only 0.083 missed rounds in each condition. The age-two early fall lost more winning probability than the late fall. A generalized claim that every early wait is cheaper fails in this experiment.

## Why can waiting help when no turn is lost?

At the late fixture card 19 gained 2.29 percentage points over card 8, even though its waiting restriction blocked zero turns in 30,000 trials. The two treatments also change which card remains in the shuffled prefix. To test this competing explanation, put the unused one of cards 8 and 19 at the end of the nineteen currently unseen cards. Both arms now face the same uniform order of the eighteen other cards first, and the drawn card is still held or returned by the usual rules.

There were zero winner differences in 30,000 paired continuations under that new conditioning. In the unrestricted experiment, 3,508 pairs changed to a Figaro win and 2,820 changed away, for a net increase of 688. The immediate wait cost alone cannot explain those differences. Conditioning the subsequent deck in this way materially changes the measured intervention.

## Exact final-straight reduction

All four legal lanes agree on field type and physical front-edge rank for **every distance from zero through eight fields before the goal**. BoardEvidence checks all 36 coordinates under both reconstructed geometry profiles. At distance seven the field is red; at five it is blue; at three it is red. All other nonglobal endpoints in this suffix are ordinary fields. The odds bands agree as well.

Take two projected race states with the same ordered entrants, programmes, active/held/skip effects, previous required moves, shared column, current turn, posteriors, fixed jockey policy and per-runner remaining distances at most eight. Allow the lanes to differ. Every ordinary or card-induced movement is forward in the engine. Repositioning behind the leader advances only if the destination is ahead. Thus successors stay on the suffix. Goal checks, physical comparisons, equalities, card types, nearest-follower lookup, release conditions and runner-up odds agree after translating absolute fields by the lane's goal index. The induced move distances and deck operations also agree. Induction on any finite event history gives equality of that history's probability after translating positions, including winner, finishing round and odds. Infinite continuations are coupled by the same draws as well.

Consequently **changing lane length has exactly zero track effect in this domain when the programmes are held fixed**. The paired late outputs agree count-for-count on the 32- and 44-field lanes. This symmetry preserves the meaning of a race kernel if the outer economic layer retains horse identities and ages for charges, eligibility and scoring. The proof does not allow merging different movement programmes or game economies merely because the current horses have reached the final straight.
