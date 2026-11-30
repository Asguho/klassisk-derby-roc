"""Enumerate all ordered age-two duels. Store every exact or bounded result and checkpoint refinements."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import itertools
import json
from math import factorial
from pathlib import Path
import tempfile

from native_measure import measure


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("exe", type=Path)
    parser.add_argument("--output", type=Path, default=Path(__file__).with_name("duels"))
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--pair", nargs=2, help="Restrict the study to a single order.")
    parser.add_argument("--joint", action="store_true", help="Retain joint physical outcomes.")
    parser.add_argument("--width", type=int, default=600000)
    parser.add_argument("--sample", type=int, default=0)
    parser.add_argument("--first-strata", action="store_true", help="Solve independent first Galop branches.")
    parser.add_argument("--profile", default="base")
    parser.add_argument("--first", nargs="+", type=int, help="Refine these first-card strata only.")
    args = parser.parse_args()
    lineup = ["Figaro", "Caruso", "Rigoletto", "Isolde", "Tristan"]
    orders = [tuple(args.pair)] if args.pair else list(itertools.permutations(lineup, 2))
    prefix = [(), (1,), (6,), (7,), (8,), (9,), (10,), (11,), (12,), (15,), (16,), (17,), (18,), (19,), (20,)] if args.first_strata else [()]
    if args.first:
        prefix = [(n,) for n in args.first]
    if args.sample and (args.first_strata or args.first):
        parser.error("Supply samples or exact strata")
    args.output.mkdir(parents=True, exist_ok=True)

    def run(task):
        pair, p = task
        i = list(itertools.permutations(lineup,2)).index(pair)
        horizon = 19-len(p)
        method = "joint" if args.joint else "winner"
        header = f"{horizon} {args.width}" + (" joint" if args.joint else "")
        if args.profile != "base":
            header += " " + args.profile
        if args.sample:
            method = f"sample{args.sample}"
            header = f"sample {20231123+i*1000003} {args.sample}"
        text = "\n".join([header, *pair] + ([" ".join(map(str,p))] if p else [])) + "\n"
        stem = "-".join(pair) + "-" + method + ("" if args.sample else str(args.width))
        if args.profile != "base":
            stem += "-" + args.profile
        if p:
            stem += "-first" + "_".join(map(str,p))
        target = args.output / (stem+".json")
        with tempfile.NamedTemporaryFile(mode="w") as src:
            src.write(text)
            src.flush()
            output,wall,cpu,rss = measure(args.exe.resolve(),["duel",src.name])
        data = json.loads(output)
        if args.sample:
            assert sum(data["wins"])+data["abandoned"]+data["censored"] == args.sample
        else:
            total = factorial(20-len(p))
            assert int(data["units"]) == total and sum(map(int,data["won"]))+int(data["abandoned"])+int(data["unresolved"]) == total
            if args.joint:
                assert sum(int(row["mass"]) for row in data["joint"]) == total-int(data["unresolved"])
        data.update(wall_s=wall,cpu_s=cpu,peak_KiB=rss,request=text)
        tmp = target.with_suffix(".tmp")
        tmp.write_text(json.dumps(data, separators=(",", ":"))+"\n")
        tmp.replace(target)
        print(stem,data["status"],f"{wall:.2f}s",flush=True)
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        list(pool.map(run,itertools.product(orders,prefix)))


if __name__ == "__main__":
    main()
