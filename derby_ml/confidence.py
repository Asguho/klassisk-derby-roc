"""Simultaneous upper bounds on the cost of choosing a particular move."""

import math

import numpy as np

from .search import STRIDE, Lineup, audit_draws

SEED = 0x37D29C820FD501B1


def upper_bounds(counts, alternatives, error):
    """Invert nonnegative test martingales for paired differences in [-1,1].

    For the true mean m, the expected factor 1 + f*(m-D) is one. For
    0 < f <= 1/2 it is nonnegative even on a maximal loss. Average
    the products for several fixed f to adapt to different effect sizes.
    Ville's inequality bounds the probability of *ever* crossing 1/alpha
    by alpha. Split error over all ordered pairs, including pairs we
    never inspect, so a leader chosen from the same data is allowed.
    """
    support = np.arange(-6, 7, dtype=float) / 6
    stakes = 0.5 ** np.arange(1, 13)
    threshold = math.log(alternatives * (alternatives - 1) / error) + math.log(
        len(stakes)
    )
    lo = np.full(len(counts), -1.0)
    hi = np.full(len(counts), 1.0)
    # The log product is monotone in m. Keep the upper endpoint so
    # finite search precision cannot round a confidence limit down.
    for _ in range(28):
        mid = (lo + hi) * 0.5
        factor = (mid[:, None, None] - support) * stakes[:, None]
        wealth = np.einsum("nk,nfk->nf", counts, np.log1p(factor))
        crossed = np.logaddexp.reduce(wealth, axis=1) >= threshold
        hi = np.where(crossed, mid, hi)
        lo = np.where(crossed, lo, mid)
    return hi


def margins(draws, leader):
    """Count worst-case differences against the leader in exact sixths."""
    base = np.maximum(0, draws[leader])
    return np.stack(
        [
            np.bincount(np.where(row < 0, 6, row) - base + 6, minlength=13)
            for i, row in enumerate(draws)
            if i != leader
        ]
    )


def _screen(game, screening, budget, tolerance, error, profiles):
    if (
        not isinstance(budget, (int, np.integer))
        or not 0 <= tolerance <= 1
        or not 0 < error < 1
    ):
        raise ValueError(
            "Expected an integer budget, tolerance in [0,1] and error in (0,1)"
        )
    rows = {r["action"]: r for r in screening}
    k = len(rows)
    if not k or k != len(screening) or set(rows) != set(game.legal()):
        raise ValueError("Screening must cover the whole legal menu exactly once")
    if not k * profiles <= budget <= 2**63 - 1:
        raise ValueError(
            f"Use a budget of at least {k * profiles} full games for this position"
        )
    return rows


def _sixths(values):
    if not np.isfinite(values).all() or (values > 1).any():
        raise RuntimeError("Invalid sample from the full-game evaluator")
    # Full settlements split first place between at most three seats.
    samples = np.where(values < 0, -1, np.rint(values * 6)).astype(np.int8)
    return samples


