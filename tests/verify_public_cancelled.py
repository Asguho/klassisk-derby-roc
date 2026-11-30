#!/usr/bin/env python3
"""Cross-check the public-menu cancellation shortcut against native game traversal."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time


def run(binary, fixture, seed, managers, budget, method):
    with tempfile.TemporaryFile(mode="w+") as output:
        start = time.perf_counter()
        proc = subprocess.Popen(
            [str(binary), fixture, str(seed), str(managers), str(budget), method],
            stdout=output,
            stderr=output,
        )
        _, status, usage = os.wait4(proc.pid, 0)
        elapsed = time.perf_counter() - start
        proc.returncode = os.waitstatus_to_exitcode(status)
        output.seek(0)
        content = output.read()
        if proc.returncode:
            raise RuntimeError(content or f"exit {proc.returncode}")
    return {
        **json.loads(content),
        "method": method,
        "budget": budget,
        "wall_s": round(elapsed, 6),
        "cpu_s": round(usage.ru_utime + usage.ru_stime, 6),
        "max_rss_kib": usage.ru_maxrss,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    states = [("withdraw", 1, n) for n in (1, 2, 3)]
    states.extend(("pulse", seed, 2) for seed in (1, 2, 3, 4, 5))
    states.extend([("pulse", 1, 3), ("illness", 3, 1), ("ordinary", 12, 3)])
    states.extend(("entry", seed, 1) for seed in (1, 3, 6))
    states.append(("entry", 12, 2))
    records = []
    for fixture, seed, managers in states:
        results = [
            run(args.binary, fixture, seed, managers, 3000000, mode)
            for mode in ("verify", "search", "physical")
        ]
        reference = results[0]
        assert reference["exact"]
        for result in results[1:]:
            assert result["exact"]
            for key in ("lower_sixths", "upper_sixths", "wealth_sixths", "first_plan"):
                assert result[key] == reference[key], (fixture, seed, managers, key)
        assert results[1]["nodes"] <= results[2]["nodes"]
        limited = run(args.binary, fixture, seed, managers, 7, "search")
        for low, value, high in zip(
            limited["lower_sixths"], reference["lower_sixths"], limited["upper_sixths"]
        ):
            assert low <= value <= high
        records.extend([*results, limited])
    if args.output:
        args.output.write_text("".join(json.dumps(row) + "\n" for row in records))
    print(f"{len(states)} boundaries, {len(records)} runs verified")


if __name__ == "__main__":
    main()
