"""Evaluate the deterministic final-registration certificate in paired tournaments."""
import argparse
import csv
import gzip
import json
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('binary',type=Path)
p.add_argument('--samples',type=int,default=1008,help='seeds per rules profile')
p.add_argument('--output',type=Path,default=root/'benchmarks/entry-policy.csv.gz')
args=p.parse_args()
exe=args.binary.resolve()
def seed_at(i):
    x=0xA73021800000+i
    mask=(1<<64)-1
    x=((x^(x>>30))*0xBF58476D1CE4E5B9)&mask
    x=((x^(x>>27))*0x94D049BB133111EB)&mask
    return x^(x>>31)
with tempfile.TemporaryDirectory() as tmp, gzip.open(args.output,'wt') as rows:
    file=Path(tmp)/'entry.game'
    writer=csv.writer(rows)
    writer.writerow(['odds','seed','seat','certified','baseline','protected','lower_gain_sixths','upper_gain_sixths'])
    for odds in ['strict','2']:
        cnt=improved=0
        for i in range(args.samples):
            seat=i%3
            seed=seed_at(i)
            profiles=['cash']*3
            profiles[(seat+2)%3]='horses'
            def run(policy):
                profiles[seat]=policy
                file.write_text(f'game {seed} 0 {odds}\npolicies ' + ' '.join(profiles)+'\n')
                return json.loads(subprocess.check_output([exe,'play',file]))
            b=run('finish-aware')
            a=run('protect-lead')
            gate=any(e.get('certified_cancellation') and e['seat']==seat for e in a['history'])
            baseline=b.get('utility_sixths',[None]*3)[seat]
            protected=a.get('utility_sixths',[None]*3)[seat]
            if gate:
                cnt+=1
                assert protected==6 and a['history'][-1]['result']=='cancelled'
                lo=0 if baseline is None else 6-baseline
                hi=6 if baseline is None else 6-baseline
                if lo>0:
                    improved+=1
                    if improved==1:
                        witness=root/'data'/f'entry-win-{odds}.game'
                        witness.write_text(file.read_text())
                        print('witness',odds,seed,seat,baseline,protected,flush=True)
            else:
                events = lambda game: [e for e in game['history'] if 'finish_searches' not in e]
                assert events(a)==events(b) and a['status']==b['status'] and baseline==protected
                lo=0
                # A shared earlier frontier can conceal a later registration
                # certificate. A frontier after race-ten entry cannot.
                observed_entry = any(e.get("phase")=="entry" and e.get("race")==10
                                     and e.get("seat")==seat for e in a["history"])
                hi=6 if baseline is None and not observed_entry else 0
            writer.writerow([odds,seed,seat,int(gate),baseline if baseline is not None else '',
                             protected if protected is not None else '',lo,hi])
        print(odds,args.samples,'certified',cnt,'strict sample gains',improved,flush=True)
