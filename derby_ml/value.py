"""Learn a three-seat probability distribution by differentiating cross entropy.

Only NumPy is required. Each seat uses the same MLP. A shared softmax couples
the three scores, so increasing one win probability decreases the others.
"""

import argparse
import time
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from .config import Mixing
from .engine import C, bind, mixed, parallel, ptr, size
from .optim import Adam, pack, split
from .weights import initial

generate = bind("generate", None, ptr, size, ptr, ptr, ptr, ptr, C.c_uint32)
predict = bind("predict", None, ptr, ptr, ptr, ptr)
value_scores = bind("value_scores", None, ptr, ptr, ptr, C.c_uint8)
SHAPES = [(64, 32), (32,), (32, 32), (32,), (32,)]


def dataset(n, params, rng, start, workers, explore):
    seeds = mixed(np.arange(n, dtype=np.uint64) + start)
    params = np.ascontiguousarray(params, dtype=np.float32)
    if (
        params.ndim != 3
        or params.shape[1:] != (10, 32)
        or not 1 <= len(params) <= 254
        or not np.isfinite(params).all()
    ):
        raise ValueError("Expected 1..254 finite policies of shape (10, 32)")
    if not 0 <= explore <= 1000:
        raise ValueError("Exploration is per thousand")
    policies = rng.integers(2, 2 + len(params), size=(n, 3), dtype=np.uint8)
    policies[rng.random((n, 3)) < 0.55] = len(params) + 1
    policies[rng.random((n, 3)) < 0.04] = 0
    x = np.empty((n, 9, 3, 64), np.float32)
    y = np.empty((n, 3), np.float32)

    def simulate(i, j):
        generate(
            seeds[i:].ctypes.data,
            j - i,
            policies[i:].ctypes.data,
            params.ctypes.data,
            x[i:].ctypes.data,
            y[i:].ctypes.data,
            explore,
        )

    parallel(simulate, n, workers)
    keep = y[:, 0] >= 0
    print("games", n, "unresolved", int((~keep).sum()), flush=True)
    if not keep.all():
        x, y = x[keep], y[keep]
    return x.reshape(-1, 3, 64), np.repeat(y, 9, axis=0)


def rivals(h):
    """Keep 24 local units and replace the last eight by the two rivals' mean.

    The mixing matrix is symmetric, so the same function propagates
    gradients in the opposite direction. No additional weights are needed.
    """
    src = h.reshape(-1, 3, 32)
    result = src.copy()
    for i in range(3):
        result[:, i, 24:] = 0.5 * (src[:, (i + 1) % 3, 24:] + src[:, (i + 2) % 3, 24:])
    return result.reshape(h.shape)


def relative(h, gradient=None):
    """Keep 20 local channels and form 12 signed leads over the best rival.

    An error on a lead also gives the winning rival the opposite gradient.
    Cyclic order resolves exact ties, which normally occur at zero ReLUs.
    """
    x = h.reshape(-1, 3, 32)[:, :, 20:]
    source = gradient if gradient is not None else h
    result = source.copy().reshape(-1, 3, 32)
    for i in range(3):
        a, b = (i + 1) % 3, (i + 2) % 3
        if gradient is None:
            result[:, i, 20:] -= np.maximum(x[:, a], x[:, b])
        else:
            delta = gradient.reshape(-1, 3, 32)[:, i, 20:]
            largest = x[:, a] >= x[:, b]
            result[:, a, 20:] -= delta * largest
            result[:, b, 20:] -= delta * ~largest
    return result.reshape(h.shape)


def _layers(x, params, coupled):
    if coupled and x.shape[1] != 3:
        raise ValueError("Opponent pooling needs three players")
    a, b, c, d, z = params
    flat = x.reshape(-1, 64)
    h = np.maximum(0, flat @ a + b)
    if coupled == Mixing.RELATIVE:
        mixed = relative(h)
    else:
        mixed = rivals(h) if coupled else h
    l = np.maximum(0, mixed @ c + d)
    logits = (l @ z).reshape(x.shape[:2])
    logits[x[:, :, 11] > 0] = -1.0e30
    p = np.exp(logits - logits.max(axis=1, keepdims=True))
    return h, mixed, l, p / p.sum(axis=1, keepdims=True)


def forward(x, params, *, coupled=False):
    return _layers(x, params, coupled)[1:]


def centered(delta, group):
    view = delta.reshape(-1, group, 3)
    return (view - view.mean(axis=1, keepdims=True)).reshape(-1, 3)


def gradients(x, y, params, group=1, advantage=10, *, coupled=False):
    h, mixed, l, p = _layers(x, params, coupled)
    delta = p - y
    if group > 1:
        # Penalize squared errors in within-position advantages.
        # The softmax Jacobian is diag(p) - p p^T.
        d = centered(delta, group)
        delta = delta + (2 * advantage) * p * (d - (p * d).sum(axis=1, keepdims=True))
    err = (delta / len(y)).ravel()
    dl = err[:, None] * params[4] * (l > 0)
    delta_hidden = dl @ params[2].T
    if coupled == Mixing.RELATIVE:
        delta_hidden = relative(h, delta_hidden)
    elif coupled:
        delta_hidden = rivals(delta_hidden)
    dh = delta_hidden * (h > 0)
    return [
        x.reshape(-1, 64).T @ dh,
        dh.sum(axis=0),
        mixed.T @ dl,
        dl.sum(axis=0),
        l.T @ err,
    ]


def unpack(weights):
    return split(weights, SHAPES)


