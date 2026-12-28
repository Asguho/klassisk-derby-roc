"""A second policy-evaluation pass with branched races and TD corrections."""

import argparse
import time

import numpy as np

from .config import Search
from .engine import C, bind, mixed, parallel, ptr, size
from .models import ACTOR, MODELS, load
from .value import fit, forward, unpack

improve = bind(
    "improve", None, ptr, size, ptr, ptr, ptr, ptr, C.c_uint32, ptr, ptr, ptr
)


def train(args):
    start = time.perf_counter()
    rng = np.random.default_rng(args.seed)
    seeds = mixed(np.arange(args.games, dtype=np.uint64) + args.seed * 10**8)
    x = np.empty((args.games, 9, 3, 64), np.float32)
    y = np.full(x.shape[:-1], -1, np.float32)
    final = np.empty((args.games, 3), np.float32)
    cfg = (
        Search((8, 16, 6, 24, 0, 0, 0, 0, 0), width=6, neural=0.45)
        if args.search
        else Search(neural=0.6)
    ).pack()
    policy = load(args.policy, ACTOR)
    manager = load(args.manager)
    old = load(args.base)
    if not 1 <= args.samples < 2**32 or not 0 <= args.trace <= 1:
        raise ValueError("Invalid network or sample count")

    def run(i, j):
        improve(
            seeds[i:].ctypes.data,
            j - i,
            policy.ctypes.data,
            old.ctypes.data,
            manager.ctypes.data,
            cfg.ctypes.data,
            args.samples,
            x[i:].ctypes.data,
            y[i:].ctypes.data,
            final[i:].ctypes.data,
        )

    parallel(run, args.games, args.workers)
    keep = (final[:, 0] >= 0) & (y >= 0).all(axis=(1, 2))
    if not keep.all():
        x, y, final = x[keep], y[keep], final[keep]
    print(
        "games",
        len(x),
        "excluded",
        args.games - len(x),
        "seconds",
        time.perf_counter() - start,
        flush=True,
    )
    params = unpack(old)
    # The first branch is the one followed next. Correct the frozen model's
    # prediction for it using the downstream difference measured on that path.
    for i in range(7, -1, -1):
        for j in range(0, len(x), 8192):
            sl = slice(j, j + 8192)
            v = forward(x[sl, i + 1], params)[2]
            target = y[sl, i]
            target += args.trace * (y[sl, i + 1] - v)
            np.maximum(target, 0, out=target)
            target /= target.sum(axis=1, keepdims=True)
    # Validation always uses actual terminal outcomes, never synthetic labels.
    nv = max(1, len(x) // 20)
    y[:nv] = final[:nv, None, :]
    test = x[:nv].reshape(-1, 3, 64)
    pred = np.concatenate(
        [forward(test[j : j + 4096], params)[2] for j in range(0, len(test), 4096)]
    )
    print(
        "previous validation loss",
        float(-(y[:nv].reshape(-1, 3) * np.log(pred + 1e-12)).sum(1).mean()),
        flush=True,
    )
    fit(args, rng, start, x.reshape(-1, 3, 64), y.reshape(-1, 3))


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--games", type=int, default=150000)
    p.add_argument("--samples", type=int, default=12)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--epochs", type=int, default=18)
    p.add_argument("--batch", type=int, default=4096)
    p.add_argument("--trace", type=float, default=0.65)
    p.add_argument("--seed", type=int, default=631)
    p.add_argument("--base", default=MODELS / "value.npy")
    p.add_argument("--policy", default=MODELS / "sprint.npy")
    p.add_argument("--manager", default=MODELS / "manager.npy")
    p.add_argument(
        "--search",
        action="store_true",
        help="Use limited lookahead through the betting phase during self-play",
    )
    p.add_argument("--out", default=".build/improved.npy")
    train(p.parse_args())
