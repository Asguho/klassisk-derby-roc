"""Read Roc insurance counts, or rebuild the prespecified comparisons using a compiled InsuranceStudy."""
import argparse
import csv
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
PILOT, CONFIRM = 68134903, 491220173
STATES = [
    ("base-pilot", f"reconstruct 1024 {PILOT} base"),
    ("base-confirm", f"reconstruct 8192 {CONFIRM} base"),
    ("base-sensitivity", f"reconstruct 2048 {CONFIRM} base"),
    *((name, f"reconstruct 2048 {CONFIRM} {name}") for name in ["held7", "blue1800", "rotation", "horse-policy"]),
    ("reached-r3", ROOT / "data/insurance-reached-r3.training"),
    ("reached-r1", ROOT / "data/insurance-reached-r1.training"),
    ("spectator", ROOT / "data/insurance-spectator.training"),
]


def evidence(histogram, null_mean):
    """For E[D] <= null_mean, each product has expectation <= 1."""
    ds = [k / 6 - 1 for k in range(13)]
    logs = [
        sum(count * math.log1p(fraction * (d - null_mean) / (1 + abs(null_mean)))
            for count, d in zip(histogram, ds))
        for fraction in (0.01, 0.02, 0.05, 0.1, 0.2, 0.4, 0.8)
    ]
    maximum = max(logs)
    return maximum + math.log(sum(math.exp(x - maximum) for x in logs) / len(logs))


def lower(histogram):
    # Return the conservative edge of the final bracket.
    lo, hi = -1.0, 1.0
    for _ in range(55):
        mid = (lo + hi) / 2
        if evidence(histogram, mid) >= math.log(40):
            lo = mid
        else:
            hi = mid
    return lo


def summary(name, a):
    n = a["trials"]
    h = a["utility_delta_sixths_histogram"]
    assert sum(h) == n and a["unresolved_pairs"] == 0
    dw = a["covered_utility_sixths"] - a["declined_utility_sixths"]
    assert dw == sum((i - 6) * c for i, c in enumerate(h))
    gross = (10000 * a["lame_claims"] + 2000 * a["sick_horse_claims"]) / n
    return {
        "state": name, "pairs": n, "lame_claims": a["lame_claims"], "sick_horses": a["sick_horse_claims"],
        "mean_direct_net_kr": round(gross - 500, 2),
        "decline_win_pct": round(100 * a["declined_utility_sixths"] / (6*n), 3),
        "cover_win_pct": round(100 * a["covered_utility_sixths"] / (6*n), 3),
        "delta_pp": round(100 * dw / (6*n), 3),
        "lower95_pp": math.floor(10000*lower(h)) / 100,
        "upper95_pp": math.ceil(-10000*lower(h[::-1])) / 100,
        "delta_final_wealth_kr": round((a["covered_wealth_sixths"] - a["declined_wealth_sixths"]) / (6*n)),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, help="Rerun comparisons using the supplied Roc executable.")
    opts = parser.parse_args()
    writer = None
    with tempfile.TemporaryDirectory() as temp:
        for name, scenario in STATES:
            result = HERE / f"{name}.json"
            if opts.engine:
                path = Path(temp)/"profile"
                path.write_text(scenario.read_text() if isinstance(scenario, Path) else scenario + "\n")
                raw = subprocess.check_output([opts.engine.resolve(), path], text=True)
                result.write_text(json.dumps(json.loads(raw), indent=2)+"\n")
            row = summary(name, json.loads(result.read_text()))
            if writer is None:
                writer = csv.DictWriter(sys.stdout, fieldnames=row.keys())
                writer.writeheader()
            writer.writerow(row)
