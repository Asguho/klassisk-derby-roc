#!/usr/bin/env python3
"""Verify exact favorable draw counts and graph dimensions for fixed horizons."""
import csv
import itertools
import math
import sys
from pathlib import Path
import subprocess
import tempfile

from native_measure import measure

root = Path(__file__).resolve().parents[1]
writer = csv.writer(sys.stdout, lineterminator="\n")
dimensions = {"physical": [1] * 20, "effects": [5, 3] + [1] * 12, "observable": [17, 3]}


def memo_nodes(name, depth):
    # Coefficients of product_i (1 + x + ... + x^copies) count all vectors.
    counts = [1] + [0] * depth
    for copies in dimensions[name]:
        counts = [sum(counts[d-j] for j in range(min(d, copies)+1)) for d in range(depth+1)]
    return sum(counts)


def tree_nodes(name, depth):
    # Insert j identical cards of one group at j out of d positions.
    counts = [1] + [0] * depth
    for copies in dimensions[name]:
        counts = [sum(math.comb(d, j)*counts[d-j] for j in range(min(d, copies)+1))
                  for d in range(depth+1)]
    return sum(counts)


with tempfile.TemporaryDirectory() as work:
    exe = str(Path(work) / "graph")
    source = root / "benchmarks/DeckGraph.roc"
    subprocess.run([root / "scripts/roc", "test", source], check=True, stdout=sys.stderr)
    subprocess.run([root / "scripts/roc", "build", "--opt=speed", f"--output={exe}", source],
                   check=True, stdout=sys.stderr)
    writer.writerow(["draws", "representation", "search", "favorable", "total", "evaluations",
                     "cache_hits", "transitions", "wall_seconds", "cpu_seconds",
                     "sampled_peak_rss_kib"])
    for depth, kind, mode in itertools.product([2, 4, 5, 6, 8, 12, 20], dimensions, ["tree", "memo"]):
        expected_nodes = memo_nodes(kind, depth) if mode == "memo" else tree_nodes(kind, depth)
        if expected_nodes > 40_000_000:
            continue
        line, elapsed, cpu, peak = measure(exe, [kind, mode, str(depth)])
        numerator, denominator, evaluated, hits = map(int, line.split(","))
        favorable_sets = 3 * (math.comb(17, depth-2) if depth >= 2 else 0)
        assert numerator == favorable_sets * math.factorial(depth)
        assert denominator == math.perm(20, depth)
        assert evaluated == expected_nodes
        writer.writerow([depth, kind, mode, numerator, denominator, evaluated, hits,
                         evaluated + hits - 1, round(elapsed, 6), round(cpu, 6), peak])
        sys.stdout.flush()
