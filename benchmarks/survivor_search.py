"""Run the Roc continuation search only on unresolved sampled boundaries."""
import argparse
import csv
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("cohort", type=Path)
parser.add_argument("--budget", type=int, default=50_000)
parser.add_argument("--binary", default=".build/survivor-search")
args = parser.parse_args()
with args.cohort.open() as stream:
    for row in csv.DictReader(line for line in stream if not line.startswith("#")):
        if row["plan"] == "Unknown":
            command = [args.binary, row["seed"], row["next_race"], str(args.budget)]
            result = json.loads(subprocess.check_output(command))
            result["index"] = int(row["index"])
            print(json.dumps(result, separators=(",", ":")), flush=True)
