#!/usr/bin/env python3
"""Paired, balanced ten-race policy tournament. Use the Roc binary for every game."""

import argparse
import csv
import gzip
import hashlib
import io
import json
import math
import os
import statistics
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BENCH = ROOT / "benchmarks"
# Priority resolves an exactly tied pilot score. All candidates and sample sizes are fixed here.
BASELINES = ("protect-lead", "finish-aware", "adaptive", "shares", "horses", "cash")
NEW = ("company-shares", "company-no-bets")
PROFILES = (("cash", "horses"), ("shares", "protect-lead"))
STAGES = (("pilot", 2791104000, 120), ("holdout", 7340616000, 1200))
HEADER = (
    "stage",
    "opponents",
    "policy",
    "index",
    "seed",
    "seat",
    "utility_sixths",
    "wealth_sixths",
    "toto",
    "frontier_race",
)


def estimate(games):
    n = len(games)
    lo = sum((v or 0) for v in games) / n
    hi = sum(1 if v is None else v for v in games) / n
    return [lo, hi]


def bands(lo, hi, family):
    # One paired difference per independent opening; seats rotate deterministically.
    # Confidence holds for the average over the balanced seat mixture. The three-seat
    # e-test uses an iid sequence of blocks spanning one case per seat.
    n = len(lo)
    low = statistics.mean(lo)
    high = statistics.mean(hi)
    # Reserve alpha/2 for each bound method, then both tails and all comparisons.
    tail = 0.05 / (4 * family)
    hoeffding = math.sqrt(2 * math.log(1 / tail) / n)

    def lower(values):
        blocks = [statistics.mean(values[i : i + 3]) for i in range(0, n, 3)]
        # For a null mean <= m, each fixed-fraction nonnegative bet has
        # expectation <= 1. Average the products over four preset stakes.
        # Their mixture is nonincreasing in m, so bisection inverts the test.
        lower_edge, upper_edge = -1.0, 1.0
        for _ in range(46):
            m = (lower_edge + upper_edge) / 2
            logs = [
                sum(math.log(1 - r + r * (1 + x) / (1 + m)) for x in blocks)
                for r in (0.125, 0.25, 0.5, 0.75)
            ]
            peak = max(logs)
            log_e = peak + math.log(sum(math.exp(v - peak) for v in logs) / len(logs))
            if log_e > math.log(1 / tail) + 1e-10:
                lower_edge = m
            else:
                upper_edge = m
        return lower_edge

    return [
        max(-1, low - hoeffding, lower(lo)),
        min(1, high + hoeffding, -lower([-v for v in hi])),
    ]


def differences(vals, benchmark):
    lows = [
        (v if v is not None else 0) - (b if b is not None else 1)
        for v, b in zip(vals, benchmark, strict=True)
    ]
    highs = [
        (v if v is not None else 1) - (b if b is not None else 0)
        for v, b in zip(vals, benchmark, strict=True)
    ]
    return lows, highs


