# Cyclic player symmetry and global payment order

**The implemented ten-race game fails cyclic equivariance.** With a uniformly rotating starter, the 180 initial deals admit 60 starter-relative descriptions. Treating those 60 descriptions as the only continuation states can discard the identity of the next player required to sell an asset. The original experiment stopped at an unpaid bill. A repeat under the player's continuation ruling distinguishes those archived frontiers from current results.

## After the bankruptcy and zero-payout rulings

The coupled assay was run again across the same six profile rows, 2,160 paired comparisons. In 2,154 pairs both paths reached final scoring. All transported terminal utilities, recorded wealth amounts, horse win totals and recorded final market states matched. In six pairs both paths reached the same frontier. The example below now finishes with original seat 1 winning in all three orientations; the other two seats are eliminated. Original-seat recorded wealth is (−98,300, 100,600, −91,000) kr. Coupled terminal outcomes in this census supply evidence for this set of fixed policies. The direct forced-sale menus still disprove node-by-node equivariance of absolute invoicing. An exact 60-key quotient for all full continuations remains unproved. [Current coupled results](../benchmarks/seat-symmetry-with-exit.json)

## Archived counterexample before the bankruptcy ruling

Assign horses [2,1,4] in absolute seat order, let seat 0 start, and use the horse-purchase policy for all three seats. Fix the card generator *after the opening deal* to 9657906943860655261. The original matched paths reached race 10, preserved the horse win records and card stream, and stopped at a bankruptcy frontier. They disagree on whose bankruptcy it is.

| Label rotation | Absolute horses | Starter | Expected distressed seat | Observed distressed seat | Cash by absolute seat at frontier, kr |
|---|---|---:|---:|---:|---|
| 0 | 2,1,4 | 0 | 0 | 0 | 1,700 / 128,600 / 9,000 |
| +1 | 4,2,1 | 1 | 1 | 0 | 9,000 / 1,700 / 128,600 |
| +2 | 1,4,2 | 2 | 2 | 1 | 119,600 / 9,000 / 1,700 |

The two distressed players both owe 100,000 kr at the credit ceiling. Their scheduled interest is 11,000 kr each, more than either cash balance. The third owes 80,000 kr with 9,000 kr interest. Billing in absolute seat order can debit that solvent player before encountering either shortfall. There is no terminal utility at this frontier. The experiment establishes a different public state and continuation obligation, without assigning a winner. The current regression constructs this interest ledger and rotates it through all three origins. The solvent seat pays 9,000 kr under the continued-payment rule. The same frontier identity discrepancy occurred with absolute or drawer-relative red invoices. Another fixed deal [3,2,4] at nonce 3508150947665015618 produced the same mismatch. [Recorded reachable example](../benchmarks/seat-symmetry-frontier.json)

## Which parts commute with a rotation?

Map old seat i to (i+k) modulo 3. Move the starter, each portfolio, company and escrow seat, drawer, insurance, policy and seat-addressed override by the same permutation. Horse identifiers, physical card classes and race-track positions remain fixed. In particular the three policies retain their association with their original portfolios. A replay uses the same post-deal card nonce in both runs. Simply changing an ordinary game seed would also change the shuffled order.

The setup rule draws three distinct horses from five and independently selects one of three starting players. There are 5 × 4 × 3 × 3 = 180 equiprobable absolute deals under uniform dealing. Every orbit has size three, since a nonidentity cyclic shift changes the starter. Reading the cards clockwise beginning at that starter gives one of 60 ordered triples. The `canonical_opening` API returns both the representative and the restoring rotation. Exhaustive Roc tests check that each key occurs three times, reconstruct all 180 initial worlds, recover each seat's actual inventory phase, and compare the starter-relative opening entry lineups. Each opening has eight possible joint entry choices. Building the race-one lineup table takes 480 rows in relative coordinates instead of 1,440 rows in absolute coordinates. Withdrawn horses remain in the deal and still matter to continuation values.

The lineup benchmark prepares each table 500 times. The absolute version constructs 720,000 rows in 4.406 s. The relative version constructs 240,000 in 1.528 s. Multiplicity-weighted checksums are 68,760,000 for both. This measures constructing this particular table on the pinned native development backend. The current full solver does not discard seat priority or divide its search time by three. [Opening benchmark](../benchmarks/seat-opening.json)

Final equal-share terminal scoring commutes with the permutation because maximum wealth and the number of maximizers do. The stated Toto residual and ordinary distribution also commute since each holder faces the same formula, and the tied-largest holding, count of leaders and pot survive a rotation. The race starter advances clockwise, which commutes with adding k modulo 3. Seat reflection reverses that direction.

