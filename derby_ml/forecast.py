"""Learn track win probabilities and expected gross payouts from new races."""

import argparse
import hashlib
import json
import time
from functools import lru_cache
from pathlib import Path

import numpy as np

from .config import BOOK_RIVALS
from .engine import C, bind, mixed, parallel, ptr, size
from .models import ACTOR, MODELS, PLANNER, STAGES, load, load_planner
from .optim import Adam, pack, split

TOKENS = 102
SHAPES = [(TOKENS, 32), (32, 32), (32, 32), (32,), (32,), (32,)]
LENGTH = sum(int(np.prod(shape)) for shape in SHAPES)
if (
    bind("forecast_size", size)() != 4 * LENGTH
    or bind("planner_size", size)() != 4 * PLANNER[0]
):
    raise RuntimeError("Stale forecast interface. Rebuild with scripts/native.")
generate = bind("forecast_set", None, ptr, size, ptr, C.c_uint32, ptr, ptr, ptr)
predict = bind("forecast_race", C.c_bool, ptr, ptr, ptr, ptr)


@lru_cache
def model():
    return load(MODELS / "payout.npy", (LENGTH,))


@lru_cache
def entry_model():
    return load(MODELS / "registration.npy")


@lru_cache
def market_model():
    return load(MODELS / "mentor.npy", STAGES)


@lru_cache
def order_model():
    return load(MODELS / "movement.npy")


@lru_cache
def planner_model():
    return load(MODELS / "planner.npy", PLANNER)


@lru_cache
def reply_model():
    weights = load_planner(MODELS / "replies.npy")
    return np.ascontiguousarray(np.broadcast_to(weights, (9, *PLANNER)))


def checked_book(arr):
    if arr.shape != (3, 5, 5, 5, 3) or arr.dtype != np.uint16 or (arr >= 4096).any():
        raise ValueError("Invalid opening table")
    choices = (arr[..., None] >> np.arange(0, 12, 3)) & 7
    a, b, c = np.indices((5, 5, 5))
    valid = choices == 0
    for runner in (a, b, c):
        valid |= choices == runner[None, ..., None, None] + 1
    if not valid.all():
        raise ValueError("Opening wager names an absent runner")
    return np.ascontiguousarray(arr)


@lru_cache
def opening_model(name="opening"):
    return checked_book(np.load(MODELS / f"{name}.npy", allow_pickle=False))


@lru_cache
def response_book():
    # Keep the three original profiles in place for mixed lineups.
    return np.concatenate([opening_model(), opening_model("response")[:1]])


class RaceModels(C.Structure):
    """Keep the race models behind the borrowed pointers alive for the caller."""

    _fields_ = (
        ("payout", ptr),
        ("entries", ptr),
        ("ordering", ptr),
        ("markets", ptr),
        ("planner", ptr),
        ("opening", ptr),
        ("proxy", ptr),
    )

    @classmethod
    def for_policies(cls, *policies):
        return cls(
            max((p.race_models for p in policies), default=0),
            any(p.mentor for p in policies),
            any(p.uses_movement for p in policies),
            any(p.planner for p in policies),
            {p.opening for p in policies if p.opening},
            any(p.proxy for p in policies),
        )

    def __init__(
        self, level, mentor=False, movement=0, planner=False, opening=(), proxy=False
    ):
        super().__init__()
        if level >= 1:
            self._payout = model()
            self.payout = self._payout.ctypes.data
        if level >= 2:
            self._entries = entry_model()
            self.entries = self._entries.ctypes.data
        if movement:
            self._ordering = order_model()
            self.ordering = self._ordering.ctypes.data
        if mentor:
            self._markets = market_model()
            self.markets = self._markets.ctypes.data
        if planner:
            self._planner = planner_model()
            self.planner = self._planner.ctypes.data
        if opening:
            self._opening = (
                response_book() if "response" in opening else opening_model()
            )
            self.opening = self._opening.ctypes.data
        if proxy:
            self._proxy = reply_model()
            if self._proxy.shape != (9, *PLANNER):
                raise ValueError("Expected one reply model per market")
            self.proxy = self._proxy.ctypes.data

    def append_book(self, name, weights):
        """Append one private profile before binding the lineup's native pointers."""
        if not name or not self.opening:
            raise ValueError("An opening override requires a bot with an opening book")
        index = 0 if name == "response" else BOOK_RIVALS.index(name)
        override = checked_book(np.asarray(weights))[index]
        self._opening = np.concatenate([self._opening, override[None]])
        self.opening = self._opening.ctypes.data
        return len(self._opening)  # One-based in the native configuration.


