"""Plot certified decision intervals and a rule-sensitive public position."""
import json
from fractions import Fraction
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
from matplotlib import pyplot as plt
from matplotlib.ticker import PercentFormatter

root = Path(__file__).resolve().parents[1]
case = json.loads((root/"benchmarks/played-final.json").read_text())
rulings = [r for r in map(json.loads,(root/"benchmarks/reached-ruling.jsonl").read_text().splitlines())
           if r['seed']==245 and isinstance(r['unmarked'],int)]
fig, (left,right) = plt.subplots(1,2,figsize=(10.6,3.8),layout="constrained",
                                gridspec_kw={"width_ratios":[1,1.25]})
for y,(a,color) in enumerate(zip(case['alternatives'],['#b65c2e','#146754'])):
    v=a['solution']
    lo,hi=(float(Fraction(int(v[k][2]),int(v['denominator']))) for k in ('win_lower_numerators','win_upper_numerators'))
    left.plot([lo,hi],[y,y],lw=7,color=color,solid_capstyle='round')
    left.text((lo+hi)/2,y+0.17,f'{lo:.1%}–{hi:.1%}',ha='center',color=color)
left.set_yticks([0,1],['Caruso first','Tristan first'])
left.set_ylim(-0.4,1.6)
left.set_xlim(-.03,1.03)
left.xaxis.set_major_formatter(PercentFormatter(1,decimals=0))
left.set_xlabel("Seat 2's probability of winning the game")
left.set_title('Horse order with unresolved odds',loc='left',weight='bold')
for i,(label,marker,color) in enumerate([('Pass','o','#586773'),('Buy black tip','x','#aa492d')]):
    q=[r['unmarked'] for r in rulings]
    w=[float(Fraction(r['options'][i]['lower'][1])) for r in rulings]
    right.scatter(q,w,marker=marker,label=label,s=54,color=color,zorder=3)
right.set_xlim(-1,21)
right.set_xticks([0,5,10,13,15,20])
right.set_ylim(-.03,1.1)
right.yaxis.set_major_formatter(PercentFormatter(1,decimals=0))
right.set_ylabel("Seat 1's probability of winning the game")
right.set_xlabel("Assumed gross multiplier for an absent runner-up")
right.set_title('Black-tip decision in a different game',loc='left',weight='bold')
right.legend(loc='center left',frameon=False)
for ax in (left,right):
    ax.spines[['top','right']].set_visible(False)
    ax.grid(axis='x' if ax is left else 'y',alpha=.22)
out=root/'research/figures/reached-decisions.png'
out.parent.mkdir(exist_ok=True)
fig.savefig(out,dpi=180)
