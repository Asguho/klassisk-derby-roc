# Conditioning action advice on the position a player sees

A training file starts with `training SAMPLES ANALYSIS_SEED`, followed by a normal game profile. Each trailing `answer INDEX` records one public decision, starting at zero for the first legal alternative. The game's seed reproduces the opening deal and observed draws. Forced transitions and one-option menus execute automatically. All seats can be played through the transcript. A normal `choose RACE PHASE SEAT INDEX` directive fixes that decision in the actual game. An answer addresses the next decision left open by the profile.

`training-menu` reconstructs the next decision and returns the full indexed menu, observable state and the action the configured policy would take. It performs no future rollouts. `actions` evaluates every alternative in this same menu. Append the selected index to continue the real game. An answer after game end or outside the current menu is rejected. At a completed game both commands return actual terminal utility and estate vectors for all three seats in sixth-units, plus the surviving seats.

## How the counterfactual is formed

The suspended position retains the three balance sheets, asset inventory, registered runners and their order, bets already placed, current movement programme slot, held cards and pending bills or trades. The deck state includes its unknown multiset and its known ordered bottom. For a sampled comparison the engine applies one legal action to a copy of this position. It installs the trial's analysis seed for future random events, clears future transcript overrides, and follows the named policies until settlement after race ten. Siblings share the same trial seeds. Even if the branches consume different numbers of draws, each one samples from its own correct posterior. A future card cannot be freely moved ahead of a known returned queue.

The sampled estimand is the change in the acting seat's probability of ultimately winning under those continuation policies, relative to action zero in the current menu. Full terminal outcomes also reveal effects on the other two players and final estate. The table reports paired uncertainty and retains unresolved paths in bounds. The separate solver can promote a tractable final-race decision to a certified public-sequential result. Its model is reported in the table itself. A recorded game's single later winner is insufficient to value an action.

## Decision coverage

| Stage | Alternatives |
|---|---|
| Regular management | Stop, or take any legal buy, sell, borrow or repayment. A second choice is generated from the actual first successor with its action type marked used. |
| Registration | Every legal subset of up to two eligible horses from the common setup engine. A second runner's move order is also decided afresh on its owner's race turns. |
| Jockey assignment | Keep the star unassigned, or assign it to an entered horse. |
| Personal wagering | Every affordable placement of the distinct 100, 200, 500 and 1,000 kr. markers among the participating colors, including unused chips. |
| Insurance | Decline or cover the stable when eligible. |
| In-race choices | Both orders for two active runners in one stable; a star jockey's fall decision; optional tips, purchases, sales and loans; legal live forced-sale alternatives. |
| Post-race invoices | Each legal forced sale, followed by the remainder of the original payment batch. |

The trainer and `play` use the same economic, movement, card, settlement, funding, action and default-policy primitives. The trainer suspends at an individual choice. Its slow-path continuation for the rest of the current race preserves the exact pending phase and then passes subsequent complete races to `Game.finish_schedule`.

## Verification and remaining pre-start case

The Roc differential suite covers eleven game profiles or opening seeds, including clockwise and absolute invoice priority, policy-driven entries and scripted withdrawal. Selecting each policy's displayed index reproduced the ordinary engine's terminal result, all asset title and account states, deck state and consumed random stream. Replaying the resulting answer transcript reproduced the same endpoint. At the first occurrence of each decision type in the unscripted cases, continuing with the ordinary policy and its held test stream reproduced the full game's result. A separate detachment test replaced the gameplay seed and retained the same rollout outcome for the same observed state, action and analysis seed. Dedicated fixtures cover a 256-allocation betting menu, jockey assignment to the second horse followed by first-mover selection, distinct live and post-race liquidation menus, and invalid transcript indices. Run `./scripts/roc test src/TrainingEvidence.roc`.

One pre-start state has an explicit frontier. Seat 0 registers a horse for the 200 kr. opening fee, has zero cash and principal of 100,000 kr., and owns A/S Galopstald. All three stables register. Its regular loan capacity is exhausted and a company sale could raise cash. The checklist orders fee payment after registrations. The source does not say which registered horses can be sold before the first move or how to revisit the starting field and existing fees if a registrant exits at that point. Both engines report the entry-fee funding frontier, identify the seat and shortfall, and preserve uncertainty about this continuation. The normal live-race and post-race liquidation decisions use the verified table ruling. [Historical Danish checklist](https://spilregler.dk/derby/) · [Rules register](RULES.md)
