#!/usr/bin/env python3
"""Rebuild the downloadable action-table CSVs from the Roc engine and verify their coverage."""

import argparse
import csv
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXAMPLES = (
    ("opening-entry-analysis.training", "opening", 2),
    ("played-final.game", "horse-order", 2),
    ("management-advice.txt", "management", 409),
    ("opening-betting-actions.game", "betting", 256),
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path, help="built Roc binary or derby wrapper")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    for source, name, count in EXAMPLES:
        doc = subprocess.check_output(
            [args.binary.resolve(), "actions", ROOT / "data" / source]
        )
        table = json.loads(doc)
        assert len(table["actions"]) == count == table["legal_action_count"]
        target = args.output / f"derby-{name}-actions.csv"
        exported = subprocess.check_output([ROOT / "scripts" / "action-csv"], input=doc)
        rows = list(csv.DictReader(exported.decode().splitlines()))
        assert len(rows) == count
        for action, row in zip(table["actions"], rows):
            assert int(row["id"]) == action["id"] and row["label"] == action["label"]
        target.write_bytes(exported)
        print(f"{target} ({count} legal actions)")


if __name__ == "__main__":
    main()
