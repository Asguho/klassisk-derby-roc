"""Summarise matched Roc star assignments and exact permutation counts."""
import csv
import json
import math
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent


def divergence(a, p):
    positive = 0 if a == 0 else a * (math.log(a) - math.log(p))
    negative = 0 if a == 1 else (1-a) * (math.log1p(-a) - math.log1p(-p))
    return positive + negative


def binomial_bounds(hits, n, log_bound):
    # One-sided Chernoff confidence sets for a single gain/loss count.
    a = hits / n
    low, high = 0.0, a
    for _ in range(52):
        mid = (low + high) / 2
        if mid == 0 or n * divergence(a, mid) > log_bound:
            low = mid
        else:
            high = mid
    lower = low
    low, high = a, 1.0
    for _ in range(52):
        mid = (low + high) / 2
        if mid == 1 or n * divergence(a, mid) > log_bound:
            high = mid
        else:
            low = mid
    return lower, high


def rows():
    cases = [json.loads((HERE/f"lineup-{i}.json").read_text()) for i in range(6)]
    comparisons = sum(len(case["rows"]) for case in cases)
    log_bound = math.log(4 * comparisons / 0.05)
    for case in cases:
        n = case["trials"]
        for horse, entry in zip(case["lineup"], case["rows"]):
            before, after = entry["base_wins"], entry["star_wins"]
            gained, lost = entry["won_only_with"], entry["won_only_without"]
            assert after-before == gained-lost
            g0,g1 = binomial_bounds(gained, n, log_bound)
            l0,l1 = binomial_bounds(lost, n, log_bound)
            gross_before = entry["base_prizes"] / n
            gross_after = entry["star_prizes"] / n
            yield dict(
                race=case["race"], lineup=" / ".join(case["lineup"]), horse=horse, trials=n,
                baseline_pct=round(before*100/n, 3), star_pct=round(after*100/n, 3),
                delta_pp=round((after-before)*100/n, 3),
                family_lower_pp=math.floor(10000*(g0-l1))/100,
                family_upper_pp=math.ceil(10000*(g1-l0))/100,
                only_immunity_delta_pp=round((entry["immune_wins"]-before)*100/n, 3),
                additional_ignore_fall_pp=round((after-entry["immune_wins"])*100/n, 3),
                baseline_prize_kr=round(gross_before, 2),
                starred_gross_prize_kr=round(gross_after, 2),
                gross_prize_change_kr=round(gross_after-gross_before, 2),
                owner_prize_change_after_commission_kr=round(0.8*gross_after-gross_before, 2),
            )


if __name__ == "__main__":
    table = list(rows())
    writer = csv.DictWriter(sys.stdout, fieldnames=table[0].keys(), lineterminator="\n")
    writer.writeheader()
    writer.writerows(table)
