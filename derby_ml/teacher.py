"""Fit a management model from paired, counterfactual simulated races."""

import argparse
import time

import numpy as np

from .engine import C, bind, mixed, parallel, ptr, size
from .models import ACTOR, MODELS, load
from .value import fit

branches = bind("branches", None, ptr, size, ptr, ptr, C.c_uint32, ptr, ptr)


def train(args):
    start = time.perf_counter()
    rng = np.random.default_rng(args.seed)
    seeds = mixed(np.arange(args.games, dtype=np.uint64) + args.seed * 10**8)
    x = np.empty((args.games, 9, 8, 3, 64), np.float32)
    y = np.full(x.shape[:-1], -1, np.float32)
    policy = load(args.policy, ACTOR)
    model = load(args.value)
    if not 1 <= args.samples < 2**32:
        raise ValueError("Expected positive sample count")

    def run(i, j):
        branches(
            seeds[i:].ctypes.data,
            j - i,
            policy.ctypes.data,
            model.ctypes.data,
            args.samples,
            x[i:].ctypes.data,
            y[i:].ctypes.data,
        )

    parallel(run, args.games, args.workers)
    keep = (y >= 0).all(axis=(1, 2, 3))
    if not keep.all():
        x, y = x[keep], y[keep]
    print(
        "training games",
        len(x),
        "excluded",
        args.games - len(x),
        "seconds",
        time.perf_counter() - start,
        flush=True,
    )
    fit(args, rng, start, x.reshape(-1, 3, 64), y.reshape(-1, 3), group=8)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--games", type=int, default=40000)
    p.add_argument("--samples", type=int, default=16)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--epochs", type=int, default=16)
    p.add_argument("--batch", type=int, default=4096)
    p.add_argument("--seed", type=int, default=521)
    p.add_argument("--policy", default=MODELS / "sprint.npy")
    p.add_argument("--value", default=MODELS / "value.npy")
    p.add_argument("--out", default=".build/teacher.npy")
    train(p.parse_args())
