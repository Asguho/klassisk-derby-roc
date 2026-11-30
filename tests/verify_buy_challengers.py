"""Compare original and extended evaluators on all ordered incumbent profiles."""

import csv
import io
import itertools
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
old = ROOT / ".build/overnight-policy"
new = ROOT / ".build/overnight-buying"
arms = ("split-markers", "protect-lead", "company-shares", "horses")
for players in itertools.product(arms, repeat=3):
    a = subprocess.check_output([old, "policy-class", *players, "600010", "2"])
    b = subprocess.check_output(
        [new, "policy-class-indices", *players, "600010,600011"]
    )
    assert a == b, players
players = ("trial-both", "fund-share", "star-early")
edge = [str(2**64 - 1), "411"]
result = subprocess.check_output(
    [new, "policy-class-indices", *players, ",".join(edge)], text=True
)
for row, idx in zip(csv.reader(io.StringIO(result)), edge, strict=True):
    assert row[0] == idx and (row[-1] != "0" or sum(map(int, row[1:4])) == 6)
print(
    "All 64 legacy profiles match on two independent openings and explicit seed batches include UINT64_MAX."
)
