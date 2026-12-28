"""Price every first wager on the 180 standard public openings."""

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

from . import calibrate
from .config import BOOK_RIVALS, SPRINTS
from .engine import C, Game, bind, parallel, ptr, size
from .forecast import checked_book
from .models import ESTIMATORS
from .search import _moments, _records, _settings, actor, choose, rank, stats_dtype


def positions(rival, book=None):
    """Normalize seat numbers to the bettor. Keep registration order."""
    if rival not in BOOK_RIVALS:
        raise ValueError("Unknown opening opponent")
    if book is not None:
        if rival != "sprint":
            raise ValueError("An opening response uses a symmetric matchup")
        book = checked_book(book)
    # BI makes exactly the checklist decisions until the second market.
    opponent = "sprint" if rival == "sprint" else "checklist"
    cases = {}
    for seed in range(5000):
        g = Game(seed)
        state = g.state
        first = int(state[1])
        field = tuple(
            int(np.flatnonzero(state[29:34] == (first + i) % 3)[0]) for i in range(3)
        )
        key = (*field, (-first) % 3)
        if key in cases:
            continue
        while g.phase != "bet" or g.state[1] != 0:
            if book is not None and g.phase == "bet":
                g.apply(int(book[(0, *field, g.state[6])]))
            else:
                g.apply(choose(g, opponent if g.state[1] != 0 else "sprint"))
        if g.state[6] != key[-1] or g.state[7] != 3 or g.state[14] != 1800:
            raise RuntimeError("Unexpected opening")
        cases[key] = g
        if len(cases) == 180:
            return cases
    raise RuntimeError("Missing public openings")


def price_response(game, tickets, samples, seed, *, estimator, policy):
    """Value all our tickets against frozen rival choices in betting order."""
    actions = game.legal()
    tickets = np.asarray(tickets)
    if (
        game.phase != "bet"
        or game.state[2] != 1
        or game.state[7] != 3
        or tickets.shape != (3,)
        or not np.issubdtype(tickets.dtype, np.integer)
        or not np.isin(tickets, actions).all()
        or not isinstance(seed, (int, np.integer))
        or not 0 <= int(seed) < 2**64
    ):
        raise ValueError("Expected three legal opening tickets and an unsigned stream")
    tickets = np.ascontiguousarray(tickets, np.uint16)
    cfg, _, net = _settings(samples, 1, False, False, True, ESTIMATORS[estimator], ())
    params = actor(SPRINTS[policy])
    price = bind(
        "price_opening",
        None,
        ptr,
        ptr,
        ptr,
        ptr,
        ptr,
        C.c_uint64,
        C.c_uint32,
        ptr,
        size,
        ptr,
    )
    stats = np.empty(len(actions), stats_dtype)
    price(
        game._data.ctypes.data,
        params.ctypes.data,
        net.ctypes.data,
        cfg.ctypes.data,
        tickets.ctypes.data,
        seed,
        samples,
        actions.ctypes.data,
        len(actions),
        stats.ctypes.data,
    )
    mean, se = _moments(stats, samples)
    return _records(actions, mean, se, stats["failed"], samples)


def book_values(rival, *, advisor=False):
    """The published policies retain the valuations used to train their book."""
    original = {
        "sprint": ("second",),
        "checklist": ("checklist",),
        "bi": ("backward2", "backward"),
    }
    return calibrate.defaults(rival, candidates=None if advisor else original[rival])