@dataclass(frozen=True)
class Coordinates:
    """Convert a network between the public features and the training basis."""

    mean: np.ndarray
    matrix: np.ndarray

    def __call__(self, weights):
        a, b, *rest = unpack(weights)
        raw = self.matrix @ a
        return pack([raw, b - self.mean @ raw, *rest])

    def initialize(self, weights):
        """Preserve the previous logits when fitting on (x - mean) @ matrix."""
        a, b, *rest = unpack(weights)
        normalized = np.linalg.solve(self.matrix, a)
        return pack([normalized, b + self.mean @ a, *rest])


def condition(rows, validation, method):
    """Fit a training-only affine change of coordinates, preserving elimination.

    The returned fold absorbs the transform into the first linear layer.
    Inference still consumes the original public features in Zig or Python.
    """
    if method not in ("center", "whiten") or not 0 < validation < len(rows):
        raise ValueError("Expected center or whiten and a nonempty training split")
    train = rows[validation:].reshape(-1, 64)
    mean = train.mean(0, dtype=float).astype(np.float32)
    # Column 11 also masks eliminated seats in the final softmax.
    mean[11] = 0
    matrix = np.identity(64, dtype=np.float32)
    if method == "whiten":
        cov = np.cov(train.T)
        cov[11, :] = cov[:, 11] = 0
        values, vectors = np.linalg.eigh(cov)
        # Bound amplification of rare features and constant race indicators.
        scale = (np.maximum(0, values) + 0.16**2) ** -0.5
        matrix = ((vectors * scale) @ vectors.T).astype(np.float32)
        matrix[:, 11] = matrix[11, :] = 0
        matrix[11, 11] = 1

    return (rows - mean) @ matrix, Coordinates(mean, matrix)


def train(args):
    rng = np.random.default_rng(args.seed)
    start = time.perf_counter()
    x, y = dataset(
        args.games,
        [initial()] + [np.load(p) for p in args.policy],
        rng,
        args.seed * 10**8,
        args.workers,
        args.explore,
    )
    fit(args, rng, start, x, y)


def fit(
    args,
    rng,
    start,
    x,
    y,
    group=1,
    *,
    stages=9,
    base=None,
    rate=0.002,
    validation_rows=None,
    advantage=10,
    coupled=False,
):
    if len(y) < 2 * stages * group or min(args.epochs, args.batch) < 1:
        raise ValueError(
            "Expected at least two resolved games and positive epochs and batch size"
        )
    if args.batch % group:
        raise ValueError("Batch size must be divisible by the sibling group size")
    if not np.isfinite(advantage) or advantage < 0:
        raise ValueError("Expected a finite nonnegative advantage weight")
    if not np.isfinite(rate) or rate <= 0:
        raise ValueError("Expected a finite positive learning rate")
    # Split by game to keep all nine correlated positions in one partition.
    per_game = stages * group
    n = (
        validation_rows
        if validation_rows is not None
        else max(1, len(y) // (20 * per_game)) * per_game
    )
    if not 0 < n < len(y) or n % group or len(y) % group:
        raise ValueError("Use a nonempty split without separating sibling actions")
    xv, yv, x, y = x[:n], y[:n], x[n:], y[n:]
    params = (
        unpack(base.copy())
        if base is not None
        else [
            rng.normal(0, np.sqrt(2 / s[0]), s).astype("f")
            if len(s) == 2 or i == 4
            else np.zeros(s, "f")
            for i, s in enumerate(SHAPES)
        ]
    )
    optimizer = Adam(params)
    best = np.inf
    best_params = None
    dst = Path(args.out) if args.out else None
    if dst:
        dst.parent.mkdir(exist_ok=True, parents=True)

    def objective(pred, loss):
        if group == 1:
            return loss
        errors = centered(pred - yv, group)
        return loss + advantage * (errors**2).sum(axis=1).mean()

    if base is not None:
        prob = forward(xv, params, coupled=coupled)[2]
        best = objective(prob, -(yv * np.log(prob + 1e-12)).sum(1).mean())
        best_params = pack(params)
    for epoch in range(args.epochs):
        order = rng.permutation(len(x) // group)
        if group > 1:
            order = (order[:, None] * group + np.arange(group)).ravel()
        lr = rate * (0.1 + 0.9 * np.cos(np.pi * epoch / (2 * args.epochs)) ** 2)
        for offset in range(0, len(order), args.batch):
            ix = order[offset : offset + args.batch]
            grads = gradients(x[ix], y[ix], params, group, advantage, coupled=coupled)
            optimizer.step(grads, lr)
        pred = np.concatenate(
            [
                forward(xv[i : i + 4096], params, coupled=coupled)[2]
                for i in range(0, n, 4096)
            ]
        )
        loss = -(yv * np.log(pred + 1e-12)).sum(1).mean()
        brier = ((pred - yv) ** 2).sum(1).mean()
        metric = objective(pred, loss)
        if metric < best:
            best = metric
            best_params = pack(params)
            if dst:
                np.save(dst, best_params)
        print(
            epoch + 1,
            "seconds",
            round(time.perf_counter() - start, 1),
            "held-out cross entropy",
            round(float(loss), 6),
            "objective",
            round(float(metric), 6),
            "Brier",
            round(float(brier), 6),
            flush=True,
        )

    if best_params is None:
        raise ValueError("No finite validation result")
    if dst:
        np.save(dst, best_params)
    return best_params


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", default=".build/value.npy")
    p.add_argument("--policy", nargs="+", required=True)
    p.add_argument("--games", type=int, default=300000)
    p.add_argument("--epochs", type=int, default=12)
    p.add_argument("--batch", type=int, default=4096)
    p.add_argument(
        "--explore", type=int, default=80, help="random management turns per thousand"
    )
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--seed", type=int, default=401)
    train(p.parse_args())
