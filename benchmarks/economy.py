#!/usr/bin/env python3
"""Build the pinned Roc benchmark and measure each native run."""
import subprocess
import tempfile
from pathlib import Path

from native_measure import measure


def main():
    root = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory() as folder:
        binary = Path(folder) / "study"
        subprocess.run([root / "scripts/roc", "build", "--opt=speed", f"--output={binary}",
                        root / "src/InvestmentBench.roc"], check=True, cwd=root)
        for mode, name, count in [("investment", "final-investment", 32),
                                  ("management", "management-growth", 3)]:
            rows, wall, cpu, rss = measure(binary, [mode, "0"])
            (root / "benchmarks" / f"{name}.csv").write_text(rows + "\n")
            stats = f"scenarios,wall_s,cpu_s,peak_rss_kib\n{count},{wall:.6f},{cpu:.6f},{rss}\n"
            (root / "benchmarks" / f"{name}-timing.csv").write_text(stats)
            print(mode, count, f"{wall:.3f}s elapsed", f"{cpu:.3f}s CPU", f"{rss} KiB peak")
    subprocess.run(["python3", root / "tests/verify_investment.py"], check=True, cwd=root)


if __name__ == "__main__":
    main()
