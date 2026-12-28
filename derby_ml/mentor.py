"""Fit market priors from sibling actions against the original BI replies."""

import argparse
import hashlib
import json
import time
from dataclasses import asdict
from pathlib import Path

import numpy as np

from . import forecast, value
from .config import Search
from .engine import C, bind, mixed, parallel, ptr, reference, size
from .models import ACTOR, MODELS, STAGES, load

generate = bind(
    "mentor_set", None, ptr, size, ptr, ptr, ptr, ptr, ptr, ptr, C.c_uint32, ptr, ptr
)
collector = Search(
    (0, 48, 16, 64, 16, 16, 32, 32, 24),
    checklist=True,
    forecast=True,
    replies=2,
    generation=3,
    features="field",
)


def dataset(args):
    if (
        not 3 <= args.games < 10**8
        or not 1 <= args.samples < 2**32
        or not 0 <= args.seed <= 10**7
    ):
        raise ValueError("Invalid game count, draws or seed")
    seeds = mixed(np.arange(args.games, dtype=np.uint64) + args.seed * 10**8)
    policy = load(args.policy, ACTOR)
    manager = load(args.manager)
    payout = load(args.payout, (forecast.LENGTH,))
    nets = load(args.value, STAGES)
    ref = reference()
    cfg = collector.pack()
    x = np.zeros((args.games, 9, 8, 3, 64), np.float32)
    y = np.full(x.shape[:-1], -1, np.float32)
    start = time.perf_counter()
    for begin in range(0, args.games, 1000):

        def simulate(i, j, offset=begin):
            i += offset
            j += offset
            generate(
                seeds[i:].ctypes.data,
                j - i,
                policy.ctypes.data,
                nets.ctypes.data,
                manager.ctypes.data,
                ref.ctypes.data,
                cfg.ctypes.data,
                payout.ctypes.data,
                args.samples,
                x[i:].ctypes.data,
                y[i:].ctypes.data,
            )

        n = min(args.games - begin, 1000)
        parallel(simulate, n, args.workers)
        print(
            "games",
            begin + n,
            "seconds",
            round(time.perf_counter() - start, 1),
            flush=True,
        )
    metadata = {
        "collector": asdict(collector),
        "games": args.games,
        "samples": args.samples,
        "seed": args.seed,
        "sha256": {
            k: hashlib.sha256(Path(getattr(args, k)).read_bytes()).hexdigest()
            for k in ("policy", "manager", "payout", "value")
        },
    }
    metadata["sha256"]["bi_bundle"] = Path(ref.filename).stem.split("-")[-1]
    return x, y, metadata


def train(args):
    if (
        args.batch % 8
        or min(args.epochs, args.batch) < 1
        or not 0 <= args.advantage < 1e6
    ):
        raise ValueError(
            "Require positive epochs, batch size divisible by 8 and a valid advantage weight"
        )
    start = time.perf_counter()
    if args.data:
        with np.load(args.data, allow_pickle=False) as data:
            x, y, metadata = data["x"], data["y"], json.loads(data["metadata"].item())
        if x.shape != (len(x), 9, 8, 3, 64) or y.shape != x.shape[:-1]:
            raise ValueError("Use a dataset saved by mentor")
    else:
        x, y, metadata = dataset(args)
        if args.save:
            args.save.parent.mkdir(exist_ok=True, parents=True)
            np.savez(args.save, x=x, y=y, metadata=json.dumps(metadata))
    # Split the games once so surviving siblings never cross a boundary.
    valid = (y >= 0).all(axis=(2, 3))
    n = max(1, len(x) // 20)
    coupled = getattr(args, "coupled", False)
    rng = np.random.default_rng(metadata["seed"])
    opts = argparse.Namespace(out=None, epochs=args.epochs, batch=args.batch)
    nets = np.zeros(STAGES, np.float32)
    report = {
        **metadata,
        "epochs": args.epochs,
        "batch": args.batch,
        "advantage": args.advantage,
        "coupled": coupled,
        "test_games": n,
        "validation_games": n,
        "excluded": int((~valid).sum()),
        "stages": [],
    }
    differences = np.zeros((n, 9))
    for k in range(9):
        val = int(valid[n : 2 * n, k].sum())
        rows = x[:, k][valid[:, k]]
        labels = y[:, k][valid[:, k]]
        m = int(valid[:n, k].sum())
        if not m or not val or val + m == len(rows):
            raise ValueError("Too few resolved games for the three splits")
        print("race", k + 2, "training", len(rows) - val - m, flush=True)
        weights = value.fit(
            opts,
            rng,
            start,
            rows[m:].reshape(-1, 3, 64),
            labels[m:].reshape(-1, 3),
            group=8,
            stages=1,
            validation_rows=val * 8,
            advantage=args.advantage,
            coupled=coupled,
        )
        nets[k] = weights
        pred = value.forward(
            rows[:m].reshape(-1, 3, 64), value.unpack(weights), coupled=coupled
        )[2].reshape(m, 8, 3)
        idx = np.arange(m)
        focal = rows[:m, 0, :, 47].argmax(1)
        pick = pred[idx, :, focal].argmax(1)
        target = labels[idx, :, focal]
        delta = target[idx, pick] - target[:, 0]
        differences[valid[:n, k], k] = delta
        stage = {
            "race": k + 2,
            "training": len(rows) - val - m,
            "validation": val,
            "test": m,
            "different": int((pick != 0).sum()),
            "paired_gain": float(delta.mean()),
            "base": float(target[:, 0].mean()),
            "sample_best": float(target.max(1).mean()),
        }
        report["stages"].append(stage)
        print(json.dumps(stage), flush=True)
    mask = valid[:n]
    gain = differences.sum() / mask.sum()
    report["test"] = {
        "paired_gain": float(gain),
        "clustered_se": float(
            (differences - gain * mask).sum(1).std(ddof=1) * np.sqrt(n) / mask.sum()
        )
        if n > 1
        else None,
    }
    path = args.out
    if path.suffix != ".npy":
        path = Path(f"{path}.npy")
    path.parent.mkdir(parents=True, exist_ok=True)
    np.save(path, nets)
    report["model_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report["test"]), flush=True)
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    source = p.add_mutually_exclusive_group()
    source.add_argument(
        "--save", type=Path, help="save sibling features and targets for reuse"
    )
    source.add_argument("--data", type=Path, help="fit on an existing dataset")
    p.add_argument(
        "--coupled",
        action="store_true",
        help="pool eight hidden units over both rival seats",
    )
    p.add_argument("--games", type=int, default=40000)
    p.add_argument("--samples", type=int, default=48)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--batch", type=int, default=1024)
    p.add_argument("--epochs", type=int, default=36)
    p.add_argument("--advantage", type=float, default=40)
    p.add_argument("--seed", type=int, default=912)
    p.add_argument("--policy", type=Path, default=MODELS / "sprint.npy")
    p.add_argument("--manager", type=Path, default=MODELS / "manager.npy")
    p.add_argument("--payout", type=Path, default=MODELS / "payout.npy")
    p.add_argument("--value", type=Path, default=MODELS / "backward.npy")
    p.add_argument("--out", type=Path, default=Path(".build/mentor.npy"))
    train(p.parse_args())
