"""Swap two stables' purchases in otherwise identical Roc track lineups."""
import csv
from fractions import Fraction
import itertools
import math
from pathlib import Path

root = Path(__file__).resolve().parent
groups = [
    ("Figaro", "Caruso", "Tristan", "Rigoletto", "Isolde"),
    ("Rusch", "Comet", "Vitesse", "Rapid", "Orkan"),
    ("Rose Room", "Solitude", "Sweet Sue", "Avalon", "Whispering"),
    ("Aldebaran", "Rigel", "Cassiopeja", "Pollux", "Castor"),
]
cells = {}
for fname, denominator, flag in [
    ("opening-census/resolved.csv", "units", "exact"),
    ("horse-comparison-orders.csv", "trials", "sampled"),
]:
    with (root / fname).open() as src:
        for r in csv.DictReader(src):
            if flag == "sampled" and r["arm"] != "peer":
                continue
            assert int(r.get("unresolved",r.get("censored",0))) == 0
            order=tuple(r[f"slot{i}"] for i in range(3))
            total=int(r[denominator])
            assert sum(int(r[f"win{i}"]) for i in range(3))+int(r["abandoned"])==total
            assert order not in cells
            cells[order]=tuple(Fraction(int(r[f"win{i}"]),total) for i in range(3))
assert len(cells)==240
records=[]
for age,group in enumerate(groups,2):
    for a,b in itertools.combinations(group,2):
        snapshots=[]
        for c in group:
            if c in (a,b):
                continue
            for order in itertools.permutations((a,b,c)):
                seat=order.index(a)
                alternate=tuple({a:b,b:a}.get(x,x) for x in order)
                snapshots.append((cells[order][seat],cells[alternate][seat]))
        va,vb=[sum(v,Fraction(0))/len(snapshots) for v in zip(*snapshots)]
        diff=[x-y for x,y in snapshots]
        # In a balanced design, reindexing the 18 alternate orders shows
        # that the mean difference is the mean of (I_A - I_B) within
        # the 18 original independent race streams. Range [-1,1].
        halfwidth=0 if age==2 else 100*math.sqrt(2*math.log(2*30/.05)/(18*16384))
        records.append(dict(age=age,choose=a,fallback=b,orders=18,
            win_primary_pct=float(100*va),win_fallback_pct=float(100*vb),
            advantage_pp=float(100*(va-vb)),min_fixed_lineup_pp=float(100*min(diff)),
            max_fixed_lineup_pp=float(100*max(diff)),simultaneous_sampling_radius_pp=halfwidth))
with (root/"purchase-substitutes.csv").open("w") as out:
    w=csv.DictWriter(out,records[0]);w.writeheader();w.writerows(records)
for row in records:
    if (row['choose'],row['fallback']) in [('Figaro','Caruso'),('Rusch','Comet'),('Rose Room','Solitude'),('Rose Room','Avalon'),('Rose Room','Whispering'),('Aldebaran','Rigel')]:
        print(row['choose'],row['fallback'],*[round(row[k],2) for k in ['win_primary_pct','win_fallback_pct','advantage_pp','min_fixed_lineup_pp','max_fixed_lineup_pp','simultaneous_sampling_radius_pp']])
