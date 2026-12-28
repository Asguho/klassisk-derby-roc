"""Measure move-order search on independent race continuations."""

import argparse
import hashlib
import json
import time
from pathlib import Path

import numpy as np

from . import forecast
from .engine import C, bind, mixed, parallel, ptr, size
from .models import ACTOR, MODELS, load

generate = bind("order_study", None, ptr, size, ptr, ptr, ptr, ptr, C.c_uint32, ptr)
GROUPS = ("quiet", "early", "late", "finish")
BUDGETS = (0, 1, 2, 4, 8, 16, 32, 64, 128, 256)


def collect(games, samples, seed, workers):
    if not (2 <= games < 10**8 and 0 <= seed <= 10**7 and 1 <= samples < 2**32):
        raise ValueError("Invalid study size, seed or sample count")
    seeds = mixed(np.arange(games, dtype=np.uint64) + seed * 10**8)
    weights = [
        load(MODELS / "sprint.npy", ACTOR),
        load(MODELS / "second.npy"),
        forecast.model(),
        forecast.order_model(),
    ]
    out = np.zeros((games, 10, 14), np.float32)
    start = time.perf_counter()
    for begin in range(0, games, 2000):

        def run(i, j, offset=begin):
            generate(
                seeds[offset + i :].ctypes.data,
                j - i,
                *(w.ctypes.data for w in weights),
                samples,
                out[offset + i :].ctypes.data,
            )

        n = min(2000, games - begin)
        parallel(run, n, workers)
        print(
            "games",
            begin + n,
            "seconds",
            round(time.perf_counter() - start, 1),
            flush=True,
        )

    return out, {
        "games": games,
        "samples": samples,
        "seed": seed,
        "sha256": {
            k: hashlib.sha256(w.astype("<f4").tobytes()).hexdigest()
            for k, w in zip(("sprint", "second", "payout", "movement"), weights)
        },
    }


def picks(rows, n, prior):
    """Match the native two-action comparison. True means swap."""
    result = rows[..., 1] == 1
    if n == 0:
        return rows[..., 2] < 0 if prior else result
    gap = rows[..., 4 + n.bit_length()] + prior * rows[..., 2]
    return np.where(gap == 0, result, gap < 0)


def optimize(train):
    # The reservoir chooses one decision per race. Weight that choice by
    # the number of eligible decisions in that race to estimate per-move cost.
    score = np.zeros((len(GROUPS), len(BUDGETS)))
    cost = np.zeros_like(score)
    priors = np.zeros_like(score, dtype=int)
    total = train[..., 0].sum()
    if not total:
        raise ValueError("No move-order situations in the training split")
    for group in range(len(GROUPS)):
        rows = train[(train[..., 0] > 0) & (train[..., 3] == group)]
        for col, n in enumerate(BUDGETS):
            weights = rows[:, 0].astype(float)
            cost[group, col] = n * weights.sum() / total
            best = -np.inf
            for prior in (0, 1) if n == 0 else (0, 2, 8, 32, 128, 512):
                # The audit gap is the value of keeping minus swapping.
                gain = np.sum(
                    weights * (rows[:, 1] - picks(rows, n, prior)) * rows[:, 4]
                )
                if gain > best:
                    best = score[group, col] = gain
                    priors[group, col] = prior
    # Four groups times ten budgets give 10,000 combinations. Search
    # this small discrete problem exactly, using the training split only.
    indices = np.indices((len(BUDGETS),) * len(GROUPS)).reshape(len(GROUPS), -1)
    groups = np.arange(len(GROUPS))[:, None]
    draws = cost[groups, indices].sum(0)
    gains = score[groups, indices].sum(0)

    def select(limit):
        columns = indices[
            :, np.argmax(np.where(draws <= limit + 1e-10, gains, -np.inf))
        ]
        return [(BUDGETS[c], int(priors[g, c])) for g, c in enumerate(columns)]

    return {n: select(n) for n in BUDGETS}


