"""Check whether the official unmarked payout can affect a reachable recommendation."""
from fractions import Fraction
from pathlib import Path
import json
import subprocess
import sys
import tempfile

exe = Path(sys.argv[1]).resolve()
out = Path(sys.argv[2]) if len(sys.argv)>2 else Path(__file__).resolve().parent/"reached-ruling.jsonl"
with tempfile.TemporaryDirectory() as tmp, out.open("w") as stream:
    path = Path(tmp)/"witness"
    for seed, step in [(245,50),(443,39)]:
        reference = None
        for mult in ("strict",0,1,2,3,5,10,12,13,14,15,20):
            path.write_text(f"checkpoint {step} 30 30000 verify\ngame {seed} 0 {mult}\npolicies shares cash horses\n")
            state = json.loads(subprocess.check_output([exe,"played-final",path]))
            public = [state["checkpoint"],state["opening_through_entry"],state["observed_final_events"]]
            if reference is None:
                reference = public
            assert reference == public
            root=state["exact_check"]
            actor=root.get("root_actor")
            options=[]
            for option in state["alternatives"]:
                v=option["solution"]
                d=int(v["denominator"])
                def get(key):
                    return [str(Fraction(int(n),d)) for n in v[key]] if v[key] is not None else None
                options.append(dict(action=option["action"],lower=get("win_lower_numerators"),upper=get("win_upper_numerators"),
                    wealth_lower=get("expected_wealth_lower_kr_numerators"),wealth_upper=get("expected_wealth_upper_kr_numerators")))
            print(json.dumps(dict(seed=seed,offset=step,unmarked=mult,exact=root,options=options)),file=stream,flush=True)
            print(seed,mult,root.get('root_action'),actor,[(x['action'],x['lower'][actor],x['wealth_lower'][actor]) for x in options] if actor is not None else "",flush=True)
