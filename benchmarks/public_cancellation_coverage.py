#!/usr/bin/env python3
"""Census of 32 reproducible cash-policy deals for two final-cancellation tests."""

import csv
import json
import subprocess
import sys
from pathlib import Path


def main(binary, destination):
    with destination.open("w", newline="") as output:
        rows = csv.writer(output)
        rows.writerow(["fixture", "seed", "remaining_stables", "guard"])
        for mode, left in (("ordinary", 3), ("ordinary", 1), ("entry", 2), ("entry", 1)):
            for seed in range(1, 33):
                proc = subprocess.run(
                    [str(binary), mode, str(seed), str(left), "0", "search"],
                    text=True,
                    capture_output=True,
                )
                if proc.returncode == 0:
                    status = "applies"
                elif "special boundary not applicable" in proc.stdout:
                    status = "can_race_or_guard_declined"
                elif "did not reach management" in proc.stdout:
                    status = "no_such_boundary"
                else:
                    raise RuntimeError(proc.stdout + proc.stderr)
                rows.writerow([mode, seed, left, status])
                output.flush()

    # Solve each qualifying first-manager boundary to completion under the
    # independent-seat public tie convention. Keep the full witness per deal.
    with destination.open() as data, destination.with_suffix(".jsonl").open("w") as exact:
        for row in csv.DictReader(data):
            if row["fixture"] == "ordinary" and row["remaining_stables"] == "3" and row["guard"] == "applies":
                raw = subprocess.check_output(
                    [str(binary), "ordinary", row["seed"], "3", "3000000", "search"],
                    text=True,
                )
                result = json.loads(raw)
                assert result["exact"], row
                exact.write(json.dumps(result) + "\n")
                exact.flush()


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
