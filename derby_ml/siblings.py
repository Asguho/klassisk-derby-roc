"""Fit market values to differences between legal branches of the same deal."""

import argparse
import ctypes as C
import hashlib
import json
import time
from pathlib import Path

import numpy as np

from . import backward, value
from .attribute import interval
from .benchmark import describe
from .config import Mixing
from .engine import bind, mixed, parallel, ptr, size
from .models import ESTIMATORS, LAYOUT, STAGES
from .search import BOTS, Lineup, Search, _Players, actor, network

WIDTH = 4
capture = bind(
    "collect_branches",
    None,
    ptr,
    size,
    ptr,
    C.POINTER(_Players),
    ptr,
    C.c_bool,
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
)
settle = bind(
    "settle_branches",
    None,
    ptr,
    size,
    C.c_uint8,
    ptr,
    C.POINTER(_Players),
    C.c_uint32,
    ptr,
)


def dataset(
    collector, rival, first, games, samples, workers=None, *, progress=False, full=False
):
    """Price four related markets, by a frozen successor or complete games."""
    cfg = Search() if collector == "sprint" else BOTS[collector]
    if not isinstance(cfg, Search) or not 1 <= samples < 2**32 or games < 1:
        raise ValueError("Use a learned collector and positive games and samples")
    if not 0 <= first <= 2**64 - games or rival not in ("bi", "checklist", "self"):
        raise ValueError("Invalid deal range or opponent type")
    symmetric = rival == "self"
    if symmetric and (cfg.replies or cfg.full_checklist):
        raise ValueError("Self-play uses a symmetric collector")
    names = [collector, *([collector] if symmetric else [rival]) * 2]
    players = Lineup(names)
    policy = actor(cfg.actor)
    generation = {"self": 4, "checklist": 6, "bi": 5}[rival]
    if collector == "sprint":
        generation = ESTIMATORS[
            {
                "self": "sprint-relative-center",
                "checklist": "sprint-relative-checklist-center",
                "bi": "sprint-relative-bi-center",
            }[rival]
        ]
    base = network(generation)
    mixing = Mixing.from_features(LAYOUT[generation])
    ids = np.arange(games, dtype=np.uint64) + np.uint64(first)
    seeds = mixed(ids)
    rotations = (ids % 3).astype(np.uint8)
    roles = players._rotations[rotations]
    x = np.empty((games, WIDTH, 9, 3, 64), np.float32)
    y = np.empty(x.shape[:-1], np.float32)
    choices = np.empty((games, 9, WIDTH), np.uint16)
    actual = np.empty((games, 3), np.float32)
    valid = np.empty(games, np.bool_)
    start = time.perf_counter()
    for offset in range(0, games, 1000):
        count = min(games - offset, 1000)
        # Keep raw engine states in memory for just one chunk. Invalid
        # groups may contain unwritten slots and never enter the labeler.
        states = np.empty((count, WIDTH, 9, backward.snapshot_size), np.uint8)

        def simulate(i, j, offset=offset, states=states):
            begin = offset + i
            capture(
                seeds[begin:].ctypes.data,
                j - i,
                roles[begin:].ctypes.data,
                players._players,
                rotations[begin:].ctypes.data,
                symmetric,
                states[i:].ctypes.data,
                x[begin:].ctypes.data,
                choices[begin:].ctypes.data,
                actual[begin:].ctypes.data,
                valid[begin:].ctypes.data,
            )

        parallel(simulate, count, workers)
        indices = np.flatnonzero(valid[offset : offset + count])
        if not len(indices):
            continue
        if len(indices) < count:
            states = states[indices]
        labels = np.empty((9, len(indices), WIDTH, 3), np.float32)
        lineups = roles[offset + indices] if full else None

        def price(i, j, states=states, labels=labels, lineups=lineups):
            for k in range(9):
                if full:
                    settle(
                        states[i:].ctypes.data,
                        j - i,
                        k,
                        lineups[i:].ctypes.data,
                        players._players,
                        samples,
                        labels[k, i:].ctypes.data,
                    )
                    continue
                backward.labels(
                    states[i:].ctypes.data,
                    (j - i) * WIDTH,
                    k,
                    policy.ctypes.data,
                    base[min(8, k + 1)].ctypes.data,
                    samples,
                    mixing,
                    labels[k, i:].ctypes.data,
                )

        parallel(price, len(indices), workers)
        y[offset + indices] = labels.transpose(1, 2, 0, 3)
        valid[offset + indices] &= (labels >= 0).all(axis=(0, 2, 3))
        if progress:
            print(
                "groups",
                offset + count,
                "seconds",
                round(time.perf_counter() - start, 1),
                flush=True,
            )
    settings, digests = describe(names, [BOTS[s] for s in names])
    digests[f"value{generation}"] = hashlib.sha256(
        base.astype("<f4").tobytes()
    ).hexdigest()
    data = {
        "x": x,
        "targets": y,
        "actual": actual,
        "actions": choices,
        "roles": rotations,
    }
    if not valid.all():
        data = {k: v[valid] for k, v in data.items()}
    meta = {
        "collector": collector,
        "rival": rival,
        "first": first,
        "games": games,
        "samples": samples,
        "successor": None if full else generation,
        "excluded": int((~valid).sum()),
        "settings": settings,
        "sha256": digests,
    }
    if full:
        meta["baseline"] = generation
        meta["continuation"] = "settlement"
    return data, meta


