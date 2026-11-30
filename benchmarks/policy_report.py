"""Render the latest completed prospective validation tiers into the project journal."""

import json
from pathlib import Path
from policy_class import ARMS, OUT, ROOT, TIERS, atomic

TITLES = {
    "split-markers": "Split markers",
    "protect-lead": "Protect lead",
    "company-shares": "Company then shares",
    "horses": "Horses",
    "trial-three": "Buy a three-year-old",
    "trial-four": "Buy a four-year-old",
    "trial-both": "Cover both classics",
    "star-early": "Buy a star early",
    "fund-share": "Borrow for a share",
}


def read(path):
    return json.loads(path.read_text())


def signed(v):
    return f"{v*100:+.2f}"


def interval(pair, signedness=True):
    fn = signed if signedness else lambda v: f"{v*100:.2f}"
    return " to ".join(map(fn, pair))


def mixture(weights):
    return ", ".join(
        TITLES[name] + (f" {w}/4" if w < 4 else "")
        for name, w in zip(ARMS, weights)
        if w
    )


def render():
    if not (OUT / "discovery.json").exists():
        return
    discovery = read(OUT / "discovery.json")["discovery"]
    seats = [mixture(row) for row in discovery["weights"]]
    eps = 100 * discovery["upper_regret"] / discovery["denominator"]
    lines = [
        "# Whole-game policy and buying results",
        "",
        f"The discovery tournament evaluated all 64 ordered policy profiles on {discovery['training_deals_per_triple']} common openings each. Among {discovery['scored']:,} independent quarter-grid mixtures the smallest empirical primary regret was {eps:.2f} percentage points. {discovery['zero_primary_regret']:,} grid profiles had zero upper primary regret on those discovery deals.",
        "",
        "| Seat | Policy chosen for validation |",
        "|---|---|",
        *(f"| {s} | {mix} |" for s, mix in enumerate(seats)),
        "",
    ]
    lex = OUT / "empirical-wealth-ties.json"
    if lex.exists():
        t = read(lex)
        if "pure_lexicographic_equilibria" in t:
            wording = (
                "satisfies"
                if t["selected_is_lexicographic_equilibrium"]
                else "violates"
            )
            lines += [
                f"On the finite discovery table, {len(t['pure_primary_equilibria'])} pure profiles survived every unilateral win comparison and {len(t['pure_lexicographic_equilibria'])} survived the wealth tie-break as well. The selected product profile {wording} the full lexicographic deviation test on those data. [Exact finite-table tie audit](../benchmarks/overnight-policy/empirical-wealth-ties.json)",
                "",
            ]
    found = [n for n in TIERS if (OUT / f"validation-{n}.json").exists()]
    if found:
        n = max(found)
        result = read(OUT / f"validation-{n}.json")["holdout"]
        lines += [
            "## Independent validation",
            "",
            f"Each of {n:,} independent held-out deals was evaluated across {result['profiles_scored']} ordered triples. There were {result['unknown_outcomes']:,} unresolved continuations. All gain bounds account for the 12 deviations and the three prespecified validation tiers.",
            "",
            "| Seat | Observed win utility | 95% win interval | Largest observed gain | 95% upper gain |",
            "|---|---:|---:|---:|---:|",
        ]
        for s in result["seats"]:
            lo, hi = s["baseline_mean"]
            win = f"{lo*100:.2f}%" if lo == hi else interval([lo, hi], False) + "%"
            lines.append(
                f"| {s['seat']} | {win} | {interval(s['simultaneous_95_win_probability'],False)}% | {s['observed_class_regret'][1]*100:.2f} pp | {s['simultaneous_95_class_regret'][1]*100:.2f} pp |"
            )
        lines += [
            "",
            f"The largest upper gain for a player switching among the four policies is **{result['primary_epsilon_upper_95']*100:.2f} percentage points** at simultaneous 95% confidence under the uniform-seed engine. Players commit before the deal. The alternatives available to an unrestricted player include changing a single purchase after seeing the actual position.",
            "",
            "| Unilateral replacement | Seat 0 gain (pp) | Seat 1 gain (pp) | Seat 2 gain (pp) |",
            "|---|---:|---:|---:|",
        ]
        for i, arm in enumerate(ARMS):
            vals = []
            for s in result["seats"]:
                r = s["pure_deviations"][i]
                vals.append(
                    f"{signed(r['mean_gain'][0])} [{interval(r['simultaneous_95_gain'])}]"
                )
            lines.append("| " + " | ".join([TITLES[arm], *vals]) + " |")
        lines += [
            "",
            f"[Validation data](../benchmarks/overnight-policy/validation-{n}.json)",
            "",
        ]
        retention = OUT / f"retention-{n}.json"
        if retention.exists():
            r = read(retention)
            names = ", ".join(map(str, r["seats_passing"])) or "none"
            lines += [
                f"The separate 90% test compares the incumbent's win probability with 90% of every class alternative's probability against the same opponents. Seats meeting all four simultaneous comparisons at 95% confidence: **{names}**. [Threshold test](../benchmarks/overnight-policy/retention-{n}.json)",
                "",
            ]
    challenger = OUT / "buying"
    tiers = [
        n for n in (256, 1024, 4096) if (challenger / f"challenge-{n}.json").exists()
    ]
    if tiers:
        n = max(tiers)
        r = read(challenger / f"challenge-{n}.json")
        lines += [
            "## Changing only purchase priorities",
            "",
            f"Each comparison below uses {n:,} new common openings, both opponents following the selected profile, and identical Split markers choices for betting and other decisions. The table shows the estimated game-winning change in percentage points with simultaneous 95% bounds. The intervals cover all 30 challenger comparisons at all three prespecified reports. Unresolved outcomes: {r['unresolved']}.",
            "",
            "| Purchase priority | Seat 0 gain (pp) | Seat 1 gain (pp) | Seat 2 gain (pp) |",
            "|---|---:|---:|---:|",
        ]
        data = {
            (z["seat"], z["purchase"]): z
            for z in r["all_comparisons"]
            if z["compared_to"] == "split-markers"
        }
        for arm in TITLES:
            if (0, arm) not in data:
                continue
            a = [data[s, arm] for s in range(3)]
            lines.append(
                "| "
                + " | ".join(
                    [
                        TITLES[arm],
                        *(
                            f"{signed(z['observed_gain'][0])} [{interval(z['simultaneous_95_gain'])}]"
                            for z in a
                        ),
                    ]
                )
                + " |"
            )
        lines += [
            "",
            f"These rules choose the cheapest eligible sound horse. A conditional purchase that uses its exact movement card, current horse ownership or the opponents' ability to pre-empt it is a different strategy. [All comparisons with both baselines](../benchmarks/overnight-policy/buying/challenge-{n}.json)",
            "",
        ]
    lines += [
        "[Methods and assumptions](OVERNIGHT_POLICY.md) · [Seed manifests and raw data](../benchmarks/overnight-policy)",
        "",
    ]
    atomic(ROOT / "research/OVERNIGHT_POLICY_RESULTS.md", "\n".join(lines).encode())


if __name__ == "__main__":
    render()
