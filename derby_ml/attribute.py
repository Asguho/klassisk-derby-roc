"""Measure where a new policy gains or loses win share against fixed rivals."""

import argparse
import ctypes as C
import hashlib
import json
import sys
from pathlib import Path
from statistics import NormalDist

import numpy as np

from .benchmark import describe
from .engine import PHASES, bind, mixed, parallel, ptr, size
from .search import BOTS, Lineup, _Players

record = bind(
    "attribute",
    None,
    ptr,
    size,
    C.c_uint64,
    C.c_uint32,
    C.POINTER(_Players),
    ptr,
    C.POINTER(_Players),
    ptr,
    ptr,
    ptr,
)


def collect(seats, baseline, first, games, samples, workers=None, *, progress=False):
    """Return one independent block of paired credits per game, in exact sixths."""
    if games < 6 or games % 3 or not 1 <= samples <= 2**32 - 1:
        raise ValueError(
            "Use at least six games in complete rotations and positive draws"
        )
    if not 0 <= first <= 2**64 - games:
        raise ValueError("Invalid deal range")
    current = Lineup(seats)
    old = Lineup([baseline, *seats[1:]])
    if 255 in current._roles or 255 in old._roles:
        raise ValueError("All players must be automatic")
    seeds = mixed(np.arange(games, dtype=np.uint64) + first)
    credit = np.empty((games, 10, 9, 5), np.int64)
    actual = np.empty((games, 4), np.int32)

    def run(i, j):
        record(
            seeds[i:].ctypes.data,
            j - i,
            first + i,
            samples,
            current._players,
            current._rotations.ctypes.data,
            old._players,
            old._rotations.ctypes.data,
            credit[i:].ctypes.data,
            actual[i:].ctypes.data,
        )

    block = 60 if progress else games
    for start in range(0, games, block):
        n = min(games - start, block)
        parallel(lambda i, j, k=start: run(k + i, k + j), n, workers)
        if progress:
            print(f"{start + n}/{games} games", file=sys.stderr, flush=True)
    return credit, actual


def interval(x, comparisons=1):
    """Cluster by deal. Decisions and alternative moves within a deal are dependent."""
    width = NormalDist().inv_cdf(1 - 0.025 / comparisons)
    mean = float(x.mean())
    radius = float(width * x.std(ddof=1) / np.sqrt(len(x)))
    return {"change": mean, "ci95": [mean - radius, mean + radius]}


def summarize(credit, actual, samples):
    # The performance difference identity uses states visited by the challenger
    # and continuation values of the incumbent. Sum before averaging over games.
    def group(rows, comparisons=19):
        visits, changes, _, missed_new, missed_old = map(int, rows.sum(0))
        result = interval(rows[:, 2] / (6 * samples), comparisons)
        return {
            "decisions": visits,
            "disagreements": changes,
            **result,
            "unresolved": [missed_new, missed_old],
            "unresolved_bounds": [
                result["change"] - missed_old / (samples * len(rows)),
                result["change"] + missed_new / (samples * len(rows)),
            ],
        }

    aggregate = group(credit.sum((1, 2)), 1)
    return {
        "matches": {
            "challenger": float(actual[:, 0].mean() / 6),
            "baseline": float(actual[:, 1].mean() / 6),
            **interval((actual[:, 0] - actual[:, 1]) / 6),
            "unresolved": (actual[:, 2:] != 0).sum(0).tolist(),
        },
        "continuations": 2 * samples * aggregate["disagreements"],
        "total": aggregate,
        "phases": {
            name: group(credit[:, :, k].sum(1)) for k, name in enumerate(PHASES[:9])
        },
        "races": {str(k + 1): group(credit[:, k].sum(1)) for k in range(10)},
        "data_sha256": hashlib.sha256(
            credit.astype("<i8").tobytes() + actual.astype("<i4").tobytes()
        ).hexdigest(),
    }


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument(
        "--seats", nargs=3, choices=BOTS, default=["pace", "sprint", "sprint"]
    )
    p.add_argument("--baseline", choices=BOTS, default="sprint")
    p.add_argument("--first", type=int, default=10200000000)
    p.add_argument("--games", type=int, default=600)
    p.add_argument(
        "--samples",
        type=int,
        default=32,
        help="fresh games per side at each disagreement",
    )
    p.add_argument("--workers", type=int, default=10)
    p.add_argument(
        "--progress", action="store_true", help="report completed deals on stderr"
    )
    p.add_argument("--out", type=Path)
    args = p.parse_args()
    settings, digests = describe(
        args.seats, [BOTS[s] for s in args.seats], args.baseline
    )
    credit, actual = collect(
        args.seats,
        args.baseline,
        args.first,
        args.games,
        args.samples,
        args.workers,
        progress=args.progress,
    )
    report = {
        "seats": args.seats,
        "baseline": args.baseline,
        "games": args.games,
        "first": args.first,
        "samples": args.samples,
        "settings": settings,
        "sha256": digests,
        "interpretation": "Sum of paired whole-game effects per deal, following the baseline after each tested move. Phase and race intervals use a 19-way Bonferroni correction. Unresolved games score zero. Bounds vary their payoffs over [0,1].",
        **summarize(credit, actual, args.samples),
    }
    text = json.dumps(report, indent=2)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(text + "\n")
    print(text)
