"""Checkpoint independent first-Galop strata and combine exact integer mass bounds."""
import argparse
import hashlib
import json
import math
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from native_measure import measure


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("executable", type=Path)
    parser.add_argument("--width", type=int, default=30000)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--output", type=Path, default=Path(__file__).with_name("track-strata"))
    args = parser.parse_args()
    if args.width <= 0 or args.jobs < 1:
        parser.error("Positive width and job count required")
    exe = args.executable.resolve()
    digest = hashlib.sha256(exe.read_bytes()).hexdigest()
    folder = args.output / str(args.width)
    folder.mkdir(parents=True, exist_ok=True)
    kinds = [1,6,7,8,9,10,11,12,15,16,17,18,19,20]

    def one(card):
        path = folder / f"first-{card}.json"
        if path.exists():
            saved = json.loads(path.read_text())
            if saved["executable_sha256"] == digest:
                return saved
        request = f"19 {args.width} prefix {card}\n0 1 base\nFigaro\nCaruso\nTristan\n"
        with tempfile.NamedTemporaryFile(mode="w") as src:
            src.write(request)
            src.flush()
            output, wall, cpu, rss = measure(exe, ["track-bound", src.name])
        packet = json.loads(output)
        assert int(packet["units"]) == math.factorial(19)
        assert packet["branch_weight"] == (5 if card == 1 else 3 if card == 12 else 1)
        entry = dict(result=packet, executable_sha256=digest, width=args.width,
                     wall_s=wall, cpu_s=cpu, peak_KiB=rss)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(entry, sort_keys=True) + "\n")
        tmp.replace(path)
        print(card, round(1 - int(packet["unresolved"])/int(packet["units"]), 5), flush=True)
        return entry

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results = list(pool.map(one,kinds))
    total = math.factorial(20)
    wins, upper = [0]*3, [0]*3
    unknown = 0
    for item in results:
        packet = item["result"]
        mult = packet["branch_weight"]
        unknown += mult * int(packet["unresolved"])
        for i in range(3):
            wins[i] += mult * int(packet["won"][i])
            upper[i] += mult * int(packet["winner_upper"][i])
    abandoned = sum(x["result"]["branch_weight"] * int(x["result"]["abandoned"]) for x in results)
    assert sum(wins)+unknown+abandoned == total
    summary = dict(units=str(total), won=list(map(str,wins)), winner_upper=list(map(str,upper)),
                   unresolved=str(unknown), abandoned=str(abandoned), width_per_stratum=args.width,
                   arcs=sum(r["result"]["arcs"] for r in results), cpu_s=sum(r["cpu_s"] for r in results),
                   largest_worker_RSS_KiB=max(r["peak_KiB"] for r in results))
    (folder/"summary.json").write_text(json.dumps(summary,indent=2)+"\n")
    print(summary)


if __name__ == "__main__":
    main()
