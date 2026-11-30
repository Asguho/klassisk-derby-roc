"""Compare the protected final entry with otherwise identical fixed tournament policies."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import json
import math
from pathlib import Path
import random
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[1]
FIELDS=("seed","seat","changed","baseline_utility_sixths","protected_utility_sixths")


def compare(task):
    binary, seed, seat = task
    def play(policy):
        policies=["cash"]*3
        policies[seat]=policy
        policies[(seat+2)%3]="horses"
        with tempfile.NamedTemporaryFile(mode="w",suffix=".game") as f:
            f.write(f"game {seed} 0 strict\npolicies {' '.join(policies)}\n")
            f.flush()
            return json.loads(subprocess.check_output([binary,"play",f.name]))
    base, new = play("finish-aware"),play("protect-lead")
    changed=any(row.get("certified_cancellation") and row["seat"]==seat for row in new["history"])
    score=lambda result: result.get("utility_sixths",[None]*3)[seat]
    before, after = score(base),score(new)
    if changed:
        assert after==6 and new["history"][-1]["result"]=="cancelled"
    else:
        assert before==after and base["status"]==new["status"]
        history=lambda game: [row for row in game["history"] if "finish_searches" not in row]
        assert history(base)==history(new)
    return [seed,seat,int(changed),before,after]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary",type=Path)
    parser.add_argument("--output",type=Path,default=ROOT/"benchmarks/simple-registration.csv")
    parser.add_argument("--count",type=int,default=768)
    args=parser.parse_args()
    # Equal chance of all three focal seats, independent of the tournament seed.
    design=random.Random(2026081607)
    tasks=[(args.binary.resolve(),design.getrandbits(64),design.randrange(3)) for _ in range(args.count)]
    assert len(set(t[1] for t in tasks))==len(tasks)
    with ThreadPoolExecutor(max_workers=3) as pool,args.output.open("w") as file:
        writer=csv.writer(file,lineterminator="\n")
        writer.writerow(FIELDS)
        writer.writerows(pool.map(compare,tasks))
    report(args.output)

def report(path):
    with path.open() as file:
        rows=list(csv.DictReader(file))
    assert all(r["baseline_utility_sixths"]!="" and r["protected_utility_sixths"]!="" for r in rows)
    n=len(rows)
    before=[int(row["baseline_utility_sixths"]) for row in rows]
    after=[int(row["protected_utility_sixths"]) for row in rows]
    gains=[(b-a)/6 for a,b in zip(before,after)]
    assert all(0<=d<=1 for d in gains)
    # Full-gain probability <= mean gain <= probability of any positive gain.
    # Invert binomial tails separately and use a union bound over both limits.
    def upper_tail_root(k,target):
        lo,hi=0.,1.
        for _ in range(60):
            p=(lo+hi)/2
            cdf=sum(math.comb(n,j)*p**j*(1-p)**(n-j) for j in range(k+1))
            if cdf>target: lo=p
            else: hi=p
        return (lo+hi)/2
    kfull=gains.count(1);kany=sum(d>0 for d in gains)
    lower=upper_tail_root(kfull-1,0.975) if kfull else 0
    upper=upper_tail_root(kany,0.025) if kany<n else 1
    print("pairs / changes / full gains",n,sum(int(row["changed"]) for row in rows),kfull)
    print("before / after / gain / 95% bounds, percentage points",*(round(v*100,5) for v in (sum(before)/(6*n),sum(after)/(6*n),sum(gains)/n,lower,upper)))

if __name__=="__main__":
    main()
