"""Cross-check grouped payoffs against individual full-chip tickets at every slot."""

import argparse
import json
from pathlib import Path

import numpy as np

from derby_ml import opening, wager_tree
from derby_ml.engine import parallel


def verify(samples, workers, estimator="sprint-relative", policy="sprint-v3"):
    roots = opening.positions("sprint")
    opts = {"estimator": estimator, "policy": policy}
    errors = np.zeros((60, 3))
    unique = np.zeros(60, int)

    def run(i, j):
        for k in range(i, j):
            field = wager_tree.FIELDS[k]
            game = roots[(*field, 0)]
            moves = wager_tree.tickets(field)
            seed = 775187 + k * 48221
            slots = np.random.default_rng(seed).integers(81, size=3)
            values, unique[k] = wager_tree.prices(game, samples, seed, **opts)
            np.testing.assert_allclose(values.sum(axis=3), 1, atol=2e-6)
            for actor in range(3):
                scores = opening.price_response(
                    game, moves[slots], samples, seed, **opts
                )
                expected = {r["action"]: r["win"] for r in scores}
                actual = values[
                    (*slots[:actor], slice(None), *slots[actor + 1 :], actor)
                ]
                errors[k, actor] = np.abs(actual - [expected[m] for m in moves]).max()
                game.apply(int(moves[slots[actor]]))

    parallel(run, len(roots) // 3, workers)
    if errors.max() > 1e-7:
        raise AssertionError(f"Opening payoff disagreement {errors.max()}")
    return {
        "fields": len(unique),
        "samples": samples,
        "distinct_settlements": int(unique.sum()),
        "tickets": errors.size * 81,
        "max_absolute_error": float(errors.max()),
        "max_error_by_slot": errors.max(0).tolist(),
        **opts,
    }


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path)
    p.add_argument("--workers", type=int, default=5)
    p.add_argument("--samples", type=int, default=257)
    p.add_argument("--estimator", default="sprint-relative")
    p.add_argument("--policy", default="sprint-v3")
    args = p.parse_args()
    report = verify(args.samples, args.workers, args.estimator, args.policy)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report))
