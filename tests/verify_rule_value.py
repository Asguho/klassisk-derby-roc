"""Audit interval claims against exact endpoints, including shared action IDs."""
from fractions import Fraction as F
import itertools
from pathlib import Path
import runpy

check = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/check-rule-value"))["check"]

def table(ranges):
    return dict(status="bounded-conditional", win_denominator="10", reference_id=0,
                legal_action_count=len(ranges), actions=[
                    dict(id=i, label=str(i), win_lower_numerator=lo, win_upper_numerator=hi)
                    for i, (lo, hi) in enumerate(ranges)])

for ranges in itertools.product([(0, 0), (0, 3), (3, 8), (8, 9), (9, 9), (10, 10)], repeat=3):
    corners = list(itertools.product(*ranges))
    for i in range(3):
        v = check(table(ranges), i)
        for name, gain in [("share_of_optimal_win_probability", False),
                           ("share_of_improvement_over_reference", True)]:
            values = [p[i] - F(9, 10) * max(p) - (F(1, 10) * p[0] if gain else 0) for p in corners]
            if v[name] in ("certified", "no available improvement"): assert min(values) >= 0
            if v[name] == "below-target": assert max(values) < 0
        regrets = [10 * (max(p) - p[i]) for p in corners]
        assert tuple(map(F, v["regret_percentage_points"])) == (min(regrets), max(regrets))
case = table([(8, 8), (9, 9), (10, 10)])
assert check(case, 1)["share_of_optimal_win_probability"] == "certified"
assert check(case, 1)["share_of_improvement_over_reference"] == "below-target"
print("648 interval decisions and the distinction between two 90% targets verified")
