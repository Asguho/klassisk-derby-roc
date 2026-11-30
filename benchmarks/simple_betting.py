"""Fit short betting menus on disjoint unordered horse pairs, score on exact Roc kernels."""

import argparse
import json
import subprocess
import sys
from collections import Counter
from fractions import Fraction
from hashlib import sha256
from itertools import product
from math import gcd
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from duel_betting import ROOT, D, extract

CHIPS = (100, 200, 500, 1000)
ACTIONS = list(product((-1, 0, 1), repeat=4))
STAKE = [
    tuple(sum(v for v, d in zip(CHIPS, a) if d == c) for c in (0, 1)) for a in ACTIONS
]
SHAPES = [tuple(sorted(p, reverse=True)) for p in STAKE]
ALL_SHAPES = sorted(set(SHAPES) - {(0, 0)})
PASS = (-1,) * 4
SCHEMES = [
    ("pass", PASS, PASS),
    ("follow leader", (0,) * 4, PASS),
    ("opposed", (0,) * 4, (1,) * 4),
    ("same color", (1,) * 4, (1,) * 4),
    ("partial", (-1, 1, -1, 0), (1, -1, 0, -1)),
    ("split", (0, 1, 1, 0), (-1, -1, -1, 1)),
]
TRAIN_GAPS = (
    -24000,
    -10000,
    -5000,
    -2000,
    -700,
    -150,
    0,
    150,
    700,
    2000,
    5000,
    10000,
    24000,
)
TEST_GAPS = (
    -28000,
    -12500,
    -4500,
    -1800,
    -800,
    -100,
    0,
    100,
    800,
    1800,
    4500,
    12500,
    28000,
)
EXPOSURES = [(0, 0, 0), (10000, 3000, 2000)]
DEN = 6 * D // 120
RANGE = np.arange(len(ACTIONS))
FULL = {(0, 0), (1800, 0)}
FIVE = FULL | {(1000, 800)}


def grouped():
    groups = {}
    for path in sorted((ROOT / "benchmarks/duels").glob("*-joint600000.json")):
        k = json.loads(path.read_text())
        order = k["order"]
        assert int(k["unresolved"]) == 0
        cells = extract(k)
        if order != sorted(order):
            cells = {
                (
                    1 - w if w >= 0 else -1,
                    q,
                    1 - r if r >= 0 else -1,
                    (h % 2) * 2 + h // 2,
                ): n
                for (w, q, r, h), n in cells.items()
            }
        groups.setdefault(tuple(sorted(order)), []).append((order, cells))
    assert len(groups) == 10 and all(len(g) == 2 for g in groups.values())
    return groups


def situations(gaps, stress=False):
    schemes = (
        SCHEMES
        if not stress
        else [
            ("opposed medium", (-1, 0, -1, 0), (1, -1, 1, -1)),
            ("uneven split", (1, 1, 0, 0), (1, 0, 1, 0)),
        ]
    )
    exposures = EXPOSURES if not stress else [(0, 0, 0), (25000, 10000, 10000)]
    return [
        (
            name,
            gap,
            behind,
            bonus,
            (*a, *b, 100000, 100000 - behind, 100000 + gap, *bonus, 1800),
        )
        for name, a, b in schemes
        for gap in gaps
        for behind in (0, 3000)
        for bonus in exposures
    ]