def certify(
    game,
    screening,
    budget,
    *,
    tolerance=0.0,
    error=0.05,
    seed=SEED,
    workers=None,
    checklist=False,
    bi=False,
    lineup=None,
):
    """Bound regret against all legal moves under one full-game continuation.

    Screening determines tie breaks only. Every surviving move receives
    the same new streams, keeping all earlier draws for later comparisons.
    Rounds end when the tolerance is certified or the total budget runs out.
    """
    rows = _screen(game, screening, budget, tolerance, error, 1)
    actions = list(rows)
    k = len(actions)
    draws = np.empty((k, 0), dtype=np.int8)
    history = []
    rejected = []
    n = spent = 0
    unresolved = 0
    while True:
        # Keep the transient float buffer small even at a very wide market.
        m = len(actions)
        take = min(max(64, n), max(1, 262144 // m), (int(budget) - spent) // m)
        values = audit_draws(
            game,
            actions,
            take,
            seed=(int(seed) + n * STRIDE) % (1 << 64),
            workers=workers,
            checklist=checklist,
            bi=bi,
            lineup=lineup,
        )
        samples = _sixths(values)
        draws = np.concatenate((draws, samples), axis=1)
        n += take
        spent += take * m
        unresolved += int((samples < 0).sum())
        low = np.maximum(0, draws).sum(1)
        missing = (draws < 0).sum(1)
        order = np.argsort(-low, kind="stable")
        lead = int(order[0])
        bounds = _against(draws, lead, k, error)
        regret = float(bounds.max())
        remaining = []
        dropped = []
        for i in order:
            action = actions[i]
            row = {
                "action": int(action),
                "win": float(low[i] / (6 * n)),
                "upper": float(low[i] / (6 * n) + missing[i] / n),
                "samples": n,
                "unresolved": int(missing[i]),
                "screening": rows[action],
                "compared_to": int(actions[lead]),
                "difference_upper": float(bounds[i]),
                "eliminated": bool(bounds[i] < 0),
            }
            if row["eliminated"]:
                dropped.append(row)
            else:
                remaining.append(row)
        rejected.extend(reversed(dropped))
        history.append(
            {
                "samples_each": n,
                "actions": m,
                "leader": int(actions[lead]),
                "eliminated": len(dropped),
                "regret_upper": regret,
            }
        )
        if regret <= tolerance or int(budget) - spent < len(remaining):
            break
        # Preserve the original tie-break order. A discarded move has
        # a strictly better witness, so at least one true maximizer survives
        # whenever the joint bounds hold.
        keep = bounds >= 0
        if not keep.all():
            actions = [a for a, retain in zip(actions, keep) if retain]
            draws = draws[keep]
    return {
        "confidence": 1 - error,
        "tolerance": tolerance,
        "within_tolerance": bool(regret <= tolerance),
        "regret_upper": regret,
        "action": remaining[0]["action"],
        "budget": int(budget),
        "spent": spent,
        "unresolved": unresolved,
        "contenders": len(remaining),
        "rounds": history,
        "ranking": [*remaining, *reversed(rejected)],
    }


def _against(draws, anchor, total, error):
    """Simultaneous upper limits on every move's advantage over anchor."""
    result = np.zeros(len(draws))
    if len(draws) > 1:
        result[np.arange(len(draws)) != anchor] = upper_bounds(
            margins(draws, anchor), total, error
        )
    return result


def robust(
    game,
    screening,
    scenarios,
    budget,
    *,
    tolerance=0.0,
    error=0.05,
    seed=SEED,
    workers=None,
):
    """Minimize the largest missed win share across a list of continuations.

    The loss for an action in a scenario is relative to that scenario's
    best action. The minimax gap compares with the best *single* action
    available before the scenario is known. A scenario's best action and
    a minimax action both survive every strict-dominance elimination.
    """
    if len(scenarios) < 2 or len(set(map(tuple, scenarios))) != len(scenarios):
        raise ValueError("Supply at least two distinct continuation lineups")
    profiles = len(scenarios)
    rows = _screen(game, screening, budget, tolerance, error, profiles)
    lineups = [Lineup(s) for s in scenarios]
    if any(255 in players._roles for players in lineups):
        raise ValueError("All scenario seats must be automatic")
    actions = list(rows)
    k = len(rows)
    draws = np.empty((profiles, k, 0), dtype=np.int8)
    history, rejected = [], []
    n = spent = unresolved = 0
    while True:
        m = len(actions)
        take = min(
            max(64, n),
            max(1, 262144 // (m * profiles)),
            (int(budget) - spent) // (m * profiles),
        )
        stream = (int(seed) + n * STRIDE) % (1 << 64)
        batch = np.stack(
            [
                _sixths(
                    audit_draws(
                        game, actions, take, seed=stream, workers=workers, lineup=lineup
                    )
                )
                for lineup in lineups
            ]
        )
        draws = np.concatenate((draws, batch), axis=2)
        n += take
        spent += take * m * profiles
        unresolved += int((batch < 0).sum())
        low = np.maximum(0, draws).sum(2) / (6 * n)
        missing = (draws < 0).sum(2)
        leaders = low.argmax(axis=1)
        losses = low.max(axis=1, keepdims=True) - low
        estimated = losses.max(axis=0)
        order = np.argsort(estimated, kind="stable")
        lead = int(order[0])
        # Each ordered pair in each scenario gets a share of the error
        # budget, so both empirical anchor choices may change every round.
        upper = np.stack([_against(d, lead, k, error / profiles) for d in draws])
        gap_lower = np.zeros(m)
        for t, anchor in enumerate(leaders):
            comparisons = (
                upper[t]
                if anchor == lead
                else _against(draws[t], anchor, k, error / profiles)
            )
            gap_lower = np.maximum(gap_lower, -comparisons)
        regret = float(upper.max())
        dominated = (upper < 0).all(axis=0)
        # When every other possible minimizer has a loss of at least L,
        # the chosen action can miss the minimax optimum by at most U-L.
        others = ~dominated
        others[lead] = False
        gap = max(0.0, regret - float(gap_lower[others].min())) if others.any() else 0.0
        remaining, dropped = [], []
        for j in order:
            a = actions[j]
            row = {
                "action": int(a),
                "estimated_max_regret": float(estimated[j]),
                "regret_lower": float(gap_lower[j]),
                "samples_per_scenario": n,
                "estimates": [
                    {
                        "win": float(low[t, j]),
                        "upper": float(low[t, j] + missing[t, j] / n),
                        "unresolved": int(missing[t, j]),
                        "loss_to_sample_leader": float(losses[t, j]),
                        "difference_upper": float(upper[t, j]),
                    }
                    for t in range(profiles)
                ],
                "screening": rows[a],
                "compared_to": int(actions[lead]),
                "eliminated": bool(dominated[j]),
            }
            (dropped if dominated[j] else remaining).append(row)
        rejected.extend(reversed(dropped))
        history.append(
            {
                "samples_each": n,
                "actions": m,
                "leader": int(actions[lead]),
                "eliminated": len(dropped),
                "regret_upper": regret,
                "minimax_gap_upper": gap,
            }
        )
        if gap <= tolerance or int(budget) - spent < len(remaining) * profiles:
            break
        if dominated.any():
            actions = [
                a for a, drop in zip(actions, dominated, strict=True) if not drop
            ]
            draws = draws[:, ~dominated]
    return {
        "objective": "minimize worst-case regret among single actions",
        "scenarios": scenarios,
        "confidence": 1 - error,
        "tolerance": tolerance,
        "within_tolerance": gap <= tolerance,
        "regret_upper": regret,
        "minimax_gap_upper": gap,
        "action": remaining[0]["action"],
        "budget": int(budget),
        "spent": spent,
        "unresolved": unresolved,
        "contenders": len(remaining),
        "rounds": history,
        "by_scenario": [
            {
                "policies": list(s),
                "sample_leader": int(actions[leaders[t]]),
                "regret_upper": float(upper[t].max()),
            }
            for t, s in enumerate(scenarios)
        ],
        "ranking": [*remaining, *reversed(rejected)],
    }
