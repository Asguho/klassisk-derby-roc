"""Three-seat unilateral policy comparisons on a shared disjoint seed block."""
import json
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
binary = Path(sys.argv[1]).resolve()
count = int(sys.argv[2]) if len(sys.argv) > 2 else 256
seed = 590000
with tempfile.TemporaryDirectory() as work, (ROOT/'benchmarks'/'unilateral.jsonl').open('w') as out:
    file = Path(work)/'state'
    runs = [('symmetric', ['adaptive']*3)]
    for seat in range(3):
        for choice in ['shares','cash']:
            policies = ['adaptive']*3
            policies[seat] = choice
            runs.append((f'seat{seat}',policies))
    for label, policies in runs:
        file.write_text(f'{count}\ngame {seed} 0 2\npolicies ' + ' '.join(policies) + '\n')
        t = time.perf_counter()
        result = json.loads(subprocess.check_output([binary,'trials',file]))
        print(json.dumps(dict(label=label,wall_s=time.perf_counter()-t,result=result)),file=out,flush=True)
        print(label, policies,result['utility_sixths_resolved'],result['frontier'],flush=True)
