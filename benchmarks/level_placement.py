"""Paired sensitivity to scoring tied second and third runners in next-move order."""
from collections import Counter
import argparse
import json
from pathlib import Path
import tempfile

from native_measure import measure


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("exe",type=Path)
    p.add_argument("--trials",type=int,default=100000)
    p.add_argument("--output",type=Path,default=Path(__file__).with_name("level-placement.json"))
    args=p.parse_args()
    rows=[]
    for seed,names in [(20231123,["Figaro","Caruso","Tristan"]),(20231124,["Figaro","Rose Room","Castor"])]:
        standings=[]
        observables=[]
        for profile in ["base","next-placement"]:
            request="\n".join([f"{seed} {args.trials} {profile}",*names])+"\n"
            with tempfile.NamedTemporaryFile(mode="w") as f:
                f.write(request);f.flush()
                raw,wall,cpu,rss=measure(args.exe.resolve(),["simulate",f.name])
            s=json.loads(raw)
            second=Counter()
            core=Counter()
            for record in s["joint"]:
                o,n=record["outcome"],record["count"]
                if o["status"]=="won":
                    second[o["runner_up"]]+=n
                    core[(o["winner"],o["gross_odds"],o["round"],tuple(o["lame"]),tuple(o["disqualified"]))]+=n
                else:
                    assert o["status"]=="abandoned"
                    core[("abandoned",)]+=n
            standings.append(second)
            observables.append(core)
        assert observables[0]==observables[1]
        # With three runners, only slot 1's victory and a tie of 0 and 2 can
        # change any rank. Every such change moves the runner-up from 0 to 2.
        changed=standings[0][names[0]]-standings[1][names[0]]
        assert changed==standings[1][names[2]]-standings[0][names[2]] and changed>=0
        rows.append(dict(names=names,seed=seed,n=args.trials,second_place_changed=changed,
                         base_second=[standings[0][n] for n in names],cyclic_second=[standings[1][n] for n in names]))
    args.output.write_text(json.dumps(rows,indent=2)+"\n")
    print(rows)