def estimate(game):
    """Track-only forecast for a registered field, before any cards are drawn."""
    from .display import COLORS, HORSES

    x = np.empty((6, 3), np.uint8)
    y = np.empty((6, 2), np.float32)
    if not predict(
        game._data.ctypes.data, model().ctypes.data, x.ctypes.data, y.ctypes.data
    ):
        raise ValueError("A race forecast requires the betting phase")
    horses = []
    payouts = {}
    for row, (chance, gross) in zip(x, y):
        if row[0] == TOKENS:
            break
        h = int(row[0]) % 20
        color = COLORS[h % 5]
        horses.append(
            {
                "horse": HORSES[h],
                "color": color,
                "first": float(chance),
                "gross": float(gross),
            }
        )
        payouts[color] = payouts.get(color, 0.0) + float(gross)
    return {
        "assumption": "Track only. The stablemate farther ahead moves first and optional falls are declined. First places are conditional on a winner.",
        "runners": horses,
        "expected_gross_per_krone": payouts,
    }


def dataset(games, draws, seed, workers, policy):
    if not 2 <= games < 10**8 or not 1 <= draws <= 1000000 or not 0 <= seed <= 10**7:
        raise ValueError("Invalid game count, draws or seed")
    seeds = mixed(np.arange(games, dtype=np.uint64) + seed * 10**8)
    x = np.full((games * 10, 6, 3), TOKENS, np.uint8)
    y = np.zeros((games * 10, 6, 2), np.float32)
    prior = np.zeros(games * 10, np.uint8)
    params = load(policy, ACTOR)

    def simulate(i, j):
        generate(
            seeds[i:].ctypes.data,
            j - i,
            params.ctypes.data,
            draws,
            x[i * 10 :].ctypes.data,
            y[i * 10 :].ctypes.data,
            prior[i * 10 :].ctypes.data,
        )

    parallel(simulate, games, workers)
    keep = x[:, 0, 0] != TOKENS
    return x[keep], y[keep], prior[keep]


def forward(x, params):
    embeddings, own, field, bias, win, gross = params
    flat = x.reshape(-1, 3)
    real = x[:, :, 0] != TOKENS
    scale = real.sum(1, keepdims=True).astype(embeddings.dtype)
    padded = np.vstack([embeddings, np.zeros((1, 32), embeddings.dtype)])
    h = np.maximum(0, padded[flat[:, 0]] + padded[flat[:, 1]] + padded[flat[:, 2]])
    mean = h.reshape(-1, 6, 32).sum(1) / scale
    z = (h @ own).reshape(-1, 6, 32) + (mean @ field + bias)[:, None, :]
    u = np.maximum(0, z).reshape(-1, 32)
    logits = (u @ win).reshape(-1, 6)
    logits[~real] = -1.0e20
    prob = np.exp(logits - logits.max(axis=1, keepdims=True))
    prob /= prob.sum(1, keepdims=True)
    rate = np.exp((u @ gross).reshape(-1, 6)) * real
    return np.stack((prob, rate), axis=2), (h, mean, scale, u)


def loss(y, prediction):
    # The log-link loss is minimized at the conditional mean of the gross
    # payout, even for these non-Poisson observations. Finish probability is
    # an auxiliary task, conditional on a winner when the race is abandoned.
    p, rate = prediction[:, :, 0], prediction[:, :, 1]
    return (
        (rate - y[:, :, 1] * np.log(rate + 1e-12) - 3 * y[:, :, 0] * np.log(p + 1e-12))
        .sum(1)
        .mean()
    )


def gradients(x, y, params):
    prediction, (h, mean, scale, u) = forward(x, params)
    p, rate = prediction[:, :, 0], prediction[:, :, 1]
    target = y[:, :, 0]
    dw = (3 / len(x)) * (p * target.sum(1, keepdims=True) - target).ravel()
    dr = (rate - y[:, :, 1]).ravel() / len(x)
    dz = (dw[:, None] * params[4] + dr[:, None] * params[5]) * (u > 0)
    context = dz.reshape(-1, 6, 32).sum(1)
    dh = (dz @ params[1].T).reshape(-1, 6, 32)
    dh += ((context @ params[2].T) / scale)[:, None, :]
    dh = dh.reshape(-1, 32) * (h > 0)
    # Each row has three distinct tokens, or three padding sentinels.
    # This is the transpose of the embedding gather used in forward().
    ones = np.zeros((len(dh), TOKENS + 1), dh.dtype)
    ones[np.arange(len(dh))[:, None], x.reshape(-1, 3)] = 1
    return [
        (ones.T @ dh)[:TOKENS],
        h.T @ dz,
        mean.T @ context,
        context.sum(0),
        u.T @ dw,
        u.T @ dr,
    ]


