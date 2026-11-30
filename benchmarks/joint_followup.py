"""Reconcile recycled queues and calculate betting continuations as kernels arrive."""
import argparse
from collections import Counter
import fcntl
import json
import os
from pathlib import Path
import resource
import subprocess
import time

from joint_bet_advice import solve
from joint_track_census import ROOT,cells,load,save

DEST=ROOT/"benchmarks/joint-continuations"
HORSES={h["name"]:h for h in json.loads((ROOT/"data/horses.json").read_text())}


def reconcile(source,out):
    p=load(source)
    if p["unresolved"]=="0":
        return p
    if all(HORSES[h]["age"]==2 for h in p["order"]):
        return p
    tail=json.loads(subprocess.check_output([ROOT/".build/joint-queue",*p["order"]],timeout=240))
    mass=sum(int(r["mass"]) for r in tail["joint"])
    assert mass+int(tail["cycle"])==int(tail["eligible"])<=int(p["unresolved"])
    if not p.get("partitioned") and p["status"]!="resource-error" and not p["capped"]:
        assert p["unresolved"]==tail["eligible"]
    combined=Counter(cells(p))
    combined.update(cells(tail))
    delta=int(p["unresolved"])-mass
    p.update(joint=[{"outcome":json.loads(k),"mass":str(v)} for k,v in combined.items()],
             unresolved=str(delta),status="bounded-conditional" if delta else "exact-conditional",
             recycled_draws=tail)
    assert sum(combined.values())+delta==int(p["units"])
    save(out,p)
    return p


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--once",action="store_true")
    cfg=parser.parse_args()
    DEST.mkdir(exist_ok=True)
    lock=open(DEST/"worker.lock","w")
    fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    os.sched_setaffinity(0,{max(os.sched_getaffinity(0))})
    os.nice(7)
    # The sidecar has lower priority than the primary transition enumeration.
    resource.setrlimit(resource.RLIMIT_AS,(2100*1024**2,2100*1024**2))
    done={}
    reference={tuple(row["order"]):row["result"] for row in load(ROOT/"benchmarks/confirmed-duel-bets.json")}
    while True:
        candidates=[]
        for folder in ["joint-track","joint-grid"]:
            candidates += sorted((ROOT/"benchmarks"/folder/"results").glob("*.json.gz"))
        for path in candidates:
            if path.stem in done:
                continue
            out=DEST/"bets"/path.name
            corrected=DEST/"queue-resolved"/path.name
            err=DEST/"deferred"/path.name
            if err.exists():
                done[path.stem]="deferred"
                continue
            if out.exists():
                done[path.stem]="exact-conditional"
                continue
            try:
                p=load(corrected) if corrected.exists() else reconcile(path,corrected)
                if p["unresolved"]!="0":
                    done[path.stem]="bounded-track"
                    continue
                b=solve(p,[1800]*3,[100000]*3)
                b["payoff_model"]="fixed equal terminal pre-bet wealth, refunded abandonment, public betting order 0-1-2"
                key=tuple(p["order"])
                if key in reference:
                    assert b["optimal"]==reference[key]["optimal"],key
                    b["independent_betting_reference_checked"]=True
                save(out,b)
                done[path.stem]="exact-conditional"
            except (subprocess.SubprocessError,ValueError) as failure:
                save(err,{"source":path.name,"error":str(failure)})
                done[path.stem]="deferred"
            save(DEST/"progress.json",{"conditional_betting_tables":sum(x=="exact-conditional" for x in done.values()),
                "bounded_track":sum(x=="bounded-track" for x in done.values()),"deferred":sum(x=="deferred" for x in done.values())})
        if cfg.once or len(done)>=7220:
            return
        time.sleep(15)


if __name__=="__main__":
    main()
