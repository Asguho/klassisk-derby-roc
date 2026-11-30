"""Stratify three-runner trials by exact field and order. The Roc CLI runs each race."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import hashlib
import itertools
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser(description=__doc__)
p.add_argument("binary", type=Path)
p.add_argument("output", type=Path)
p.add_argument("--workers", type=int, default=4)
p.add_argument("--arm", choices=["all","peer","open"], default="all")
args = p.parse_args()
binary = args.binary.resolve()
catalogue = json.loads(subprocess.check_output([binary, "horses"]))
names = [h["name"] for h in catalogue]
age = {h["name"]:h["age"] for h in catalogue}

def sample(job):
    arm, lineup, trials = job
    key = "\0".join(["derby-horse-comparison-v1", arm, *lineup])
    seed = int.from_bytes(hashlib.sha256(key.encode()).digest()[:8], "big")
    with tempfile.NamedTemporaryFile(mode="w", suffix=".match") as f:
        f.write(f"{seed} {trials} base\n" + "\n".join(lineup) + "\n")
        f.flush()
        result = json.loads(subprocess.check_output([binary, "simulate", f.name]))
    assert result["ordered_horses"] == list(lineup) and result["samples"] == trials
    wins = dict.fromkeys(lineup, 0)
    abandoned = censored = 0
    for r in result["joint"]:
        end, n = r["outcome"], r["count"]
        if end["status"] == "won":
            wins[end["winner"]] += n
        elif end["status"] == "abandoned":
            abandoned += n
        else:
            assert end["status"] == "event-budget", end
            censored += n
    assert sum(wins.values()) + abandoned + censored == trials
    return (arm, *lineup, seed, trials, *wins.values(), abandoned, censored)

orders = list(itertools.permutations(names, 3))
jobs = [("peer", xs, 16384) for xs in orders if age[xs[0]] > 2 and len({age[x] for x in xs}) == 1]
jobs += [("open", xs, 256) for xs in orders]
assert len(jobs) == 7020
if args.arm != "all":
    jobs = [j for j in jobs if j[0] == args.arm]
with ThreadPoolExecutor(max_workers=args.workers) as pool, args.output.open("w", newline="") as out:
    w = csv.writer(out)
    w.writerow("arm slot0 slot1 slot2 seed trials win0 win1 win2 abandoned censored".split())
    for row in pool.map(sample, jobs):
        w.writerow(row)
