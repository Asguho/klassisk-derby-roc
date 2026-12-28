"""Cross-check every paired sample of a public final race by two engine paths."""

import argparse
import hashlib
import json
from fractions import Fraction
from pathlib import Path

import numpy as np

from derby_ml.benchmark import share_interval_from_counts
from derby_ml.display import label
from derby_ml.engine import ROOT, mixed, state_size
from derby_ml.exact import solve
from derby_ml.position import load
from derby_ml.search import Lineup, rank_batch


def check(n, workers, first=0):
    if n < 2 or not 0 <= first <= 2**64 - n:
        raise ValueError("Supply at least two pairs within the 64-bit stream range")
    root = load(ROOT / "data/decision-live-exact.game")
    before = root.public()
    solution = solve(root, 10000)
    fixed = solve(root, 10000, continuation="sprint")
    assert solution["complete"] and fixed["complete"]
    actions = root.legal()
    assert len(actions) == 2
    streams = (np.arange(n, dtype=np.uint64) + first) * np.uint64(
        11400714819323198485
    ) + 243853
    forks = root.forks(np.tile(mixed(streams), len(actions)), workers)
    # First path scores each public position in Zig. Requesting one draw
    # per row lets us compare individual outcomes, including fractional ties.
    predictions = rank_batch(forks[:n], streams, samples=1, depth=10, workers=workers)
    assert not predictions.unresolved.any()
    np.testing.assert_array_equal(
        predictions.actions.reshape(n, 2), np.tile(actions, (n, 1))
    )
    # Second path advances the two groups of live games independently.
    forks.step(np.repeat(actions, n), workers)
    results = Lineup(["sprint"] * 3).advance(forks, workers=workers)
    assert (results[:, 0] == 9).all()
    assert (results[:, 3] == 0).all()
    scores = results[:, 4 + root.state[1]].reshape(2, n)
    np.testing.assert_array_equal(
        predictions.win, (scores.T.astype(np.float32) / 6).ravel()
    )
    np.testing.assert_array_equal(predictions.best, actions[scores.argmax(0)])
    # Recycling a contiguous view leaves the other half untouched.
    forks[:n].reset(mixed(streams), workers=workers)
    assert (forks[:n].advance(0, workers=workers)[:, 0] == 1).all()
    np.testing.assert_array_equal(forks[n:].advance(0, workers=workers), results[n:])
    assert root.public() == before
    fixed_values = {r["action"]: r["win_exact"] for r in fixed["ranking"]}
    exact = {r["action"]: r["win_exact"] for r in solution["ranking"]}
    return {
        "position": "data/decision-live-exact.game",
        "first": first,
        "pairs": n,
        "simultaneous_forks": len(forks),
        "raw_state_bytes": state_size * len(forks),
        "recycled": n,
        "outcome_mismatches": 0,
        "continuation": "sprint",
        "exact_nodes": solution["nodes"],
        "scores_sha256": hashlib.sha256(scores.astype("<i4").tobytes()).hexdigest(),
        "choices": [
            {
                "label": label(root.state, a),
                "action": int(a),
                "maxn_exact": exact[a],
                "maxn_share": float(Fraction(exact[a])),
                "sprint_exact": fixed_values[a],
                "sprint_share": share_interval_from_counts(np.bincount(y, minlength=7)),
            }
            for a, y in zip(actions, scores)
        ],
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pairs", type=int, default=1_000_000)
    parser.add_argument("--first", type=int, default=0)
    parser.add_argument("--workers", type=int, default=10)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    output = json.dumps(check(args.pairs, args.workers, args.first), indent=2)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(output + "\n")
    print(output)
