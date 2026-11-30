#!/usr/bin/env python3
"""Time and checkpoint the conditional race-nine to final-management result."""
import argparse
import json
import subprocess
import tempfile
from pathlib import Path

from native_measure import measure


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--raw", action="store_true", help="also run exhaustive physical management plans")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    records = {}
    with tempfile.TemporaryDirectory() as folder:
        binary = Path(folder) / "two-races"
        subprocess.run([root / "scripts/roc", "build", "--opt=speed", f"--output={binary}",
                        root / "src/TwoRaceBench.roc"], check=True, cwd=root)
        for mode in (["grouped", "raw"] if args.raw else ["grouped"]):
            budget = 1000000 if mode == "grouped" else 20000000
            output, wall, cpu, rss = measure(binary, ["10000", str(budget), mode])
            result = json.loads(output)
            stats = dict(result=result, wall_s=wall, cpu_s=cpu, peak_rss_kib=rss)
            name = "two-race.json" if mode == "grouped" else "two-race-raw.json"
            (root / "benchmarks" / name).write_text(json.dumps(stats, indent=2) + "\n")
            if mode == "grouped":
                assert result["status"] == "exact_conditional_two_races", result
            records[mode] = result
            print(mode, result["win_lower_numerators"], result["mean_wealth_numerators"],
                  f"denominator {result['value_denominator']}", f"{wall:.2f}s elapsed", flush=True)
    if args.raw:
        grouped, raw = records["grouped"], records["raw"]
        for estimate, lower, upper in zip(grouped["win_lower_numerators"], raw["win_lower_numerators"], raw["win_upper_numerators"]):
            assert lower <= estimate <= upper
        for a, b in zip(grouped["branches"], raw["branches"]):
            assert a["pot_kr"] == b["pot_kr"] and a["mass"] == b["mass"]
            if b["wealth_sixths"] is not None:
                assert a["wealth_sixths"] == b["wealth_sixths"]
                assert a["win_low_sixths"] == b["win_low_sixths"] == b["win_high_sixths"]
        if raw["status"] == "exact_conditional_two_races":
            assert grouped["mean_wealth_numerators"] == raw["mean_wealth_numerators"]
            print("Raw and grouped values agree for both boundary worlds.")
        else:
            print("Raw search reached its budget. Completed worlds agree and raw bounds contain the exact grouped vector.")


if __name__ == "__main__":
    main()
