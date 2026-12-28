"""Learn an asymmetric value function from entire games against the original BI bot."""

import argparse
import time
from pathlib import Path

import numpy as np

from .config import Search
from .engine import bind, mixed, parallel, ptr, reference, size
from .models import ACTOR, MODELS, load
from .value import fit, forward, unpack

versus = bind("versus", None, ptr, size, ptr, ptr, ptr, ptr, ptr, ptr, ptr)


def train(args):
    rng = np.random.default_rng(args.seed)
    start = time.perf_counter()
    policy = load(args.policy, ACTOR)
    manager = load(args.manager)
    model = load(args.base)
    cfg = Search(
        (12, 24, 8, 32, 8, 4, 8, 12, 8), width=8, checklist=True, prior=0.6, neural=0.45
    ).pack()
    ref = reference()
    x = np.empty((args.games, 9, 3, 64), np.float32)
    y = np.empty((args.games, 3), np.float32)
    seeds = mixed(np.arange(args.games, dtype=np.uint64) + args.seed * 10**8)

    def run(i, j):
        versus(
            seeds[i:].ctypes.data,
            j - i,
            policy.ctypes.data,
            model.ctypes.data,
            manager.ctypes.data,
            cfg.ctypes.data,
            ref.ctypes.data,
            x[i:].ctypes.data,
            y[i:].ctypes.data,
        )

    for offset in range(0, args.games, 10000):
        n = min(10000, args.games - offset)

        def block(i, j, at=offset):
            run(at + i, at + j)

        parallel(block, n, args.workers)
        print(
            "simulated",
            offset + n,
            "games in",
            round(time.perf_counter() - start, 1),
            "seconds",
            flush=True,
        )
    keep = y[:, 0] >= 0
    if not keep.all():
        x, y = x[keep], y[keep]
    print(
        "excluded",
        args.games - len(x),
        "training player win share",
        (x[:, 0, :, 47] * y).sum(axis=1).mean(),
        flush=True,
    )
    if args.save:
        np.savez(args.save, x=x, y=y)
    nv = max(1, len(x) // 20)
    test = x[:nv].copy()
    test[:, :, :, 47] = np.arange(2, 11, dtype=np.float32)[None, :, None] * 0.1
    test = test.reshape(-1, 3, 64)
    labels = np.repeat(y, 9, axis=0)
    old = unpack(model)
    pred = np.concatenate(
        [forward(test[i : i + 4096], old)[2] for i in range(0, len(test), 4096)]
    )
    print(
        "previous validation loss",
        float(-(labels[: len(test)] * np.log(pred + 1e-12)).sum(1).mean()),
        flush=True,
    )
    fit(args, rng, start, x.reshape(-1, 3, 64), labels)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--games", type=int, default=150000)
    p.add_argument("--seed", type=int, default=801)
    p.add_argument("--epochs", type=int, default=14)
    p.add_argument("--batch", type=int, default=4096)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--policy", default=MODELS / "sprint.npy")
    p.add_argument("--manager", default=MODELS / "manager.npy")
    p.add_argument("--base", default=MODELS / "second.npy")
    p.add_argument("--save", type=Path, help="Optional .npz training data file")
    p.add_argument("--out", default=".build/versus.npy")
    train(p.parse_args())
