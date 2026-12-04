"""Verify tournament search against independent final-race answers and public-prefix invariants."""
from fractions import Fraction
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BINARY = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / ".build/tournament-bound"
PREFIX = (ROOT / "data/decision-live-exact.game").read_text().splitlines()


def run(path, count, nodes, depth=40, memo=True, policy=None):
    lines = PREFIX[:3 + count]
    if policy:
        lines[0] = "training 1 12345"
        lines[2] = policy
    path.write_text("\n".join(lines) + "\n")
    args = [BINARY, path, str(depth), str(nodes)]
    if not memo:
        args.append("no-memo")
    result = json.loads(subprocess.check_output(args))
    assert result["stats"]["visited"] <= nodes
    d = int(result["denominator"])
    for row in [result] + result["actions"]:
        lo = list(map(int, row["win_lower_numerators"]))
        hi = list(map(int, row["win_upper_numerators"]))
        assert all(0 <= a <= b <= d for a, b in zip(lo, hi))
        assert sum(lo) <= d <= sum(hi)
    return result


def value(row, seat, den):
    lo = row["win_lower_numerators"][seat]
    assert lo == row["win_upper_numerators"][seat]
    return Fraction(int(lo), int(den))


def verify():
    with tempfile.TemporaryDirectory() as folder:
        p = Path(folder) / "transcript.txt"
        final = run(p, 191, 100000)
        assert final["status"] == "exact-conditional" and final["root_action_id"] == 1
        assert [value(a, 2, final["denominator"]) for a in final["actions"]] == [
            Fraction(4291, 18720), Fraction(14111, 14560)]
        plain = run(p, 191, 100000, memo=False)
        assert plain["actions"] == final["actions"]
        assert plain["root_action_id"] == final["root_action_id"]
        assert run(p, 191, 100000, policy="policies horses horses horses") == final
        earlier = run(p, 190, 100000)
        assert earlier["phase"] == "order-12" and earlier["root_action_id"] == 1
        assert [value(a, 2, earlier["denominator"]) for a in earlier["actions"]] == [
            Fraction(183887, 185640), Fraction(246173, 247520)]
        market = run(p, 167, 10000)
        assert market["phase"] == "manage1" and market["seat"] == 2
        assert market["primary_vector_exact"] and market["root_action_id"] is None
        assert [value(market, i, market["denominator"]) for i in range(3)] == [0, 0, 1]
        assert value(market["actions"][0], 2, market["denominator"]) == 1
        reg = run(p, 170, 10000)
        assert reg["phase"] == "entry" and reg["actions"][0]["label"] == "Enter no horses"
        assert value(reg["actions"][0], 2, reg["denominator"]) == 1
        prev = run(p, 163, 10000)
        assert prev["race"] == 9 and prev["stats"]["boundaries"] > 0
        cut = run(p, 191, 10000, depth=0)
        assert cut["status"] == "bounded-conditional" and cut["stats"]["depth_cuts"] == 1
        assert cut["root_action_id"] is None and not cut["wealth_bounds_known"]


if __name__ == "__main__":
    verify()
    print("Tournament bounds, memo, transcript and final-order regressions passed")
