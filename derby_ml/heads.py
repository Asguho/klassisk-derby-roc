"""Fine-tune a shared value model independently at each race boundary."""

import argparse
import time
from pathlib import Path

import numpy as np

from .models import load
from .value import fit


def train(args):
    with np.load(args.data, allow_pickle=False) as data:
        x, y = data["x"], data["y"]
    if x.shape != (len(y), 9, 3, 64) or y.shape != (len(x), 3):
        raise ValueError("Expected the per-game data saved by versus")
    base = load(args.base)
    rng = np.random.default_rng(args.seed)
    start = time.perf_counter()
    nets = np.empty((9, 3168), np.float32)
    opts = argparse.Namespace(out=None, epochs=args.epochs, batch=args.batch)
    for i in reversed(range(9)):
        print("race", i + 2, flush=True)
        nets[i] = fit(
            opts, rng, start, x[:, i].copy(), y, stages=1, base=base, rate=0.001
        )
    args.out.parent.mkdir(parents=True, exist_ok=True)
    np.save(args.out, nets)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--data", required=True)
    p.add_argument("--base", default=".build/versus.npy")
    p.add_argument("--out", type=Path, default=Path(".build/heads.npy"))
    p.add_argument("--seed", type=int, default=445)
    p.add_argument("--epochs", type=int, default=18)
    p.add_argument("--batch", type=int, default=1024)
    train(p.parse_args())
