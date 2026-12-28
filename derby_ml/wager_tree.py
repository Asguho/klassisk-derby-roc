"""Backward induction over the three public, fully invested opening wagers."""

import argparse
import hashlib
import json
from itertools import permutations
from pathlib import Path

import numpy as np

from .calibrate import fingerprint
from .config import SPRINTS
from .engine import C, bind, parallel, ptr, size
from .forecast import checked_book
from .models import ESTIMATORS, LAYOUT
from .opening import positions
from .search import _settings, actor

FIELDS = tuple(permutations(range(5), 3))
# Ticket digits are runner indices in betting order, lowest chip first.
DIGITS = (np.arange(81)[:, None] // (3 ** np.arange(4))) % 3
MASKS = np.array([(DIGITS == c) @ (1 << np.arange(4)) for c in range(3)])
SHAPE = (len(FIELDS), 1 + 81 + 81**2)


def tickets(field):
    """Translate the 81 complete allocations to engine action codes."""
    if tuple(field) not in FIELDS:
        raise ValueError("Expected three different opening horses")
    return ((np.asarray(field)[DIGITS] + 1) @ (8 ** np.arange(4))).astype(np.uint16)


def prices(game, samples, seed, *, estimator="sprint-relative", policy="sprint-v3"):
    """Return all joint expected win shares, indexed by the three tickets."""
    generation = ESTIMATORS[estimator]
    if not LAYOUT[generation].endswith("self") or policy not in SPRINTS:
        raise ValueError("Use a symmetric value model and a fixed Sprint actor")
    if not isinstance(seed, (int, np.integer)) or not 0 <= int(seed) < 2**64:
        raise ValueError("Expected an unsigned 64-bit opening stream")
    cfg, _, net = _settings(samples, 1, False, False, False, generation, ())
    params = actor(SPRINTS[policy])
    evaluate = bind(
        "opening_payoffs", size, ptr, ptr, ptr, ptr, C.c_uint64, C.c_uint32, ptr
    )
    sums = np.zeros((3, 16, 16, 16, 3))
    groups = evaluate(
        game._data.ctypes.data,
        params.ctypes.data,
        net.ctypes.data,
        cfg.ctypes.data,
        seed,
        samples,
        sums.ctypes.data,
    )
    if not groups:
        raise ValueError("Expected a complete first betting round starting with seat 0")
    # Each joint wager receives one term from each possible winning colour.
    joint = np.zeros((81, 81, 81, 3))
    for k, masks in enumerate(MASKS):
        joint += sums[k][np.ix_(masks, masks, masks)]
    return joint, groups


def solve(joint, rivals=None):
    """Price later seats either by optimal reply or a fixed published ticket."""
    if joint.shape != (81, 81, 81, 3) or not np.isfinite(joint).all():
        raise ValueError("Expected the three-seat payoff table")
    first = np.arange(81)
    third = joint[..., 2].argmax(axis=2)
    if rivals is None:
        after = joint[first[:, None], first, third]
        second = after[..., 1].argmax(axis=1)
        opening = after[first, second, 0].argmax()
    else:
        if len(rivals) != 3 or not all(0 <= i < 81 for i in rivals):
            raise ValueError("Expected three complete opening wagers")
        _, b, c = rivals
        second = joint[:, :, c, 1].argmax(axis=1)
        opening = joint[:, b, c, 0].argmax()
    return np.concatenate([[opening], second, third.ravel()]).astype(np.uint8)


def path(strategies):
    """Play one strategy per seat and return the resulting ticket indices."""
    a = int(strategies[0][0])
    b = int(strategies[1][1 + a])
    return a, b, int(strategies[2][82 + 81 * a + b])


def fixed(field, book):
    """Expand a public, fixed ticket per seat to the same decision tree."""
    index = {int(a): i for i, a in enumerate(tickets(field))}
    try:
        a, b, c = [index[int(move)] for move in book[(0, *field)]]
    except KeyError as exc:
        raise ValueError("The opening study requires all four chips in play") from exc
    tree = np.full(SHAPE[1], c, np.uint8)
    tree[0] = a
    tree[1:82] = b
    return tree


def evaluate(joint, policy, opponent):
    """Each seat deviates in turn, with later seats observing its wager."""
    result = []
    for i in range(3):
        others = [opponent] * 3
        others[i] = policy
        result.append(joint[path(others)][i])
    return np.array(result)


def train(args):
    if (
        not 0 <= args.seed < 2**63
        or not 1
        <= min(args.samples, args.audit)
        <= max(args.samples, args.audit)
        < 2**32
    ):
        raise ValueError("Expected positive 32-bit sample counts and a 63-bit seed")
    if args.out.suffix != ".npy" or args.out.resolve() == args.book.resolve():
        raise ValueError("Use a separate .npy output for the sequential strategy")
    book = checked_book(np.load(args.book, allow_pickle=False))
    roots = positions("sprint")
    learned = np.empty(SHAPE, np.uint8)
    metrics = np.empty((len(FIELDS), 4, 3))
    distinct = np.zeros((len(FIELDS), 2), int)
    opts = {"estimator": args.estimator, "policy": args.policy}

    def run(i, j):
        for k in range(i, j):
            field = FIELDS[k]
            game = roots[(*field, 0)]
            incumbent = fixed(field, book)
            seed = args.seed + 104729 * k
            joint, distinct[k, 0] = prices(game, args.samples, seed, **opts)
            rivals = path([incumbent] * 3) if args.respond else None
            strategy = solve(joint, rivals)
            learned[k] = strategy
            del joint
            audit, distinct[k, 1] = prices(game, args.audit, seed ^ (1 << 63), **opts)
            metrics[k] = [
                evaluate(audit, strategy, incumbent),
                evaluate(audit, incumbent, strategy),
                evaluate(audit, strategy, strategy),
                evaluate(audit, incumbent, incumbent),
            ]
            del audit
            print(k, field, "distinct settlements", *distinct[k], flush=True)

    parallel(run, len(FIELDS), args.workers)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    np.save(args.out, learned)
    report = {
        "seed": args.seed,
        "samples": args.samples,
        "audit": args.audit,
        "fields": len(FIELDS),
        "actions": 81,
        "histories": learned.size,
        "distinct_settlements": distinct.sum(0).tolist(),
        "response": "fixed" if args.respond else "sequential",
        "rival_sha256": hashlib.sha256(args.book.read_bytes()).hexdigest(),
        "estimator": args.estimator,
        "value_sha256": fingerprint(args.estimator),
        "policy": args.policy,
        "policy_sha256": hashlib.sha256(
            actor(SPRINTS[args.policy]).astype("<f4").tobytes()
        ).hexdigest(),
        "strategy_sha256": hashlib.sha256(args.out.read_bytes()).hexdigest(),
        "objective": "Expected next-market win share per betting slot. Each player spends all four chips.",
        "estimates": {
            name: {"by_slot": row.mean(axis=0).tolist(), "mean": float(row.mean())}
            for name, row in zip(
                ("new_vs_fixed", "fixed_vs_new", "new_vs_new", "fixed_vs_fixed"),
                metrics.transpose(1, 0, 2),
                strict=True,
            )
        },
    }
    args.out.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report), flush=True)
    return report


if __name__ == "__main__":
    from .models import MODELS

    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, default=Path(".build/wager-tree.npy"))
    p.add_argument("--book", type=Path, default=MODELS / "opening.npy")
    p.add_argument(
        "--respond", action="store_true", help="assume later seats use the fixed book"
    )
    p.add_argument("--policy", choices=SPRINTS, default="sprint-v3")
    p.add_argument(
        "--estimator",
        choices=[k for k, i in ESTIMATORS.items() if LAYOUT[i].endswith("self")],
        default="sprint-relative",
    )
    p.add_argument("--seed", type=int, default=571120)
    p.add_argument("--samples", type=int, default=4096)
    p.add_argument("--audit", type=int, default=2048)
    p.add_argument("--workers", type=int, default=6)
    train(p.parse_args())
