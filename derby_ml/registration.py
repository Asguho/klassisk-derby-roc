"""Fit an entry policy from matched alternatives and a race forecast."""

import argparse
import hashlib
import json
import time
from pathlib import Path

import numpy as np

from . import forecast, value
from .engine import C, bind, mixed, parallel, ptr, size
from .models import ACTOR, MODELS, load

generate = bind("entry_set", None, ptr, size, ptr, ptr, ptr, C.c_uint32, ptr, ptr, ptr)


def dataset(args):
    if (
        not 3 <= args.games < 10**8
        or not 1 <= args.samples < 2**32
        or not 0 <= args.seed <= 10**7
    ):
        raise ValueError("Invalid game count, draws or seed")
    seeds = mixed(np.arange(args.games, dtype=np.uint64) + args.seed * 10**8)
    policy = load(args.policy, ACTOR)
    net = load(args.value)
    payout = load(args.payout, (forecast.LENGTH,))
    x = np.empty((args.games, 10, 4, 3, 64), np.float32)
    y = np.full(x.shape[:-1], -1, np.float32)
    seat = np.full(x.shape[:2], 3, np.uint8)

    def run(i, j):
        generate(
            seeds[i:].ctypes.data,
            j - i,
            policy.ctypes.data,
            net.ctypes.data,
            payout.ctypes.data,
            args.samples,
            x[i:].ctypes.data,
            y[i:].ctypes.data,
            seat[i:].ctypes.data,
        )

    parallel(run, args.games, args.workers)
    return x, y, seat


def train(args):
    if not np.isfinite(args.advantage) or args.advantage < 0:
        raise ValueError("Expected a finite nonnegative advantage weight")
    start = time.perf_counter()
    x, y, seat = dataset(args)
    valid = (y >= 0).all(axis=(2, 3))
    n = max(1, args.games // 20)
    test_mask = valid[:n]
    test = (x[:n][test_mask], y[:n][test_mask], seat[:n][test_mask])
    validation = int(valid[n : 2 * n].sum())
    if not test_mask.any() or not validation:
        raise ValueError("Too few resolved races to separate validation and test games")
    stats = {
        "seed": args.seed,
        "games": args.games,
        "samples": args.samples,
        "epochs": args.epochs,
        "advantage": args.advantage,
        "batch": args.batch,
        "training": int(valid[2 * n :].sum()),
        "validation": validation,
        "omitted_single_choice_or_unreached": int((seat == 3).sum()),
        "omitted_unresolved": int(((seat != 3) & ~valid).sum()),
        "sha256": {
            k: hashlib.sha256(Path(getattr(args, k)).read_bytes()).hexdigest()
            for k in ("policy", "value", "payout")
        },
    }
    print(
        json.dumps(stats), "seconds", round(time.perf_counter() - start, 1), flush=True
    )
    mask = valid[n:]
    x = x[n:][mask].reshape(-1, 3, 64)
    y = y[n:][mask].reshape(-1, 3)
    weights = value.fit(
        args,
        np.random.default_rng(args.seed),
        start,
        x,
        y,
        group=4,
        stages=1,
        validation_rows=4 * validation,
        advantage=args.advantage,
    )
    tx, ty, actor = test
    pred = value.forward(tx.reshape(-1, 3, 64), value.unpack(weights))[2].reshape(
        -1, 4, 3
    )
    idx = np.arange(len(tx))
    pick = pred[idx, :, actor].argmax(1)
    target = ty[idx, :, actor]
    realized = target[idx, pick]
    delta = realized - target[:, 0]
    # The test set contains up to ten decisions per game. Estimate noise
    # by aggregating centered paired differences within entire games.
    game = np.zeros(test_mask.shape)
    game[test_mask] = delta - delta.mean()
    stats["test"] = {
        "games": n,
        "situations": len(idx),
        "different_from_first": int((pick != 0).sum()),
        "prior": float(target[:, 0].mean()),
        "chosen": float(realized.mean()),
        "paired_gain": float(delta.mean()),
        "clustered_se": float(np.sqrt(n) * game.sum(1).std(ddof=1) / len(delta))
        if n > 1
        else None,
        "sample_best": float(target.max(1).mean()),
    }
    path = Path(args.out)
    if path.suffix != ".npy":
        path = Path(f"{path}.npy")
    stats["model_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix(".json").write_text(json.dumps(stats, indent=2) + "\n")
    print(json.dumps(stats), flush=True)
    return stats


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, default=Path(".build/registration.npy"))
    p.add_argument("--games", type=int, default=48000)
    p.add_argument("--samples", type=int, default=40)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--epochs", type=int, default=36)
    p.add_argument(
        "--advantage",
        type=float,
        default=300,
        help="weight for errors in the relative merits of sibling actions",
    )
    p.add_argument("--batch", type=int, default=2048)
    p.add_argument("--seed", type=int, default=704)
    p.add_argument("--policy", type=Path, default=MODELS / "sprint.npy")
    p.add_argument("--value", type=Path, default=MODELS / "second.npy")
    p.add_argument("--payout", type=Path, default=MODELS / "payout.npy")
    train(p.parse_args())
