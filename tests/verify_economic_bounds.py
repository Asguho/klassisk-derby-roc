#!/usr/bin/env python3
"""Differential checks against directly transcribed fees and the full race ledger."""

import argparse
import itertools
import json
from fractions import Fraction
from pathlib import Path
import subprocess
import tempfile
from functools import lru_cache

ROOT = Path(__file__).resolve().parents[1]
ACTIVE = [1, 2, 8, 9, 15, 16, 19, 28]
NEUTRAL = [3, 4, 6, 7, 17, 18, 23, 24, 26, 27, 29, 30]
DEBTS = (
    0,
    2000,
    4000,
    8000,
    12000,
    18000,
    24000,
    30000,
    40000,
    50000,
    60000,
    70000,
    80000,
    90000,
    100000,
)
INTEREST = dict(
    zip(
        DEBTS,
        (
            0,
            200,
            400,
            1000,
            1500,
            2000,
            3000,
            4000,
            5000,
            6000,
            7000,
            8000,
            9000,
            10000,
            11000,
        ),
    )
)


def apply(account, card, drawer):
    cash, debt = account
    delta = {
        1: -10000,
        2: -(cash // 2000) * 1000,
        8: -20000 * drawer,
        9: -2000,
        15: min(cash, 25000),
        16: 5000 * drawer,
        19: -2000,
        28: -3000,
    }.get(card, 0)
    cash += delta
    if cash < 0:
        new_debt = next(d for d in DEBTS if d >= debt - cash)
        cash += new_debt - debt
        debt = new_debt
    return cash, debt


def net(account):
    cash, debt = account
    return cash - debt - INTEREST[debt]


@lru_cache(maxsize=None)
def range_oracle(cash, credits=()):
    # Forward construction, independently of the Roc inverse recurrence.
    rows = [{(cash, 0)}] + [set() for _ in range(2048 * (1 + len(credits)) - 1)]
    for mask, states in enumerate(rows):
        if mask // 2048 < len(credits):
            for balance, debt in states:
                rows[mask + 2048].add((balance + credits[mask // 2048], debt))
        if mask // 1024 % 2 == 0:
            for balance, debt in states:
                rows[mask + 1024].add((balance, debt))
                if debt < 80000:
                    raised = DEBTS[DEBTS.index(debt) + 1]
                    rows[mask + 1024].add((balance + raised - debt, raised))
        if mask // 256 % 4 < 3:
            for balance, debt in states:
                rows[mask + 256].add((balance, debt))
                if balance >= 1000:
                    rows[mask + 256].add((balance - 1000, debt))
        for j, card in enumerate(ACTIVE):
            if mask & (1 << j):
                continue
            dest = rows[mask | (1 << j)]
            for acc in states:
                dest.add(apply(acc, card, True))
                if card in (8, 16):
                    dest.add(apply(acc, card, False))
    return [[min(map(net, x)), max(map(net, x))] for x in rows]


def two_red_endgame(cards, issued):
    prizes_and_horses = (29000, 14000, 106000)

    def recurse(index, accounts, held, pot):
        if index == 2:
            small = 100 * (pot // 1000)
            final = (5000, pot - small, small + 1000) if issued else (0, 0, 0)
            return tuple(
                net(a) + prizes_and_horses[i] + (5000 if i in held else 0) + final[i]
                for i, a in enumerate(accounts)
            )
        card = cards[index]
        values = [apply(a, card, i == index) for i, a in enumerate(accounts)]
        if issued and card in (26, 27):
            credits = [
                (pot * n // 1000) * 100 if pot >= 10000 else 0 for n in (0, 2, 1)
            ]
            pot -= sum(credits)
            values = [(c + v, d) for (c, d), v in zip(values, credits)]
        available_tip = card in (20, 21, 22) and values[index][0] >= 1000
        available_loan = card == 25 and values[index][1] < 80000
        if not (available_tip or available_loan):
            return recurse(index + 1, values, held, pot)
        scenarios = [recurse(index + 1, values, held, pot)]
        cash, debt = values[index]
        if available_loan:
            raised = DEBTS[DEBTS.index(debt) + 1]
            values[index] = (cash + raised - debt, raised)
        else:
            values[index] = (cash - 1000, debt)
        scenarios.append(
            recurse(index + 1, values, held | ({index} if card == 22 else set()), pot)
        )

        def preference(wealth):
            tied = sum(w == max(wealth) for w in wealth)
            score = Fraction(1, tied) if wealth[index] == max(wealth) else 0
            return score, wealth[index]

        return max(scenarios, key=preference)

    return recurse(0, [(90000, 0), (0, 0), (0, 0)], set(), 400000 if issued else 0)


def output(cmd):
    return subprocess.check_output([str(x) for x in cmd], text=True)


def tally_physical(r, order, odds, issued):
    # Enumerate unordered physical red cards rather than the binomial weighting
    # of the production tally. Strict dominance is evaluated in exact sixths.
    baseline = [4000, 4000, 4000]
    for j, seat in enumerate(order):
        baseline[seat] += (100000, 25000, 10000)[j] + (2000 if j == 0 else 0)
    if issued:
        stakes = [
            1000 if order[0] == 2 else 0,
            500 if order[0] == 1 else 0,
            200 if order[0] == 2 else 0,
        ]
        bonus = 10000 * odds if order[0] in (0, 1) else 0
        pots = [400000, 280000, 196000]
        credits = [(0, 0), (80000, 56000), (40000, 28000)]
    else:
        stakes = [0] * 3
        bonus = 0
        pots = [0]
        credits = [()] * 3
    eligible = (
        ACTIVE
        + [i for i in NEUTRAL if not issued or i not in (29, 30)]
        + [20, 21, 22, 25]
    )
    ranges = [range_oracle(cash, credits[i]) for i, cash in enumerate((90000, 0, 0))]
    wins = [0] * 3
    losses = [0] * 3
    for cards in itertools.combinations(eligible, r):
        mask = sum(1 << i for i, c in enumerate(ACTIVE) if c in cards)
        tips = sum(c in (20, 21, 22) for c in cards)
        draws = sum(i in (26, 27) for i in cards) if issued else 0
        row = mask + 256 * tips + 1024 * (25 in cards) + 2048 * draws
        pot = pots[draws] + bonus
        small = 100 * (pot // 1000)
        dividends = [0, pot - small, small]
        marked = [x + y + z * odds for x, y, z in zip(baseline, dividends, stakes)]
        winner_tip = 20 + order[0] in cards
        if winner_tip and odds == 0:
            continue
        bounds = [
            [
                marked[i] + ranges[i][row][0],
                marked[i] + ranges[i][row][1] + 1000 * odds * winner_tip,
            ]
            for i in range(3)
        ]
        for i, (low, high) in enumerate(bounds):
            rivals = [bounds[j] for j in range(3) if i != j]
            wins[i] += low > max(v[1] for v in rivals)
            losses[i] += high < max(v[0] for v in rivals)
    return [wins, losses]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("economic", type=Path)
    p.add_argument("derby", type=Path)
    a = p.parse_args()
    economic, derby = a.economic.resolve(), a.derby.resolve()
    start = (ROOT / "data/start.financial").read_text()
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "test.financial"
        for amounts in [(90000, 0, 0), (800, 2999, 25501), (100000, 43200, 1200)]:
            lines = start.splitlines()
            i = 0
            for n, line in enumerate(lines):
                if line.startswith("seat "):
                    tokens = line.split()
                    tokens[1] = str(amounts[i])
                    lines[n] = " ".join(tokens)
                    i += 1
            path.write_text("\n".join(lines) + "\n")
            rows = output([economic, "ranges", path]).splitlines()
            assert len(rows) == 3
            for cash, found in zip(amounts, rows):
                wanted = range_oracle(cash)
                assert json.loads(found) == wanted, (cash, found, wanted)
        share_file = ROOT / "data/toto-start.financial"
        actual = output([economic, "ranges", share_file]).splitlines()
        assert len(actual) == 3
        for row, cash, credits in zip(
            actual, (90000, 0, 0), [(0, 0), (80000, 56000), (40000, 28000)]
        ):
            assert json.loads(row) == range_oracle(cash, credits)
        # Two red spaces reach known cards before the sole winning
        # galop. The third horse wins. Equal runner-up physical positions break
        # in move order, so Caruso collects second. Prices reflect prior wins.
        pre = (ROOT / "data/tip.financial").read_text().split("\n---\n")
        pre[0] = pre[0].replace("Tristan|31", "Tristan|25")
        checks = 0
        for issued in (False, True):
            src = ROOT / (
                "data/toto-start.financial" if issued else "data/start.financial"
            )
            pre[1] = src.read_text().split("\n---\n")[1]
            available = [
                c
                for c in ACTIVE + NEUTRAL + [20, 21, 22, 25]
                if not issued or c not in (29, 30)
            ]
            for first, second in itertools.permutations(available, 2):
                physical = [first, second] + [
                    i for i in range(1, 31) if i not in (first, second)
                ]
                pre[2] = "-\n" + " ".join(map(str, physical)) + "\n"
                path.write_text("\n---\n".join(pre))
                rec = json.loads(output([derby, "financial", path]))
                expected = two_red_endgame((first, second), issued)
                den = int(rec["denominator"])
                assert rec["status"] == "exact-conditional" and rec["red_draws"] >= 2, (
                    first,
                    second,
                    rec,
                )
                assert list(map(int, rec["expected_wealth_lower_kr_numerators"])) == [
                    v * den for v in expected
                ], (first, second, rec, expected)
                checks += 1
        # Different representations must assign the same probability mass when
        # the beam is wide enough to retain every reached cell.
        census = 0
        for near in (False, True):
            src = start if not near else start.replace("|0|0|0", "|31|0|0")
            path.write_text(src)
            for depth in (1, 2, 3, 4):
                common = ["100000", path]
                tree = json.loads(output([economic, "tree", depth, *common]))
                beam = json.loads(output([economic, "beam", depth, *common]))
                keys = (
                    "blue_mass",
                    "outcome_groups",
                    "win_lower_numerators",
                    "win_upper_numerators",
                )
                assert all(tree[k] == beam[k] for k in keys), (near, depth, tree, beam)
                census += 1
        tally_count = 0
        for issued in (False, True):
            fixture = ROOT / (
                "data/toto-start.financial" if issued else "data/start.financial"
            )
            for order, odds in [([0, 1, 2], 5), ([2, 0, 1], 20), ([1, 2, 0], 10)]:
                for r in (0, 1, 2, 3, 4):
                    got = json.loads(
                        output(
                            [
                                economic,
                                "tally",
                                r,
                                ",".join(map(str, [*order, odds])),
                                fixture,
                            ]
                        )
                    )
                    want = tally_physical(r, order, odds, issued)
                    assert want == got, (issued, r, order, odds, got, want)
                    tally_count += 1
    print(
        f"36864 cash-range rows, {checks} ordered physical red pairs and {census} raw/merged blue censuses and {tally_count} enumerated physical subset tallies agree."
    )


if __name__ == "__main__":
    main()
