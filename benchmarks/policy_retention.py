"""Direct simultaneous test of retaining at least 90% of class-best win probability."""

import argparse
import json
import statistics
from fractions import Fraction as F
from policy_class import (
    OUT,
    ROOT,
    ARMS,
    TIERS,
    bound_below,
    fingerprint,
    get,
    profile_weights,
    store_json,
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("deals", type=int, choices=TIERS)
    args = parser.parse_args()
    n = args.deals
    prior = json.loads((OUT / f"validation-{n}.json").read_text())
    manifest = OUT / "holdout-indices.txt"
    assert fingerprint(manifest) == prior["holdout_manifest_sha256"]
    indices = list(map(int, manifest.read_text().splitlines()))
    exe = ROOT / ".build/overnight-policy"
    assert fingerprint(exe) == prior["binary_sha256"]
    cache = OUT / ("raw-" + prior["binary_sha256"][:16])
    weights = prior["discovery"]["weights"]
    base = profile_weights(weights)
    changes = {
        (s, a): profile_weights(weights, s, a) for s in range(3) for a in range(4)
    }
    keys = set(base)
    for alt in changes.values():
        keys.update(alt)
    bank = get("holdout-" + fingerprint(manifest)[:12], keys, indices, n, exe, cache)
    rows = []
    alpha = 0.05 / (3 * 4 * len(TIERS))
    for (s, a), alt in changes.items():
        d = {p: base.get(p, 0) - F(9, 10) * alt.get(p, 0) for p in keys}
        negative = sum(min(F(0), w) for w in d.values())
        positive = sum(max(F(0), w) for w in d.values())
        centre = (positive + negative) / 2
        half = (positive - negative) / 2
        values = []
        for i in range(n):
            low = sum(
                (w * bank[p][i][0][s] / 6 if bank[p][i] is not None else min(0, w))
                for p, w in d.items()
                if w
            )
            values.append(float(low - centre))
        lower = max(
            float(negative), float(centre) + bound_below(values, alpha, float(half))
        )
        rows.append(
            {
                "seat": s,
                "alternative": ARMS[a],
                "mean_margin_lower": statistics.mean(values) + float(centre),
                "simultaneous_95_lower_margin": lower,
                "ninety_percent_class_pair_certified": lower >= 0,
            }
        )
    report = {
        "deals": n,
        "threshold": "9/10",
        "quantity": "V(incumbent) - (9/10) V(unilateral alternative)",
        "all_seats_all_policies_pass": all(
            r["ninety_percent_class_pair_certified"] for r in rows
        ),
        "seats_passing": [
            s
            for s in range(3)
            if all(
                r["ninety_percent_class_pair_certified"] for r in rows if r["seat"] == s
            )
        ],
        "rows": rows,
    }
    store_json(OUT / f"retention-{n}.json", report)
    print(
        "90% class win-probability retention",
        n,
        "certified seats",
        report["seats_passing"],
    )


if __name__ == "__main__":
    main()
    from policy_report import render

    render()
