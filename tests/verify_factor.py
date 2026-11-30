"""Exercise factored Galop rows, exact permutation arithmetic and queue correction."""
import argparse
import json
from math import factorial
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("exe", type=Path)
parser.add_argument("--factor-exe",type=Path,help="Optional separate production factor build.")
parser.add_argument("--independent",action="store_true",help="Recompile and run the independent full-triple C++ verification oracle.")
args = parser.parse_args()


def call(cmd, text):
    exe = args.factor_exe if args.factor_exe and cmd=="track-factor" else args.exe
    with tempfile.NamedTemporaryFile(mode="w") as f:
        f.write(text)
        f.flush()
        return json.loads(subprocess.check_output([str(exe.resolve()),cmd,f.name]))


lineups = [
    ["Figaro","Caruso","Tristan"], ["Figaro","Isolde","Rigoletto"],
    ["Rigoletto","Figaro","Tristan"], ["Figaro","Cassiopeja","Rose Room"],
    ["Rigel","Aldebaran","Figaro"], ["Solitude","Comet","Whispering"],
]
for k,names in enumerate(lineups):
    request = "\n".join(names)+"\n"
    depth = 3+(k%2)
    a = call("track-factor",f"{depth} 400000\n"+request)
    b = call("track-bound",f"{depth} 400000 prefix\n0 1 base\n"+request)
    assert int(a["units"]) == int(b["units"]) == factorial(20)
    assert list(map(int,a["won_and_abandoned"])) == list(map(int,b["won"]+[b["abandoned"]]))
    assert int(a["open"]) == int(b["unresolved"])
    assert a["arcs"] == b["arcs"]
    assert a["status"]=="bounded" and b["dropped_cells"]==0

# The following counts were independently found by the full-prefix calculation.
for names,amount in [
    (["Figaro","Caruso","Tristan"],0),
    (["Figaro","Caruso","Rigoletto"],6543360),
    (["Figaro","Rigoletto","Caruso"],7856640),
]:
    c = call("track-factor","tail\n"+"\n".join(names))
    assert int(c["eligible_permutations"]) == amount
    assert sum(map(int,c["tail_wins_and_abandoned"])) == amount
    assert int(c["cycle"]) == 0
c = call("track-factor","complete 3\nFigaro\nCaruso\nTristan")
assert c["status"]=="bounded" and c["capped"] and int(c["open"])>0
print("Six uncapped representative/factored comparisons, three fresh-deck tails and a capped complete call passed.")


reference = json.loads((root/"benchmarks/factored/initial-d20-cap25000000.json").read_text())
expected = list(map(int,reference["won_and_abandoned"]))+[int(reference["open"])]
kinds = (1,6,7,8,9,10,11,12,15,16,17,18,19,20)
strata = [json.loads((root/f"benchmarks/factored/strata/Figaro-Caruso-Tristan-first{k}-cap25000000.json").read_text()) for k in kinds]
assert sum(x["multiplicity"] for x in strata)==20
assert all(int(x["units"])==factorial(19) for x in strata)
weighted = [sum(int(x["won_and_abandoned"][i])*x["multiplicity"] for x in strata) for i in range(4)]
weighted.append(sum(int(x["open"])*x["multiplicity"] for x in strata))
assert weighted == expected and sum(expected)==factorial(20)
audit = json.loads((root/"benchmarks/factored/independent-audit.json").read_text())
assert audit["wins_and_abandonment"]+[audit["unresolved"]]==expected
if args.independent:
    with tempfile.TemporaryDirectory() as folder:
        exe = Path(folder)/"audit"
        subprocess.run(["c++","-std=c++17","-O3",root/"tests/verify_opening_projection.cpp","-o",exe],check=True)
        wins = list(map(int,subprocess.check_output([exe,"Figaro","Caruso","Tristan"]).split()))
        assert wins==expected
print("All 14 exact first-Galop strata and independent audit equal full-triple integer masses.")
bounds=json.loads((root/"benchmarks/track-strata/80000/summary.json").read_text())
for position, exact in enumerate(expected[:3]):
    assert int(bounds["won"][position]) <= exact <= int(bounds["winner_upper"][position])
assert int(bounds["won"][0])>max(map(int,bounds["winner_upper"][1:3]))
print("Earlier partial-expansion winner certificate contains the later exact distribution.")
