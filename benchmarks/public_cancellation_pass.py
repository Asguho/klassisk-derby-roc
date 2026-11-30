#!/usr/bin/env python3
"""Paired exact comparison of passing versus optimizing the first management plan."""

import json
from pathlib import Path
import subprocess
import sys


def solve(binary, seed, managers):
    return json.loads(
        subprocess.check_output(
            [binary, "pulse", str(seed), str(managers), "200000", "search"], text=True
        )
    )


def main(binary, destination):
    with destination.open("w") as outfile:
        for seed in range(1, 33):
            root = solve(binary, seed, 3)
            # The two-manager fixture reaches the identical boundary then the
            # first manager passes. Everyone still optimizes all later menus.
            passing = solve(binary, seed, 2)
            row = {"seed": seed, "best": root, "pass": passing}
            if root["exact"] and passing["exact"]:
                seat = int(root["first_plan"].split()[0].split("-")[1])
                delta = root["lower_sixths"][seat] - passing["lower_sixths"][seat]
                assert delta >= 0
                row.update(seat=seat, win_gain_sixths=delta)
            outfile.write(json.dumps(row) + "\n")
            outfile.flush()


if __name__ == "__main__":
    main(sys.argv[1], Path(sys.argv[2]))
