"""Audit Roc's discovered equilibria by exact direct Cartesian enumeration."""
import argparse
import itertools
import json
import subprocess
import tempfile
from collections import Counter
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("binary", type=Path)
parser.add_argument("--output", type=Path, default=ROOT / "benchmarks/three-mixed.json")
args = parser.parse_args()
exe = args.binary.resolve()
chips = [100, 200, 500, 1000]


def run(file):
    return json.loads(subprocess.check_output([exe, "solve", file], text=True))


def audit(file):
    text = file.read_text().strip().splitlines()
    cash = list(map(int, text[1].split()))
    nq = int(text[2])
    rows = [list(map(int, s.split())) for s in text[3:] if not s.startswith("mix ")]
    qmass = sum(r[0] for r in rows)
    choices = list(itertools.product(range(-1, nq), repeat=4))
    menus = [[a for a in choices if sum(v for c, v in zip(a, chips) if c >= 0) <= funds]
             for funds in cash]
    mixed = run(file)
    profiles = [{tuple(a["chips"]): F(a["count"], mixed["mix_denominator"]) for a in seat}
                for seat in mixed["seat_mixtures"]]
    assert all(sum(p.values()) == 1 and len(p) == 2 for p in profiles)
    for i in range(3):
        assert all(a in menus[i] for a in profiles[i])

    def score(actions):
        totals = [[F(0), F(0)] for _ in range(3)]
        for weight, color, odds, *base in rows:
            marks = [base[i] + sum((odds * int(dest == color) - int(dest >= 0))*v
                                    for dest, v in zip(a, chips)) for i, a in enumerate(actions)]
            winners = [i for i, w in enumerate(marks) if w == max(marks)]
            for i in range(3):
                totals[i][0] += F(weight * (i in winners), qmass * len(winners))
                totals[i][1] += F(weight * marks[i], qmass)
        return totals

    def deviations(i, rivals):
        out = {}
        for a in menus[i]:
            u = w = F(0)
            for (b, pb), (c, pc) in itertools.product(rivals[(i+1)%3].items(), rivals[(i+2)%3].items()):
                joint = [None]*3
                joint[i], joint[(i+1)%3], joint[(i+2)%3] = a,b,c
                v = score(joint)[i]
                u += pb*pc*v[0]
                w += pb*pc*v[1]
            out[a] = (u,w)
        return out

    census = None
    witness = [{} for _ in range(3)]
    if max(map(len,menus)) <= 5:
        census = 0
        for action in itertools.product(*menus):
            rivals = [{a:F(1)} for a in action]
            ds = [deviations(i, rivals) for i in range(3)]
            if all(ds[i][action[i]] == max(ds[i].values()) for i in range(3)):
                census += 1
            for i, d in enumerate(ds):
                best = [a for a,v in d.items() if v == max(d.values())]
                if len(best) == 1 and best[0] in profiles[i]:
                    witness[i][str(best[0])] = [action[(i+1)%3],action[(i+2)%3]]
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "pure.kernel"
            path.write_text("simultaneous-pure\n"+"\n".join(r for r in text[1:] if not r.startswith("mix ")))
            assert census == run(path)["pure_equilibria"]

    seats = []
    for i in range(3):
        ds = deviations(i, profiles)
        win, wealth = max(ds.values())
        assert all(ds[a] == (win, wealth) for a in profiles[i])
        assert win == F(mixed["win_numerators"][i], mixed["win_denominator"])
        assert wealth == F(mixed["wealth_numerators"][i], mixed["wealth_denominator"])
        seats.append(dict(
            legal_actions=len(menus[i]), mix={str(a):str(p) for a,p in profiles[i].items()},
            win=str(win), expected_wealth=str(wealth),
            deviation_value_counts=dict(Counter(f"{u}, {w}" for u,w in ds.values())),
            deviation_win_ordered_by_pass_then_color=[str(ds[a][0]) for a in menus[i]] if len(menus[i])<=5 else None,
            strictly_best_response_witnesses=witness[i]))
    return dict(file=file.name,all_unilateral_gains_zero=mixed["lexicographic_equilibrium"],
                pure_equilibria=census,seats=seats,roc_result=mixed)


results = {name:audit(ROOT / f"data/three-mixed-{name}.kernel")
           for name in ("symmetric","two","three","full")}
assert results["two"]["pure_equilibria"] == results["three"]["pure_equilibria"] == 0
assert all(len(s["strictly_best_response_witnesses"]) == 2
           for name in ("two","three") for s in results[name]["seats"])
args.output.write_text(json.dumps(results,indent=2)+"\n")
