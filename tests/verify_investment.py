#!/usr/bin/env python3
"""Independent two-outcome arithmetic audit of the Roc investment experiment."""
import csv
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def payout(pot, shares):
    dividends = [n * pot // 1000 * 100 if pot >= 10000 else 0 for n in shares]
    maximum = max(shares)
    if maximum:
        leaders = [p for p, n in enumerate(shares) if n == maximum]
        residual = F(pot - sum(dividends), len(leaders))
        for p in leaders:
            dividends[p] += residual
    return dividends


def evaluate(row, move):
    cash, rival_cash, pot, own, rival = (int(row[k]) for k in ("cash", "rival_cash", "pot", "own", "rival"))
    held = [own, rival, 0]
    if move == "buy Toto":
        held[0] += 1
        cash -= 6000
    elif move == "sell Toto":
        held[0] -= 1
        cash += 6000
    else:
        # These are terminal net effects after the purchase/sale and coupon.
        cash += {"pass": 0, "buy bond 25000": 2500, "buy bond 50000": 5000,
                 "bank trade at par": 0, "buy star jockey": -5000, "borrow": -200}[move]
    utility = wealth = F(0)
    for prizes, winners, end_pot in (([10000, 100000, 25000], [0, 1, 0], pot + 200000),
                                      ([25000, 0, 100000], [0, 0, 1], pot)):
        dividends = payout(end_pot, held)
        totals = [c + 4000 + 2000 * win + d + p for c, win, d, p in
                  zip([cash, rival_cash, 0], winners, dividends, prizes)]
        high = max(totals)
        wealth += F(totals[0], 2)
        if totals[0] == high:
            utility += F(1, 2 * totals.count(high))
    return utility, wealth


def main():
    with (ROOT / "benchmarks/final-investment.csv").open() as stream:
        rows = list(csv.DictReader(stream))
    assert len(rows) == 32
    for row in rows:
        moves = ["pass", "buy Toto", "buy bond 25000", "buy bond 50000",
                 "bank trade at par", "buy star jockey", "borrow"]
        if int(row["own"]):
            moves.append("sell Toto")
        optimum = max(evaluate(row, m) for m in moves)
        for prefix, move in (("best", row["best"]), ("pass", "pass"), ("share", "buy Toto")):
            exact = tuple(F(row[f"{prefix}_{item}"]) for item in ("win", "mean_kr"))
            assert exact == evaluate(row, move), (row, move, exact)
            if prefix == "best":
                assert exact == optimum
    print(f"{len(rows)} payoff distributions, complete one-transaction optima, pass and Toto values verified")


if __name__ == "__main__":
    main()
