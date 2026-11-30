"""Independently score the two market exercises embedded in the trainer."""
import argparse
from fractions import Fraction
from html.parser import HTMLParser
from itertools import product
import json
from pathlib import Path


class Cases(HTMLParser):
    def __init__(self):
        super().__init__()
        self.reading = False
        self.data = []

    def handle_starttag(self, tag, attrs):
        if tag == "script" and dict(attrs).get("id") == "cases":
            self.reading = True

    def handle_endtag(self, tag):
        if tag == "script":
            self.reading = False

    def handle_data(self, text):
        if self.reading:
            self.data.append(text)


def point(row, prefix, denominator):
    low = int(row[prefix + "_lower_numerator"])
    assert low == int(row[prefix + "_upper_numerator"])
    return Fraction(low, int(denominator))


def verify_betting(table):
    options = table["actions"]
    assert len(options) == 9
    assert {tuple(r["chips"][:2]) for r in options} == set(product([-1, 0, 1], repeat=2))
    for row in options:
        first, second, third, fourth = row["chips"]
        assert third == fourth == -1
        stake = 100 * (first >= 0) + 200 * (second >= 0)
        wealths = [2600 - stake + mult * (100 * (first == i) + 200 * (second == i))
                   for i, mult in enumerate([3, 4])]
        expected = sum(Fraction(p, 5) * n for p, n in zip([3, 2], wealths))
        win = sum(Fraction(p, 5) * (int(n > 2650) + Fraction(int(n == 2650), 2))
                  for p, n in zip([3, 2], wealths))
        assert win == point(row, "win", table["win_denominator"])
        assert expected == point(row, "wealth", table["wealth_denominator"])
    best = next(row for row in options if row["id"] == table["recommended_id"])
    assert best["chips"] == [1, 0, -1, -1]


def verify_management(table):
    expected = {
        "Pass": (0, 8000 - 2000 - 200 + Fraction(10000, 3)),
        "Borrow another 2,000 kr.": (0, 10000 - 4000 - 400 + Fraction(10000, 3)),
        "Repay your 2,000 kr. debt": (0, 6000 + Fraction(10000, 3)),
        "Sell your Toto share": (1, 14000 - 2000 - 200),
    }
    observed = {r["label"]: (point(r, "win", table["win_denominator"]),
                             point(r, "wealth", table["wealth_denominator"])) for r in table["actions"]}
    assert observed == expected


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("html", type=Path)
    args = parser.parse_args()
    data = Cases()
    data.feed(args.html.read_text())
    tables = {t["practice"]["source"]: t for t in json.loads("".join(data.data))}
    verify_betting(tables["data/practice-last-bets.txt"])
    verify_management(tables["data/practice-last-share.txt"])
    print("Verified all nine marker allocations and four final management choices with exact fractions.")
