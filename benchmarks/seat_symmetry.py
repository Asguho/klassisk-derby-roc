"""Run the Roc coupled-game assay and save measurements for each profile."""
import argparse
import json
import resource
import subprocess
import time
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("binary", type=Path)
parser.add_argument("--output", type=Path, required=True)
args = parser.parse_args()
exe = args.binary.resolve()
profiles = [
    (27, "shares cash horses", "strict", "absolute"),
    (27, "shares cash horses", "1", "absolute"),
    (27, "cash cash cash", "1", "absolute"),
    (107, "horses horses horses", "1", "absolute"),
    (107, "horses horses horses", "strict", "absolute"),
    (107, "horses horses horses", "strict", "drawer"),
]
rows = []
for seed, policies, odds, invoices in profiles:
    previous = resource.getrusage(resource.RUSAGE_CHILDREN)
    start = time.perf_counter()
    result = subprocess.check_output([exe, str(seed), "0", "180", *policies.split(), odds, invoices])
    elapsed = time.perf_counter() - start
    now = resource.getrusage(resource.RUSAGE_CHILDREN)
    row = json.loads(result)
    row["wall_seconds"] = round(elapsed, 3)
    row["cpu_seconds"] = round(now.ru_stime + now.ru_utime - previous.ru_stime - previous.ru_utime, 3)
    assert row["counts"]["pairs"] == 360
    rows.append(row)
args.output.write_text(json.dumps(rows, indent=2, sort_keys=True) + "\n")
