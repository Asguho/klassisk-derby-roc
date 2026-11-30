#!/usr/bin/env python3
"""Measure disjoint economic certificates at increasing native search budgets."""

import argparse
import json
from fractions import Fraction
from pathlib import Path

from native_measure import measure


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("exe", type=Path)
    parser.add_argument(
        "--mode",
        choices=["words", "words-core", "words-tips", "beam", "beam-core", "beam-tips"],
        default="words",
    )
    parser.add_argument("--widths", nargs="+", type=int)
    root = Path(__file__).resolve().parents[1]
    parser.add_argument("--file", type=Path, default=root / "data/start.financial")
    args = parser.parse_args()
    words = args.mode.startswith("words")
    budgets = args.widths or (
        [100, 1000, 10000, 100000] if words else [100, 1000, 10000]
    )
    for budget in budgets:
        args_before_budget = [] if args.mode == "words" else [args.mode]
        if not words:
            args_before_budget.append("20")
        command = [*args_before_budget, str(budget), str(args.file)]
        raw, wall, cpu, rss = measure(args.exe.resolve(), command)
        record = json.loads(raw)
        denominator = int(record["denominator"])
        lows = [Fraction(int(x), denominator) for x in record["win_lower_numerators"]]
        highs = [Fraction(int(x), denominator) for x in record["win_upper_numerators"]]
        assert all(0 <= low <= high <= 1 for low, high in zip(lows, highs))
        assert sum(lows) <= 1 <= sum(highs)
        print(
            json.dumps(
                {
                    "mode": args.mode,
                    "budget": budget,
                    "wall_s": round(wall, 6),
                    "cpu_s": round(cpu, 6),
                    "rss_kib": rss,
                    **record,
                }
            ),
            flush=True,
        )


if __name__ == "__main__":
    main()
