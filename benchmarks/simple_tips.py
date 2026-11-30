"""Evaluate fixed last-straight shortcuts against Roc's exact two-action values."""
import csv
from fractions import Fraction as F
import gzip
import math
import statistics
import json
from pathlib import Path

root = Path(__file__).resolve().parent
rows = list(csv.DictReader((root / "simple-tips.csv").open()))
assert [int(r["id"]) for r in rows] == list(range(1024, 2048))
def evaluate(subset, policy):
    pass_total = opt_total = rule_total = 0
    regret = []
    mistakes = ties = 0
    for r in subset:
        den = 6 * int(r["mass"])
        a,b = [F(int(r[k]), den) for k in ("pass_u", "take_u")]
        aw,bw = [int(r[k]) for k in ("pass_w", "take_w")]
        if policy == "pass":
            take = False
        elif policy == "take":
            take = True
        elif policy == "exact_cash":  # deliberately generous cash-only comparator
            take = bw > aw
        else:
            take = bool(int(r[policy]))
        value = b if take else a
        best = max(a,b)
        pass_total += a
        rule_total += value
        opt_total += best
        regret.append(best-value)
        mistakes += best > value
        ties += (a == b and (bw if take else aw) < max(aw,bw))
    n=len(subset)
    return dict(cases=n, primary_errors=mistakes, secondary_errors_on_primary_ties=ties,
                pass_pct=float(100*pass_total/n), rule_pct=float(100*rule_total/n),
                optimal_pct=float(100*opt_total/n), mean_regret_pp=float(100*sum(regret)/n),
                worst_regret_pp=float(100*max(regret)), gain_retained_pct=float(100*(rule_total-pass_total)/(opt_total-pass_total)))
output = {c: {p: evaluate([r for r in rows if c=="all" or c==r["cohort"]],p)
              for p in ("pass","take","exact_cash", "depth0","depth1","depth2","depth3")}
          for c in ("all","crossing","broad","tie")}
(root/"simple-tips.json").write_text(json.dumps(output, indent=2)+"\n")
for p, stats in output["all"].items():
    print(p, " ".join(f"{k}={v:.3f}" for k,v in stats.items()))

with gzip.open(root/"simple-tips-replication.csv.gz", "rt") as f:
    replication=list(csv.DictReader(f))
assert [int(r["id"]) for r in replication] == list(range(60000, 68192))
replica={p:evaluate(replication,p) for p in ("pass","take","depth0","depth1","depth2","depth3")}
# One preselected test using an independent replication bank, stratified
# by the generator's margin design. Each margin lies between -1 and +0.1.
lower=0.0
for cohort in ("crossing","broad","tie"):
    margins=[]
    for row in replication:
        if row["cohort"]!=cohort: continue
        den=6*int(row["mass"])
        a,b=[int(row[k])/den for k in ("pass_u","take_u")]
        v=b if int(row["depth2"]) else a
        margins.append(v - .9*max(a,b) - .1*a)
    n=len(margins)
    logterm=math.log(2/(.05/3))
    penalty=math.sqrt(2*statistics.variance(margins)*logterm/n)+7*1.1*logterm/(3*(n-1))
    lower+=n/len(replication)*(statistics.mean(margins)-penalty)
replica["depth2"]["one_sided_95_lower_margin_vs_90_pp"]=100*lower
(root/"simple-tips-replication.json").write_text(json.dumps(replica,indent=2)+"\n")
print("replication", json.dumps(replica["depth2"]), "depth3", replica["depth3"])
