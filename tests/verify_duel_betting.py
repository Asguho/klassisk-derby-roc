"""Independent dense normal-form oracle for the exact public-sequential betting results.

NumPy int64 arrays hold integer *utility* after GCD reduction. Expected wealths
use unbounded Python integers. Every betting action is built independently.
"""
import argparse
import csv
import gzip
from random import Random
from functools import reduce
from itertools import product
import json
from math import gcd
from pathlib import Path
import sys

import numpy as np


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "benchmarks"))
from duel_betting import extract, packet_for


def oracle(record):
    r = record["result"]
    rows = extract(packet_for(record["order"]))
    scale = reduce(gcd, rows.values())
    assert 6 * sum(rows.values()) // scale < np.iinfo(np.int64).max
    chips = (100, 200, 500, 1000)
    all_bets = list(product((-1, 0, 1), repeat=4))
    bets = [[bet for bet in all_bets if sum(c for c, t in zip(chips, bet) if t >= 0) <= limit]
            for limit in record["cash"]]
    shape = tuple(len(b) for b in bets)
    scores = [np.zeros(shape, np.int64) for _ in range(3)]
    money = [[0] * len(b) for b in bets]
    for (w, q, runner, lame), mass in rows.items():
        gross = int(q) if q.isdecimal() else dict(zip(["U", "A", "R"], [*record["odds"], 0]))[q]
        marks = []
        for seat, legal in enumerate(bets):
            award, second, loss = record["exposure"]
            base = record["wealth"][seat] + (seat == w) * award + (seat == runner) * second - bool(lame & (1 << seat)) * loss
            values = []
            for n, bet in enumerate(legal):
                gain = 0 if w < 0 else sum(amount * ((target == w) * gross - (target >= 0))
                                            for amount, target in zip(chips, bet))
                values.append(base + gain)
                money[seat][n] += (base + gain) * mass
            axis = [1, 1, 1]
            axis[seat] = -1
            marks.append(np.array(values, dtype=np.int64).reshape(axis))
        maximum = np.maximum(np.maximum(marks[0], marks[1]), marks[2])
        leads = [v == maximum for v in marks]
        ties = sum(v.astype(np.int8) for v in leads)
        for seat, won in enumerate(leads):
            scores[seat] += (mass // scale) * (6 // ties).astype(np.int64) * won

    def favorite(states, seat):
        return max(states, key=lambda abc: (int(scores[seat][abc]), money[seat][abc[seat]]))

    roots = []
    for a in range(shape[0]):
        responses = [favorite(((a, b, c) for c in range(shape[2])), 2) for b in range(shape[1])]
        roots.append(favorite(responses, 1))
    best = favorite(roots, 0)
    mean = max(roots, key=lambda abc: money[0][abc[0]])
    for mode, abc in [("optimal", best), ("root_ev_max_with_replies", mean), ("root_pass_with_replies", roots[0])]:
        if mode not in r:
            continue
        answer = r[mode]
        assert answer["chips"] == [list(bets[p][abc[p]]) for p in range(3)]
        assert answer["win_numerators"] == [int(scores[p][abc]) * scale for p in range(3)]
        assert answer["wealth_numerators"] == [money[p][abc[p]] for p in range(3)]


def schedule_oracle(record):
    order = record["order"]
    slug = "-".join(order).lower()
    with gzip.open(ROOT / f"benchmarks/{slug}-bet-leads.csv.gz", "rt") as f:
        rows = list(csv.DictReader(f))
    bets = list(product((-1, 0, 1), repeat=4))
    chips = [100, 200, 500, 1000]
    ties = {0}
    for quote in (2, 3, 4, 5, 10, 20):
        net = {sum(amount * ((target == 0) * quote - (target >= 0)) for amount, target in zip(chips, bet)) for bet in bets}
        ties.update(left - right for left in net for right in net)
    points = sorted(ties)
    limits = [("-inf", str(points[0] - 1))]
    for i, n in enumerate(points):
        limits.append((str(n), str(n)))
        if i == len(points) - 1:
            limits.append((str(n + 1), "+inf"))
        elif points[i+1] - n > 1:
            limits.append((str(n + 1), str(points[i+1] - 1)))
    assert limits == [(r["lead_from"], r["lead_to"]) for r in rows]
    leads = [-36001, -36000, -5000, -1999, -200, -199, -101, -100, -1, 0, 1, 2900, 2901, 36000, 36001]
    leads.extend(Random(173).sample(range(-35999,36000), 16))
    D = record["result"]["mass_denominator"]
    for lead in leads:
        row = next(r for r in rows if float(r["lead_from"]) <= lead <= float(r["lead_to"]))
        amounts = [int(row["wealth0_at_zero"]) + D*lead, int(row["wealth1"]), int(row["wealth2"])]
        opt = {"win_numerators": [int(row[f"win{i}"]) for i in range(3)],
               "wealth_numerators": amounts,
               "chips": [[{"F":0,"S":1,"-":-1}[x] for x in row[k]]
                         for k in ("first_color_second_color_chips_0","chips_1","chips_2")]}
        trial = dict(record, wealth=[100000+lead,100000,100000], result={"optimal":opt})
        oracle(trial)
    return len(leads)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--leads", action="store_true", help="prove both interval partitions independently and check 62 representative profiles")
    parser.add_argument("--all-pairs", action="store_true")
    args = parser.parse_args()
    cases = json.loads((ROOT / "benchmarks/duel-betting.json").read_text())
    checked = 0
    for c in cases:
        if args.all or c["experiment"] in ("flat-0", "owners-0", "asymmetric-cash"):
            oracle(c)
            checked += 1
    if args.all_pairs:
        for c in json.loads((ROOT / "benchmarks/duel-betting-all-pairs.json").read_text()):
            oracle(c)
            checked += 1
    if args.leads:
        for c in cases:
            if c["experiment"] == "flat-0":
                checked += schedule_oracle(c)
    print(f"Independent full-profile utility cube agrees on {checked} exact sequential games.")
