#!/usr/bin/env python3
"""Differential checks across traversal, cache and certification on terminal races."""
from fractions import Fraction
import json
import random
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
cli = Path(sys.argv[1]).resolve()
rng = random.Random(2733)
fixture = (root / "data/tip.financial").read_text().split("---")
exact = 0
cases = 0
with tempfile.TemporaryDirectory() as folder:
    f = Path(folder) / "race.financial"
    for idx in range(20):
        unknown = rng.sample(range(1,21), rng.randrange(1,5))
        queue = sorted(set(range(1,21)) - set(unknown))
        rng.shuffle(queue)
        rn = rng.randrange(1,13)
        rows = [f"{rn} 1 25 200000 grouped", " ".join(map(str,unknown)), " ".join(map(str,queue))]
        for name in ["Caruso","Tristan","Figaro"]:
            rows.append(f"{name}|{rng.randrange(28,32)}|2|{rng.randrange(2)}")
        finance = "\n".join(rows)+"\n---"+fixture[1]+"---"+fixture[2]
        f.write_text(finance)
        def run(args):
            return json.loads(subprocess.check_output([cli,*args,str(f)]))
        def bounds(r,k):
            return tuple(Fraction(int(n),int(r['denominator'])) for n in r[k])
        source = run(["dfs"])
        keys = ("win_lower_numerators","win_upper_numerators","expected_wealth_lower_kr_numerators",
                "expected_wealth_upper_kr_numerators")
        for order in ("split","finish-first","memo-full","memo"):
            r = run([order])
            # Intrinsic unresolved branches also have the same envelope when all
            # tree work fits inside each traversal and the decision horizon.
            if r["budget_frontiers"] == source["budget_frontiers"] == 0:
                assert all(r[k]==source[k] for k in keys), (idx,order)
            if source["status"] == "exact-conditional":
                truth = bounds(source,keys[0])
                assert all(l<=v<=h for l,v,h in zip(bounds(r,keys[0]),truth,bounds(r,keys[1])))
        if source["status"] == "exact-conditional":
            exact += 1
            truth = bounds(source,keys[0])
            for mode in ("proof","proof-stretch"):
                r = run([mode,"80"])
                assert all(l<=v<=h for l,v,h in zip(bounds(r,keys[0]),truth,bounds(r,keys[1])))
        cases += 1
print(json.dumps({"seed":2733,"financial_positions":cases,"point_valued_cases":exact,"search_methods":5}))
