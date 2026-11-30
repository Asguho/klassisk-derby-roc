# Whole-game policy and buying results

The discovery tournament evaluated all 64 ordered policy profiles on 96 common openings each. Among 42,875 independent quarter-grid mixtures the smallest empirical primary regret was 0.00 percentage points. 2 grid profiles had zero upper primary regret on those discovery deals.

| Seat | Policy chosen for validation |
|---|---|
| 0 | Protect lead |
| 1 | Split markers 1/4, Protect lead 3/4 |
| 2 | Split markers |

On the finite discovery table, 0 pure profiles survived every unilateral win comparison and 0 survived the wealth tie-break as well. The selected product profile violates the full lexicographic deviation test on those data. [Exact finite-table tie audit](../benchmarks/overnight-policy/empirical-wealth-ties.json)

## Independent validation

Each of 8,192 independent held-out deals was evaluated across 16 ordered triples. There were 0 unresolved continuations. All gain bounds account for the 12 deviations and the three prespecified validation tiers.

| Seat | Observed win utility | 95% win interval | Largest observed gain | 95% upper gain |
|---|---:|---:|---:|---:|
| 0 | 33.00% | 31.11 to 34.90% | 0.46 pp | 1.90 pp |
| 1 | 31.60% | 29.71 to 33.50% | 0.58 pp | 2.53 pp |
| 2 | 35.39% | 33.50 to 37.29% | 0.00 pp | 0.31 pp |

The largest upper gain for a player switching among the four policies is **2.53 percentage points** at simultaneous 95% confidence under the uniform-seed engine. Players commit before the deal. The alternatives available to an unrestricted player include changing a single purchase after seeing the actual position.

| Unilateral replacement | Seat 0 gain (pp) | Seat 1 gain (pp) | Seat 2 gain (pp) |
|---|---:|---:|---:|
| Split markers | -0.75 [-3.03 to +1.52] | +0.58 [-1.38 to +2.53] | +0.00 [+0.00 to -0.00] |
| Protect lead | +0.00 [+0.00 to -0.00] | -0.19 [-0.84 to +0.46] | -2.64 [-4.97 to -0.33] |
| Company then shares | +0.46 [-0.97 to +1.90] | -0.38 [-1.96 to +1.22] | -2.12 [-4.57 to +0.31] |
| Horses | -10.53 [-13.17 to -7.86] | -9.88 [-12.52 to -7.19] | -11.11 [-13.76 to -8.43] |

[Validation data](../benchmarks/overnight-policy/validation-8192.json)

The separate 90% test compares the incumbent's win probability with 90% of every class alternative's probability against the same opponents. Seats meeting all four simultaneous comparisons at 95% confidence: **0, 1, 2**. [Threshold test](../benchmarks/overnight-policy/retention-8192.json)

## Changing only purchase priorities

Each comparison below uses 4,096 new common openings, both opponents following the selected profile, and identical Split markers choices for betting and other decisions. The table shows the estimated game-winning change in percentage points with simultaneous 95% bounds. The intervals cover all 30 challenger comparisons at all three prespecified reports. Unresolved outcomes: 0.

| Purchase priority | Seat 0 gain (pp) | Seat 1 gain (pp) | Seat 2 gain (pp) |
|---|---:|---:|---:|
| Buy a three-year-old | +9.76 [+6.17 to +13.33] | +8.81 [+4.90 to +12.75] | +7.02 [+3.54 to +10.46] |
| Buy a four-year-old | +8.63 [+5.10 to +12.11] | +6.52 [+2.71 to +10.33] | +5.57 [+2.17 to +8.93] |
| Cover both classics | +16.95 [+13.05 to +20.85] | +15.73 [+11.57 to +19.99] | +13.37 [+9.59 to +17.14] |
| Buy a star early | -8.18 [-10.83 to -5.66] | -8.68 [-11.72 to -5.64] | -7.24 [-9.92 to -4.66] |
| Borrow for a share | -11.02 [-13.75 to -8.41] | -11.45 [-14.50 to -8.42] | -12.16 [-14.95 to -9.48] |

These rules choose the cheapest eligible sound horse. A conditional purchase that uses its exact movement card, current horse ownership or the opponents' ability to pre-empt it is a different strategy. [All comparisons with both baselines](../benchmarks/overnight-policy/buying/challenge-4096.json)

[Methods and assumptions](OVERNIGHT_POLICY.md) · [Seed manifests and raw data](../benchmarks/overnight-policy)
