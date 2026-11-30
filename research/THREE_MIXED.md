# Three players mixing in terminal Derby bets

All three seats can need strategic randomization when bets are simultaneous. In the three-color example below, **none of the 64 pure profiles is an equilibrium**, yet independent mixtures yield exact winning probabilities **(5/18, 13/36, 13/36)**. A second, two-color example also has no pure equilibrium. The evidence concerns conditional joint terminal-wealth tables and the real marker-allocation rules. Neither the race-outcome probabilities nor the conditional estates in these examples have been derived from a reachable race-ten board state. The full tournament's betting protocol remains an independent factual question.

## Three-color certificate

Each seat has exactly 100 kr. of liquid betting cash, so the entire menu is pass or bet the 100 kr. marker on A, B or C. All four physical denominations enter the affordability filter. A, B and C each win with probability 1/3 and pay a gross multiplier of three, including the stake. The race, prizes, previous liabilities and all other wealth exposure are conditioned together in this terminal kernel. [Playable fixture](../data/three-mixed-three.kernel)

| Winning color | Seat 0 estate before its personal bet | Seat 1 estate | Seat 2 estate |
|---|---:|---:|---:|
| A | 1,000 | 1,200 | 800 |
| B | 1,000 | 800 | 1,100 |
| C | 1,000 | 1,200 | 1,200 |

The following four deviation columns hold the two opponents' independently randomized strategies fixed. They show the exact probability of winning, splitting any terminal tie equally.

| Seat | Equilibrium mixture | Pass | Bet A | Bet B | Bet C | Expected estate (kr.) |
|---|---|---:|---:|---:|---:|---:|
| 0 | A 1/2, B 1/2 | 5/36 | **5/18** | **5/18** | 1/108 | 1,000 |
| 1 | A 1/6, C 5/6 | 11/36 | **13/36** | 19/72 | **13/36** | 3,200/3 |
| 2 | B 1/6, C 5/6 | 2/9 | 7/36 | **13/36** | **13/36** | 3,100/3 |

Every supported action maximizes its seat's primary objective and all other legal actions give strictly less. Fair odds give every pure allocation at a seat the same expected estate. An arbitrary unilateral randomized deviation averages its pure deviations, so it cannot improve winning probability or break a winning-probability tie by increasing expected wealth. For each of the six supported actions the audit also found a pair of pure opposing bets against which this action is the seat's **unique** best response. There is no strategically powerless seat in this example. The independent pure-profile census finds a profitable deviation in each of the 64 possible profiles. [Action-level checks and witnesses](../benchmarks/three-mixed.json)

## Controls

* **Matching symmetric estates.** With two equally probable colors at gross two, all estates 1,000 kr. and each player holding 100 kr. of betting cash, every player independently chooses A or B with probability 1/2. Either bet gives winning probability 1/3. Passing wins only when both opponents choose the losing color, with probability 1/4. All choices have expected estate 1,000 kr. This case also has six pure equilibria. [Kernel](../data/three-mixed-symmetric.kernel)
* **Asymmetric estates with the same two colors, gross odds and liquidity.** Conditional estates for A and B are (1,000, 1,150, 950) and (1,000, 1,050, 950) respectively. Seats 0 and 2 each split 1/2 between A and B. Seat 1 splits 1/2 between passing and B. The winning probabilities are (1/4, 11/16, 1/16) and expected estates are (1,000, 1,100, 950) kr. All 27 pure profiles admit a profitable deviation. [Kernel](../data/three-mixed-two.kernel)
* **Full bankroll and all markers.** Raise liquid cash and equal estates to 1,800 kr., keeping the fair two-color race. Each seat independently sends all four markers to A or all four to B with probability 1/2. This checks **81 raw legal allocations per player**. Each outcome changes the wealth of an extreme bettor by ±1,800 kr. An interior allocation puts its player's wealth strictly between those endpoints, so this player wins exactly when both opponents backed the losing color, with probability 1/4. Each extreme action yields 1/3, and every allocation has expected wealth 1,800 kr. The independent checker found 79 actions at 1/4 and exactly two at 1/3 for each seat. [Kernel and explicit certificate](../data/three-mixed-full.kernel)
* **A symmetric guess that fails.** With three fair equiprobable colors, equal estates, and one 100 kr. marker each, suppose each player chooses a color uniformly and never passes. Seat symmetry would give each 1/3 utility under this profile, but passing against the other two wins with probability (2/3)² = 4/9. The presence of a third color changes the incentive to hold cash.

## Search, checks and limits

`./derby solve data/three-mixed-three.kernel` discovers the three-color mixture. For two to five legal actions at each of three seats the `simultaneous-support` mode enumerates every size-two support, with candidate positive masses 1/6 through 5/6. It caches exact lexicographic best responses to every pair of opponent mixtures. An accepted product profile must put positive mass only on best responses for each seat. The usual histogram-based certificate then checks all pure deviations again. The three-color example uses 30 candidate mixtures per seat, 2,700 opponent-pair tables and 15,926 candidate products through the first certificate. The two-color asymmetric case uses 675 opponent-pair tables and tests 2,818 products. The size and probability limits apply only to discovery. The separate `verify-mixed` mode can check wider menus and other supplied rational weights. A failed search leaves equilibrium existence unresolved. [Discovery](../src/ThreeMixed.roc) · [Production certificate](../src/MixedPlay.roc)

The Roc audit directly enumerates the Cartesian product of opponent actions and terminal rows, compares all three estates and counts ties. It independently recomputes the deviation maxima and the pure censuses for all three small examples. A separate Python verifier enumerates legal physical allocations from the denominations, evaluates exact fractions and obtains the same results for all four kernels. A regression with equal utility and unequal negative expected estates checks the secondary comparison even when fair odds do not exercise it. [Roc audit](../src/ThreeMixedAudit.roc) · [Fraction-based audit](../benchmarks/three_mixed.py)

Reproduce with `scripts/roc test src/ThreeMixedAudit.roc`. To verify the CLI outputs and regenerate the complete deviation tables run `scripts/roc build --opt=dev --output=/tmp/derby-three src/Main.roc` and `python3 benchmarks/three_mixed.py /tmp/derby-three`. The unconditioned tournament retains decisions before betting and events after betting that can change the legal economic continuation. Estimating a terminal table at one profile gives no guarantee it stays valid for a different allocation.
