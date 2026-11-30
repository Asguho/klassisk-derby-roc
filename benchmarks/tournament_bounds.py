"""Measure full public search on prefixes of one reached, played-final transcript."""
from argparse import ArgumentParser
from fractions import Fraction
import json
from pathlib import Path
import resource
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]


def measure(binary, deep):
    source = (ROOT / 'data/decision-live-exact.game').read_text().splitlines()
    tasks = [(165,10000),(169,10000),(170,10000),(171,10000),(172,10000),(178,10000),
             (193,100000),(192,100000)]
    if deep:
        tasks += [(191,1000000),(190,1000000),(189,1000000)]
    records = []
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder)/'input.training'
        for n, budget in tasks:
            path.write_text('\n'.join(source[:3+n])+'\n')
            for memo in ([False,True] if n in (190,192,193) else [True]):
                args = [binary, path, '48', str(budget)] + ([] if memo else ['no-memo'])
                before = resource.getrusage(resource.RUSAGE_CHILDREN)
                start = time.monotonic()
                j = json.loads(subprocess.check_output(args))
                wall = time.monotonic()-start
                after = resource.getrusage(resource.RUSAGE_CHILDREN)
                d = int(j['denominator'])
                fraction = lambda n: str(Fraction(int(n),d))
                actions = [{'id':a['id'],'label':a['label'],
                            'actor_lower':fraction(a['win_lower_numerators'][j['seat']]),
                            'actor_upper':fraction(a['win_upper_numerators'][j['seat']])} for a in j['actions']]
                records.append({'prefix_answers': n, 'race':j['race'],'phase':j['phase'],'seat':j['seat'],
                                'node_limit':budget,'depth':48,'memo':memo,'stats':j['stats'],
                                'status':j['status'],'action':j['root_action_id'],
                                'lower':list(map(fraction,j['win_lower_numerators'])),
                                'upper':list(map(fraction,j['win_upper_numerators'])),
                                'actions':actions,'wall_seconds':round(wall,4),
                                'cpu_seconds':round(after.ru_utime+after.ru_stime-before.ru_utime-before.ru_stime,4),
                                'peak_child_rss_kib_so_far':after.ru_maxrss})
                print(n,memo,j['status'],j['root_action_id'],j['stats']['visited'],
                      j['stats']['memo_hits'],round(wall,3),flush=True)
    return records


if __name__=='__main__':
    parser=ArgumentParser(description=__doc__)
    parser.add_argument('binary',type=Path)
    parser.add_argument('output',type=Path)
    parser.add_argument('--deep',action='store_true')
    args=parser.parse_args()
    args.output.write_text(json.dumps(measure(args.binary.resolve(),args.deep),indent=2)+'\n')
