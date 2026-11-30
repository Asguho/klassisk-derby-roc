#!/usr/bin/env python3
"""Audit the Roc final-race policy grid and summarize utility, regret and uplift."""
import csv
import importlib.util
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
audit = importlib.util.spec_from_file_location("investment", ROOT / "tests/verify_investment.py")
investment = importlib.util.module_from_spec(audit)
audit.loader.exec_module(investment)
path = ROOT / "benchmarks/simple-toto.csv"

def summarize(rows, candidate):
    best, raw, baseline = (sum(F(r[f"{m}_win"]) for r in rows) for m in ("best", candidate, "pass"))
    regrets = [F(r["best_win"]) - F(r[f"{candidate}_win"]) for r in rows]
    largest = max(regrets)
    losses = sum(r > 0 for r in regrets)
    return dict(cells=len(rows), best=best/len(rows), candidate=raw/len(rows), pass_=baseline/len(rows),
                retained=(raw-baseline)/(best-baseline) if best > baseline else None,
                primary_suboptimal=losses, worst_loss=largest,
                witness=rows[regrets.index(largest)] if largest > 0 else None)

def check_portfolios():
    # This check also exercises three positive holders, absent from the two-finish grid.
    checked = 0
    for a in range(10):
        for b in range(10-a):
            for c in range(10-a-b):
                for pot in (0, 500, 9800, 9999, 10000, 10500, 40000, 109999, 110000, 110050, 310800):
                    old = investment.payout(pot, [a, b, c])
                    new = investment.payout(pot, [a+1, b, c])
                    if a > max(b,c):
                        assert new == old
                    elif a+1 < max(b,c) and pot >= 110000:
                        assert new[0] - old[0] >= 11000
                        assert all(new[k] <= old[k] for k in (1,2))
                    if sum([a,b,c]) > 0:
                        assert sum(old) == pot
                    assert sum(new) == pot
                    checked += 1
    print(f"{checked} fixed-pot comparisons including two- and three-way ties")
    
def check(path):
    with path.open() as source:
        rows = list(csv.DictReader(source))
    assert len(rows) == len(set((r['own'], r['rival'], r['pot'], r['cash'], r['rival_cash']) for r in rows)) == 1375
    for row in rows:
        moves = ["pass", "buy bond 50000", "buy Toto"]
        if int(row["own"]):
            moves.append("sell Toto")
        values = {move: investment.evaluate(row, move) for move in moves}
        for key in ("best", "wealth", "rule", "guard", "pass"):
            move = row[f"{key}_action"]
            recorded = F(row[f"{key}_win"]), F(row[f"{key}_mean"])
            assert recorded == values[move], (row, key)
        assert max(values.values()) == values[row["best_action"]]
        assert max(value[1] for value in values.values()) == values[row["wealth_action"]][1]
    for key in ("wealth", "rule", "guard"):
        print(key, summarize(rows, key))
        for pot in sorted({int(r["pot"]) for r in rows}):
            s = summarize([r for r in rows if int(r["pot"]) == pot], key)
            print(pot, "pass, candidate, optimal, retained, suboptimal", *(s[k] for k in ("pass_","candidate","best","retained","primary_suboptimal")))
if __name__ == "__main__":
    check_portfolios()
    check(path)
    check(path.with_name("simple-toto-challenge.csv"))