def analyze(records):
    def get(stage, arm, profile):
        rows = sorted(
            (r for r in records if r[0:3] == (stage, "/".join(profile), arm)),
            key=lambda r: int(r[3]),
        )
        return [(int(r[6]) / 6 if r[6] else None) for r in rows], rows

    def pilot_score(arm):
        return statistics.mean(estimate(get("pilot", arm, p)[0])[0] for p in PROFILES)

    reference = max(BASELINES, key=pilot_score)
    focal = max(NEW, key=pilot_score)
    # Report absolute rates and every arm versus the selected reference, plus the
    # selected candidate's seat-specific contrasts and matchup-balanced pooled gap.
    pairs = {}
    groups = {}
    for profile in PROFILES:
        benchmark, base_rows = get("holdout", reference, profile)
        env = "/".join(profile)
        groups[env] = {}
        for arm in (*BASELINES, *NEW):
            vals, rows = get("holdout", arm, profile)
            assert [(r[3], r[4], r[5]) for r in rows] == [
                (r[3], r[4], r[5]) for r in base_rows
            ]
            lo, hi = differences(vals, benchmark)
            if arm == reference:
                lo = hi = [0.0] * len(vals)
            families = len(PROFILES) * 7
            intervals = [0, 0] if arm == reference else bands(lo, hi, families)
            totals = estimate(vals)
            resolved = [int(r[7]) / 6 for r in rows if r[6]]
            seats = {}
            for s in range(3):
                ix = [i for i, r in enumerate(rows) if int(r[5]) == s]
                seats[str(s)] = estimate([vals[i] for i in ix])
            groups[env][arm] = {
                "games": len(vals),
                "unresolved": sum(v is None for v in vals),
                "empirical_win_bounds": totals,
                "absolute_simultaneous_95": [
                    max(
                        0,
                        totals[0]
                        - math.sqrt(
                            math.log(2 * len(PROFILES) * 8 / 0.05) / (2 * len(vals))
                        ),
                    ),
                    min(
                        1,
                        totals[1]
                        + math.sqrt(
                            math.log(2 * len(PROFILES) * 8 / 0.05) / (2 * len(vals))
                        ),
                    ),
                ],
                "seat_empirical_win_bounds": seats,
                "mean_wealth_kr_resolved": statistics.mean(resolved)
                if resolved
                else None,
                "paired_change_bounds": [statistics.mean(lo), statistics.mean(hi)],
                "paired_simultaneous_95": intervals,
            }
            if arm == focal:
                pairs[env] = (lo, hi)
    a, b = pairs.values()
    pooled_lo = [(x + y) / 2 for x, y in zip(a[0], b[0])]
    pooled_hi = [(x + y) / 2 for x, y in zip(a[1], b[1])]
    betting = {}
    for p in PROFILES:
        with_bets = get("holdout", "company-shares", p)[0]
        no_bets = get("holdout", "company-no-bets", p)[0]
        low, high = differences(with_bets, no_bets)
        betting["/".join(p)] = {
            "empirical_difference_bounds": [
                statistics.mean(low),
                statistics.mean(high),
            ],
            "simultaneous_95": bands(low, high, len(PROFILES)),
        }
    compared = {}
    for control in BASELINES:
        # Equal opponent-profile weights; mixing within each seed keeps all
        # correlations between the two opponent profiles in the paired interval.
        by_profile = [
            differences(get("holdout", focal, p)[0], get("holdout", control, p)[0])
            for p in PROFILES
        ]
        low, high = (
            [
                statistics.mean(vs)
                for vs in zip(*(entry[j] for entry in by_profile), strict=True)
            ]
            for j in (0, 1)
        )
        compared[control] = {
            "empirical_difference_bounds": [
                statistics.mean(low),
                statistics.mean(high),
            ],
            "simultaneous_95": bands(low, high, len(BASELINES)),
        }
    return {
        "design": {
            "independent_seed_blocks": STAGES,
            "opponents_clockwise": PROFILES,
            "selected_reference": reference,
            "selected_candidate": focal,
            "pilot_mean_lower": {arm: pilot_score(arm) for arm in (*BASELINES, *NEW)},
        },
        "holdout": groups,
        "selected_vs_each_control_balanced": compared,
        "adaptive_personal_bet_ablation": betting,
        "selected_balanced_paired_bounds": [
            statistics.mean(pooled_lo),
            statistics.mean(pooled_hi),
        ],
        "selected_balanced_paired_95": bands(pooled_lo, pooled_hi, 1),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument(
        "--checkpoint", type=Path, default=ROOT / ".build" / "simple-policy-raw"
    )
    args = parser.parse_args()
    exe = args.binary.resolve()
    path = args.checkpoint
    checksum = hashlib.sha256(exe.read_bytes()).hexdigest()
    cache = path / checksum
    cache.mkdir(parents=True, exist_ok=True)
    all_rows = []

    def task(stage, policy, profile, start, count):
        name = f"{stage}-{policy}-{profile[0]}-{profile[1]}-{start}-{count}"
        chunk = cache / (name + ".csv")
        if not chunk.exists():
            data = subprocess.check_output(
                [exe, "scan", policy, *profile, str(start), str(count)]
            )
            tmp = chunk.with_suffix(f".{os.getpid()}.tmp")
            tmp.write_bytes(data)
            tmp.replace(chunk)
        out = list(csv.reader(chunk.read_text().splitlines()))
        assert len(out) == count
        for index, r in enumerate(out):
            assert (
                int(r[0]) == start + index
                and int(r[2]) == int(r[0]) % 3
                and len(r) == 7
            )
            assert (not r[3]) == (int(r[6]) != 0) and (not r[3] or 0 <= int(r[3]) <= 6)
        return [(stage, "/".join(profile), policy, *r) for r in out]

    begin = time.monotonic()
    for stage, origin, n in STAGES:
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            futures = [
                pool.submit(task, stage, a, p, origin + shift, min(30, n - shift))
                for shift in range(0, n, 30)
                for a in (*BASELINES, *NEW)
                for p in PROFILES
            ]
            for f in as_completed(futures):
                all_rows.extend(f.result())
        print(
            stage,
            "complete",
            len(all_rows),
            "games",
            round(time.monotonic() - begin, 1),
            "s",
            flush=True,
        )
    all_rows.sort(key=lambda r: (r[0], r[1], r[2], int(r[3])))
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow(HEADER)
    w.writerows(all_rows)
    (BENCH / "simple_policy_games.csv.gz").write_bytes(
        gzip.compress(buf.getvalue().encode(), mtime=0)
    )
    summary = analyze(all_rows)
    summary["engine_sha256"] = checksum
    (BENCH / "simple_policy_results.json").write_text(
        json.dumps(summary, indent=2) + "\n"
    )
    print(json.dumps(summary["design"]), flush=True)


if __name__ == "__main__":
    main()
