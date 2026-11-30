"""Joint fresh-deck financial bounds, using an independently checkpointed all-active blue search."""
from collections import Counter
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import resource
import subprocess
import time

from joint_track_census import CARDS, ROOT, load, save

BIN=ROOT/".build/economic-joint"
OUT=ROOT/"benchmarks/economic-joint"
FIX=ROOT/"data/start.financial"


def used():
    t=resource.getrusage(resource.RUSAGE_CHILDREN)
    return t.ru_utime+t.ru_stime


def measure(command):
    t=time.monotonic()
    c=used()
    raw=subprocess.check_output(command,timeout=900)
    return {**json.loads(raw),"wall_s":round(time.monotonic()-t,4),"cpu_s":round(used()-c,4)}


def solve(prefix):
    path=OUT/("root" if not prefix else "prefix-"+"-".join(map(str,prefix)))
    path=path.with_suffix(".json.gz")
    if path.exists():
        return load(path)
    packet=measure([BIN,FIX,"20","13000000",*map(str,prefix)])
    assert int(packet["units"])==sum(int(k[2]) for k in packet["groups"])+int(packet["excluded"])+int(packet["unresolved"])
    packet["binary_sha256"]=hashlib.sha256(BIN.read_bytes()).hexdigest()
    save(path,packet)
    return packet


def keys(p):
    return {(r,*order):int(m) for r,order,m in p["groups"]}


def evaluate(groups,fixture):
    if not groups:
        raise ValueError("Empty event set")
    path=OUT/"groups.txt"
    path.write_text("".join(" ".join(map(str,[*k,m]))+"\n" for k,m in sorted(groups.items())))
    return measure([BIN,fixture,"evaluate",path])


def validate():
    raw=measure([BIN,FIX,"5","500000"])
    f=evaluate(keys(raw),FIX)
    old=measure([ROOT/".build/derby-r6","economic-bound","5","500000",FIX])
    for k in ("win_lower_numerators","win_upper_numerators","blue_mass","outcome_groups"):
        assert f[k]==old[k],(k,f[k],old[k])
    save(OUT/"short-horizon-differential.json",{"depth":5,"status":"equal","blue_mass":f["blue_mass"],"groups":f["outcome_groups"],"factor_blue_cpu":raw["cpu_s"],"reference_cpu_including_finance":old["cpu_s"]})


def main():
    OUT.mkdir(exist_ok=True)
    lock=open(OUT/"worker.lock","w")
    fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
    os.sched_setaffinity(0,{max(os.sched_getaffinity(0))})
    os.nice(1)
    resource.setrlimit(resource.RLIMIT_AS,(2600*1024**2,2600*1024**2))
    validate()
    root=solve(())
    groups=keys(root)
    excluded=int(root["excluded"])
    completed=not int(root["unresolved"])
    if not completed:
        combined=Counter()
        excluded2=0
        for card,count in CARDS.items():
            child=solve((card,))
            for k,m in keys(child).items():
                combined[k]+=count*m
            excluded2+=count*int(child["excluded"])
            best=dict(groups)
            for k,m in combined.items():
                best[k]=max(m,best.get(k,0))
            f=evaluate(best,FIX)
            save(OUT/"running-financial-bound.json",f)
        groups={k:max(combined.get(k,0),groups.get(k,0)) for k in set(combined)|set(groups)}
        excluded=max(excluded,excluded2)
        completed=excluded+sum(groups.values())==math.factorial(20)
    assert excluded+sum(groups.values())<=math.factorial(20)
    for fixture in [FIX,ROOT/"data/toto-start.financial"]:
        f=evaluate(groups,fixture)
        f.update(fixture=fixture.name,eligible_event_class_complete=completed,
                 blue_excluded_with_cause=str(excluded),source="EconomicJointFactor")
        save(OUT/(fixture.stem+"-financial-bound.json"),f)
        print(fixture.name,completed, sum(map(int,f["win_lower_numerators"]))/int(f["denominator"]),flush=True)


if __name__=="__main__":
    main()
