"""Paired complete-game validation of two prespecified management rules."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import argparse
from collections import Counter
import csv
import gzip
import json
import math
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "benchmarks"
CASES = [(79,2,"horses"), (194,2,"horses"), (3,4,"horses"), (35,4,"shares"),
         (34,5,"shares"), (131,6,"shares"), (34,7,"horses"), (79,8,"shares"),
         (32,9,"shares"), (100,10,"horses"), (32,10,"shares")]
BLOCKS = [("pilot", 16003141, 64), ("holdout", 81871339, 512)]
PROTOCOL = "simple-management"
VALIDATION = [(462,2,"horses"), (462,2,"shares"), (401,4,"horses"), (401,4,"shares"),
              (446,5,"shares"), (966,6,"shares"), (434,7,"horses"), (432,8,"shares"),
              (405,9,"shares"), (403,10,"horses"), (408,10,"shares")]
RAW = OUT / (PROTOCOL+"-samples.json.gz")


def sample(binary):
    def run(spec):
        ix, state, block = spec
        label, start, n = block
        g, r, rivals = state
        base = start + ix * 3929  # Separate streams across positions as well as panels.
        command = [str(binary), str(g), str(r), str(base), str(n), rivals]
        row = json.loads(subprocess.check_output(command))
        row["block"] = label
        return row
    start = time.monotonic()
    todo = [(i,state,block) for i,state in enumerate(CASES) for block in BLOCKS]
    with ThreadPoolExecutor(max_workers=2) as pool:
        rows = list(pool.map(run, todo))
    RAW.write_bytes(gzip.compress(json.dumps(rows,separators=(",", ":")).encode(), mtime=0))
    print(f"{len(rows)} panels in {time.monotonic()-start:.2f}s", flush=True)
    return rows


def write_csv(name, rows):
    with (OUT / name).open("w") as f:
        w = csv.DictWriter(f,fieldnames=rows[0],lineterminator="\n")
        w.writeheader()
        w.writerows(rows)


def lower_mean(ys, bound, alpha):
    # Invert a mixture of fixed positive test fractions against an upper
    # null on the mean. The trials may tie. Each y is in [-bound,bound].
    if bound == 0:
        assert all(y == 0 for y in ys)
        return 0
    counts = Counter(ys)
    lo, hi = -bound, bound
    for _ in range(32):
        x = (lo+hi)/2
        centered = [((y-x)/(bound+abs(x)), k) for y,k in counts.items()]
        logs = [sum(k*math.log1p(j*z/16) for z,k in centered) for j in range(1,16)]
        maximum = max(logs)
        log_e = maximum + math.log(sum(math.exp(v-maximum) for v in logs)/len(logs))
        if log_e > -math.log(alpha) + 1e-10:
            lo=x
        else:
            hi=x
    return lo


def summarize(panels):
    by_key = {(x["game_seed"],x["target"],x["rivals"],x["block"]):x for x in panels}
    fixed = ["aggressive","cautious"] + (["guarded"] if PROTOCOL.endswith("validation") else []) + ["pilot_pick"]
    means = {k:[] for k in ["pass",*fixed,"best_tested"]}
    paired = {k:[] for k in fixed}
    differing = {k:0 for k in fixed}
    csvrows, action_rows = [], []
    n = BLOCKS[1][2]
    for game,race,rivals in CASES:
        p,h = [by_key[game,race,rivals,block] for block,_,_ in BLOCKS]
        to_samples = lambda row: {a["name"]:a["utilities"] for a in row["rows"]}
        training = to_samples(p)
        holdout = to_samples(h)
        assert list(training)==list(holdout)
        assert all(v in [0,2,3,6] for x in [h,p] for row in x["rows"] for v in row["utilities"]), "frontier needs interval handling"
        assert all(len(v)==n for v in holdout.values())
        pick = max(training,key=lambda k:sum(training[k]))
        best = max(holdout,key=lambda k:sum(holdout[k]))
        choices = {"pass": "Pass", "aggressive": h["aggressive"], "cautious": h["cautious"], "pilot_pick": pick, "best_tested": best}
        if "guarded" in fixed: choices["guarded"] = h["guarded"]
        for k in fixed:
            paired[k].append([(v-b)/6 for v,b in zip(holdout[choices[k]],holdout["Pass"])])
            differing[k] += choices[k] != "Pass"
        row = dict(game=game,race=race,seat1_policy=rivals,cash=h["cash"],debt=h["debt"],pot=h["pot"],shares=",".join(map(str,h["shares"])))
        for key,arm in choices.items():
            win = statistics.mean(holdout[arm])/6
            means[key].append(win)
            row[key]=arm
            row[key+"_rate"]=win
        csvrows.append(row)
        for a in h["rows"]:
            y=a["utilities"]
            ds=[(v-b)/6 for v,b in zip(y,holdout["Pass"])]
            action_rows.append(dict(game=game,race=race,rivals=rivals,arm=a["name"],moves=a["actions"],
                                    cash_after=a["cash_after"],debt_after=a["debt_after"],win=sum(y)/(6*n),
                                    delta_pp=100*statistics.mean(ds),paired_se_pp=100*statistics.stdev(ds)/math.sqrt(n)))
    write_csv(PROTOCOL+"-states.csv",csvrows)
    write_csv(PROTOCOL+"-actions.csv",action_rows)
    means={k:statistics.mean(v) for k,v in means.items()}
    N = n*len(CASES)
    gains = {k:v-means["pass"] for k,v in means.items()}
    menus = [len(by_key[(*state,"holdout")]["rows"]) for state in CASES]
    # 0.04 across the two tails of the prespecified pooled policy gains.
    # 0.01 across all state-action one-sided upper bounds.
    fixed_bands = {}
    for k in fixed:
        ys = [statistics.mean(column) for column in zip(*paired[k])]
        support = differing[k]/len(CASES)
        alpha = .04/(2*len(fixed))
        fixed_bands[k] = [lower_mean(ys,support,alpha),-lower_mean([-v for v in ys],support,alpha)]
    individual_alpha = .01/(sum(menus)-len(CASES))
    best_upper = []
    for g,r,rival in CASES:
        panel=by_key[g,r,rival,"holdout"]
        ref=panel["rows"][0]["utilities"]
        assert panel["rows"][0]["name"]=="Pass"
        highs = [0]
        for a in panel["rows"][1:]:
            negative_diffs = [(b-v)/6 for b,v in zip(ref,a["utilities"])]
            highs.append(-lower_mean(negative_diffs,1,individual_alpha))
        best_upper.append(max(highs))
    lower_best = max(0,*[fixed_bands[k][0] for k in fixed])
    upper_best = statistics.mean(best_upper)
    result = dict(states=len(CASES),trials_per_state=n,holdout_paths=sum(menus)*n,
                  pilot_paths=sum(menus)*64,pool="equal weight per selected state",
                  rates=means,gains=gains,simultaneous_fixed_gain_intervals=fixed_bands,
                  population_best_tested_gain_interval=[lower_best,upper_best],retention={})
    for rule in [k for k in fixed if k != "pilot_pick"]:
        g, (low,high) = gains[rule], fixed_bands[rule]
        lo = low/upper_best if low>=0 else (low/lower_best if lower_best>0 else None)
        hi = min(1,high/lower_best) if high>=0 and lower_best>0 else (1 if high>=0 else high/upper_best)
        result["retention"][rule] = dict(vs_holdout_best=g/gains["best_tested"],
                                         vs_independent_lookup=g/gains["pilot_pick"],
                                         simultaneous_interval_vs_true_best=[lo,hi])
    (OUT/(PROTOCOL+"-summary.json")).write_text(json.dumps(result,indent=2)+"\n")
    print(json.dumps(result,indent=2))


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--binary",type=Path)
    p.add_argument("--validation",action="store_true")
    args=p.parse_args()
    if args.validation:
        PROTOCOL = "simple-management-validation"
        RAW = OUT / (PROTOCOL+"-samples.json.gz")
        CASES = VALIDATION
        BLOCKS = [("pilot", 43002109, 64), ("holdout", 91234871, 512)]
    summarize(sample(args.binary.resolve()) if args.binary else json.loads(gzip.decompress(RAW.read_bytes())))
