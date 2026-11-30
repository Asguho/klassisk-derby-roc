"""Brute-force differential of every root betting choice in small high-mass fixtures."""
from itertools import product
import json
from pathlib import Path
import subprocess
from tempfile import NamedTemporaryFile
from math import factorial

ROOT=Path(__file__).resolve().parents[1]
CHIPS=(100,200,500,1000)


def verify(colors,cash,rows):
    bets=[[b for b in product(range(-1,colors),repeat=4)
           if sum(w for w,c in zip(CHIPS,b) if c>=0)<=limit] for limit in cash]
    def payoff(actions):
        wins=[0]*3
        ev=[0]*3
        for mass,col,odds,*base in rows:
            marks=[base[i]+(0 if col==-1 else sum(w*(odds*(dest==col)-(dest>=0)) for w,dest in zip(CHIPS,b)))
                   for i,b in enumerate(actions)]
            top=max(marks)
            for i,w in enumerate(marks):
                ev[i]+=mass*w
                if w==top:
                    wins[i]+=6//marks.count(top)*mass
        return {"chips":list(map(list,actions)),"win_numerators":wins,"wealth_numerators":ev}
    def favorite(choices,seat):
        return max(choices,key=lambda r:(r["win_numerators"][seat],r["wealth_numerators"][seat]))
    root=[favorite([favorite([payoff((a,b,c)) for c in bets[2]],2) for b in bets[1]],1) for a in bets[0]]
    lines=[str(colors)," ".join(map(str,cash)),*[" ".join(map(str,r)) for r in rows]]
    with NamedTemporaryFile("w") as f:
        f.write("\n".join(lines))
        f.flush()
        out=json.loads(subprocess.check_output([ROOT/".build/joint-bets",f.name]))
    assert out["root_actions_with_optimal_replies"]==root and out["optimal"]==favorite(root,0)
    assert int(out["win_denominator"])==6*sum(r[0] for r in rows)
    return len(root)


if __name__=="__main__":
    n=factorial(20)
    cases = [(1,[1800,500,200],[(n//2,0,2,700,900,200),(n//2-1,0,0,0,0,0),(1,-1,0,500,500,500)]),
             (3,[300,200,350],[(n//3,0,0,0,0,0),(n//3,1,5,200,100,300),(n//3,2,20,-100,100,300)])]
    print("Independent optimum and all root replies matched in",sum(verify(*k) for k in cases),"root actions.")