def metrics(x, y, prior, params):
    pred = np.concatenate(
        [forward(x[i : i + 4096], params)[0] for i in range(0, len(x), 4096)]
    )
    colors = x[:, :, 0] % 5

    def returns(v):
        # Column zero means keeping the krone. A winning bet pays the gross
        # marked odds, including the original stake.
        return np.column_stack(
            [np.ones(len(x)), *[(v[:, :, 1] * (colors == k)).sum(1) for k in range(5)]]
        )

    actual, forecast = returns(y), returns(pred)
    idx = np.arange(len(x))
    before = actual[idx, prior]
    after = actual[idx, forecast.argmax(1)]
    delta = after - before
    return {
        "fields": len(x),
        "objective": float(loss(y, pred)),
        "winner_cross_entropy": float(
            -(y[:, :, 0] * np.log(pred[:, :, 0] + 1e-12)).sum(1).mean()
        ),
        "gross_rmse": float(
            np.sqrt(
                ((y[:, :, 1] - pred[:, :, 1]) ** 2).sum() / np.sum(x[:, :, 0] != TOKENS)
            )
        ),
        "sprint_return": float(before.mean()),
        "forecast_return": float(after.mean()),
        "paired_gain": float(delta.mean()),
        "paired_se": float(delta.std(ddof=1) / np.sqrt(len(x))),
        "sample_best_return": float(actual.max(1).mean()),
    }


def fit(args, data):
    x, y, prior = data
    rng = np.random.default_rng(args.seed)
    # Keep every copy of a field in a single split and weight distinct
    # fields equally. Average repeated simulations for common lineups.
    _, first, groups, counts = np.unique(
        np.ascontiguousarray(x).reshape(-1, 18).view("V18").ravel(),
        return_index=True,
        return_inverse=True,
        return_counts=True,
    )
    if len(first) < 40 or min(args.epochs, args.batch) < 1:
        raise ValueError(
            "Need at least 40 distinct fields and positive epochs and batch size"
        )
    total = np.zeros((len(first), 6, 2), np.float64)
    np.add.at(total, groups.ravel(), y)
    x, y, prior = (
        x[first],
        (total / counts[:, None, None]).astype(np.float32),
        prior[first],
    )
    n = len(x) // 20
    order = rng.permutation(len(x))
    test, valid, train = order[:n], order[n : 2 * n], order[2 * n :]
    params = [
        rng.normal(0, 0.2 if i < 3 else 0.1, s).astype("f")
        if i != 3
        else np.zeros(s, "f")
        for i, s in enumerate(SHAPES)
    ]
    optimizer = Adam(params)
    best = np.inf
    weights = None
    start = time.perf_counter()
    report = {
        "games": args.games,
        "races": len(groups),
        "draws_per_race": args.draws,
        "distinct_fields": len(x),
        "training_fields": len(train),
        "seed": args.seed,
        "epochs": args.epochs,
        "batch": args.batch,
        "policy_sha256": hashlib.sha256(Path(args.policy).read_bytes()).hexdigest(),
    }
    print(json.dumps(report), flush=True)
    for epoch in range(args.epochs):
        order = rng.permutation(train)
        lr = 0.005 * (0.1 + 0.9 * np.cos(np.pi * epoch / (2 * args.epochs)) ** 2)
        for i in range(0, len(train), args.batch):
            ix = order[i : i + args.batch]
            optimizer.step(gradients(x[ix], y[ix], params), lr)
        stats = metrics(x[valid], y[valid], prior[valid], params)
        if stats["objective"] < best:
            best = stats["objective"]
            report.update(validation=stats, selected_epoch=epoch + 1)
            weights = pack(params)
        print(
            epoch + 1,
            "seconds",
            round(time.perf_counter() - start, 1),
            json.dumps(stats),
            flush=True,
        )
    if weights is None:
        raise ValueError("No finite validation result")
    report["test"] = metrics(x[test], y[test], prior[test], split(weights, SHAPES))
    path = Path(args.out)
    if path.suffix != ".npy":
        path = Path(f"{path}.npy")
    path.parent.mkdir(parents=True, exist_ok=True)
    np.save(path, weights)
    report["model_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    print("test", json.dumps(report["test"]), flush=True)
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, default=Path(".build/payout.npy"))
    p.add_argument("--games", type=int, default=64000)
    p.add_argument("--draws", type=int, default=192)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--epochs", type=int, default=40)
    p.add_argument("--batch", type=int, default=1024)
    p.add_argument("--seed", type=int, default=703)
    p.add_argument("--policy", type=Path, default=MODELS / "sprint.npy")
    args = p.parse_args()
    fit(args, dataset(args.games, args.draws, args.seed, args.workers, args.policy))
