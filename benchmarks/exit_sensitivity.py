"""Project archived Roc trials onto historical bankruptcy-exit utility bounds."""
import argparse
import csv
from fractions import Fraction
import itertools
import json
import math
from pathlib import Path
import re
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
EXIT = re.compile(r"Bankruptcy continuation requires a ruling for seat ([012])")


def classify(packet):
    n, f = packet["samples"], packet["frontier"]
    points = packet["utility_sixths_resolved"]
    assert len(points) == 3 and all(0 <= p <= 6 * (n-f) for p in points)
    assert sum(points) == 6 * (n-f) and 0 <= f <= n
    assert sum(packet["frontiers_by_race"]) == f
    exits, unknown = [0, 0, 0], 0
    for item in packet["frontier_reasons"]:
        k = item["count"]
        assert isinstance(k, int) and k > 0
        matched = EXIT.fullmatch(item["reason"])
        if matched:
            exits[int(matched.group(1))] += k
        else:
            unknown += k
    assert sum(exits) + unknown == f
    return points, exits, unknown


def support(weights, exits, unknown):
    """Maximum total weighted unresolved utility; minimum follows by negation."""
    return sum(e * max(weights[j] for j in range(3) if i != j)
               for i, e in enumerate(exits)) + unknown * max(weights)


def verify_geometry():
    # Enumerate every integral resolution for four tiny unresolved observations.
    allowed = [(1, 2), (1, 2), (0, 2), (0, 1, 2)]
    vertices = list(itertools.product(*allowed))
    for w in itertools.product((-3, 0, 2), repeat=3):
        assert max(sum(w[s] for s in row) for row in vertices) == support(w, [2, 1, 0], 1)


def add_rows(packet, cohort, source):
    points, ex, unknown = classify(packet)
    n, f = packet["samples"], packet["frontier"]
    radius = math.sqrt(math.log(120) / (2*n))
    for i in range(3):
        weight = [int(i == j) for j in range(3)]
        lower = Fraction(points[i], 6*n)
        strict_high = lower + Fraction(f, n)
        high = lower + Fraction(support(weight, ex, unknown), n)
        assert strict_high - high == Fraction(ex[i], n)
        yield dict(archive=source, cohort=cohort, base_seed=packet["seed"],
                   n=n, policies=packet["policies"], odds=packet["unmarked_multiplier"],
                   seat=i, resolved=n-f, exit0=ex[0], exit1=ex[1], exit2=ex[2],
                   other_unknown=unknown, points_sixths=points[i], lower=lower,
                   strict_upper=strict_high, exit_upper=high, removed_width=strict_high-high,
                   exit_ci95_low=f'{max(0, float(lower)-radius):.9f}',
                   exit_ci95_high=f'{min(1, float(high)+radius):.9f}')


def verify_holdout(executable, packet):
    """Run every archived seed individually and reproduce disjoint stratum counts."""
    points, exits, unknown = [0, 0, 0], [0, 0, 0], 0
    races = [0] * 10
    reasons = {}
    odds = packet['unmarked_multiplier']
    with tempfile.TemporaryDirectory() as temp:
        state = Path(temp) / "input.trials"
        for seed in range(packet['seed'], packet['seed'] + packet['samples']):
            state.write_text(f"1\ngame {seed} {packet['initial_toto']} {odds}\npolicies {packet['policies'].replace(',', ' ')}\n")
            p = json.loads(subprocess.check_output([executable, 'trials', state]))
            win, exited, other = classify(p)
            for j in range(3):
                points[j] += win[j]
                exits[j] += exited[j]
            unknown += other
            for j, count in enumerate(p["frontiers_by_race"]):
                races[j] += count
            for r in p["frontier_reasons"]:
                reasons[r['reason']] = reasons.get(r['reason'], 0) + r['count']
    assert (points, exits, unknown) == classify(packet)
    assert races == packet['frontiers_by_race']
    assert reasons == {r['reason']: r['count'] for r in packet['frontier_reasons']}
    print(f"Verified all {packet['samples']} seeds for {packet['policies']}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify-holdout", type=Path, help="run all 1,536 holdout observations singly with this Roc CLI")
    parser.add_argument("--output", type=Path, default=HERE / "exit-sensitivity.csv")
    args = parser.parse_args()
    verify_geometry()
    rows = []
    for source in ("policy-trials", "unilateral"):
        for line in (HERE / (source + ".jsonl")).read_text().splitlines():
            trial = json.loads(line)
            packet, cohort = trial['result'], trial.get('stage', trial.get('label'))
            if args.verify_holdout and cohort == 'holdout':
                verify_holdout(args.verify_holdout.resolve(), packet)
            rows.extend(add_rows(packet, cohort, source))
    with args.output.open('w') as out:
        table = csv.DictWriter(out, fieldnames=rows[0])
        table.writeheader()
        table.writerows(rows)


if __name__ == "__main__":
    main()
