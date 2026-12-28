"""Antithetic evolution strategies with common deals and a frozen opponent pool."""

import argparse
import time
from pathlib import Path

import numpy as np

from .engine import mixed, play
from .models import ACTOR, load
from .weights import SCALE, initial

STYLES = (
    "rally",
    "rally-v2",
    "rally-v3",
    "rally-v4",
    "gambit",
    "pace",
    "tempo",
    "gallop",
    "relay",
)


def simulator(style):
    """Preserve the deployed controls while perturbing only management weights."""
    if style is None:
        return play
    if style not in STYLES:
        raise ValueError("Unknown playing style")
    # Base training can run with an empty model directory. Only installed
    # styles need the resolver and its learned models.
    from .search import Lineup

    players = Lineup([style] * 3)

    def simulate(seeds, bots, workers, params):
        return players.variants(seeds, np.asarray(bots, dtype=int) - 2, params, workers)

    return simulate


def fitness(result, focal):
    n = np.arange(len(result))
    wins = result[n, focal] / 6
    wealth = result[:, 3:6].astype(float) / 6
    gap = wealth[n, focal] - np.maximum(
        wealth[n, (focal + 1) % 3], wealth[n, (focal + 2) % 3]
    )
    return np.where(result[:, 7] == 0, wins + 0.45 * np.tanh(gap / 130000), -1)


def rotate(focal, opponents):
    n = np.arange(len(focal))
    bots = np.zeros((len(n), 3), np.uint8)
    bots[n, (focal + 1) % 3] = opponents[:, 0]
    bots[n, (focal + 2) % 3] = opponents[:, 1]
    return bots


def train(args):
    dst = Path(args.out)
    dst.mkdir(exist_ok=True, parents=True)
    rng = np.random.default_rng(args.seed)
    if min(args.games, args.generations, args.pairs) < 1 or args.pairs > 120:
        raise ValueError("Expected positive games, generations and 1..120 pairs")
    run = simulator(getattr(args, "style", None))
    base = initial() if not args.start else load(args.start, ACTOR)
    z = np.zeros_like(base)
    pool = [base]
    momentum, variance = 0, 0
    start = time.perf_counter()
    for gen in range(1, args.generations + 1):
        frac = gen / args.generations
        sigma = 0.55 * (1 - frac) + 0.12
        rate = 0.085 * (1 - frac) + 0.012
        noise = rng.normal(size=(args.pairs, 10, 32)).astype(np.float32)
        # Couple adjacent stages while retaining race-specific directions.
        common = rng.normal(size=(args.pairs, 1, 32)).astype(np.float32)
        noise = 0.8 * noise + 0.6 * common
        params = base + (z + sigma * np.concatenate([noise, -noise])) * SCALE
        center = base + z * SCALE
        params = np.concatenate([params, [center], pool])
        size = args.pairs * args.games
        seeds = mixed(np.arange(size, dtype=np.uint64) + args.seed * 10**8 + gen * size)
        focal = rng.integers(3, size=size)
        current = 2 + 2 * args.pairs
        opponents = rng.integers(current, len(params) + 2, size=(size, 2))
        opponents[rng.random((size, 2)) < 0.6] = current
        bots = np.tile(rotate(focal, opponents), (2, 1))
        bots[np.arange(size * 2), np.tile(focal, 2)] = np.repeat(
            np.arange(2, current), args.games
        )
        result = run(np.tile(seeds, 2), bots, params=params, workers=args.workers)
        scores = fitness(result, np.tile(focal, 2)).reshape(2, args.pairs, args.games)
        delta = (scores[0] - scores[1]).mean(axis=1)
        grad = (noise * delta[:, None, None]).mean(axis=0) / (delta.std() + 1e-6)
        momentum = 0.9 * momentum + 0.1 * grad
        variance = 0.99 * variance + 0.01 * grad**2
        z += rate * (
            (momentum / (1 - 0.9**gen)) / np.sqrt(variance / (1 - 0.99**gen) + 1e-6)
            - 0.025 * z
        )
        z = np.clip(z, -3, 3)
        if gen % 25 == 0 or gen == args.generations:
            center = base + z * SCALE
            pool = [base] + pool[1:][-10:] + [center]
            np.save(dst / f"gen{gen}.npy", center)
            games = 6000
            seeds = mixed(np.arange(games) + 9_000_000_000 + gen * games)
            result = run(seeds, [2, 3, 3], params=[center, base], workers=args.workers)
            print(
                gen,
                "seconds",
                round(time.perf_counter() - start, 1),
                "vs initial",
                round(result[:, 0].mean() / 6, 4),
                "wealth gap",
                int((result[:, 3] - result[:, 4]).mean() / 6),
                "unresolved",
                np.count_nonzero(result[:, 7]),
                flush=True,
            )

    # The initial policy stays in slot zero, outside the moving average.
    average = np.mean(pool[1:][-8:], axis=0)
    if getattr(args, "average", None):
        target = Path(args.average)
        target.parent.mkdir(exist_ok=True, parents=True)
        np.save(target, average)
    return average


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", default=".build/evolution")
    p.add_argument("--start")
    p.add_argument(
        "--style",
        choices=STYLES,
        help="use these race controls for all candidates and opponents",
    )
    p.add_argument(
        "--average", help="save the mean of the final eight updated checkpoints"
    )
    p.add_argument("--generations", type=int, default=600)
    p.add_argument("--pairs", type=int, default=96)
    p.add_argument("--games", type=int, default=32)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--seed", type=int, default=307)
    train(p.parse_args())
