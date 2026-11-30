"""Checkpoint the 60 ordered age-two lineups, with hard layer guards and additive mass bounds."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import csv
import itertools
import json
import math
from pathlib import Path
import tempfile
import threading

from native_measure import measure


NAMES = ["Figaro","Caruso","Tristan","Isolde","Rigoletto"]


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("executable",type=Path)
    parser.add_argument("--jobs",type=int,default=2)
    parser.add_argument("--cap",type=int,default=25000000)
    parser.add_argument("--output",type=Path,default=Path(__file__).with_name("opening-census"))
    parser.add_argument("--prefixes",action="store_true",help="Partition the first named lineup by physical Galop effect")
    parser.add_argument("--reverse",action="store_true",help="Process last openings first when resuming in parallel")
    parser.add_argument("--order",nargs=3,help="Restrict to one lineup")
    args=parser.parse_args()
    args.output.mkdir(exist_ok=True,parents=True)
    lock=threading.Lock()
    orders=[tuple(args.order)] if args.order else list(itertools.permutations(NAMES,3))
    kinds=[1,6,7,8,9,10,11,12,15,16,17,18,19,20] if args.prefixes else [None]

    def run(case):
        lineup,first=case
        limit=20 if first is None else 19
        stem="-".join(lineup)+(f"-first{first}" if first is not None else "")
        path=args.output/(stem+f"-cap{args.cap}.json")
        request="\n".join([f"{limit} {args.cap}",*lineup]+([] if first is None else [str(first)]))+"\n"
        if path.exists():
            entry=json.loads(path.read_text())
            if entry.get("request")==request:
                return entry
        with tempfile.NamedTemporaryFile(mode="w") as f:
            f.write(request);f.flush()
            raw,wall,cpu,rss=measure(args.executable.resolve(),["track-factor",f.name])
        r=json.loads(raw)
        n=int(r["units"]); wins=list(map(int,r["won_and_abandoned"]));unknown=int(r["open"])
        assert n==math.factorial(limit) and sum(wins)+unknown==n
        r.update(wall_s=wall,cpu_s=cpu,peak_KiB=rss,request=request,lineup=lineup,first=first,cap=args.cap)
        tmp=path.with_suffix(".tmp");tmp.write_text(json.dumps(r,indent=2)+"\n");tmp.replace(path)
        with lock:
            print(stem,("exact" if not unknown else f"resolved {(1-unknown/n):.5%}"),f"{cpu:.1f} CPU s",flush=True)
        return r

    cases = list(itertools.product(orders,kinds))
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results=list(pool.map(run,reversed(cases) if args.reverse else cases))
    if args.reverse:
        results.reverse()
    if args.prefixes:
        for names in orders:
            rows=[x for x in results if tuple(x.get("lineup",[]))==names]
            mass=[sum(x["multiplicity"]*int(x["won_and_abandoned"][i]) for x in rows) for i in range(4)]
            open_mass=sum(x["multiplicity"]*int(x["open"]) for x in rows)
            assert sum(mass)+open_mass == math.factorial(20)
            (args.output/("-".join(names)+"-aggregate.json")).write_text(json.dumps(dict(wins=mass,open=open_mass,units=math.factorial(20)))+"\n")
    else:
        dest=args.output/"ordered-results.csv"
        with dest.open("w") as fp:
            w=csv.writer(fp);w.writerow(["slot_0","slot_1","slot_2","denominator","wins_0","wins_1","wins_2","abandoned","unresolved","cpu_s","wall_s","peak_KiB"])
            for names,x in zip(orders,results):
                w.writerow([*names,x["units"],*x["won_and_abandoned"],x["open"],x["cpu_s"],x["wall_s"],x["peak_KiB"]])


if __name__=="__main__":
    main()