def evaluate(test, policy):
    choice = np.zeros(test.shape[:2], dtype=bool)
    count = np.zeros(test.shape[:2])
    for group, (n, prior) in enumerate(policy):
        mask = test[..., 3] == group
        choice[mask] = picks(test[mask], n, prior)
        count[mask] = n
    return choice, count


def difference(test, before, after):
    weights = test[..., 0].astype(float)
    if not weights.sum():
        raise ValueError("No move-order situations in the test split")
    delta = (before.astype(float) - after) * test[..., 4]
    gain = (weights * delta).sum() / weights.sum()
    # Cluster by deal. All paired comparisons share the same audit stream.
    residual = (weights * (delta - gain)).sum(1)
    se = residual.std(ddof=1) * np.sqrt(len(test)) / weights.sum()
    return {
        "gain": float(gain),
        "clustered_se": float(se),
        "different": int(np.count_nonzero((weights > 0) & (before != after))),
    }


def compare(trials):
    if trials.ndim != 3 or trials.shape[1:] != (10, 14) or len(trials) < 4:
        raise ValueError("Need at least four games of order-study data")
    train, test = np.array_split(trials, 2)
    policies = optimize(train)
    base = test[..., 1] == 1
    weights = test[..., 0].astype(float)
    if not weights.sum():
        raise ValueError("No test decisions")
    output = {
        "groups": list(GROUPS),
        "test_games": len(test),
        "test_positions": int(np.count_nonzero(weights)),
        "test_opportunities": int(weights.sum()),
        "frequency": [
            float(weights[test[..., 3] == i].sum() / weights.sum())
            for i in range(len(GROUPS))
        ],
        "network_vs_leader": difference(test, base, picks(test, 0, 1)),
        "budgets": [],
    }
    for limit, policy in policies.items():
        fixed = picks(test, limit, 0)
        smart, count = evaluate(test, policy)
        output["budgets"].append(
            {
                "limit": limit,
                "allocation": policy,
                "test_draws_per_action": float((weights * count).sum() / weights.sum()),
                "fixed_vs_leader": difference(test, base, fixed),
                "allocated_vs_leader": difference(test, base, smart),
                "allocated_vs_fixed": difference(test, fixed, smart),
            }
        )
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--data", type=Path)
    source.add_argument("--save", type=Path)
    parser.add_argument("--games", type=int, default=24000)
    parser.add_argument("--samples", type=int, default=256)
    parser.add_argument("--seed", type=int, default=1096)
    parser.add_argument("--workers", type=int, default=10)
    parser.add_argument("--out", type=Path)
    parser.add_argument(
        "--matches",
        type=int,
        help="check the selected schedule in this many paired games against two Pace players",
    )
    parser.add_argument("--limit", type=int, choices=BUDGETS, default=16)
    parser.add_argument("--first", type=int, default=11200000000)
    args = parser.parse_args()
    if args.data:
        with np.load(args.data, allow_pickle=False) as pack:
            trials = pack["trials"]
            metadata = json.loads(pack["metadata"].item())
    else:
        trials, metadata = collect(args.games, args.samples, args.seed, args.workers)
        if args.save:
            args.save.parent.mkdir(exist_ok=True, parents=True)
            np.savez(args.save, trials=trials, metadata=json.dumps(metadata))
    result = {**metadata, **compare(trials)}
    if args.matches is not None:
        from .benchmark import tournament
        from .config import Search

        schedule = result["budgets"][BUDGETS.index(args.limit)]["allocation"]
        fixed = Search(
            sims=(0, 0, 0, 0, 0, args.limit, 0, 0, 0), forecast=True, generation=2
        )
        challenger = Search(order_schedule=tuple(schedule), forecast=True, generation=2)
        result["matches"] = tournament(
            [challenger, "pace", "pace"],
            args.first,
            args.matches,
            args.workers,
            compare=fixed,
            batch=3000,
            progress=True,
        )
    report = json.dumps(result, indent=2)
    if args.out:
        args.out.parent.mkdir(exist_ok=True, parents=True)
        args.out.write_text(report + "\n")
    print(report)


if __name__ == "__main__":
    main()
