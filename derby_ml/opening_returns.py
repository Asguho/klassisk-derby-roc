"""Fit the opening tickets to actual game wins against two fixed-book players."""

import argparse
import ctypes as C
import hashlib
import json
from pathlib import Path

import numpy as np

from .benchmark import describe
from .engine import bind, parallel, ptr, size
from .forecast import checked_book, opening_model
from .models import MODELS
from .opening import positions
from .search import BOTS, STRIDE, Lineup, Search, _Players, audit_draws
from .wager_tree import MASKS, tickets

FIXED = {
    name: "response" if p.opening == "response" else "opening"
    for name, p in BOTS.items()
    if isinstance(p, Search)
    and p.opening in ("sprint", "response")
    and not p.uses_search
    and not p.endgame_nodes
}
simulate = bind(
    "opening_outcomes", C.c_bool, ptr, C.c_uint64, size, ptr, C.POINTER(_Players), ptr
)


def collect(game, lineup, samples, seed):
    """One winning colour and sixteen settlement results in sixths per draw."""
    if not 1 <= samples < 2**32 or not 0 <= seed < 2**64:
        raise ValueError("Invalid sample count or random stream")
    result = np.empty((samples, 17), np.uint8)
    if not simulate(
        game._data.ctypes.data,
        seed,
        samples,
        lineup._roles.ctypes.data,
        lineup._players,
        result.ctypes.data,
    ):
        raise ValueError("Expected a standard first wager and a fixed opening book")
    return result


def utilities(field, rows):
    """Reconstruct the outcomes of every complete ticket, with -1 for no result."""
    masks = np.zeros((256, 81), np.uint8)
    masks[list(field)] = MASKS
    # On a refund the result is independent of the wager. A failed
    # pre-settlement draw has 255 in all columns, including the colour.
    units = rows[np.arange(len(rows))[:, None], 1 + masks[rows[:, 0]]]
    return np.where(units == 255, -1.0, units / 6)


def choose(scores, incumbent, penalty):
    """Prefer the old ticket on a tie. Charge for uncertainty in the paired gain."""
    if len(scores) < 2 or not 0 <= penalty < np.inf:
        raise ValueError("Need at least two draws and a finite nonnegative penalty")
    old = scores[:, incumbent, None]
    gains = np.maximum(0, scores) - np.where(old < 0, 1, old)
    gains[:, incumbent] = 0
    adjusted = gains.mean(0) - penalty * gains.std(0, ddof=1) / np.sqrt(len(gains))
    best = int(adjusted.argmax())
    return best if adjusted[best] > 0 else incumbent


def audit(game, lineup, old, new, n, seed):
    """Use independent direct play, without the winner-subset shortcut."""
    if old == new:
        return np.zeros(5)
    before, after = audit_draws(
        game, [old, new], n, seed=seed, workers=1, lineup=lineup
    ).astype(float)
    low = np.maximum(after, 0) - np.where(before < 0, 1, before)
    high = np.where(after < 0, 1, after) - np.maximum(before, 0)
    return np.array(
        [
            low.mean(),
            high.mean(),
            low.var(ddof=1) / n,
            high.var(ddof=1) / n,
            np.count_nonzero((before < 0) | (after < 0)),
        ]
    )


def train(args):
    if not 2 <= args.samples < 2**32 or not 2 <= args.audit < 2**32:
        raise ValueError("Use at least two training and two audit draws per opening")
    if not 0 <= args.seed < 2**64 or not 0 <= args.penalty < np.inf:
        raise ValueError("Invalid seed or risk penalty")
    name = FIXED[args.bot]
    if (
        args.out.suffix != ".npy"
        or args.out.resolve() == (MODELS / f"{name}.npy").resolve()
    ):
        raise ValueError("Use a separate .npy output for the new book")
    incumbent = opening_model(name)
    book = incumbent.copy()
    roots = sorted(positions("sprint", incumbent).items())
    names = [args.bot] * 3
    lineup = Lineup(names)
    settings, digests = describe(names, [BOTS[args.bot]] * 3)
    evaluations = np.zeros((len(roots), 5))
    selections = np.zeros((len(roots), 2), np.uint16)
    failures = np.zeros(len(roots), np.int64)

    def run(i, j):
        for k in range(i, j):
            key, game = roots[k]
            old = int(incumbent[(0, *key)])
            moves = tickets(key[:3])
            if old not in moves or game.choose(args.bot) != old:
                raise ValueError(
                    "Reference must play a complete ticket at each opening"
                )
            # Each field and slot gets two disjoint ranges of 2**32 streams.
            seed = (args.seed + STRIDE * (k << 33)) % (1 << 64)
            rows = collect(game, lineup, args.samples, seed)
            scores = utilities(key[:3], rows)
            failures[k] = (scores < 0).sum()
            ix = choose(scores, int(np.flatnonzero(moves == old)[0]), args.penalty)
            new = int(moves[ix])
            book[(0, *key)] = new
            selections[k] = old, new
            evaluations[k] = audit(
                game,
                lineup,
                old,
                new,
                args.audit,
                (seed + STRIDE * (1 << 32)) % (1 << 64),
            )
            if args.progress:
                print(k, key, old, new, flush=True)

    parallel(run, len(roots), args.workers)
    # There are 60 equi-probable ordered fields and three betting slots.
    # Stratifying by these known probabilities removes between-field noise.
    n = len(roots)
    low, high, var_lo, var_hi, failed = evaluations.sum(0)
    changed = selections[:, 0] != selections[:, 1]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    np.save(args.out, checked_book(book))
    report = {
        "bot": args.bot,
        "seed": args.seed,
        "penalty": args.penalty,
        "samples": args.samples,
        "audit": args.audit,
        "openings": n,
        "training_unresolved_tickets": int(failures.sum()),
        "changed": int(changed.sum()),
        "audit_pairs": int(changed.sum()) * args.audit,
        "unresolved_pairs": int(failed),
        "gain_range": [low / n, high / n],
        "ci95": [
            (low - 1.96 * np.sqrt(var_lo)) / n,
            (high + 1.96 * np.sqrt(var_hi)) / n,
        ],
        "settings": settings,
        "sha256": digests,
        "book_sha256": hashlib.sha256(args.out.read_bytes()).hexdigest(),
    }
    args.out.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--bot", choices=FIXED, default="rally-v4")
    p.add_argument(
        "--samples", type=int, default=4096, help="training draws per field and slot"
    )
    p.add_argument(
        "--audit", type=int, default=8192, help="independent games per changed ticket"
    )
    p.add_argument("--seed", type=int, default=741011)
    p.add_argument(
        "--penalty",
        type=float,
        default=1,
        help="standard errors to subtract from training gains",
    )
    p.add_argument("--workers", type=int, default=6)
    p.add_argument("--progress", action="store_true")
    p.add_argument("--out", type=Path, default=Path(".build/settled-opening.npy"))
    print(json.dumps(train(p.parse_args()), indent=2))
