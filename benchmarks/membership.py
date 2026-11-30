#!/usr/bin/env python3
"""Run the native Roc lookup microbenchmark. Emit per-process measurements in CSV."""
import argparse
import csv
from pathlib import Path
import subprocess
import sys
import tempfile
from native_measure import measure

root = Path(__file__).resolve().parents[1]
args = argparse.ArgumentParser()
args.add_argument("--iterations", type=int, default=32_000_000)
args.add_argument("--repetitions", type=int, default=5)
options = args.parse_args()
if options.iterations <= 0 or options.repetitions <= 0:
    args.error("iterations and repetitions must be positive")
fields = {2, 6, 12, 17, 22, 27}
cycles, remainder = divmod(options.iterations, 32)
expected = cycles * 6 + sum((13 * k) % 32 in fields for k in range(1, remainder + 1))
writer = csv.writer(sys.stdout, lineterminator="\n")
modes = ["list", "dense", "set", "mask"]
with tempfile.TemporaryDirectory() as work:
    exe = str(Path(work) / "membership")
    subprocess.run([root / "scripts/roc", "test", root / "benchmarks/Membership.roc"],
                   check=True, stdout=sys.stderr)
    subprocess.run([root / "scripts/roc", "build", "--opt=speed", f"--output={exe}",
                    root / "benchmarks/Membership.roc"], check=True, stdout=sys.stderr)
    writer.writerow(["run", "mode", "lookups", "hits", "wall_seconds", "cpu_seconds",
                     "sampled_peak_rss_kib", "lookups_per_second"])
    for run in range(options.repetitions):
        for offset in range(4):
            mode = modes[(run + offset) % 4]
            output, elapsed, cpu, peak = measure(exe, [mode, str(options.iterations)])
            if output != str(expected):
                raise RuntimeError(f"incorrect result in {mode}")
            writer.writerow([run + 1, mode, options.iterations, expected, round(elapsed, 6),
                             round(cpu, 6), peak, round(options.iterations / elapsed)])
