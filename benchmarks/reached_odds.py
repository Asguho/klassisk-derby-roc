"""Hold a reachable public history fixed while varying the unmarked payout."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("binary", type=Path)
p.add_argument("scan", type=Path)
p.add_argument("out", type=Path)
p.add_argument("--nodes",type=int,default=12000)
a = p.parse_args()
with tempfile.TemporaryDirectory() as tmp, a.out.open("w") as out:
    file = Path(tmp)/"cp"
    for raw in a.scan.read_text().splitlines():
        m = json.loads(raw)
        if m["pending"] == "Idle" and "DecideFall" not in m["phase"]:
            continue
        checkpoint = None
        for odds in ["strict",0,1,2,20]:
            file.write_text(f"checkpoint {m['offset']} 30 {a.nodes}\ngame {m['seed']} 0 {odds}\npolicies shares cash horses\n")
            x = json.loads(subprocess.check_output([a.binary.resolve(),"played-final",file]))
            evidence = (x["opening_through_entry"],x["observed_final_events"],x["checkpoint"])
            if checkpoint is None:
                checkpoint = evidence
            assert checkpoint == evidence, "Odds changed the state of the chosen replay prefix"
            s=x["solution"]
            print(json.dumps(dict(seed=m["seed"],offset=m["offset"],odds=odds,action=s["root_action"],
                status=s["status"],lo=s["win_lower_numerators"],hi=s["win_upper_numerators"],
                grid=s["denominator"],visited=s["visited"],rule=s["rule_frontiers"])),file=out,flush=True)
