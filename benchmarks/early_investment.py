#!/usr/bin/env python3
"""Shared-seed, fixed-policy investment continuations and simultaneous paired bounds."""
import argparse
import csv
import gzip
import io
import math
import statistics
import subprocess
import tempfile
from collections import defaultdict
from pathlib import Path

from native_measure import measure

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "benchmarks"
ARMS = ["Pass", "Stable", "Trainer", "Insurer", "Share", "ThreeYearOld", "JockeyService"]
FOCUSED = [(a, "Pass") for a in ARMS[1:]] + [("Stable", a) for a in ("Trainer", "Insurer", "Share", "ThreeYearOld")]
# Two endpoint bounds per contrast, across eight state/rival/odds profiles.
# Pilot estimates are not used for inferential claims.
TAIL_COUNT = len(FOCUSED) * 2 * 2 * 2 * 2


def average(values):
    return sum(values) / len(values)


def deviation(xs):
    # Maurer-Pontil empirical Bernstein bound after scaling [-1,1] to [0,1].
    n = len(xs)
    log_term = math.log(2 * TAIL_COUNT / 0.05)
    return math.sqrt(2 * statistics.variance(xs) * log_term / n) + 14 * log_term / (3 * (n - 1))


def write_table(name, rows):
    with (OUT / name).open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def run(binary):
    sample_rows, totals, contrasts, timings = [], [], [], []
    for prefix in [79, 194]:
        for rivals in ["default", "contest"]:
            for payout, split, offset, count in [
                    ("two", "pilot", 50000, 64),
                    ("two", "holdout", 990000, 1024),
                    ("strict", "holdout", 990000, 256)]:
                raw, wall, cpu, rss = measure(binary, ["run", str(prefix), str(offset), str(count), rivals, payout])
                rows = list(csv.DictReader(io.StringIO(raw)))
                assert len(rows) == count * len(ARMS)
                profile = dict(prefix=prefix, rival=rivals, odds=payout, split=split)
                timings.append(dict(**profile, samples=count, wall_s=wall, cpu_s=cpu, peak_rss_kib=rss))
                sample_rows.extend(dict(**profile, **r) for r in rows)
                by_arm = defaultdict(dict)
                for r in rows:
                    i, arm = int(r["trial"]), r["arm"]
                    assert arm in ARMS and i not in by_arm[arm]
                    y = float(r["win_sixths"]) / 6 if r["win_sixths"] else None
                    by_arm[arm][i] = y
                for arm, samples in by_arm.items():
                    seen = [y for y in samples.values() if y is not None]
                    unresolved = count - len(seen)
                    data = [r for r in rows if r["arm"] == arm]
                    wealth = [int(r["wealth_sixths"]) / 6 for r in data if r["wealth_sixths"]]
                    totals.append(dict(**profile, arm=arm, samples=count, unresolved=unresolved,
                                       utility_lo=sum(seen)/count, utility_hi=(sum(seen)+unresolved)/count,
                                       cash_after=int(data[0]["seat0_cash_after_action"]),
                                       extra_debt=int(data[0]["extra_debt"]),
                                       rival_gets_stable=int(data[0]["rival_gets_stable"]),
                                       completed_mean_wealth=average(wealth) if wealth else ""))
                if split == "holdout":
                    for arm, base in FOCUSED:
                        low, high = [], []
                        for i, a in by_arm[arm].items():
                            b = by_arm[base][i]
                            low.append((a if a is not None else 0) - (b if b is not None else 1))
                            high.append((a if a is not None else 1) - (b if b is not None else 0))
                        contrasts.append(dict(**profile, arm=arm, baseline=base, samples=count,
                                              sample_delta_lo=average(low), sample_delta_hi=average(high),
                                              simultaneous_lo=max(-1,average(low)-deviation(low)),
                                              simultaneous_hi=min(1,average(high)+deviation(high))))
                print(prefix, rivals, payout, split, count, round(wall,2), flush=True)
                write_table("early-investment.csv", totals)
                write_table("early-investment-timing.csv", timings)
                if contrasts:
                    write_table("early-investment-contrasts.csv", contrasts)
    # Preserve all per-seed pairs while keeping the checkpoint small.
    buf = io.StringIO()
    writer = csv.DictWriter(buf,fieldnames=list(sample_rows[0]))
    writer.writeheader()
    writer.writerows(sample_rows)
    (OUT/"early-investment-samples.csv.gz").write_bytes(gzip.compress(buf.getvalue().encode(),mtime=0))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--binary", type=Path)
    args = p.parse_args()
    if args.binary:
        run(args.binary)
    else:
        with tempfile.TemporaryDirectory() as folder:
            exe = Path(folder) / "study"
            subprocess.run([ROOT/"scripts/roc","build","--opt=speed",f"--output={exe}",ROOT/"src/EarlyBench.roc"],cwd=ROOT,check=True)
            run(exe)


if __name__ == "__main__":
    main()
