"""Learn the win-share difference between two stablemates' move orders."""

import argparse
import hashlib
import json
import time
from pathlib import Path

import numpy as np

from . import forecast, value
from .engine import C, bind, mixed, parallel, ptr, size
from .models import ACTOR, MODELS, checked, load

generate = bind("movement_set", None, ptr, size, ptr, ptr, ptr, C.c_uint32, ptr, ptr)
_predict = bind("order_gap", C.c_float, ptr, ptr, ptr)


def estimate(game, weights=None):
    """Predicted game win share for keeping the order minus swapping it."""
    if game.phase != "order":
        raise ValueError("An ordering forecast needs a move-order decision")
    net = forecast.order_model() if weights is None else checked(weights)
    x = np.empty((2, 64), np.float32)
    gap = _predict(game._data.ctypes.data, net.ctypes.data, x.ctypes.data)
    return gap, x


def dataset(args):
    if not (
        3 <= args.games <= 10**8
        and 0 <= args.seed <= 10**7
        and 1 <= args.samples < 2**32
    ):
        raise ValueError("Invalid training size, seed or rollout count")
    seeds = mixed(np.arange(args.games, dtype=np.uint64) + args.seed * 10**8)
    policy = load(args.policy, ACTOR)
    net = load(args.value)
    payout = load(args.payout, (forecast.LENGTH,))
    x = np.zeros((args.games, 10, 2, 64), np.float32)
    y = np.full(x.shape[:-1], -1, np.float32)
    start = time.perf_counter()
    for begin in range(0, args.games, 5000):

        def run(i, j, offset=begin):
            i += offset
            j += offset
            generate(
                seeds[i:].ctypes.data,
                j - i,
                policy.ctypes.data,
                net.ctypes.data,
                payout.ctypes.data,
                args.samples,
                x[i:].ctypes.data,
                y[i:].ctypes.data,
            )

        n = min(args.games - begin, 5000)
        parallel(run, n, args.workers)
        print(
            "games",
            begin + n,
            "seconds",
            round(time.perf_counter() - start, 1),
            flush=True,
        )
    metadata = {
        "games": args.games,
        "samples": args.samples,
        "seed": args.seed,
        "sha256": {
            k: hashlib.sha256(Path(getattr(args, k)).read_bytes()).hexdigest()
            for k in ("value", "payout", "policy")
        },
    }
    return x, y, metadata


def targets(y):
    # The gap is bounded by [-1, 1]. Encoding it as two probabilities lets
    # us reuse the shared softmax trainer. Their difference recovers the gap.
    return 0.5 * (1 + y - y[:, ::-1])


def train(args):
    start = time.perf_counter()
    if args.data:
        with np.load(args.data, allow_pickle=False) as data:
            x, y, metadata = data["x"], data["y"], json.loads(data["metadata"].item())
        if x.shape != (len(x), 10, 2, 64) or y.shape != x.shape[:-1]:
            raise ValueError("Use a dataset saved by movement")
    else:
        x, y, metadata = dataset(args)
        if args.save:
            args.save.parent.mkdir(exist_ok=True, parents=True)
            np.savez(args.save, x=x, y=y, metadata=json.dumps(metadata))
    # Reserve entire games before discarding races with no ordering decision.
    valid = (y >= 0).all(2)
    n = max(1, len(x) // 20)
    val_rows = int(valid[n : 2 * n].sum())
    test = valid[:n]
    if not test.any() or not val_rows or not valid[2 * n :].any():
        raise ValueError(
            "Need an order decision in each split. Increase the training games."
        )
    rng = np.random.default_rng(metadata["seed"])
    weights = value.fit(
        args,
        rng,
        start,
        x[n:][valid[n:]],
        targets(y[n:][valid[n:]]),
        stages=1,
        validation_rows=val_rows,
    )
    tx, ty = x[:n][test], y[:n][test]
    prob = value.forward(tx, value.unpack(weights))[2]
    first = (tx[:, 1, 0] > tx[:, 0, 0]).astype(int)
    predicted = prob.argmax(1)
    idx = np.arange(len(tx))
    gap = ty[idx, predicted] - ty[idx, first]
    by_game = np.zeros(test.shape)
    by_game[test] = gap - gap.mean()
    path = args.out if args.out.suffix == ".npy" else Path(f"{args.out}.npy")
    stats = {
        **metadata,
        "epochs": args.epochs,
        "batch": args.batch,
        "training": int(valid[2 * n :].sum()),
        "validation": val_rows,
        "model_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "test": {
            "games": n,
            "situations": len(tx),
            "different": int((predicted != first).sum()),
            "paired_gain": float(gap.mean()),
            "clustered_se": float(np.sqrt(n) * by_game.sum(1).std(ddof=1) / len(tx))
            if n > 1
            else None,
            "prior": float(ty[idx, first].mean()),
            "chosen": float(ty[idx, predicted].mean()),
            "sample_best": float(ty.max(1).mean()),
            "gap_rmse": float(
                np.mean(((prob[:, 0] - prob[:, 1]) - (ty[:, 0] - ty[:, 1])) ** 2) ** 0.5
            ),
        },
    }
    path.with_suffix(".json").write_text(json.dumps(stats, indent=2) + "\n")
    print(json.dumps(stats["test"]), flush=True)
    return stats


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    source = p.add_mutually_exclusive_group()
    source.add_argument("--save", type=Path, help="save paired positions for reuse")
    source.add_argument("--data", type=Path, help="reuse a saved dataset")
    p.add_argument("--games", type=int, default=120000)
    p.add_argument("--samples", type=int, default=112)
    p.add_argument("--seed", type=int, default=919)
    p.add_argument("--batch", type=int, default=2048)
    p.add_argument("--epochs", type=int, default=68)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--policy", type=Path, default=MODELS / "sprint.npy")
    p.add_argument("--value", type=Path, default=MODELS / "second.npy")
    p.add_argument("--payout", type=Path, default=MODELS / "payout.npy")
    p.add_argument("--out", type=Path, default=Path(".build/movement.npy"))
    train(p.parse_args())
