"""Differentially check exact winner masses around the known-queue horizon."""
import json
import random
import subprocess
import sys
import tempfile
from pathlib import Path

exe = Path(sys.argv[1]).resolve()
rng = random.Random(20231123)
lineup = ["Figaro", "Caruso", "Tristan"]
modes = ["physical", "grouped", "queue", "prefix"]


def result(mode, round_, depth, bottom, runners):
    lines = [f"{depth} 100000 {mode}", f"0 1 base {round_} 1", *runners, " ".join(map(str, bottom)), "-"]
    with tempfile.NamedTemporaryFile(mode="w") as src:
        src.write("\n".join(lines))
        src.flush()
        packet = json.loads(subprocess.check_output([str(exe), "track-bound", src.name]))
    assert packet["dropped_cells"] == 0
    return packet["won"], packet["unresolved"], packet["abandoned"]


for k in range(36):
    ids = list(range(1, 21))
    rng.shuffle(ids)
    unseen = k % 7
    queue = ids[unseen:]
    depth = k % 8 + 1
    positions = [rng.randint(20, 31) for _ in lineup]
    runners = [f"{name}|{p}|{rng.randint(0, 5)}|{rng.randint(0, 1)}" for name, p in zip(lineup, positions)]
    col = rng.randrange(1, 13)
    reference = result("physical", col, depth, queue, runners)
    for method in modes[1:]:
        assert result(method, col, depth, queue, runners) == reference, (k, method)
    if depth <= unseen:
        rng.shuffle(queue)
        assert result("prefix", col, depth, queue, runners) == reference

# Only card 12 is unknown. It prevents a pre-finish move. At the following
# slot the first returned card decides whether Caruso wins or becomes lame.
near = [f"{h}|31|2|0" for h in lineup]
base = [n for n in range(1, 21) if n not in {12, 1, 20}]
a, b = [1, 20, *base], [20, 1, *base]
assert result("prefix", 10, 1, a, near) == result("prefix", 10, 1, b, near)
assert result("prefix", 10, 3, a, near) != result("prefix", 10, 3, b, near)
for bottom in [a, b]:
    assert result("prefix", 10, 3, bottom, near) == result("physical", 10, 3, bottom, near)
print("36 posterior fixtures and explicit queue-order witness passed.")

# Independently aggregate named first-Galop strata using exact Fractions.
from fractions import Fraction
from math import factorial

folder = Path(__file__).resolve().parents[1] / "benchmarks/track-strata/80000"
strata = [json.loads(p.read_text())["result"] for p in sorted(folder.glob("first-*.json"))]
assert len(strata) == 14 and sum(p["branch_weight"] for p in strata) == 20
den = factorial(20)
certificate = json.loads((folder / "summary.json").read_text())
for field in ("won", "winner_upper"):
    for seat in range(3):
        q = sum(Fraction(int(s[field][seat]), int(s["units"])) * Fraction(s["branch_weight"], s["branch_total"]) for s in strata)
        assert q == Fraction(int(certificate[field][seat]), den)
diff = int(certificate["won"][0]) - max(map(int, certificate["winner_upper"][1:]))
assert Fraction(diff, den) > Fraction(674, 10000)
print("Independent 20! denominator and most-likely-winner certificate passed.")
