"""Optimize pre-race choices jointly, then evaluate the selected lines afresh."""

import math

import numpy as np

from .display import label
from .engine import PHASES, C, bind, parallel, ptr, size

_line = np.dtype(
    [("moves", "u2", (4,)), ("alternatives", "u4"), ("optimistic_sum", "f8")],
    align=True,
)
_plan = bind(
    "plan_race_bounds",
    None,
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
    C.c_uint64,
    C.c_uint32,
    C.c_uint32,
    C.c_uint8,
    ptr,
    size,
    ptr,
    ptr,
)


def evaluate(
    game, actions, actor, nets, cfg, model, seed, pilot, samples, depth, workers, stats
):
    """Write independent test moments and return the selected continuation per root."""
    if not isinstance(pilot, (int, np.integer)) or not 1 <= int(pilot) < 2**32:
        raise ValueError("Planning requires a positive 32-bit pilot budget")
    if game.phase not in PHASES[:4]:
        raise ValueError("Plan from management, entry, jockey assignment or betting")
    race = int(game.state[2])
    pilot_net = nets if nets.ndim == 1 else nets[min(8, race - 1)]
    final_net = nets if nets.ndim == 1 else nets[min(8, race + depth - 2)]
    lines = np.empty(len(actions), _line)

    def run(i, j):
        _plan(
            game._data.ctypes.data,
            actor.ctypes.data,
            pilot_net.ctypes.data,
            final_net.ctypes.data,
            cfg.ctypes.data,
            model,
            seed,
            pilot,
            samples,
            depth,
            actions[i:].ctypes.data,
            j - i,
            stats[i:].ctypes.data,
            lines[i:].ctypes.data,
        )

    parallel(run, len(actions), workers)
    return {
        int(a): {
            "alternatives": int(line["alternatives"]),
            **(
                {"pilot_optimistic": min(1.0, float(line["optimistic_sum"]) / pilot)}
                if race == 10
                else {}
            ),
            "followup": {
                phase: int(move)
                for phase, move in zip(PHASES[1:5], line["moves"], strict=True)
                if move != 65535
            },
        }
        for a, line in zip(actions, lines, strict=True)
    }


def _upper(p, draws, error):
    """Fixed-sample one-sided Chernoff bound for independent [0,1] scores."""
    if p == 1:
        return 1.0
    target = -math.log(error) / draws
    if p == 0:
        return -math.expm1(-target)
    lo, hi = p, 1.0
    for _ in range(52):
        mid = (lo + hi) / 2
        if mid == hi or mid == lo:
            break
        divergence = p * math.log(p / mid) + (1 - p) * math.log((1 - p) / (1 - mid))
        if divergence < target:
            lo = mid
        else:
            hi = mid
    return hi


def final_bound(game, rows, pilot, samples, action, error=0.05):
    """Compare a selected line to every legal pre-race combination.

    The unknown *true* optimum is fixed before sampling. Its pilot mean
    cannot exceed the largest optimistic pilot mean. For the lower bound,
    condition on the pilot and protect every re-evaluated line. A new
    decision made after observing the re-evaluations is therefore allowed.
    """
    selected = {row["action"]: row for row in rows}
    if (
        game.state[2] != 10
        or game.phase not in PHASES[:4]
        or len(selected) != len(rows)
        or set(selected) != set(game.legal())
        or action not in selected
        or any("pilot_optimistic" not in r for r in rows)
        or not 1 <= pilot < 2**32
        or not 1 <= samples < 2**32
        or not 0 < error < 1
    ):
        raise ValueError(
            "Use the full final-race planning result with fixed draw counts"
        )
    # Unresolved pilot outcomes count as wins, unresolved fresh outcomes
    # as losses. Round outwards for f32 tie shares and the f64 accumulators.
    pad = 1e-6
    peak = min(1.0, max(r["pilot_optimistic"] for r in rows) + pad)
    complement = min(1.0, 1 - selected[action]["win"] + pad)
    high = _upper(peak, pilot, error / 2)
    low = 1 - _upper(complement, samples, error / (2 * len(rows)))
    count = sum(r["alternatives"] for r in rows)
    return {
        "action": int(action),
        "lines": count,
        "confidence": 1 - error,
        "best_upper": high,
        "selected_lower": low,
        "regret_upper": max(0.0, high - low) if count > 1 else 0.0,
    }


def replay(game, row, opponent):
    """Stop immediately before the focal player's last pre-race decision."""
    g = game.forks([0], 1)[0]
    seat, race = g.state[1:3]
    action = row["action"]
    remaining = dict(row["followup"])
    result = []
    while remaining:
        g.apply(action)
        state = g.state.tolist()
        if state[2] != race or g.phase not in PHASES[:5]:
            raise ValueError("Plan extends beyond the pre-race choices")
        own = state[1] == seat
        if own and g.phase not in remaining:
            raise ValueError("Missing follow-up on the selected line")
        action = remaining.pop(g.phase) if own else g.choose(opponent)
        if own or len(g.legal()) > 1:
            result.append(
                {
                    "seat": state[1],
                    "phase": g.phase,
                    "action": action,
                    "policy": "planned" if own else opponent,
                    "label": label(state, action),
                }
            )
    if action not in g.legal():
        raise ValueError("Invalid final action on the selected line")
    return g, action, result


def explain(game, row, opponent):
    return replay(game, row, opponent)[2]


class FrozenPlans:
    """Audit the same selected line each time a root action is sampled."""

    def __init__(self, game, rows, opponent, *, lineup=None):
        from .search import Lineup

        self._position = game.public()
        self._lines = {}
        self.after = lineup or Lineup(["sprint", opponent, opponent])
        for row in rows:
            action = int(row["action"])
            if action in self._lines:
                raise ValueError("Supply one selected line per root action")
            self._lines[action] = replay(game, row, opponent)

    def positions(self, game, actions):
        if game.public() != self._position:
            raise ValueError("Frozen plans belong to a different position")
        if not set(actions) <= self._lines.keys():
            raise ValueError("No frozen line for a requested action")
        return [self._lines[a][:2] for a in actions]

    def line(self, action):
        return self._lines[action][2]


def confirm(
    game, rows, opponent, samples, *, workers=None, lineup=None, seed=0x6B390007
):
    """Hold the selected lines fixed. Compare final settlements on common draws."""
    from .search import confirm as compare

    return compare(
        game,
        [row["action"] for row in rows],
        samples,
        seed=seed,
        workers=workers,
        lineup=FrozenPlans(game, rows, opponent, lineup=lineup),
    )
