"""Replay archived Roc results against the Zig engine."""

import argparse
import hashlib
import json
import time
from pathlib import Path

import numpy as np

from .engine import BOTS, ROOT, mixed, play, reference

COHORTS = ("bi-checklist-checklist", "bi-bi-bi", "checklist-bi-bi")


def verify(name, n, workers):
    path = ROOT / f"benchmarks/backward/tour4/{name}.json"
    raw = path.read_bytes()
    data = json.loads(raw)
    if not 1 <= n <= len(data["games"]):
        raise ValueError(f"{name} has {len(data['games'])} reference games")
    rows = data["games"][:n]
    seats = [BOTS.index(s) for s in data["seats"]]
    bots = np.array([np.roll(seats, row[1]) for row in rows])
    seeds = mixed([row[0] for row in rows])
    start = time.perf_counter()
    actual = play(seeds, bots, workers)
    seconds = time.perf_counter() - start
    # Backward.walk_recorded captures share counts at the last management turn.
    # Live Chance trades and forced sales can change them before settlement.
    actual[:, 3:6] = np.trunc(actual[:, 3:6] / 6)
    expected = np.array(
        [u + wealth + [pot, status] for _, _, u, status, pot, _, wealth in rows]
    )
    diffs = np.flatnonzero((actual[:, :8] != expected).any(axis=1))
    result = {
        "cohort": name,
        "games": n,
        "seconds": seconds,
        "source_sha256": hashlib.sha256(raw).hexdigest(),
        "compared_sha256": hashlib.sha256(
            actual[:, :8].astype("<i4").tobytes()
        ).hexdigest(),
        "mismatches": len(diffs),
        "examples": [
            {
                "id": rows[i][0],
                "roc": expected[i].tolist(),
                "zig": actual[i, :8].tolist(),
            }
            for i in diffs[:4]
        ],
    }
    print(
        f"{name}   {n} games   {seconds:.2f} seconds   {len(diffs)} mismatches",
        flush=True,
    )
    return result


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("n", type=int, nargs="?", default=100)
    p.add_argument("--out", type=Path)
    p.add_argument("--workers", type=int, default=10)
    args = p.parse_args()
    report = {
        "bi_bundle_sha256": Path(reference().filename).stem.split("-")[-1],
        "columns": [
            "utility_sixths_0",
            "utility_sixths_1",
            "utility_sixths_2",
            "wealth_kr_0",
            "wealth_kr_1",
            "wealth_kr_2",
            "pot",
            "status",
        ],
        "workers": args.workers,
        "results": [verify(name, args.n, args.workers) for name in COHORTS],
    }
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(report, indent=2) + "\n")
    raise SystemExit(any(x["mismatches"] for x in report["results"]))
