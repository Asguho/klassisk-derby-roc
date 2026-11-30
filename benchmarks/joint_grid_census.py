"""Checkpoint three-runner joint track outcomes, prioritizing races 1, 6 and 8."""
from collections import Counter
import csv
import fcntl
import hashlib
import itertools
import json
import os
from types import SimpleNamespace

from joint_track_census import ROOT, load, paths, resolve, save


def orders():
    horses = json.loads((ROOT/"data/horses.json").read_text())
    groups = [[h["name"] for h in horses if h["age"]==age] for age in range(2,6)]
    age_lines = [list(itertools.permutations(group,3)) for group in groups]
    priority = [("Figaro","Caruso","Tristan"),("Vitesse","Comet","Rusch"),
                ("Rose Room","Sweet Sue","Whispering"),("Figaro","Caruso","Rigoletto")]
    for lines in zip(*age_lines):
        priority.extend(lines)
    priority.extend(itertools.permutations([h["name"] for h in horses],3))
    return list(dict.fromkeys(priority))


def validate(row, reference):
    totals = Counter()
    for cell in row["joint"]:
        totals[cell["outcome"].get("winner","abandoned")] += int(cell["mass"])
    exact = [int(reference[k]) for k in ("win0","win1","win2","abandoned")]
    delta = int(row["unresolved"])
    for name,m in zip([*row["order"],"abandoned"],exact):
        assert totals[name] <= m <= totals[name]+delta, (row["order"],name,totals[name],m,delta)


def main():
    out = ROOT/"benchmarks/joint-grid"
    binary = ROOT/".build/joint-grid"
    cfg = SimpleNamespace(out=out,binary=binary,width=14000000,seconds=480,memory=2400,
                          sha=hashlib.sha256(binary.read_bytes()).hexdigest(),depth=1)
    out.mkdir(exist_ok=True)
    lock = open(out/"worker.lock","w")
    fcntl.flock(lock, fcntl.LOCK_EX|fcntl.LOCK_NB)
    os.sched_setaffinity(0,{max(os.sched_getaffinity(0))})
    os.nice(6)
    catalog = orders()
    references = {(r["slot0"],r["slot1"],r["slot2"]):r for r in
                  csv.DictReader((ROOT/"benchmarks/opening-census/resolved.csv").open()) if r["status"]=="exact"}
    completed = []
    for i,lineup in enumerate(catalog):
        path = out/"results"/paths(lineup,(),out).name
        if path.exists():
            row = load(path)
        else:
            row = resolve(lineup,(),cfg)
            if lineup in references:
                validate(row,references[lineup])
                row["winner_reference_checked"] = True
            save(path,row)
            print(i+1,len(catalog),*lineup,row["status"],row["unresolved"],flush=True)
        assert row["benchmark"]["binary_sha256"] == cfg.sha
        completed.append({"order":lineup,"unresolved":row["unresolved"],"cells":len(row["joint"]),
                          "status":row["status"], "root_seconds":row["benchmark"]["seconds"],
                          "reference_checked":row.get("winner_reference_checked",False)})
        save(out/"progress.json",{"total_ordered_triples":len(catalog),"completed":len(completed),
             "exact":sum(r["unresolved"]=="0" for r in completed),"records":completed})


if __name__=="__main__":
    main()
