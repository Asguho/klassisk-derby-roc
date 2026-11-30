# Winning the game by declining the last race

**When a stable can force race ten to cancel and the resulting estate is uniquely richest, declining entry guarantees primary utility one.** This decision occurs after management, before entry fees, jockeys, marker bets, insurance and either shuffled deck. The profile uses public sequential registration, cancellation below two horses, no entry fees on cancellation, and the documented terminal rules.

## Reached decision

The game in `data/entry-registration.game` reaches seat 2 with Caruso already registered and no player still to declare. Seat 2 may register Tristan or register no horse. Withdrawing settles the following net estates.

| Seat 0 | Seat 1 | Seat 2 |
|---:|---:|---:|
| −6,300 kr. | −5,400 kr. | 10,200 kr. |

This is a unique win for seat 2 with no race randomness remaining. The secondary expected-wealth preference between withdrawing and an alternative that might also win with certainty is not certified by this argument. In this particular history the alternative demonstrably has a losing continuation against the stated fixed opponents: entering Tristan lets Caruso win on the recorded draws, with final estates of −6,300, 94,600 and 78,800 kr. The model awards the unique game win to seat 1. Seat 2's larger final estate in that branch illustrates the cost of optimizing its own expected wealth. Both cancellation-income rulings give the withdrawing seat a unique win in this position. [Public position and certificate](../benchmarks/entry-reached.json)

Run `./derby --human advise data/entry-registration.game` to inspect the entry recommendation. The `registration SEAT` header precedes an ordinary game profile. Earlier management and entry overrides can reconstruct a different observed history. The JSON output enumerates legal entry subsets, identifies those guaranteeing a cancellation, gives the projected settlement and reports whether both cancellation-income conventions confirm a win.

## Why the certificate holds

Let H be the number of horses already registered. Let L be the sum, over players still to act after this seat, of the largest cardinality in each player's legal entry menu. Even a cash-unaffordable entry in that bound only increases L. Later declarations cannot transfer titles, cure a sick horse or award new prior victories. Hence a declaration of k horses forces cancellation if H + k + L < 2. The independent players' preferences and any coordination among them cannot alter that inequality.

The financial calculation releases expired illness and processes the actual cancellation ledger with interest and coupons. Certification requires that this produces immediately settled estates and a unique win. A required forced sale or unspecified insolvency yields no certificate. Human advice checks the alternative income convention separately. A realized payment on a played race could increase the acting seat's wealth, and an alternative action could also win with certainty. The guarantee concerns the primary objective.

The `protect-lead` policy otherwise uses `finish-aware` decisions. It changes a declaration only if a normally selected nonempty entry could allow racing, an empty entry forces cancellation, and that guarantees the actor a unique win. Explicit action overrides still take precedence. Holding opponents' policies fixed, any changed decision receives utility one. Unchanged histories retain their previous strategy. This implies weak improvement at the opening against those same fixed opponents under the profile. It does not establish improvement against opponents who anticipate the changed policy and revise earlier decisions.

## Paired tournament comparison

For each of two odds profiles we used 1,008 held-out openings. The protected seat rotates through 0, 1 and 2. Its opponents use the cash and horse policies in fixed relative seats. The baseline focal policy is finish-aware. Each pair receives the same opening seed. Pairs in the 2× sensitivity run reuse the opening seeds of the strict run, so comparisons across those two sets are dependent.

| Odds profile | Paired games | Changed registration to a guaranteed win | Observed losses turned into unique wins | Baseline result still unknown among changed games |
|---|---:|---:|---:|---:|
| Strict | 1,008 | 27 | 1 | 5 |
| Hypothetical 2× | 1,008 | 77 | 14 | 0 |

In the 2× profile the other 63 changed registrations were wins already on the sampled continuation. Across the entire set, 26 pairs reached an unresolved rule without a policy intervention. A shared early frontier can still hide a later gain. The paired CSV retains that uncertainty. In strict mode, 711 baseline and 706 protected games stopped at a rule frontier. Across all 1,008 paired seeds, the sample mean primary gain is enclosed by 14/1008 to 22/1008 under 2× and 1/1008 to 672/1008 under strict odds, before sampling uncertainty. Pairs that stopped after the focal registration without an intervention have zero gain. These observed frequencies apply to the named policy comparison, with substantial censoring in strict mode. [Paired data](../benchmarks/entry-policy.csv.gz) · [Reproduction](../benchmarks/entry_policy.py)

## Action table at registration

`./derby actions data/entry-registration.game` compares every legal registration roster at the reached seat's final-race decision. Each row names its horses. The empty roster is the reference. The table computes whether even the largest legal later submissions would leave fewer than two entries. If so, the branch runs the cancellation ledger, including a bounded exhaustive search of strategic forced sales if one is required. Resolved cancellation scoring is exact. Roster choices that could produce a played race retain the conservative [0,1] interval for the acting seat. [Registration table](../src/EntryAdvice.roc)

In the supplied fixture, Caruso has already been entered. Seat 2 may enter nobody or enter Tristan. With no later seat to enter a second horse, entering nobody forces cancellation and gives seat 2 a unique game win with 10,200 kr. Entering Tristan has winning-probability difference in [−100,0] percentage points versus cancellation. `primary_optimal_ids` identifies the empty roster as optimal on winning probability. `recommended_id` remains null because the other roster could tie on that primary utility and its expected wealth remains unknown. [Reached state](../data/entry-registration.game)
