"""Known-payoff games and cross-checks against the original single-focal Roc path."""

import csv
import io
import itertools
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FIT = ROOT / ".build/overnight-policy-fit"
PLAY = ROOT / ".build/overnight-policy"
if len(sys.argv) > 1:
    PLAY = Path(sys.argv[1]).resolve()
if len(sys.argv) > 2:
    FIT = Path(sys.argv[2]).resolve()


def fixture(make):
    with tempfile.TemporaryDirectory() as tmp:
        p = Path(tmp) / "payoff-sums.txt"
        p.write_text(
            "".join(
                " ".join(map(str, make(*triple))) + "\n"
                for triple in itertools.product(range(4), repeat=3)
            )
        )
        return json.loads(subprocess.check_output([FIT, p]))


def run(operation, *args):
    data = subprocess.check_output([PLAY, operation, *map(str, args)], text=True)
    return list(csv.reader(io.StringIO(data)))


# Matching pennies for seats A and B, regardless of C. All payoff mass stays at A or B.
pennies = fixture(lambda a, b, c: (6, 0, 0, 0) if a % 2 == b % 2 else (0, 6, 0, 0))
assert pennies["upper_regret"] == 0 and pennies["scored"] == 42875
a, b, c = pennies["weights"]
assert a[0] + a[2] == b[0] + b[2] == 2 and max(c) == 4
assert pennies["denominator"] == 6 * 4**3

# All unknown except an all-zero-label profile whose payoff cannot ever increase
# for seat A. Uncertainty at other profiles must be charged to a possible deviation
# for B or C. A fully mixed candidate cancels its own common mass on each arm.
unknown = fixture(lambda a, b, c: (0, 0, 0, 1))
assert unknown["zero_primary_regret"] == 0
assert unknown["weights"] == [[1] * 4] * 3
assert unknown["upper_regret"] == 3 * unknown["denominator"] // 4

# Existing per-seat scan returns one seat on a rotating schedule. Compare the
# complete all-party path at the same deal in the no-forecast control.
for arm in ("horses", "shares", "cash"):
    raw = run("policy-class", arm, arm, arm, 772000, 24)
    old = run("scan", arm, arm, arm, 772000, 24)
    for joint, single in zip(raw, old, strict=True):
        actor = int(single[2])
        assert joint[0] == single[0] and joint[7] == single[6]
        assert joint[1 + actor] == single[3] and joint[4 + actor] == single[4]
print("Two exact four-policy fixtures and 72 paired complete-game paths passed.")

# Check interval inversion on every success count of small Bernoulli designs.
# A single probability-weighted sum integrates all sequences of each count.
sys.path.insert(0, str(ROOT / "benchmarks"))
from policy_class import bound_below
from math import comb

for n in (5, 12, 24):
    for p in (0.0, 0.05, 0.25, 0.5, 0.9, 1.0):
        missed = 0.0
        for k in range(n + 1):
            values = [1.0] * k + [-1.0] * (n - k)
            lower = bound_below(values, 0.025, 1)
            upper = -bound_below([-x for x in values], 0.025, 1)
            if not lower - 1e-12 <= 2 * p - 1 <= upper + 1e-12:
                missed += comb(n, k) * p**k * (1 - p) ** (n - k)
        assert missed <= 0.05 + 1e-12
print("Paired interval inversion passed 18 exhaustively weighted Bernoulli designs.")
