"""Find and re-solve public checkpoints on reproducible completed prefixes."""
import argparse
import json
import re
import subprocess
import tempfile
from pathlib import Path

p = argparse.ArgumentParser(description=__doc__)
p.add_argument("binary", type=Path)
p.add_argument("--first", type=int, default=1)
p.add_argument("--count", type=int, default=100)
p.add_argument("--window", type=int, default=10)
p.add_argument("--nodes", type=int, default=2000)
p.add_argument("--outside", default="strict")
p.add_argument("--out", type=Path, required=True)
a = p.parse_args()
exe = a.binary.resolve()
with tempfile.TemporaryDirectory() as tmp, a.out.open("w") as rows:
    file = Path(tmp) / "played.game"
    for seed in range(a.first, a.first + a.count):
        cfg = f"game {seed} 0 {a.outside}\npolicies shares cash horses\n"
        def call(offset, depth, nodes):
            file.write_text(f"checkpoint {offset} {depth} {nodes}\n" + cfg)
            return subprocess.run([exe, "played-final", file], capture_output=True, text=True)
        r = call(10000, 0, 1)
        match = re.search(r"Final race prefix ended at step (\d+)", r.stderr)
        if not match:
            if "InvalidRequest" not in r.stderr:
                raise RuntimeError(r.stderr)
            continue
        end = int(match[1])
        for offset in range(max(0,end-a.window),end):
            r = call(offset,0,1)
            if r.returncode:
                raise RuntimeError(r.stderr)
            event = json.loads(r.stdout)["checkpoint"]
            is_choice = event['pending'] != 'Idle' or 'DecideFall' in event['phase']
            if not is_choice and not (event['phase'] == 'Blue(Stretch)' and offset == end-1):
                continue
            r = call(offset,25,a.nodes)
            if r.returncode:
                raise RuntimeError(r.stderr)
            result = json.loads(r.stdout)
            s = result["solution"]
            print(json.dumps(dict(seed=seed, offset=offset, end=end, phase=event["phase"], pending=event['pending'],
                order=[x['horse'] for x in event["positions"]], lower=s['win_lower_numerators'],
                upper=s['win_upper_numerators'], denominator=s['denominator'], status=s['status'],
                action=s['root_action'], visited=s['visited'], rule_cuts=s['rule_frontiers'],
                depths=s['depth_frontiers'], budgets=s['budget_frontiers'])),file=rows,flush=True)
