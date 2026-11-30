"""A paired 90%-of-gain check against one named reference on the fresh policy holdout."""
import csv
import gzip
import json
import math
from fractions import Fraction as F
from pathlib import Path
from statistics import mean

root=Path(__file__).resolve().parent
with gzip.open(root/'simple_policy_checklist_games.csv.gz','rt') as f:
    rows=list(csv.DictReader(f))
policies=("split-markers","protect-lead","cash")
profiles=("cash/horses","shares/protect-lead")
scores={(int(r["index"]),r["opponents"],r["policy"]):F(int(r["utility_sixths"]),6) for r in rows}
indices=sorted(set(i for i,p,a in scores))
assert len(indices)==1200 and set(i%3 for i in indices)=={0,1,2}
def bank(p):
    r=[scores[i,p,policies[0]] for i in indices]
    o=[scores[i,p,policies[1]] for i in indices]
    b=[scores[i,p,policies[2]] for i in indices]
    return [(v-y,t-y) for v,t,y in zip(r,o,b)]
banks={p:bank(p) for p in profiles}
banks["equal mixture"]=[tuple((a+b)/2 for a,b in zip(x,y)) for x,y in zip(*(banks[p] for p in profiles))]
def lower(values):
    # Average within each independent set of three consecutive deals (one
    # for each seat). Fixed mixture of valid one-sided e-tests. Allocate
    # the 5% family error budget equally across the three contrasts.
    x=[float(mean(values[i:i+3])) for i in range(0,len(values),3)]
    def log_e(m):
        logs=[sum(math.log1p(k*(v-m)/(1+m)) for v in x) for k in (.0625,.125,.25,.5,.75,.9375)]
        mx=max(logs)
        return mx+math.log(sum(math.exp(z-mx) for z in logs)/len(logs))
    lo,hi=-1.0,1.0
    for _ in range(50):
        m=(lo+hi)/2
        if log_e(m)>math.log(3/.05)+1e-12: lo=m
        else: hi=m
    return lo
results={}
for profile, outcomes in banks.items():
    a,o=map(mean,zip(*outcomes))
    gap=[x-F(9,10)*y for x,y in outcomes]
    results[profile]=dict(gain_over_cash_pp=float(100*a),reference_gain_pp=float(100*o),
                          observed_gain_retention_pct=float(100*a/o),target_margin_pp=float(100*mean(gap)),
                          simultaneous_95_lower_margin_pp=100*lower(gap))
(root/'simple-policy-target.json').write_text(json.dumps(results,indent=2)+'\n')
print(json.dumps(results,indent=2))
