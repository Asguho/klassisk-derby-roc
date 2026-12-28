"""Enumerate a public final-race tree with exact permutation counts."""

from fractions import Fraction
from math import factorial

import numpy as np

from .engine import DEFAULT, STATUS, C, bind, ptr, size

POLICIES = {
    "maxn": "each seat maximizes win share, ties use first action",
    "sprint": "sprint for all seats",
    "best-vs-sprint": "optimize the actor's later decisions against two Sprint opponents",
    "best-vs-checklist": "optimize the actor's later decisions against two Checklist opponents",
}
_solve = bind(
    "exact_tree",
    C.c_uint8,
    ptr,
    C.c_uint8,
    ptr,
    C.c_uint64,
    C.POINTER(C.c_uint64),
    ptr,
    ptr,
    size,
)


def _values(row, denominator):
    return tuple(
        Fraction(int.from_bytes(x, "little", signed=True), denominator) for x in row
    )


def _partial(actions, bounds, denominator):
    """Ranges over every possible allocation of still-unexplored win share."""
    rows = [
        (int(action), *_values(interval, denominator))
        for action, interval in zip(actions, bounds, strict=True)
    ]
    rows.sort(key=lambda x: x[1], reverse=True)
    action, guaranteed, _ = rows[0]
    best_other = max((high for _, _, high in rows[1:]), default=0)
    return {
        "provable_best": action if guaranteed >= best_other else None,
        "bounds": [
            {
                "action": a,
                "lower": float(low),
                "upper": float(high),
                "lower_exact": str(low),
                "upper_exact": str(high),
            }
            for a, low, high in rows
        ],
    }


def solve(game, nodes=50000, *, continuation="maxn"):
    """Return exact root utilities or rigorous win-share ranges at cutoff."""
    phase, p, race = map(int, game.state[:3])
    if (
        not isinstance(nodes, (int, np.integer))
        or not 1 <= int(nodes) < 2**64
        or race != 10
        or phase >= 9
    ):
        raise ValueError(
            "Exact search requires a final-race decision and a positive node budget"
        )
    if continuation not in POLICIES:
        raise ValueError("Unknown exact continuation")
    if continuation == "best-vs-checklist" and phase < 3:
        raise ValueError(
            "Checklist response search starts at betting, after jockey selection"
        )
    policy = DEFAULT
    if continuation in ("sprint", "best-vs-sprint"):
        from .search import SPRINT

        policy = SPRINT

    actions = game.legal()
    values = np.empty((len(actions), 6, 32), np.uint8)
    bounds = np.empty((len(actions), 2, 32), np.uint8)
    visited = C.c_uint64()
    status = _solve(
        game._data.ctypes.data,
        tuple(POLICIES).index(continuation),
        policy.ctypes.data,
        int(nodes),
        C.byref(visited),
        values.ctypes.data,
        bounds.ctypes.data,
        len(actions),
    )
    count = visited.value
    # Every physical ordering of the unseen blue and red cards has equal
    # probability. Returned cards are already ordered. Payouts use sixths.
    cards = game.cards
    denominator = 6 * factorial(int(cards[0])) * factorial(int(cards[66]))
    if status:
        if status == 8:
            raise MemoryError("Cannot allocate the endgame stack")
        if status > 6:
            raise ValueError("Invalid exact tree")
        return {
            "complete": False,
            "reason": (*STATUS, "node budget", "depth limit")[status],
            "nodes": count,
            "policy": continuation,
            **_partial(actions, bounds, denominator),
        }

    table = [
        (int(action), _values(row, denominator))
        for action, row in zip(actions, values, strict=True)
    ]
    table.sort(key=lambda pair: pair[1][p], reverse=True)
    return {
        "complete": True,
        "nodes": count,
        "policy": continuation,
        "ranking": [
            {
                "action": a,
                "win": float(row[p]),
                "win_exact": str(row[p]),
                "utility": [str(v) for v in row[:3]],
                "wealth_kr": [str(v) for v in row[3:]],
            }
            for a, row in table
        ],
    }
