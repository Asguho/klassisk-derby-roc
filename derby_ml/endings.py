"""Measure provable losses on late decisions in the last race."""

import argparse
import hashlib
import json
from fractions import Fraction
from pathlib import Path

import numpy as np

from .benchmark import describe
from .engine import PHASES, Games, mixed, parallel
from .exact import solve
from .search import BOTS, Lineup


def losses(tree):
    """Bound regret relative to the best *other* action, clipping below zero."""
    if tree["complete"]:
        values = {r["action"]: (Fraction(r["win_exact"]),) * 2 for r in tree["ranking"]}
    else:
        values = {
            r["action"]: (Fraction(r["lower_exact"]), Fraction(r["upper_exact"]))
            for r in tree["bounds"]
        }

    def leaders(side):
        # Only the top two are needed, even for large trade menus.
        return sorted(((v[side], a) for a, v in values.items()), reverse=True)[:2]

    low, high = leaders(0), leaders(1)

    def alternative(ranking, a):
        return next((score for score, action in ranking if action != a), 0)

    return {
        a: (max(0, alternative(low, a) - hi), max(0, alternative(high, a) - lo))
        for a, (lo, hi) in values.items()
    }


def decision(game, seats, p, start):
    """Sample at most once per deal. Stop before seeing the next card."""
    while (state := game.state)[0] < 9:
        role = (int(state[1]) - p) % 3
        if role == 0 and state[0] >= 5 and state[93] >= start and len(game.legal()) > 1:
            return game
        game.apply(game.choose(seats[role]))
    return None


def audit(game, game_id, policies, nodes, continuation):
    tree = solve(game, nodes, continuation=continuation)
    gaps = losses(tree)
    actions = [int(game.choose(bot)) for bot in policies]
    return {
        "deal": int(game_id),
        "round": int(game.state[93]),
        "phase": game.phase,
        "decisions": len(gaps),
        "complete": tree["complete"],
        "nodes": tree["nodes"],
        "action_matters": any(lo > 0 for lo, _ in gaps.values()),
        "proved": any(hi == 0 for _, hi in gaps.values()),
        "actions": actions,
        "regret": [[float(x) for x in gaps[a]] for a in actions],
    }


def summarize(rows, policies):
    result = {
        "positions": len(rows),
        "nodes": sum(r["nodes"] for r in rows),
        "complete": sum(r["complete"] for r in rows),
        "proved": sum(r["proved"] for r in rows),
        "at_least_one_inferior": sum(r["action_matters"] for r in rows),
    }
    if rows:
        mask = np.array([r["complete"] for r in rows])
        gaps = np.array([r["regret"] for r in rows])
        result["policies"] = {}
        for j, name in enumerate(policies):
            low, high = gaps[:, j].T
            result["policies"][name] = {
                "proved_optimal": int(np.count_nonzero(high == 0)),
                "proved_inferior": int(np.count_nonzero(low > 0)),
                "mean_regret_range": [float(low.mean()), float(high.mean())],
                "mean_regret_solved_only": float(low[mask].mean())
                if mask.any()
                else None,
            }
    return result


def run(seats, policies, first, games, workers, start, nodes, *, progress=False):
    if (
        not 0 <= first <= 2**64 - games
        or games < 3
        or games % 3
        or not 1 <= start <= 10000
        or not 1 <= nodes < 2**64
        or not policies
        or len(set(policies)) != len(policies)
    ):
        raise ValueError(
            "Use full seat rotations, distinct policies and positive budgets"
        )
    rivals = set(seats[1:])
    if rivals <= {"checklist", "bi"}:
        continuation = "best-vs-checklist"
    elif rivals == {"sprint"}:
        continuation = "best-vs-sprint"
    else:
        raise ValueError("Use two Sprint rivals or any combination of BI and Checklist")
    lineup = Lineup(seats)

    def collect(ids):
        batch = Games(mixed(ids), workers)
        found = lineup.seek(batch, "entry", 10, workers, rotation=ids % 3)
        chunk = [None] * len(ids)

        def evaluate(i, j):
            for k in range(i, j):
                if not found[k]:
                    continue
                g = decision(batch[k], seats, int(ids[k] % 3), start)
                if g is not None:
                    chunk[k] = audit(g, ids[k], policies, nodes, continuation)

        parallel(evaluate, len(ids), workers)
        return [r for r in chunk if r is not None]

    rows = []
    for off in range(0, games, 300):
        ids = np.arange(min(games - off, 300), dtype=np.uint64) + (first + off)
        rows.extend(collect(ids))
        if progress:
            print(f"{off + len(ids)}/{games} games, {len(rows)} positions", flush=True)

    names = [*seats, *policies]
    settings, digests = describe(names, [BOTS[s] for s in names])
    return {
        "seats": seats,
        "first": first,
        "games": games,
        "round": start,
        "nodes_per_position": nodes,
        "continuation": continuation,
        "policies": policies,
        "settings": settings,
        "models": digests,
        "sha256": hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest(),
        "overall": summarize(rows, policies),
        "by_phase": {
            name: summarize([r for r in rows if r["phase"] == name], policies)
            for name in PHASES[5:9]
        },
        "largest_proved_losses": {
            name: sorted(
                (r for r in rows if r["regret"][i][0] > 0),
                key=lambda r: r["regret"][i][0],
                reverse=True,
            )[:3]
            for i, name in enumerate(policies)
        },
    }


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument(
        "--seats",
        nargs=3,
        choices=BOTS,
        default=["express-v2", "checklist", "checklist"],
    )
    p.add_argument(
        "--policies", nargs="+", choices=BOTS, default=["sprint", "focus-v2", "wave"]
    )
    p.add_argument("--first", type=int, default=15500000000)
    p.add_argument("--games", type=int, default=600)
    p.add_argument("--round", type=int, default=8, help="first eligible movement round")
    p.add_argument("--nodes", type=int, default=150000)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--progress", action="store_true")
    p.add_argument("--out", type=Path)
    a = p.parse_args()
    report = run(
        a.seats,
        a.policies,
        a.first,
        a.games,
        a.workers,
        a.round,
        a.nodes,
        progress=a.progress,
    )
    output = json.dumps(report, indent=2)
    if a.out:
        a.out.parent.mkdir(parents=True, exist_ok=True)
        a.out.write_text(output + "\n")
    print(output)
