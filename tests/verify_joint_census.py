"""Audit the durable subset available at invocation time; never extrapolate unfinished grids."""
import gzip
import json
from math import factorial
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ARCHIVE = ROOT/"benchmarks"


def load(path):
    with gzip.open(path,"rt") as file:
        return json.load(file)


def verify():
    horses = {h["name"]:h for h in json.loads((ROOT/"data/horses.json").read_text())}
    verified={}
    for folder in ["joint-track","joint-grid"]:
        exact=0
        cells=0
        paths=list((ARCHIVE/folder/"results").glob("*.json.gz"))
        for path in paths:
            packet=load(path)
            keys=set()
            mass=0
            for row in packet["joint"]:
                key=json.dumps(row["outcome"],sort_keys=True)
                assert key not in keys
                keys.add(key)
                assert int(row["mass"])>0
                mass+=int(row["mass"])
                event=row["outcome"]
                if event["status"]=="won":
                    assert horses[event["winner"]]["color"]==event["color"]
                    assert set(event["placed"])|set(event["lame"])|set(event["disqualified"])==set(packet["order"])
                    if event["runner_up"] is not None:
                        lane=horses[event["runner_up"]]["age"]
                        to_finish=24+4*lane-event["runner_up_field"]
                        assert event["gross_odds"]=={1:20,2:10,3:5,4:4,5:3,6:2}.get(to_finish,0)
                    else:
                        assert event["gross_odds"]==0
            delta=int(packet["unresolved"])
            assert mass+delta==int(packet["units"])==factorial(20)
            assert (packet["status"]=="exact-conditional")== (delta==0)
            exact+=delta==0
            cells+=len(keys)
        verified[folder]=dict(checked=len(paths),exact=exact,joint_cells=cells)
    n=0
    for path in (ARCHIVE/"joint-continuations/bets").glob("*.json.gz"):
        p=load(path)
        roots=p["root_actions_with_optimal_replies"]
        assert len({tuple(r["chips"][0]) for r in roots})==len(roots)==p["seat_action_counts"][0]
        for r in roots:
            assert sum(r["win_numerators"])==int(p["win_denominator"])==6*factorial(20)
            assert all(all(-1<=c<len(p["colors"]) for c in chips) for chips in r["chips"])
        assert max(roots,key=lambda r:(r["win_numerators"][0],r["wealth_numerators"][0]))==p["optimal"]
        n+=1
    verified["betting_tables"]=n
    return verified


if __name__=="__main__":
    print(json.dumps(verify(),indent=2))
