"""Independent decision selection and evaluation over a short menu of transactions."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import gzip
import json
import math
from pathlib import Path
from statistics import mean, stdev
from time import monotonic
import subprocess
from simple_management import CASES, VALIDATION, OUT, lower_mean

ALL = CASES + VALIDATION
PATH = OUT / "simple-management-lookahead.json.gz"
TRIALS = [16, 64, 256, 1024]
def collect(binary):
    jobs = [(i,case,label,seed,n) for i,case in enumerate(ALL) for label,seed,n in
            [('planning',31017731,1024),('test',74291719,512)]]
    def run(job):
        i,(g,r,policy),label,seed,n = job
        cmd=[binary,str(g),str(r),str(seed+7919*i),str(n),policy]
        j=json.loads(subprocess.check_output(cmd)); j["block"]=label
        return j
    t=monotonic()
    with ThreadPoolExecutor(max_workers=3) as pool:
        rows=list(pool.map(run,jobs))
    PATH.write_bytes(gzip.compress(json.dumps(rows,separators=(",",":")).encode(),mtime=0))
    print(f"{len(rows)} panels in {monotonic()-t:.2f}s",flush=True)
    return rows


def summarize(panels):
    bykey={(j["game_seed"],j["target"],j["rivals"],j["block"]):j for j in panels}
    keys=[(n,gate) for n in TRIALS for gate in ["point","two-se"]]
    recorded={k:[] for k in keys}
    goals, bounds, log=[], [], []
    for ix,case in enumerate(ALL):
        p,h=[bykey[(*case,label)] for label in ["planning","test"]]
        learn={r["name"]:r["utilities"] for r in p["rows"]}
        test={r["name"]:r["utilities"] for r in h["rows"]}
        assert list(learn)==list(test)
        assert all(x in [0,2,3,6] for ys in list(learn.values())+list(test.values()) for x in ys)
        ref=test["Pass"]
        best=max(test,key=lambda name:sum(test[name]))
        diffs={nm:[(a-b)/6 for a,b in zip(ys,ref)] for nm,ys in test.items()}
        goals.append(mean(diffs[best]))
        bounds.append(max([0]+[-lower_mean([-v for v in ys],1,.01/(sum(len(bykey[(*c,"test")]["rows"])-1 for c in ALL))) for nm,ys in diffs.items() if nm!="Pass"]))
        for n,gate in keys:
            independent = "Pass"
            estimate = 0
            for arm,ys in learn.items():
                ds=[(a-b)/6 for a,b in zip(ys[:n],learn["Pass"][:n])]
                gain=mean(ds)
                acceptable=gate=="point" or gain>2*stdev(ds)/math.sqrt(n)
                if acceptable and gain>estimate:
                    estimate,independent=gain,arm
            selected = next(x for x in p["planning_choices"] if x["n"] == n)
            use = selected["point" if gate=="point" else "cautious"]
            assert use == independent, "Roc integer rule differs from independent reference"
            recorded[(n,gate)].append((use,diffs[use]))
            log.append(dict(cohort="initial" if ix<len(CASES) else "new",game=case[0],race=case[1],rival=case[2],
                            planner=n,rule=gate,action=use,reference_rate=mean(ref)/6,win=mean(test[use])/6,
                            delta_pp=100*mean(diffs[use]),empirical_best=best,empirical_gain_pp=100*goals[-1]))
    intervals={}
    for k,cells in recorded.items():
        ds=[mean(column) for column in zip(*(x[1] for x in cells))]
        support=sum(name!="Pass" for name,_ in cells)/len(cells)
        tail=.04/(2*len(keys))
        intervals[k]=(lower_mean(ds,support,tail),-lower_mean([-y for y in ds],support,tail))
    upper_best=mean(bounds)
    lower_best=max(0,*[v[0] for v in intervals.values()])
    result=[]
    for (n,gate),cells in recorded.items():
        gain=mean(mean(ds) for _,ds in cells)
        lo,hi=intervals[n,gate]
        rl=lo/upper_best if lo>=0 else lo/lower_best if lower_best>0 else None
        rh=min(1,hi/lower_best) if lower_best>0 else None
        result.append(dict(planning_trials=n,rule=gate,gain_pp=100*gain,lo_pp=100*lo,hi_pp=100*hi,
                           best_tested_gain_pp=100*mean(goals),observed_retention=gain/mean(goals),
                           simultaneous_retention_lower=rl,simultaneous_retention_upper=rh,
                           pass_count=sum(name=="Pass" for name,_ in cells)))
    for name,content in [("simple-management-lookahead.csv",result),("simple-management-lookahead-states.csv",log)]:
        with (OUT/name).open("w") as f:
            w=csv.DictWriter(f,fieldnames=content[0],lineterminator="\n");w.writeheader();w.writerows(content)
    print(json.dumps(result,indent=2))
if __name__=="__main__":
    par=argparse.ArgumentParser();par.add_argument("--binary",type=Path);args=par.parse_args()
    summarize(collect(args.binary.resolve()) if args.binary else json.loads(gzip.decompress(PATH.read_bytes())))
