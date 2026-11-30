#!/usr/bin/env python3
"""Measure bounded Roc search from a conditional race-ten start and a short suffix."""
import argparse
import json
from pathlib import Path
import sys
import tempfile
from native_measure import measure

parser = argparse.ArgumentParser()
parser.add_argument("cli", type=Path)
parser.add_argument("--orders", nargs="+", default=["financial"])
parser.add_argument("--max-budget", type=int, default=100_000)
args = parser.parse_args()
exe = args.cli.resolve()
root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as folder:
    q = Path(folder)/"state.financial"
    for fixture, budgets in [("tip",[10_000]), ("start",[100,1000,10_000,100_000,1_000_000])]:
        text = (root / f"data/{fixture}.financial").read_text().splitlines()
        row = next(i for i,s in enumerate(text) if s.strip() and not s.strip().startswith("#"))
        for budget in budgets:
            if budget > args.max_budget:
                continue
            header = text[row].split()
            header[3] = str(budget)
            text[row] = " ".join(header)
            q.write_text("\n".join(text)+"\n")
            for order in args.orders:
                raw, elapsed, cpu, peak = measure(exe, [order,str(q)])
                result = json.loads(raw)
                for lo,hi in zip(result["win_lower_numerators"],result["win_upper_numerators"]):
                    assert 0 <= int(lo) <= int(hi) <= int(result["denominator"])
                assert result["visited"] <= budget
                print(json.dumps(dict(order=order,fixture=fixture,budget=budget,wall_s=round(elapsed,6),
                    cpu_s=round(cpu,6),rss_kib=peak,**result)), flush=True)
