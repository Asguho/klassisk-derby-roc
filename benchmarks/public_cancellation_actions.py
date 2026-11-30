#!/usr/bin/env python3
"""Recreate natural final-management public menus and price every first action."""

import csv
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def report(command):
    return json.loads(subprocess.check_output(command, text=True))


def transcript(engine, seed, path, pulse=False):
    lines = ["training 1 1", f"game {seed} 0 0", "policies cash cash cash"]
    while True:
        path.write_text("\n".join(lines) + "\n")
        event = report([engine, "training-menu", path])
        if event["race"] == 10 and event["phase"] == "manage1":
            return
        if event["policy_action_id"] is None:
            raise ValueError(f"no final management reached for seed {seed}")
        action = event["policy_action_id"]
        if pulse and (event["phase"].startswith("manage") or (event["phase"] == "entry" and event["race"] > 1)):
            action = 0
        lines.append(f"answer {action}")


def main(engine, solver, census, destination):
    with census.open() as f:
        seeds = [
            row["seed"] for row in csv.DictReader(f)
            if row["fixture"] == "ordinary" and row["remaining_stables"] == "3" and row["guard"] == "applies"
        ]
    with tempfile.TemporaryDirectory() as directory, destination.open("w") as output:
        for seed in seeds:
            path = Path(directory) / f"cash-{seed}.training"
            transcript(engine, seed, path)
            values = report([solver, path, "64", "3000000"])
            assert values["status"] == "exact-conditional", seed
            row = {"seed": int(seed), "transcript": path.read_text().splitlines(), "values": values}
            output.write(json.dumps(row, separators=(",", ":")) + "\n")
            output.flush()


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], Path(sys.argv[3]), Path(sys.argv[4]))