The standard financial rules create some ordered lists by absolute seat. This affects information and available choices when multiple bills trigger debt or forced sales. In a concrete red-card-1 regression, old seats 0 and 2 have zero cash, debt 100,000, and distinct sellable bonds. The active horses remain locked. Old seat 0 must sell lot 36. After a one-seat rotation, the default engine asks new seat 0 (old seat 2) to sell lot 37. Rotating the original successor would ask new seat 1 to sell lot 36. Payment amounts alone therefore do not determine equivalence of the public decision tree.

An ordinary game file accepts an optional line `invoice-order absolute` or `invoice-order drawer`. The default is absolute. Drawer mode posts the individual bills on global red cards 1, 2, 4, 9, 19 and 28 clockwise starting with the drawer. It preserves quoted amounts and payees. The real engine then asks the expected new seat 1 to sell lot 36 in the card-1 example. Ordered-invoice tests cover all six cards, all three drawers, both nonidentity shifts and omitted self-payments. Race forecasts and replay use the same configured rules. The numerical debt table specifies the amount owed. The available 2023 material does not specify a priority between simultaneous debtors. Drawer mode is a sensitivity assumption. Scheduled interest remains in absolute seat order and can itself break equivariance.

## Conditions for an ex ante one-third probability

Let v(d) be the complete three-seat expected terminal utility at an absolute deal. Suppose terminal scoring allocates one unit on **every** continuation, the initial distribution is invariant under rotation, and v(Rd) equals Rv(d). The latter requires equivariant game transitions, chance laws, information, policies and equilibrium selection. For any three-element deal orbit the average of v, Rv and R²v is (1/3,1/3,1/3), since each player's coordinate receives each of the three components once. Weighted averaging over orbits gives the same result. The proof applies to appropriately transported fixed strategies as well as an equivariantly selected equilibrium. Equal starting probabilities by themselves test neither a unilateral deviation nor optimality. A conditional deal, an assigned mixture of distinct named-seat strategies held fixed across rotations, or an asymmetric equilibrium selection need not give the identity. Sampling only games that avoid unspecified bankruptcy or odds changes the experiment.

Mapping absolute states to relative coordinates while **also** recording which relative stable occupies absolute seat zero remains invertible. That extra three-way priority marker restores the distinctions the 60-key quotient would erase. Proving a reduction that drops it would require an invariant settlement order throughout or proof that every live ordering difference is continuation-irrelevant. In the current game the public action and even the distressed seat differ. No initial-state equilibrium values are inferred.

## Archived coupled ten-race study

The assay enumerates all 60 possible starter-relative lineups at each of three independently specified reproducible card nonces per profile. Within an orbit it simulates all three full game paths and compares both rotated paths to the baseline in matching coordinates. Each row below contains 360 coupled comparisons from 540 games. World comparisons cover every entry in the economic world, including ownership, balances, conditions, race, horse wins and bank delta. Separate checks compare the remaining deck, held cards, generator state, utility, wealth, pot and frontier details. Repeated seeds and shared baseline paths make these diagnostic counts, not independent estimates of frequencies in tournament play.

| Policies in baseline seat order | Unmarked odds | Global invoices | Both terminal | Both frontier | Different economic worlds | Different frontier results |
|---|---|---|---:|---:|---:|---:|
| shares / cash / horses | strict | absolute | 144 | 216 | 2 | 0 |
| shares / cash / horses | 1 | absolute | 358 | 2 | 2 | 0 |
| cash / cash / cash | 1 | absolute | 360 | 0 | 0 | 0 |
| horses / horses / horses | 1 | absolute | 288 | 72 | 65 | 4 |
| horses / horses / horses | strict | absolute | 126 | 234 | 45 | 4 |
| horses / horses / horses | strict | drawer | 126 | 234 | 15 | 4 |

All 1,402 comparisons for which both paths reached terminal scoring had equal transported utility and wealth vectors. All 2,160 comparisons preserved the horse win counts and remaining chance stream. Drawer-relative red invoices reduced differing economic worlds from 45 to 15 in the matched strict-odds horse-policy experiment. Four mismatched frontier identities persisted. These finite tests do not establish symmetry on every complete path, nor that any policy is an equilibrium. [Raw measurements and examples](../benchmarks/seat-symmetry.json)

## Reproduction

```sh
scripts/roc test src/SeatSymmetryStudy.roc
scripts/roc build --opt=dev --output=/tmp/derby-seat-symmetry src/SeatSymmetryBench.roc
/tmp/derby-seat-symmetry witness
/tmp/derby-seat-symmetry detail 107 29 horses horses horses strict absolute
/tmp/derby-seat-symmetry detail 107 29 horses horses horses strict drawer
/tmp/derby-seat-symmetry opening expanded 500
/tmp/derby-seat-symmetry opening relative 500
python3 benchmarks/seat_symmetry.py /tmp/derby-seat-symmetry --output /tmp/seat-symmetry.json
```

The detailed replay takes a fixed opening from the 60-element list and injects an identical post-deal nonce for each orientation. Ordinary `derby play` and `derby replay` choose their deal from the ordinary game seed. Both accept `invoice-order` in the same game file.
