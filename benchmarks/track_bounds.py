"""Run the compiled Roc forward DP and check shallow exact representational equivalence."""
import argparse
import csv
import json
import tempfile
from pathlib import Path

from native_measure import measure


def cases():
    for mode in ["physical", "grouped", "queue", "prefix"]:
        yield 4, 120000, mode
    for mode in ["grouped", "queue", "prefix"]:
        yield 12, 1000, mode
    for width in [100, 1000, 10000, 30000]:
        yield 20, width, "prefix"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("executable", type=Path)
    parser.add_argument("--output", type=Path, default=Path(__file__).with_name("track-bounds.csv"))
    args = parser.parse_args()
    rows = []
    baseline = None
    for depth, width, mode in cases():
        text = f"{depth} {width} {mode}\n0 1 base\nFigaro\nCaruso\nTristan\n"
        with tempfile.NamedTemporaryFile(mode="w") as src:
            src.write(text)
            src.flush()
            out, elapsed, cpu, peak = measure(args.executable.resolve(), ["track-bound", src.name])
        x = json.loads(out)
        wins = list(map(int, x["won"]))
        total, unknown = map(int, [x["units"], x["unresolved"]])
        assert sum(wins) + unknown + int(x["abandoned"]) == total
        if depth == 4:
            assert x["dropped_cells"] == 0
            if baseline is None:
                baseline = wins, unknown
            assert (wins, unknown) == baseline
        r = dict(mode=mode, depth=depth, width=width, units=total, p0_mass=wins[0], p1_mass=wins[1], p2_mass=wins[2],
                 abandoned=x["abandoned"], unresolved=unknown, expanded=x["expanded"], arcs=x["arcs"], merges=x["merges"],
                 dropped_cells=x["dropped_cells"], peak_layer=x["peak_layer"], wall_s=f"{elapsed:.6f}", cpu_s=f"{cpu:.6f}", peak_KiB=peak)
        rows.append(r)
        print(depth, width, mode, f"resolved {(total-unknown)/total:.4%}, wall {elapsed:.2f}s", flush=True)
        with args.output.open("w") as dest:
            writer = csv.DictWriter(dest, fieldnames=r)
            writer.writeheader()
            writer.writerows(rows)


if __name__ == "__main__":
    main()
