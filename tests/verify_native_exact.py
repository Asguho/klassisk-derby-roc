"""Check the Zig permutation counter against Python Fraction arithmetic."""

import argparse
import hashlib
import json
import time
from collections import Counter
from fractions import Fraction
from itertools import groupby
from pathlib import Path

import numpy as np

from derby_ml.engine import ROOT, STATUS, C, Games, bind, mixed, ptr
from derby_ml.exact import POLICIES, solve
from derby_ml.position import load
from derby_ml.search import Lineup

_expand = bind("expand", C.c_bool, ptr, C.c_uint16)
_remaining = bind("remaining", C.c_uint8, ptr, ptr)


class Incomplete(Exception):
    """The computation cannot certify the entire action table."""


def branch(g, choice):
    next_game = g.copy()
    if not _expand(next_game._data.ctypes.data, int(choice)):
        raise ValueError("Invalid public branch")
    return next_game


def reference(game, nodes, continuation):
    """Return exact values for every root choice, or a reason for incompleteness."""
    p = int(game.state[1])
    count = 1

    def visit(parent, choice, depth=1):
        nonlocal count
        if count >= nodes:
            raise Incomplete("node budget")
        if depth > 256:
            raise Incomplete("depth limit")
        count += 1
        g = branch(parent, choice)
        s = g.state
        if s[0] == 10:
            raise Incomplete(STATUS[s[4]])
        if s[0] == 9:
            return tuple(Fraction(int(x), 6) for x in (*s[11:14], *s[8:11]))
        if s[0] == 12:
            cards = (C.c_uint8 * 32)()
            n = _remaining(g._data.ctypes.data, cards)
            result = [0] * 6
            start = 0
            for _, group in groupby(cards[:n]):
                copies = len(list(group))
                child = visit(g, start, depth + 1)
                for k, v in enumerate(child):
                    result[k] += v * copies
                start += copies
            return tuple(v / n for v in result)
        # Sprint makes a deterministic choice from the public state and
        # needs no private draws. Chance nodes remain fully enumerated.
        if continuation == "sprint" or (
            continuation.startswith("best-vs-") and s[1] != p
        ):
            return visit(g, g.choose(continuation.removeprefix("best-vs-")), depth + 1)
        actor = s[1]
        return max(
            (visit(g, a, depth + 1) for a in g.legal()),
            key=lambda values: values[actor],
        )

    try:
        table = [(int(a), visit(game, a)) for a in game.legal()]
    except Incomplete as exc:
        return {"complete": False, "reason": str(exc), "nodes": count}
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


def positions(first, games, workers):
    # Keep one late decision per deal. Prefer unusual choices over the
    # numerous order prompts, then take the last occurrence in that game.
    ids = np.arange(games, dtype=np.uint64) + first
    batch = Games(mixed(ids), workers)
    lineup = Lineup(["sprint"] * 3)
    lineup.seek(batch, "entry", 10, workers, rotation=ids % 3)
    priority = {"order": 1, "card": 2, "fall": 3, "sale": 4}
    for i in range(len(batch)):
        g, saved, best = batch[i], None, 1
        while g.state[0] < 9:
            if priority.get(g.phase, 0) >= best and len(g.legal()) > 1:
                saved, best = g.copy(), priority[g.phase]
            g.apply(g.choose("sprint"))
        if saved is not None:
            yield saved


def check_bounds(g, policy, expected):
    """Interrupt the exact tree at several depths and check every interval."""
    truth = {r["action"]: Fraction(r["win_exact"]) for r in expected["ranking"]}
    previous = {a: (0, 1) for a in truth}
    n = expected["nodes"]
    cuts = sorted({1, max(1, n // 5), n // 2, 4 * n // 5, n - 1})
    proofs = 0
    for cap in cuts:
        result = solve(g, cap, continuation=policy)
        assert not result["complete"] and result["nodes"] == cap
        assert result["reason"] == "node budget" and result["policy"] == policy
        assert set(truth) == {row["action"] for row in result["bounds"]}
        for row in result["bounds"]:
            a = row["action"]
            low, high = Fraction(row["lower_exact"]), Fraction(row["upper_exact"])
            assert previous[a][0] <= low <= truth[a] <= high <= previous[a][1]
            previous[a] = (low, high)
        best = result["provable_best"]
        if best is not None:
            assert truth[best] == max(truth.values())
            proofs += 1
    return len(cuts), proofs


def check(first, games, limit, workers):
    calls, completed = Counter(), Counter()
    phases, incomplete = Counter(), Counter()
    digest = hashlib.sha256()
    nodes = alternatives = 0
    interruptions = proofs = 0
    fast = slow = 0.0
    saved = load(ROOT / "data/decision-live-exact.game")

    def compare(g, cap):
        nonlocal fast, slow, nodes, alternatives, interruptions, proofs
        phases[g.phase] += 1
        before = g.public()
        for policy in POLICIES:
            calls[policy] += 1
            start = time.process_time()
            actual = solve(g, cap, continuation=policy)
            fast += time.process_time() - start
            start = time.process_time()
            expected = reference(g, cap, policy)
            slow += time.process_time() - start
            observed = (
                actual if expected["complete"] else {k: actual[k] for k in expected}
            )
            if expected != observed or g.public() != before:
                raise AssertionError((before, policy, expected, actual))
            nodes += actual["nodes"]
            digest.update(json.dumps(actual, sort_keys=True).encode())
            if actual["complete"]:
                completed[policy] += 1
                alternatives += len(actual["ranking"])
                cuts, successes = check_bounds(g, policy, expected)
                interruptions += cuts
                proofs += successes
            else:
                incomplete[actual["reason"]] += 1

    compare(saved, 10000)
    for i, g in enumerate(positions(first, games, workers)):
        compare(g, limit)
        if (i + 1) % 50 == 0:
            print(i + 1, "decisions", nodes, "nodes", flush=True)
    return {
        "games": games,
        "first": first,
        "node_limit": limit,
        "additional_position": "data/decision-live-exact.game",
        "additional_limit": 10000,
        "positions": sum(phases.values()),
        "phases": phases,
        "calls": calls,
        "complete": completed,
        "incomplete": incomplete,
        "nodes": nodes,
        "actions_compared": alternatives,
        "interrupted_trees_checked": interruptions,
        "correct_proofs_before_completion": proofs,
        "mismatches": 0,
        "sha256": digest.hexdigest(),
        "cpu_seconds": {"zig_with_python_interface": fast, "python_fractions": slow},
    }


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--first", type=int, default=14700000000)
    p.add_argument("--games", type=int, default=600)
    p.add_argument("--workers", type=int, default=6)
    p.add_argument("--nodes", type=int, default=2048)
    p.add_argument("--out", type=Path)
    args = p.parse_args()
    result = json.dumps(
        check(args.first, args.games, args.nodes, args.workers), indent=2
    )
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(result + "\n")
    print(result)
