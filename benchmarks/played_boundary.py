#!/usr/bin/env python3
"""Reproduce or check conditional race-nine and played-final certificates."""
import argparse
import json
from math import isclose, log, sqrt
from pathlib import Path
import subprocess
import tempfile

from native_measure import measure


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "benchmarks"


def certified(record):
    result = record["result"]
    assert result["status"] == "certified_conditional_fixed_policies"
    units = result["mass_denominator_each_final"]
    branches = result["boundaries"]
    assert [(b["race_nine_mass_out_of_six"], b["starting_pot"], b["final_entries"])
            for b in branches] == [(4, 210000, ["Aldebaran", "Figaro"]),
                                   (2, 110000, ["Rigoletto", "Aldebaran"])]
    assert units == 10**30 and result["utility_denominator_each_final"] == 6 * units
    joint = result["joint_mass_denominator"]
    assert joint == 6 * units and result["joint_utility_denominator"] == 6 * joint
    covered = 0
    lower = [0, 0, 0]
    for branch in branches:
        f = branch["final"]
        weight = branch["race_nine_mass_out_of_six"]
        assert 0 <= f["paid_mass"] <= units
        assert f["blue_states"] + f["red_states"] == f["expanded"]
        assert sum(f["lower"]) == 6 * f["paid_mass"]
        covered += weight * f["paid_mass"]
        for i, (lo, hi) in enumerate(zip(f["lower"], f["upper"], strict=True)):
            assert 0 <= lo <= hi <= 6 * units
            assert hi - lo == 6 * (units - f["paid_mass"])
            lower[i] += lo * weight
    assert result["joint_settled_mass"] == covered and result["win_lower_numerators"] == lower
    assert result["win_upper_numerators"] == [v + 6 * (joint - covered) for v in lower]
    assert sum(lower) == 6 * covered


def sampled(record):
    r = record["result"]
    n = r["samples"]
    assert r["status"] == "sampled_fixed_policy" and r["seed"] == 183041
    assert sum(r["utility_sixths_sum"]) == 6 * (n - r["rule_or_step_frontiers"])
    epsilon = sqrt(log(120) / (2 * n))
    assert 0 < r["first_boundary_samples"] < n
    for s, (lo, hi) in zip(r["utility_sixths_sum"], r["simultaneous_95pct_intervals"], strict=True):
        assert isclose(lo, max(0, s / (6 * n) - epsilon), abs_tol=1e-12)
        assert isclose(hi, min(1, (s / 6 + r["rule_or_step_frontiers"]) / n + epsilon), abs_tol=1e-12)


def run(binary, args):
    raw, elapsed, cpu, rss = measure(binary, args)
    return dict(result=json.loads(raw), elapsed_s=elapsed, cpu_s=cpu, peak_rss_kib=rss)


def run_bound(binary, horizon, width, mode, save_mode):
    record = run(binary, ["10000", str(horizon), str(width), mode])
    record.update(width=width, horizon=horizon)
    if save_mode:
        record["mode"] = mode
    certified(record)
    r = record["result"]
    print(mode, horizon, width, f"{r['joint_settled_mass']/r['joint_mass_denominator']:.6%}",
          f"{record['elapsed_s']:.2f}s", flush=True)
    return record


def save(suffix, records):
    target = OUT / f"played-boundary-{suffix}.json"
    with tempfile.NamedTemporaryFile("w", dir=OUT, delete=False) as f:
        json.dump(records, f, indent=2)
        f.write("\n")
    Path(f.name).replace(target)


def verify():
    files = sorted(OUT.glob("played-boundary-*.json"))
    assert files
    mc = json.loads((OUT / "played-boundary-mc.json").read_text())
    sampled(mc)
    ci = mc["result"]["simultaneous_95pct_intervals"]
    for path in files:
        if path.name == "played-boundary-mc.json":
            continue
        records = json.loads(path.read_text())
        for d in records if isinstance(records, list) else [records]:
            certified(d)
            r = d["result"]
            denom = r["joint_utility_denominator"]
            for lo, hi, (a, b) in zip(r["win_lower_numerators"], r["win_upper_numerators"], ci, strict=True):
                assert lo / denom <= b and a <= hi / denom
    print(f"Checked all {len(files)} checkpoint files.")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--full", action="store_true", help="include 8192, 32768 and 65536-cell runs")
    p.add_argument("--verify-checkpoints", action="store_true", help="verify saved outputs without timing")
    args = p.parse_args()
    if args.verify_checkpoints:
        verify()
        return
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "played-boundary"
        subprocess.run([ROOT / "scripts/roc", "build", "--opt=speed", f"--output={binary}",
                        ROOT / "src/PlayedBoundaryBench.roc"], cwd=ROOT, check=True)
        for width in [32, 128, 512, 2048] + ([8192, 32768, 65536] if args.full else []):
            horizon = 19 if width >= 8192 else 15
            save(width, run_bound(binary, horizon, width, "pooled", False))
        controls = [(8, 512, "pooled"), (12, 512, "pooled"), (19, 512, "pooled"),
                    (15, 512, "raw"), (15, 2048, "raw")]
        save("controls", [run_bound(binary, *case, True) for case in controls])
        if args.full:
            ordered = [(15, 512), (15, 2048), (19, 8192)]
            save("ordering", [run_bound(binary, *case, "near-finish", True) for case in ordered])
        mc = run(binary, ["sample", "10000", "183041", "65536"])
        sampled(mc)
        save("mc", mc)
    verify()


if __name__ == "__main__":
    main()