def measure(x, target, role, actual, model, coupled=False):
    """Evaluate absolute fit and the value of the chosen sibling for each group."""
    p = value.forward(x, value.unpack(model), coupled=coupled)[2].reshape(-1, WIDTH, 3)
    pred, truth = [a[np.arange(len(role)), :, role] for a in (p, target)]

    def centered(a):
        return a - a.mean(axis=1, keepdims=True)

    chosen = truth[np.arange(len(role)), pred.argmax(axis=1)]
    return {
        **backward.metrics(actual, p[:, 0]),
        "advantage_rmse": float(
            np.sqrt(np.mean((centered(pred) - centered(truth)) ** 2))
        ),
        "estimated_regret": float((truth.max(axis=1) - chosen).mean()),
    }, chosen


def train(args):
    if not 0 <= args.seed < 2**32 or not 0 <= args.advantage <= 1e6:
        raise ValueError("Invalid training seed or advantage")
    start = time.perf_counter()
    if args.data:
        if getattr(args, "full", False):
            raise ValueError("A saved dataset already specifies its continuation")
        with np.load(args.data, allow_pickle=False) as archive:
            data = {
                k: archive[k] for k in ("x", "targets", "actions", "actual", "roles")
            }
            meta = json.loads(archive["metadata"].item())
    else:
        data, meta = dataset(
            args.collector,
            args.rival,
            args.first,
            args.games,
            args.samples,
            args.workers,
            progress=True,
            full=getattr(args, "full", False),
        )
        if args.save:
            args.save.parent.mkdir(exist_ok=True, parents=True)
            np.savez(args.save, **data, metadata=json.dumps(meta))
    x, y = data["x"], data["targets"]
    n = len(x)
    v = max(2, n // 20)
    if (
        n <= 2 * v
        or x.shape != (n, WIDTH, 9, 3, 64)
        or y.shape != x.shape[:-1]
        or x.dtype != np.float32
        or y.dtype != np.float32
        or data["actual"].shape != (n, 3)
        or data["actual"].dtype != np.float32
        or not np.isfinite(data["actual"]).all()
        or not np.allclose(data["actual"].sum(-1), 1)
        or (data["actual"] < 0).any()
        or data["roles"].shape != (n,)
        or data["roles"].dtype != np.uint8
        or (data["roles"] >= 3).any()
        or data["actions"].shape != (n, 9, WIDTH)
        or data["actions"].dtype != np.uint16
        or not np.isfinite(x).all()
        or not np.isfinite(y).all()
        or not np.allclose(y.sum(-1), 1, atol=0.0002)
        or (y < 0).any()
    ):
        raise ValueError("Need at least five complete groups from siblings")
    generation = meta.get("baseline", meta["successor"])
    base = network(generation)
    if (
        hashlib.sha256(base.astype("<f4").tobytes()).hexdigest()
        != meta["sha256"][f"value{generation}"]
    ):
        raise ValueError(
            "The reference network differs from the one used for collection"
        )
    rng = np.random.default_rng(args.seed)
    net = np.empty(STAGES, np.float32)
    opts = argparse.Namespace(out=None, epochs=args.epochs, batch=args.batch)
    report = {
        **meta,
        "groups": n,
        "validation": v,
        "test": v,
        "epochs": args.epochs,
        "seed": args.seed,
        "advantage": args.advantage,
        "coupled": bool(args.coupled),
        "mixing": Mixing(args.coupled).name.lower(),
        "stages": [],
    }
    difference = np.empty((v, 9))
    condition = getattr(args, "condition", None)
    if condition:
        report["conditioning"] = condition
    baseline_mixing = Mixing.from_features(LAYOUT[generation])
    warm = getattr(args, "warm_start", False)
    if warm:
        if baseline_mixing != args.coupled:
            raise ValueError("Use the reference network's mixing mode for a warm start")
        report["warm_start"] = True
    rate = getattr(args, "rate", None)
    if rate is None:
        rate = 0.0004 if warm else 0.002
    if warm or rate != 0.002:
        report["rate"] = rate
    for k in range(9):
        # The first block never enters model or early stopping decisions.
        # Each sibling group and all its stages stay on the same side.
        rows = np.ascontiguousarray(x[:, :, k].reshape(-1, 3, 64))
        truth = y[:, :, k]
        print("race", k + 2, flush=True)
        inputs = rows[v * WIDTH :]
        initial = base[k] if warm else None
        if condition:
            inputs, fold = value.condition(inputs, v * WIDTH, condition)
            if warm:
                initial = fold.initialize(initial)
        weights = value.fit(
            opts,
            rng,
            start,
            inputs,
            truth[v:].reshape(-1, 3),
            WIDTH,
            stages=1,
            validation_rows=v * WIDTH,
            base=initial,
            rate=rate,
            advantage=args.advantage,
            coupled=args.coupled,
        )
        net[k] = fold(weights) if condition else weights
        test = (rows[: v * WIDTH], truth[:v], data["roles"][:v], data["actual"][:v])
        before, old = measure(*test, base[k], baseline_mixing)
        after, new = measure(*test, net[k], args.coupled)
        difference[:, k] = new - old
        actions = data["actions"][:, k]
        distinct = (np.diff(np.sort(actions, axis=1), axis=1) != 0).sum(axis=1) + 1
        report["stages"].append(
            {
                "race": k + 2,
                "actions_per_group": float(distinct.mean()),
                "baseline": before,
                "candidate": after,
                "choice_gain": interval(difference[:, k], 9),
            }
        )
    report["mean_choice_gain"] = interval(difference.mean(1))
    path = args.out.with_suffix(".npy")
    path.parent.mkdir(exist_ok=True, parents=True)
    np.save(path, net)
    report["model_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report["mean_choice_gain"]))
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument(
        "--collector",
        choices=["sprint", *[s for s, c in BOTS.items() if isinstance(c, Search)]],
        default="dash",
    )
    p.add_argument("--rival", choices=["bi", "self", "checklist"], default="bi")
    p.add_argument("--games", type=int, default=42000)
    p.add_argument(
        "--samples", type=int, help="draws per branch (default 96, or 1 for --full)"
    )
    p.add_argument(
        "--full",
        action="store_true",
        help="play each branch to settlement using the actual lineup",
    )
    p.add_argument("--condition", choices=["center", "whiten"])
    p.add_argument(
        "--warm-start",
        action="store_true",
        help="fine-tune the reference model, including epoch zero in selection",
    )
    p.add_argument(
        "--rate",
        type=float,
        help="initial learning rate (0.002 or 0.0004 with --warm-start)",
    )
    p.add_argument("--first", type=int, default=13500000000)
    p.add_argument("--epochs", type=int, default=48)
    p.add_argument("--seed", type=int, default=433)
    p.add_argument("--batch", type=int, default=1024)
    p.add_argument("--advantage", type=float, default=32)
    Mixing.options(p)
    p.add_argument("--workers", type=int, default=8)
    p.add_argument("--data", type=Path)
    p.add_argument("--save", type=Path)
    p.add_argument("--out", type=Path, default=Path(".build/siblings.npy"))
    args = p.parse_args()
    if args.samples is None:
        args.samples = 1 if args.full else 96
    train(args)