def pool(packets):
    cells = Counter()
    for _, c in packets:
        cells.update(c)
    common = gcd(*cells.values())
    # Totals after reduction fit DuelBetting's exact 20! cap.
    return {k: v // common for k, v in cells.items()}


def score(binary, packets, situations_, work, public=False):
    cells = pool(packets)
    names = packets[0][0]
    mass = sum(cells.values())
    lines = [*names, "0", "0 0", "1800 1800 1800", "100000 100000 100000", "0 0 0"]
    lines.extend(f"{n} {w} {q} {r} {h}" for (w, q, r, h), n in sorted(cells.items()))
    lines += (
        ["---"]
        + (["public"] if public else [])
        + [" ".join(map(str, s[-1])) for s in situations_]
    )
    case = Path(work) / "scenario.bets"
    case.write_text("\n".join(lines) + "\n")
    text = subprocess.check_output([binary, case], text=True)
    U, E = [], []
    for s, line in zip(situations_, text.splitlines(), strict=True):
        vals = [tuple(map(int, cell.split(":"))) for cell in line.split()]
        assert len(vals) == 81 and all(0 <= u <= mass * 6 for u, _ in vals)
        us, es = zip(*vals)
        U.append(us)
        rank = {v: i for i, v in enumerate(sorted(set(es)))}
        E.append([rank[v] for v in es])
    u = np.array(U, dtype=np.int64)
    # Utility dominates any monetary EV rank, then earliest legal index.
    order = np.lexsort((np.broadcast_to(-RANGE, u.shape), np.asarray(E), u), axis=1)
    rank = np.empty(order.shape, dtype=np.int16)
    np.put_along_axis(rank, order, np.broadcast_to(RANGE, u.shape), axis=1)
    if len(packets) == 1:
        factor = D // mass
        assert D % mass == 0 and factor % 120 == 0
        u *= factor // 120
    return u, rank, np.asarray(E, dtype=np.int16)


def choose(rank, shapes):
    ids = np.array([i for i, p in enumerate(SHAPES) if p in shapes])
    return ids[rank[:, ids].argmax(axis=1)]


def values(u, ids):
    return u[np.arange(len(u)), ids]


def total(xs):
    return sum(map(int, xs))


def summary(u, choice, weights=None):
    best = u.max(axis=1)
    zero = u[:, 0]
    picked = values(u, choice)
    if weights is not None:
        best, zero, picked = [np.repeat(v, weights) for v in (best, zero, picked)]
    n = len(best)
    gain = best - zero
    regret = best - picked
    positive = gain > 0
    capture = Fraction(total(picked - zero), total(gain)) if positive.any() else None
    return dict(
        n=n,
        positive=int(positive.sum()),
        no_gain=int((~positive).sum()),
        exact_win_actions=int((regret == 0).sum()),
        lost_vs_pass=int((picked < zero).sum()),
        no_gain_lost=int(((picked < zero) & (~positive)).sum()),
        within_90_positive=int(
            ((picked - zero).astype(object) * 10 >= gain.astype(object) * 9)[
                positive
            ].sum()
        ),
        pass_mean_p=total(zero) / (DEN * n),
        optimal_mean_p=total(best) / (DEN * n),
        pass_gain_capture=float(capture) if capture is not None else None,
        gain_capture_fraction=str(capture) if capture is not None else None,
        mean_regret_pp=100 * total(regret) / (DEN * n),
        worst_regret_pp=100 * int(regret.max()) / DEN,
    )


def candidate_key(truth, predicted, shapes):
    return total(values(truth, choose(predicted, shapes)))


def greedy(truth, predicted):
    chosen = {(0, 0)}
    steps = []
    for _ in range(10):
        # Tie between equally useful shapes goes to fewer distinct nonzero stakes,
        # then larger first stake. The test groups never enter this function.
        options = [s for s in ALL_SHAPES if s not in chosen]
        add = max(
            options,
            key=lambda s: (
                candidate_key(truth, predicted, chosen | {s}),
                -len(set(s) - {0}),
                s,
            ),
        )
        chosen.add(add)
        metrics = summary(truth, choose(predicted, chosen))
        steps.append(
            dict(added=add, n_actions=sum(k in chosen for k in SHAPES), **metrics)
        )
        if metrics["pass_gain_capture"] >= 0.90:
            break
    return chosen, steps


def extra_situations():
    # Prospective stress set for the copy extension. Prior stress profiles were
    # read before this set was designed; its public stakes and wealths are new.
    from random import Random

    rng = Random(734143)
    seen = set()
    items = []
    while len(items) < 300:
        a, b = rng.choice(ACTIONS), rng.choice(ACTIONS)
        gap = rng.randint(-150, 150) * 100 + rng.choice((-1, 0, 1))
        behind = rng.choice((0, 1, 500, 1000, 2000, 5000))
        prizes = rng.choice(
            ((0, 0, 0), (5000, 2000, 0), (15000, 5000, 2000), (25000, 10000, 10000))
        )
        vals = (*a, *b, 100000, 100000 - behind, 100000 + gap, *prizes, 1800)
        if vals not in seen:
            items.append(("random public markers", gap, behind, prizes, vals))
            seen.add(vals)
    return items


def copy_choice(ranks, shapes, rows):
    options = [i for i, p in enumerate(SHAPES) if p in shapes]
    out = []
    for i, r in enumerate(ranks):
        src = rows[i % len(rows)][-1]
        enabled = sorted(
            set(options)
            | {ACTIONS.index(tuple(src[:4])), ACTIONS.index(tuple(src[4:8]))}
        )
        out.append(max(enabled, key=lambda j: r[j]))
    return np.array(out)


def neutral_grid():
    # A six-way utility can change only where final wealth equals the
    # richest opponent. Include each tie itself and a representative for
    # each intervening open interval, with its count of integer deficits.
    limit = 35000
    critical = {-limit, 0, limit}
    for x, y in STAKE:
        for g in (0, 2, 3, 4, 5, 10, 20):
            for val in (x * g - x - y, y * g - x - y):
                if -limit <= val <= limit:
                    critical.add(val)
    lo = -limit
    windows = []
    for hi in sorted(critical):
        if lo < hi:
            windows.append((lo, hi - 1))
        windows.append((hi, hi))
        lo = hi + 1
    rows = []
    counts = []
    heads = []
    for runner_gap in (0, 3000):
        for low, high in windows:
            rows.append(
                (
                    "pass",
                    -low,
                    runner_gap,
                    (0, 0, 0),
                    (
                        *PASS,
                        *PASS,
                        100000,
                        100000 - runner_gap,
                        100000 - low,
                        0,
                        0,
                        0,
                        1800,
                    ),
                )
            )
            counts.append(high - low + 1)
            heads.append(low)
    return rows, np.asarray(counts), np.asarray(heads)


def staircase(predicted, counts, deficits, max_steps=4):
    # Optimize contiguous deficit ranges on train data using exact integers.
    n = len(deficits) // 2
    which = np.flatnonzero(deficits[:n] >= 0)
    lows = deficits[which]
    highs = lows + counts[which] - 1
    points = (
        predicted[which].astype(object) + predicted[n + which].astype(object)
    ) * counts[which, None]
    sums = np.vstack([np.zeros((1, len(ACTIONS)), dtype=object), points.cumsum(axis=0)])
    intervals = {}
    for hi in range(1, len(which) + 1):
        utilities = sums[hi] - sums[:hi]
        options = utilities.argmax(axis=1)
        intervals[hi] = [
            (int(utilities[lo, k]), int(k)) for lo, k in enumerate(options)
        ]
    previous = {0: (0, [])}
    fits = []
    for _ in range(max_steps):
        current = {}
        for hi in range(1, len(which) + 1):
            candidates = [
                (
                    v + intervals[hi][lo][0],
                    segments + [(int(highs[hi - 1]), intervals[hi][lo][1])],
                )
                for lo, (v, segments) in previous.items()
                if lo < hi
            ]
            if candidates:
                current[hi] = max(candidates, key=lambda x: x[0])
        _, selected = current[len(which)]
        rule = np.zeros(len(deficits), dtype=int)
        for maximum, aid in reversed(selected):
            rule[(deficits >= 0) & (deficits <= maximum)] = aid
        fits.append((selected, rule))
        previous = current
    return fits


def neutral_study(binary, work, packets, test, groups):
    rows, counts, deficits = neutral_grid()
    u, _, _ = score(binary, packets, rows, work)
    fits = staircase(u, counts, deficits)
    best_key = None
    for split in [(1000, 800), (800, 1000)]:
        sid = STAKE.index(split)
        for allin in [(1800, 0), (0, 1800)]:
            aid = STAKE.index(allin)
            # This family passes on a lead. Fit the one boundary and two
            # orientations to the training pairs. Test cases are absent.
            for cut in sorted({g for g in deficits + counts - 1 if g >= 0}):
                ids = np.where(deficits < 0, 0, np.where(deficits <= cut, sid, aid))
                merit = sum(int(a) * int(b) for a, b in zip(values(u, ids), counts))
                key = (merit, -int(cut), -sid, -aid)
                if best_key is None or key > best_key:
                    best_key = key
                    winner = (cut, sid, aid)
    cut, sid, aid = winner
    decision = np.where(deficits < 0, 0, np.where(deficits <= cut, sid, aid))
    us = []
    detail = {}
    worst = []
    for k in test:
        for p in groups[k]:
            u, _, _ = score(binary, [p], rows, work)
            us.append(u)
            regret = u.max(axis=1) - values(u, decision)
            j = int(regret.argmax())
            detail[" / ".join(p[0])] = summary(u, decision, counts)
            worst.append(
                dict(
                    ordered=p[0],
                    gap=rows[j][1],
                    runner_gap=rows[j][2],
                    chosen=STAKE[decision[j]],
                    optimal=STAKE[int(u[j].argmax())],
                    regret_pp=100 * int(regret[j]) / DEN,
                )
            )
    observed = np.vstack(us)
    freq = np.tile(counts, len(us))
    d = np.tile(deficits, len(us))
    f = STAKE.index((1800, 0))
    g = STAKE.index((0, 1800))
    choice = np.where(observed[:, f] >= observed[:, g], f, g)
    # Only which of two actual tail probabilities is larger is supplied here.
    # All other parameters and thresholds were fitted from the training pairs.
    with_chart = np.tile(decision, len(us))
    with_chart[d > cut] = choice[d > cut]
    assert np.all(
        observed[d > 14200].max(axis=1) == values(observed, choice)[d > 14200]
    )
    assert max(20 * min(x, y) - x - y for x, y in STAKE) == 14200
    chart_metrics = summary(observed, with_chart, freq)
    charts2 = []
    for table, rule in fits:
        ids = np.tile(rule, len(us))
        if len(table) > 1 and STAKE[table[-1][1]] in [(1800, 0), (0, 1800)]:
            change = d > table[-2][0]
            ids[change] = choice[change]
            charts2.append(dict(steps=len(table), results=summary(observed, ids, freq)))
    schedules = [
        dict(
            steps=[(maximum, STAKE[i]) for maximum, i in table],
            results=summary(observed, np.tile(rule, len(us)), freq),
        )
        for table, rule in fits
    ]
    return dict(
        one_cut_with_odds_card=chart_metrics,
        staircases_with_odds_card=charts2,
        staircase=schedules,
        deficit_cut=int(cut),
        close=STAKE[sid],
        far=STAKE[aid],
        gaps=[-35000, 35000],
        strata_per_tie_pattern=len(rows) // 2,
        results=summary(
            np.vstack(us), np.tile(decision, len(us)), np.tile(counts, len(us))
        ),
        by_lineup=detail,
        worst=max(worst, key=lambda v: v["regret_pp"]),
    )


def run(binary, work):
    groups = grouped()
    keys = sorted(
        groups,
        key=lambda p: sha256(
            ("klassisk-duel-study-v1/" + "/".join(p)).encode()
        ).hexdigest(),
    )
    train, test = keys[:6], keys[6:]
    scenarios = situations(TRAIN_GAPS)
    train_u = []
    train_r = []
    packets = [p for k in train for p in groups[k]]
    for key in train:
        other = [p for k in train if k != key for p in groups[k]]
        _, rank, _ = score(binary, other, scenarios, work)
        for packet in groups[key]:
            u, _, _ = score(binary, [packet], scenarios, work)
            train_u.append(u)
            train_r.append(rank)
    u, r = np.vstack(train_u), np.vstack(train_r)
    chosen, steps = greedy(u, r)
    out = dict(
        train=train, holdout=test, selected=sorted(chosen), selection=steps, heldout={}
    )
    for regime, scenarios in [
        ("main", situations(TEST_GAPS)),
        ("stress", situations(TEST_GAPS, True)),
        ("new_random", extra_situations()),
    ]:
        _, blind, _ = score(binary, packets, scenarios, work)
        ulist = []
        pr = []
        br = []
        ev = []
        lineups = []
        for key in test:
            for packet in groups[key]:
                vals, rank, money = score(binary, [packet], scenarios, work)
                ulist.append(vals)
                pr.append(rank)
                br.append(blind)
                ev.append(money)
                lineups.extend([packet[0]] * len(vals))
        u, truth, blind, money = map(np.vstack, [ulist, pr, br, ev])
        x = np.tile(np.arange(len(scenarios)), len(ulist))
        allfirst = STAKE.index((1800, 0))
        policies = {
            "pass": np.zeros(len(u), dtype=int),
            "ahead_pass_else_back_first": np.array(
                [0 if scenarios[i][1] > 0 else allfirst for i in x]
            ),
            "max_expected_wealth": money.argmax(axis=1),
            "three_known": choose(truth, FULL),
            "five_known": choose(truth, FIVE),
            "selected_known": choose(truth, chosen),
            "selected_blind": choose(blind, chosen),
            "selected_plus_copy_blind": copy_choice(blind, chosen, scenarios),
            "selected_plus_copy_known": copy_choice(truth, chosen, scenarios),
            "all81_blind": blind.argmax(axis=1),
            "three_blind": choose(blind, FULL),
            "five_blind": choose(blind, FIVE),
        }
        main = policies["selected_blind"]
        optimum = truth.argmax(axis=1)
        section = dict(
            metrics={name: summary(u, ids) for name, ids in policies.items()},
            selected_lex_opt=int((main == optimum).sum()),
            by_lead={},
            by_lineup={},
            by_rivals={},
        )
        for category, labels in [
            (
                "by_lead",
                [
                    "ahead"
                    if scenarios[i][1] > 0
                    else "behind"
                    if scenarios[i][1] < 0
                    else "level"
                    for i in x
                ],
            ),
            ("by_lineup", [" / ".join(names) for names in lineups]),
            ("by_rivals", [scenarios[i][0] for i in x]),
        ]:
            for name in sorted(set(labels)):
                mask = np.array([n == name for n in labels])
                section[category][name] = summary(u[mask], main[mask])
        examples = []
        for name in ("selected_blind", "three_known", "ahead_pass_else_back_first"):
            selected = policies[name]
            j = int(np.argmax(u.max(axis=1) - values(u, selected)))
            base = scenarios[x[j]]
            examples.append(
                dict(
                    rule=name,
                    order=lineups[j],
                    opponent_bets=base[0],
                    rival_markers=base[-1][:8],
                    gap=base[1],
                    second_rival_behind=base[2],
                    exposure=base[3],
                    selected=STAKE[selected[j]],
                    optimum=STAKE[optimum[j]],
                    pass_p=str(Fraction(int(u[j, 0]), DEN)),
                    selected_p=str(Fraction(int(u[j, selected[j]]), DEN)),
                    best_p=str(Fraction(int(u[j, optimum[j]]), DEN)),
                )
            )
        section["counterexamples"] = examples
        out["heldout"][regime] = section
    out["neutral"] = neutral_study(binary, work, packets, test, groups)
    first_rows = [
        (
            "first public bettor",
            g,
            0,
            bonus,
            (*PASS, *PASS, 100000 + g, 100000, 100000, *bonus, 1800),
        )
        for g in TEST_GAPS
        for bonus in EXPOSURES
    ]
    _, model, _ = score(binary, packets, first_rows, work, public=True)
    costs = []
    decisions = []
    for key in test:
        for packet in groups[key]:
            u, q, _ = score(binary, [packet], first_rows, work, public=True)
            costs.append(u)
            decisions.append(q)
    ut = np.vstack(costs)
    exact = np.vstack(decisions)
    model = np.tile(model, (len(costs), 1))
    out["sequential_transfer"] = {
        key: summary(ut, choose(rank, chosen))
        for key, rank in [("blind", model), ("known", exact)]
    }
    training_pool = pool(packets)
    mass = sum(training_pool.values())
    bands = Counter()
    for (w, quote, _, _), count in training_pool.items():
        bands[(w, quote if quote.isnumeric() else "0")] += count
    out["pooled_band_percent"] = {
        f"{w}/{q}": 100 * n / mass for (w, q), n in sorted(bands.items())
    }
    return out


def independent_row(packet, scenario):
    # Direct projected settlement, enumerating physical marker destinations.
    # Does not call the Roc transition, oracle or cutoff code.
    _, cells = packet
    _, _, _, _, amounts = scenario
    left, right = amounts[:4], amounts[4:8]
    initial = amounts[8:11]
    f, s, loss = amounts[11:14]
    win = []
    money = []
    for player in ACTIONS:
        utility = wealth = 0
        for (w, q, r, lame), weight in cells.items():
            estates = list(initial)
            for i, bet in enumerate((left, right, player)):
                if w >= 0:
                    estates[i] -= sum(
                        value for value, dest in zip(CHIPS, bet) if dest != -1
                    )
                    odds = int(q) if q.isdigit() else 0
                    estates[i] += odds * sum(
                        value for value, dest in zip(CHIPS, bet) if dest == w
                    )
                if i < 2:
                    if i == w:
                        estates[i] += f
                    elif i == r:
                        estates[i] += s
                    if lame & (1 << i):
                        estates[i] -= loss
            if estates[2] == max(estates):
                utility += weight * (6 // estates.count(estates[2]))
            wealth += weight * estates[2]
        assert utility % 120 == 0
        win.append(utility // 120)
        money.append(wealth)
    ids = sorted(range(81), key=lambda i: (win[i], money[i], -i))
    ranked = np.empty(81, dtype=np.int16)
    ranked[ids] = RANGE
    return win, ranked


def export_exact(binary, work):
    import csv

    rows, weights, starts = neutral_grid()
    half = len(rows) // 2
    n = 0
    with (ROOT / "data/neutral-duel-optimal-bets.csv").open("w", newline="") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(
            [
                "first",
                "second",
                "rivals_tied_at_top",
                "deficit_min_kr",
                "deficit_max_kr",
                "chip_100",
                "chip_200",
                "chip_500",
                "chip_1000",
                "min_win_probability",
                "max_win_probability",
            ]
        )
        for _, pairs in sorted(grouped().items()):
            for packet in pairs:
                u, rank, _ = score(binary, [packet], rows, work)
                for check in [0, half // 2, half + half // 2 + 1, len(rows) - 1]:
                    win, ref = independent_row(packet, rows[check])
                    assert np.array_equal(win, u[check]) and np.array_equal(
                        ref, rank[check]
                    )
                ids = rank.argmax(axis=1)
                for k in range(2):
                    groups = []
                    for j in range(k * half, (k + 1) * half):
                        lo = int(starts[j])
                        hi = lo + int(weights[j]) - 1
                        i = int(ids[j])
                        value = int(u[j, i])
                        if groups and groups[-1][2] == i:
                            begin, _, _, lower, upper = groups.pop()
                            groups.append(
                                (begin, hi, i, min(lower, value), max(upper, value))
                            )
                        else:
                            groups.append((lo, hi, i, value, value))
                    assert groups[0][0] == -35000 and groups[-1][1] == 35000
                    assert all(
                        a[1] + 1 == b[0] and a[2] != b[2]
                        for a, b in zip(groups, groups[1:])
                    )
                    for lo, hi, i, minu, maxu in groups:
                        writer.writerow(
                            [
                                *packet[0],
                                2 - k,
                                "" if lo == -35000 else lo,
                                "" if hi == 35000 else hi,
                                *ACTIONS[i],
                                str(Fraction(minu, DEN)),
                                str(Fraction(maxu, DEN)),
                            ]
                        )
                        n += 1
    return n


def write_reference(result):
    import csv

    groups = grouped()
    packets = [p for k in result["train"] for p in groups[tuple(k)]]
    archive = pool(packets)
    # The Roc parser requires two distinct names to establish the roles;
    # the predictor pools 12 ordered duels rather than simulating this pair.
    source = [
        "# Role zero is the first mover, role one the second mover.",
        "# Names are parser placeholders; weights pool twelve training duels.",
        "Caruso",
        "Figaro",
        "0",
        "0 0",
        "1800 1800 1800",
        "0 0 0",
        "0 0 0",
    ]
    source.extend(f"{c} {w} {q} {r} {h}" for (w, q, r, h), c in sorted(archive.items()))
    (ROOT / "data/simple-bet-pooled.bets").write_text("\n".join(source) + "\n")
    with (ROOT / "data/simple-bet-odds-card.csv").open("w") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(
            [
                "first",
                "second",
                "deficit_8201_to_16199",
                "at_16200_one_rival_at_top",
                "at_16200_two_rivals_at_top",
                "deficit_16201_to_34200",
                "Pr_first_10x",
                "Pr_second_10x",
                "Pr_first_20x",
                "Pr_second_20x",
            ]
        )
        for pair, group in sorted(grouped().items()):
            for names, c in group:
                occ = lambda w, g: sum(
                    n for (i, q, r, h), n in c.items() if w == i and q == str(g)
                )
                t = [occ(w, 10) for w in (0, 1)]
                h = [occ(w, 20) for w in (0, 1)]
                pick = lambda a, b: (
                    names[0] if a > b else names[1] if b > a else "Either"
                )
                choices = [
                    pick(t[0] + h[0], t[1] + h[1]),
                    pick(t[0] + 2 * h[0], t[1] + 2 * h[1]),
                    pick(t[0] + 3 * h[0], t[1] + 3 * h[1]),
                    pick(h[0], h[1]),
                ]
                writer.writerow(
                    [*names, *choices, *[str(Fraction(n, D)) for n in t + h]]
                )


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--binary", type=Path)
    ap.add_argument("--write-reference", action="store_true")
    args = ap.parse_args()
    with TemporaryDirectory() as work:
        binary = (args.binary or Path(work) / "study").resolve()
        if args.binary is None:
            subprocess.run(
                [
                    ROOT / "scripts/roc",
                    "build",
                    "--opt=speed",
                    f"--output={binary}",
                    ROOT / "src/SimpleBetStudy.roc",
                ],
                check=True,
                stdout=sys.stderr,
            )
        result = run(binary, work)
        if args.write_reference:
            write_reference(result)
            export_exact(binary, work)
        print(json.dumps(result, indent=2))
