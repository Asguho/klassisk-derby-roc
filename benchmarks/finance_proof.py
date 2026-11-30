#!/usr/bin/env python3
"""Run certification budgets and compare fixed policies at the same public start."""
import argparse
from fractions import Fraction
import json
from pathlib import Path
import tempfile

from native_measure import measure

parser = argparse.ArgumentParser()
parser.add_argument("study", type=Path)
parser.add_argument("cli", type=Path)
parser.add_argument("--proof-mode", choices=["proof","proof-stretch"], default="proof")
parser.add_argument("--skip-simulation", action="store_true")
parser.add_argument("--max-candidates", type=int, default=100_000)
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
for fixture in ["tip","start"]:
    source = root / f"data/{fixture}.financial"
    prev = None
    for n in (100,1000,10_000,100_000,1_000_000):
        if n > args.max_candidates or (fixture == "tip" and n > 100):
            continue
        raw, wall, cpu, peak = measure(args.study.resolve(), [args.proof_mode, str(n), str(source)])
        r = json.loads(raw)
        d = int(r["denominator"])
        low = tuple(Fraction(int(x), d) for x in r["win_lower_numerators"])
        high = tuple(Fraction(int(x), d) for x in r["win_upper_numerators"])
        assert all(0 <= l <= h <= 1 for l,h in zip(low, high))
        assert sum(low) == Fraction(int(r["covered_permutations"]), int(r["total_permutations"]))
        assert prev is None or all(a <= b for a,b in zip(prev,low))
        prev = low
        if fixture == "tip":
            assert low == (Fraction(1,3),0,0) and high == (1,Fraction(2,3),Fraction(2,3))
        print(json.dumps(dict(fixture=fixture,wall_s=round(wall,6),cpu_s=round(cpu,6),
                              sampled_rss_kib=peak,**r)), flush=True)
if args.skip_simulation:
    raise SystemExit(0)
with tempfile.TemporaryDirectory() as folder:
    for policy in ("cash","shares","first"):
        q = Path(folder)/"p.financial"
        lines = (root/"data/start.financial").read_text().splitlines()
        lines[-1] = f"2023 10000 300 {policy} cash cash"
        q.write_text("\n".join(lines)+"\n")
        raw, wall, cpu, peak = measure(args.cli.resolve(), ["sample-final", str(q)])
        print(json.dumps(dict(fixture="start",policy=policy,wall_s=round(wall,6),cpu_s=round(cpu,6),
                              sampled_rss_kib=peak,**json.loads(raw))), flush=True)