def train(args):
    if (
        not 1 <= args.samples < 2**32
        or not 1 <= args.audit < 2**32
        or not 0 <= args.seed < 2**63
    ):
        raise ValueError("Invalid sample budget or seed")
    book = np.zeros((3, 5, 5, 5, 3), np.uint16)
    report = {
        "seed": args.seed,
        "samples": args.samples,
        "audit": args.audit,
        "openings": 180,
        "models": {},
    }
    incumbent = None
    if args.respond_to:
        if args.out.with_suffix(".npy").resolve() == args.respond_to.resolve():
            raise ValueError("Use a new output file for the opening response")
        incumbent = checked_book(np.load(args.respond_to, allow_pickle=False))
        book[:] = incumbent
        report.update(
            responds_to_sha256=hashlib.sha256(args.respond_to.read_bytes()).hexdigest(),
            policy=args.policy,
            policy_sha256=hashlib.sha256(
                actor(SPRINTS[args.policy]).astype("<f4").tobytes()
            ).hexdigest(),
        )
    elif args.policy != "sprint" or args.estimator:
        raise ValueError("--policy and --estimator apply to --respond-to")
    for k, rival in enumerate(BOOK_RIVALS):
        if incumbent is not None and k != 0:
            continue
        estimator, calibration = book_values(rival, advisor=args.advisor)
        if args.estimator:
            estimator = args.estimator
        opts = {
            "workers": 1,
            "checklist": rival != "sprint",
            "generation": ESTIMATORS[estimator],
            "calibration": calibration["parameters"] if calibration else (),
        }
        games = sorted(positions(rival, incumbent).items())
        entries = np.zeros((len(games), 5))

        def prices(g, key, samples, seed, *, opts=opts, estimator=estimator):
            if incumbent is None:
                return rank(g, samples, seed=seed, **opts)
            return price_response(
                g,
                incumbent[(0, *key[:3])],
                samples,
                seed,
                estimator=estimator,
                policy=args.policy,
            )

        def evaluate(i, j, *, games=games, prices=prices, entries=entries, k=k):
            # Seeds are keyed by public position and disjoint from the
            # deal generator. A second stream checks the selected action.
            for ix in range(i, j):
                key, g = games[ix]
                seed = args.seed + 104729 * ix
                all_plans = prices(g, key, args.samples, seed)
                action = all_plans[0]["action"]
                single = {0, *[(h + 1) * 585 for h in key[:3]]}
                best_single = next(
                    p["action"] for p in all_plans if p["action"] in single
                )
                fresh = {
                    p["action"]: p["win"]
                    for p in prices(g, key, args.audit, seed ^ (1 << 63))
                }
                book[(k, *key)] = action
                colors = {(action >> (3 * h)) & 7 for h in range(4)} - {0}
                entries[ix] = [
                    fresh[action],
                    fresh[best_single],
                    fresh[choose(g, "sprint")],
                    len(colors) > 1,
                    fresh[incumbent[(k, *key)]] if incumbent is not None else 0,
                ]

        parallel(evaluate, len(games), args.workers)
        metrics = {
            "estimator": estimator,
            "value_sha256": calibrate.fingerprint(estimator),
            "calibrated": bool(calibration),
            "split": int(entries[:, 3].sum()),
            "estimated_win": float(entries[:, 0].mean()),
            "single_colour_or_pass": float(entries[:, 1].mean()),
            "sprint": float(entries[:, 2].mean()),
        }
        if incumbent is not None:
            metrics["incumbent"] = float(entries[:, 4].mean())
            metrics["changed"] = int(np.count_nonzero(book[k] != incumbent[k]))
        report["models"][rival] = metrics
        print(rival, json.dumps(metrics), flush=True)
    path = args.out.with_suffix(".npy")
    path.parent.mkdir(parents=True, exist_ok=True)
    np.save(path, checked_book(book))
    report["model_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path, default=Path(".build/opening.npy"))
    p.add_argument("--samples", type=int, default=8192)
    p.add_argument("--audit", type=int, default=2048)
    p.add_argument("--seed", type=int, default=310073)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument(
        "--advisor",
        action="store_true",
        help="price openings with the latest installed advisor for each matchup",
    )
    p.add_argument(
        "--respond-to",
        type=Path,
        metavar="BOOK",
        help="replace only the Sprint slice with a response to this frozen book",
    )
    p.add_argument(
        "--policy",
        choices=SPRINTS,
        default="sprint",
        help="actor for in-race choices after the opening bets",
    )
    p.add_argument(
        "--estimator",
        choices=ESTIMATORS,
        help="frozen market value network for a book response",
    )
    train(p.parse_args())
