#!/usr/bin/env python3
"""Fresh held-out tournament: hand-playable split markers plus three fixed baselines."""

import argparse
import csv
import gzip
import hashlib
import io
import json
import math
import statistics
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import NamedTuple

from simple_policy_study import (
    BENCH,
    HEADER,
    PROFILES,
    ROOT,
    bands,
    differences,
    estimate,
)


class Design(NamedTuple):
    start: int
    n: int
    arms: tuple
    profiles: tuple
    stage: str
    output: str


ORIGINAL = Design(
    9814530000,
    1200,
    ("split-markers", "protect-lead", "shares", "cash"),
    PROFILES,
    "hand-holdout",
    "simple_policy_checklist",
)
STRESS = Design(
    14217360000,
    900,
    ("split-markers", "protect-lead", "cash"),
    (("adaptive", "protect-lead"), ("horses", "horses")),
    "stress-holdout",
    "simple_policy_stress",
)


def summarize(records, design):
    envs = {}
    # One simultaneous family: one absolute checklist rate and one paired
    # contrast against each other candidate for each fixed opponent profile.
    family = len(design.arms) * len(design.profiles)
    errors = 0.05 / (2 * family)
    for p in design.profiles:
        profile = "/".join(p)
        samples = {}
        for arm in design.arms:
            rows = sorted(
                (r for r in records if r[1:3] == (profile, arm)),
                key=lambda r: int(r[3]),
            )
            assert len(rows) == design.n and all(
                int(r[3]) == design.start + i and int(r[5]) == (design.start + i) % 3
                for i, r in enumerate(rows)
            )
            samples[arm] = [(int(r[6]) / 6 if r[6] else None) for r in rows]
        rates = {a: estimate(s) for a, s in samples.items()}
        low, high = rates["split-markers"]
        margin = math.sqrt(math.log(1 / errors) / (2 * design.n))
        absolute = [max(0, low - margin), min(1, high + margin)]
        balances = {}
        seats = {}
        for a in design.arms:
            g = [r for r in records if r[1:3] == (profile, a)]
            balances[a] = statistics.mean(int(r[7]) / 6 for r in g if r[7])
            seats[a] = [
                estimate(
                    [int(r[6]) / 6 if r[6] else None for r in g if int(r[5]) == seat]
                )
                for seat in range(3)
            ]
        comparisons = {}
        for other in design.arms[1:]:
            lower, upper = differences(samples["split-markers"], samples[other])
            ci = bands(lower, upper, family)
            comparisons[other] = {
                "split_minus_reference": [
                    statistics.mean(lower),
                    statistics.mean(upper),
                ],
                "simultaneous_95": ci,
            }
        best = max(design.arms[1:], key=lambda a: rates[a][0])
        tested_gap = [
            max(0, max(-k["split_minus_reference"][1] for k in comparisons.values())),
            max(0, max(-k["split_minus_reference"][0] for k in comparisons.values())),
        ]
        tested_interval = [
            max(0, max(-k["simultaneous_95"][1] for k in comparisons.values())),
            max(0, max(-k["simultaneous_95"][0] for k in comparisons.values())),
        ]
        envs[profile] = {
            "games_per_arm": design.n,
            "unresolved": {a: v.count(None) for a, v in samples.items()},
            "empirical_win_bounds": rates,
            "mean_wealth_kr_resolved": balances,
            "seat_empirical_win_bounds": seats,
            "split_absolute_95": absolute,
            "paired_comparisons": comparisons,
            "best_control_observed": best,
            "regret_in_tested_class": tested_gap,
            "regret_in_tested_class_95": tested_interval,
            "regret_to_unrestricted_best_response_95": [
                tested_interval[0],
                1 - absolute[0],
            ],
        }
    return {"seed_start": design.start, "n": design.n, "profiles": envs}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("binary", type=Path)
    p.add_argument("--jobs", type=int, default=3)
    p.add_argument(
        "--stress",
        action="store_true",
        help="run the fresh two-bettor and two-horse-buyer profiles",
    )
    args = p.parse_args()
    design = STRESS if args.stress else ORIGINAL
    binary = args.binary.resolve()
    digest = hashlib.sha256(binary.read_bytes()).hexdigest()
    folder = ROOT / ".build" / "simple-checklist-raw" / digest
    folder.mkdir(parents=True, exist_ok=True)

    def chunk(config):
        idx, arm, profile = config
        start = design.start + idx
        filename = folder / f"{start}-{arm}-{profile[0]}-{profile[1]}.csv"
        if not filename.exists():
            raw = subprocess.check_output(
                [binary, "scan", arm, *profile, str(start), "30"]
            )
            temp = filename.with_suffix(".tmp")
            temp.write_bytes(raw)
            temp.replace(filename)
        rows = list(csv.reader(filename.read_text().splitlines()))
        assert len(rows) == 30
        return [(design.stage, "/".join(profile), arm, *r) for r in rows]

    start_time = time.monotonic()
    rows = []
    params = [
        (i, arm, profile)
        for i in range(0, design.n, 30)
        for arm in design.arms
        for profile in design.profiles
    ]
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for rs in pool.map(chunk, params):
            rows.extend(rs)
    rows.sort(key=lambda r: (r[1], r[2], int(r[3])))
    buf = io.StringIO()
    wr = csv.writer(buf)
    wr.writerow(HEADER)
    wr.writerows(rows)
    (BENCH / f"{design.output}_games.csv.gz").write_bytes(
        gzip.compress(buf.getvalue().encode(), mtime=0)
    )
    result = summarize(rows, design)
    result["engine_sha256"] = digest
    (BENCH / f"{design.output}_results.json").write_text(
        json.dumps(result, indent=2) + "\n"
    )
    print(len(rows), "games;", round(time.monotonic() - start_time, 2), "seconds")


if __name__ == "__main__":
    main()
