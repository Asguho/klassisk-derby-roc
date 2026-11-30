# A sole finisher pays zero on winning tickets

In seed 245, a race-ten Galop card has removed Orkan. At public replay step 50 Tristan is the sole remaining runner. His owner, seat 1, is considering chance card 21's 1,000 kr. tip on black. Tristan stands on field 29 and may still be disqualified. The Toto pot is 26,900 kr. Seat 0 owns three shares and both personal opponents have already passed on regular betting. In fact none of the three players placed a regular marker. If Tristan crosses the line, his owner receives the Derby prize and the syndicate receives zero on black. If the race is abandoned the staked tip is refunded.

No earlier settlement depends on a missing runner-up in this history. Replaying from the opening produced identical earlier actions, card trace, deck posterior, holdings and race positions under every tested multiplier. The public state's seed reconstructs only the past. An exact search from the checkpoint considers every possible future draw.

The player confirmed that a winning ticket pays nothing when the other horse has been removed. In the strict replay, passing and placing the tip both give game-win probabilities **(0, 1, 0)**. Passing preserves an extra **728200/819 kr.** in expected final wealth for seat 1. The tip loses 1,000 kr. whenever Tristan finishes, and is refunded on abandonment. The probability of losing the stake is exactly 3641/4095. The separate exhaustive calculation visited 3,119 nodes and counted 2,616 terminal continuations. It agreed with the bounded solver on the decision, utility vector and expected wealth.

Run `./derby played-final data/missing-runner.game` to reproduce. The multiplier option now applies only when a live runner-up is on an unmarked field. This position has the same result under strict, 2× and 20× settings for that separate case. [Machine-readable result](../benchmarks/reached-zero.json) · [Regression check](../tests/verify_reached.py)

## Effect on whole-game coverage

To measure how often this ruling lets strict play continue, run `trials` with 256 on the first line followed by the contents of `data/three-stables.game`. The three fixed policies and the 256 seeded deals were identical before and after the ruling. Fully scored games increased from **86 to 163 of 256**. Of the remaining 93 games, 91 stopped at a live runner-up on an unmarked field and two stopped at bankruptcy. The player subsequently confirmed zero gross payout on those unmarked fields as well. Repeating the same 256 strict games completed 252. All four remaining stops were bankruptcies in seat 2. These counts measure coverage for the chosen policies. [Paired run summaries](../benchmarks/sole-finisher-coverage.json)

## Earlier sensitivity experiment

Before the player supplied the ruling, an experiment varied the sole-finisher multiplier. For example, it selected the tip at a hypothetical 13× and found a lower optimal winning probability at 20×. The archived numbers describe those counterfactuals. [Earlier results](../benchmarks/reached-ruling.jsonl)
