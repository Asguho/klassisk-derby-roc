"""Drive the Roc financial-game simulator on prespecified disjoint seed blocks."""
import argparse
import json
import os
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def measure(exe, tmp, count, seed, profile, odds):
    state = tmp / 'trials.txt'
    state.write_text(f'{count}\ngame {seed} 0 {odds}\npolicies {profile} cash horses\n')
    output = tmp / 'result.json'
    with output.open('wb') as stream:
        start = time.perf_counter()
        child = subprocess.Popen([exe,'trials',state],stdout=stream)
        _, code, ru = os.wait4(child.pid,0)
        child.returncode = os.waitstatus_to_exitcode(code)
    if child.returncode:
        raise RuntimeError(child.returncode)
    return {'wall_s':time.perf_counter()-start,'cpu_s':ru.ru_utime+ru.ru_stime,
            'rss_kib':ru.ru_maxrss,'result':json.loads(output.read_text())}

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('binary',type=Path)
    p.add_argument('--train',type=int,default=128)
    p.add_argument('--holdout',type=int,default=512)
    p.add_argument('--file',type=Path,default=ROOT/'benchmarks'/'policy-trials.jsonl')
    a = p.parse_args()
    exe = a.binary.resolve()
    with tempfile.TemporaryDirectory() as temp, a.file.open('w') as checkpoint:
        tmp = Path(temp)
        def run(stage, n, seed, actor, odds):
            v = measure(exe,tmp,n,seed,actor,odds)
            data = v['result']
            print(json.dumps({'stage':stage,**v}),file=checkpoint,flush=True)
            print(stage, actor, odds, data['utility_sixths_resolved'], data['frontier'], f"{v['wall_s']:.3f}s",flush=True)
            return data['utility_sixths_resolved'][0] # lower sample utility with unresolved = 0
        candidates = ['cash','horses','shares','adaptive']
        training = [(run('selection', a.train, 170000, act, '2'),act) for act in candidates]
        chosen = max(training, key=lambda x:x[0])[1]
        for actor in dict.fromkeys([chosen,'cash','shares','adaptive']):
            run('holdout', a.holdout, 290000, actor, '2')
        for odds in ['strict','1']:
            run('sensitivity', a.holdout, 410000, chosen, odds)
if __name__ == '__main__':
    main()
