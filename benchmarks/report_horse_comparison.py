"""Summarize the Roc matchup trials and the exact age-two census."""
import csv
from collections import Counter
from fractions import Fraction
import itertools
import json
import math
from pathlib import Path
import sys

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

base = Path(__file__).resolve().parent
catalog = json.loads((base.parent/'data/horses.json').read_text())
target = Path(sys.argv[1])
target.mkdir(parents=True, exist_ok=True)
counts, wins = Counter(), Counter()
names = [h['name'] for h in catalog]
ages = {h['name']:h['age'] for h in catalog}
seen = set()
with (base/'horse-comparison-orders.csv').open() as f:
    for r in csv.DictReader(f):
        arm = r['arm']
        trio = tuple(r[f'slot{i}'] for i in range(3))
        assert (arm,trio) not in seen
        seen.add((arm,trio))
        n = int(r['trials'])
        assert n == (256 if arm=='open' else 16384)
        assert sum(int(r[f'win{i}']) for i in range(3)) == n
        assert int(r['censored']) == int(r['abandoned']) == 0
        for i,h in enumerate(trio):
            counts[arm,h] += n
            wins[arm,h] += int(r[f'win{i}'])
orders = list(itertools.permutations(names,3))
assert seen == ({('open',t) for t in orders} | {('peer',t) for t in orders if len({ages[h] for h in t})==1 and ages[t[0]]!=2})
with (base/'opening-census/resolved.csv').open() as f:
    exact_orders=set()
    for r in csv.DictReader(f):
        t=tuple(r[f'slot{i}'] for i in range(3))
        assert t not in exact_orders and r['status']=='exact' and int(r['units']) == math.factorial(20)
        exact_orders.add(t)
        for i,name in enumerate(t):
            wins['peer',name]+=int(r[f'win{i}'])
            counts['peer',name]+=int(r['units'])
    assert exact_orders==set(itertools.permutations([h for h in names if ages[h]==2],3))
results=[]
for h in catalog:
    name=h['name']
    results.append(dict(horse=name,color=h['color'],age=h['age'],initial_price_kr=h['value_kr_0_to_5_wins'][0],
      open_win_percent=float(100*Fraction(wins['open',name],counts['open',name])),
      same_age_win_percent=float(100*Fraction(wins['peer',name],counts['peer',name])),
      open_trials=counts['open',name],same_age_method='exact' if h['age']==2 else 'sampled',
      same_age_trials='' if h['age']==2 else counts['peer',name]))
results.sort(key=lambda r:(r['age'],-r['open_win_percent']))
with (target/'derby-horse-comparison.csv').open('w',newline='') as f:
    w=csv.DictWriter(f,fieldnames=results[0]); w.writeheader(); w.writerows(results)

fig,ax=plt.subplots(figsize=(8.3,10.8))
fig.subplots_adjust(left=0.06,right=0.97,bottom=0.12,top=0.87)
ax.set(xlim=(0,100),ylim=(25.8,-1.2)); ax.axis('off')
fig.text(.06,.95,'Which horses win?',size=24,weight='bold',color='#143d30')
fig.text(.06,.91,'Three-runner races  •  One horse per stable  •  All starting orders weighted equally',size=11)
for x,k,ha in [(0,'Horse','left'),(31,'Color','left'),(62,'Initial price','right'),(80,'Open field','right'),(99,'Same age','right')]:
    ax.text(x,-.65,k,ha=ha,weight='bold',size=10)
y=0
for age in range(2,6):
    ax.axhspan(y-.32,y+.48,color='#e3eee8')
    ax.text(0,y+.16,f'Age {age}',color='#19442e',va='center',size=10,weight='bold')
    y+=1.15
    for r in [r for r in results if r['age']==age]:
        for x,k,ha in [(0,r['horse'],'left'),(31,r['color'],'left'),(62,f"{r['initial_price_kr']:,} kr.",'right'),
                       (80,f"{r['open_win_percent']:.1f}%",'right'),(99,f"{r['same_age_win_percent']:.1f}%",'right')]:
            ax.text(x,y,k,ha=ha,va='center',size=11,color='#18271f')
        y+=1
    y+=.15
fig.text(.06,.087,'Open field draws two opponents from the other 19 horses. Same age draws from the other four.',size=9)
fig.text(.06,.067,'Age-two peer results are exact. Simultaneous 95% sampling margins are ±0.38 percentage points',size=9)
fig.text(.06,.049,'for open fields and ±0.25 for older peer results. Fresh decks, no stars or handicaps, solvent stables.',size=9)
fig.text(.06,.024,'Initial prices assume zero previous wins. The figures measure first place in one race.',size=9)
fig.savefig(target/'derby-horse-comparison.pdf')
print('Rows checked:',len(seen),len(exact_orders),len(results))
for r in results: print(r['age'],r['horse'],round(r['open_win_percent'],1),round(r['same_age_win_percent'],1))
