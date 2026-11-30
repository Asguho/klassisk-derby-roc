"""Independently check the role of wealth ties on the finite discovery payoff table."""

import itertools
import json
from fractions import Fraction
from policy_class import (
    OUT,
    TRIPLES,
    ARMS,
    ROOT,
    FIT_N,
    TRAIN_SEED,
    get,
    profile_weights,
    store_json,
)


def main():
    prior = json.loads((OUT / "discovery.json").read_text())
    n = prior["discovery"]["training_deals_per_triple"]
    bank = get(
        "train",
        TRIPLES,
        range(TRAIN_SEED, TRAIN_SEED + n),
        n,
        ROOT / ".build/overnight-policy",
        OUT / ("raw-" + prior["binary_sha256"][:16]),
    )
    if any(r is None for rows in bank.values() for r in rows):
        store_json(
            OUT / "empirical-wealth-ties.json",
            {"status": "unknown frontier prevents exact wealth comparisons"},
        )
        return
    cells = {
        p: [(sum(r[0][i] for r in rows), sum(r[1][i] for r in rows)) for i in range(3)]
        for p, rows in bank.items()
    }
    pure = []
    primary = []
    for p in TRIPLES:
        lex_ok = primary_ok = True
        for s in range(3):
            best = max(cells[p[:s] + (a,) + p[s + 1 :]][s] for a in range(4))
            lex_ok = lex_ok and cells[p][s] == best
            primary_ok = primary_ok and cells[p][s][0] == best[0]
        if primary_ok:
            primary.append([ARMS[a] for a in p])
        if lex_ok:
            pure.append([ARMS[a] for a in p])
    weights = prior["discovery"]["weights"]
    base = profile_weights(weights)
    cases = []
    for s in range(3):
        baseline = tuple(
            sum(w * cells[p][s][k] for p, w in base.items()) for k in range(2)
        )
        for a in range(4):
            alt = profile_weights(weights, s, a)
            value = tuple(
                sum(w * cells[p][s][k] for p, w in alt.items()) for k in range(2)
            )
            du, dw = ((new - old) / (n * 6) for new, old in zip(value, baseline))
            if (du, dw) > (0, 0):
                cases.append(
                    dict(
                        seat=s,
                        alternative=ARMS[a],
                        win_gain=str(du),
                        wealth_gain_kr=str(dw),
                    )
                )
    store_json(
        OUT / "empirical-wealth-ties.json",
        dict(
            status="exact only for the empirical payoff table",
            pure_primary_equilibria=primary,
            pure_lexicographic_equilibria=pure,
            selected_is_lexicographic_equilibrium=not cases,
            selected_profitable_deviations=cases,
        ),
    )
    print(
        "Empirical payoff table:",
        len(primary),
        "pure win equilibria,",
        len(pure),
        "pure lexicographic equilibria; selected primary profile has",
        len(cases),
        "profitable lexicographic deviations.",
    )


if __name__ == "__main__":
    main()
