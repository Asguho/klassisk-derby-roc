# Backward induction with both decks

`FinanceSearch` explores events from `RaceFinance`. It branches over all available red and blue draws, retaining their multiplicities, held cards and known queues. Public player decisions use the acting seat reported by the rules engine. This includes intermediary card offers, extra trades and forced sales exposed by that engine. It settles held betting tips, then calls the supplied full final settlement at the resulting world. Failure to settle or to continue a mandatory obligation leaves a rule frontier. An unresolved frontier's winning utility is enclosed in [0,1] for each seat. Expected wealth at an unresolved frontier has no assumed finite bound.

## Numerical and strategic guarantees

The grid denominator is 13,974,537,376,800 = 6 × lcm(1,…,30). All terminal score sixths are represented exactly. At a chance node the implementation multiplies child lower and upper endpoints by integer multiplicities, sums them, and rounds the first quotient down and the second quotient up. Negative wealth endpoints use signed outward rounding. A U64 count up to 30 multiplies grid-scaled I64 terminal sixths inside I128. Convex combinations remain within the endpoint range, up to the outward rounding by one unit per level. Inputs from the CLI limit depth to 100.

At seat *i*'s decision, an action is excluded if its upper winning utility is smaller than another action's lower winning utility. If those bounds touch, a strict guaranteed advantage in the other action's expected wealth also permits exclusion. A proven wealth tie permits the earlier enumerated action under the specified tertiary tie convention. For surviving actions, each other seat receives the union enclosure, taking the lowest of their lower bounds and highest of their upper bounds. The acting seat's lower bound can be strengthened to the highest lower bound over all actions. The induction uses only payoff comparisons at the deciding seat. Two different optimal actions for one seat can give another seat different values. Holding unresolved alternatives in the enclosure prevents a false certificate for the other seats. Sturtevant and Korf describe the restrictions on deeper adversarial pruning in max-n search. [AAAI-00 paper](https://cdn.aaai.org/AAAI/2000/AAAI00-031.pdf)

Depth or budget exhaustion returns an enclosure. If every remaining runner is already waiting, no landing or elimination can release one through forced turn advances, and the solver preserves this cycle as unresolved. Stochastic cycles at the event horizon also retain an enclosure. A point interval accompanied by exact expected wealth gives a conditional value for the chosen rules and tie selection. Broad bounds from a stopped search give no general lower bound on the CPU time of a different exact algorithm.

## Exact financial suffix

In `data/tip.financial`, round 13 reuses programme index 1 as labelled on the cards. Caruso lands on a red field before Tristan reaches the line. The unknown chance cards are 16, 20 and 21, with equal mass. Two offer a 1,000 kr. tip. Galop order is known. The final payout model uses the financial state in the file.

The 18 evaluated nodes include one red draw node, five blue draw nodes, two public choices, and five terminal settlements. Both suboptimal actions were excluded. The terminal winning probabilities are (2/3,1/3,0), and expected final wealths are (112,000,106,000,29,000) kr. Reproduce with `./derby financial data/tip.financial`. A separate regression test uses a cash-only score oracle for a controlled case with analytic value (7/9,1/9,1/9).

## From the beginning of race ten

`data/start.financial` fixes an eligible ordered lineup of Caruso, Tristan and Figaro, their earlier victories, posted economic state and two independently shuffled full decks. These are conditional race-ten holdings. They do not establish a reachable prior ten-race history or an initial-state equilibrium. The baseline advances deterministic movement then performs bounded depth-first search without memoization. The horizon allows 100 events. Compiled native `--opt=speed` timings on the machine in `TOOLCHAIN.md` include process startup. The fixed budgets ensure exact reproducibility of the traversal counts.

| Node budget | Completed terminal evaluations | Rule frontiers | Red draw nodes | Decision nodes | Wall s |
|---:|---:|---:|---:|---:|---:|
| 100 | 38 | 0 | 9 | 1 | 0.005 |
| 1,000 | 248 | 208 | 9 | 1 | 0.007 |
| 10,000 | 2,497 | 2,131 | 9 | 1 | 0.035 |
| 100,000 | 25,909 | 20,422 | 9 | 2 | 0.368 |
| 1,000,000 | 258,795 | 204,538 | 9 | 4 | 4.450 |

Every root component still spanned [0,1]. The search spent most of its work below a handful of early chance choices. Three comparisons varied the traversal and cache.

1. Splitting the remaining budget among strategic alternatives reached 17 red draw nodes and seven decision nodes at one million visits. Root bounds remained [0,1].
2. Exploring a simple receipt first on red and likely quick forward moves first on blue, with the same decision budget split, reached 60 red draw nodes, one decision node and 235,134 terminal evaluations in 2.70 s. Root bounds remained [0,1].
3. Adding a direct-mapped cache of up to 8,192 point-valued states to this traversal yielded 3,264 hits and 233,368 terminal evaluations in 4.28 s at one million visits. Every hit compares the complete stored state for equality. Collisions evict an entry. With the projection below, hits rose to 235,729 and repeated terminal settlement dropped to 976 evaluations in 3.81 s. Peak sampled memory was 22,792 and 21,196 KiB, respectively. Distinct time measurements are single runs. These cache sizes count surviving entries, not all distinct states encountered. Caching did not tighten the root bounds.

### When can the red return queue be forgotten?

For each active runner count the red fields strictly ahead, and add one if a red draw is pending and its card has not yet been drawn. This upper-bounds the remaining draws from that deck in the current race. Normal and additional movements never lower a field coordinate. A red field encountered on landing ends that turn after its card resolves. Remaining on a field during a wait or inactive turn creates no new encounter. Each runner can therefore trigger each future red field at most once. If the resulting bound does not exceed the unknown prefix length, no continuation can reach the bottom queue before the game terminates. Its contents can be omitted from a final-race cache key. Held cards and current financial effects are retained. For three runners starting at zero the bound is eighteen, below the thirty unknown cards.

At a post-tip terminal callback, the financial scorer does not read either deck or expired movement effects. The projected cache drops both decks then, preserves fallen status for ranking and retains ownership, prizes, positions and financial state. This optimization requires a financial scorer with those dependencies. An arbitrary callback could examine the queues. The comparison combines terminal forgetting and pre-terminal queue projection; it does not attribute every extra hit to the latter alone. The generic `report` API defaults to depth-first search without that assumption.

### Disjoint chance histories as certificates

The tree visits gave no positive root lower bound at this budget. A second exact bounding method searches for terminal paths reached entirely through forced transitions and chance, stopping before any decision with more than one legal action. A deterministic generator proposes paths. Each completed path is identified by its ordered uncertain draw outcomes including the deck identity. Single-outcome draws and forced actions are implicit because the shared state determines them. Distinct terminating words describe disjoint events: a common prefix determines the same state, so a completed word cannot be a proper prefix of another. A Set of full words prevents double counting.

At the root, physical completions have total weight *n*! × *m*! for the two independent unknown decks. Along each draw multiply by the applicable class count and divide by the unknown count, taking exact integer quotients in the order proved in `SUFFIX_VERIFICATION.md`. Each sum counts all compatible deck completions, including cards the trajectory never draws. If a discovery run stops at a rule issue, a true player choice, or its step cap, it contributes no evidence. For seat *i*, the lower probability is the covered mass weighted by terminal winning utility. The upper bound adds the uncovered mass. These are deterministic certificates for every opponent policy, even though randomness helps locate the words. No inference from sample frequency is required.

With 100,000 candidate trajectories and seed 2023, 11,497 disjoint completed words certified about 1.20537616 × 10⁻⁸ of the full pair of deck orders at the race-ten start. Seat lower bounds are approximately (3.70575 × 10⁻⁹, 8.33721 × 10⁻¹¹, 8.26464 × 10⁻⁹). All three are positive. The remaining uncertainty is too large to recommend a strategy. There were 87,443 candidates ending at a real player decision and 1,060 ending at a rule frontier. The raw arbitrary-precision numerators, denominators and upper bounds appear in `benchmarks/finance-certificates-linux-x64.jsonl`. At the short tip suffix the same approach certifies exactly 1/3 of deck orders before any player choice; the complete backward-induction solver resolves the other 2/3.

A follow-up stops each candidate at its first mandatory finish draw and enumerates **all** drawable galop outcomes that finish immediately. The prefix and the completing final draws uniquely identify disjoint deck events. Later effects and unfinished branches remain unresolved. This variant certified 12,075 prefixes and 1.02010668 × 10⁻⁷ of the start-position deck mass in 6.45 seconds for the same 100,000 seeds, about 8.46 times the terminal-word coverage. The certified lower bounds became approximately (3.29609 × 10⁻⁸, 5.61115 × 10⁻¹⁰, 6.84887 × 10⁻⁸). Results are in `benchmarks/finance-stretch-linux-x64.jsonl`. First-stretch and terminal-word sets can overlap, so their bounds may be intersected but their masses cannot be added.

The differential verifier generated 20 further three-seat financial positions at seed 2733. All produced point values. Five traversal/cache combinations agreed on all tested complete values; both certificate methods enclosed the exact winning probability of each seat in all twenty cases.

### Fixed policies

At the same start, 10,000 trials per policy shared the same seeds. The two opponents preserved cash. Seat zero either preserved cash, sought an affordable share on a card offer, or played the first legal action. All three profiles left 720 trials unresolved. The reported simultaneous 95% winning-probability intervals for seat zero were [0.5852,0.6882], [0.5974,0.7005] and [0.5852,0.6882], respectively (endpoints rounded outwards). These estimates refer to the three fixed policy profiles. The intervals overlap; the comparison does not certify a preferred deviation. A useful next experiment is to extend each disjoint chance prefix through a small public-decision subtree and aggregate exact lower and upper bounds for its remaining play. That would attack the observed strategic frontier directly.

## Reproduce

```sh
scripts/roc build --opt=speed --output=/tmp/derby-cli src/Main.roc
scripts/roc build --opt=speed --output=/tmp/derby-study src/FinanceStudy.roc
python3 benchmarks/finance_search.py /tmp/derby-cli --max-budget 1000000
python3 benchmarks/finance_search.py /tmp/derby-study --max-budget 1000000 --orders split finish-first memo-full memo
python3 benchmarks/finance_proof.py /tmp/derby-study /tmp/derby-cli --max-candidates 100000
python3 benchmarks/finance_proof.py /tmp/derby-study /tmp/derby-cli --max-candidates 100000 --proof-mode proof-stretch --skip-simulation
python3 tests/finance_methods.py /tmp/derby-study
```
