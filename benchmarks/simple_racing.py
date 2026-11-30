"""Audit simple race-picking rules and measure the race-seven maiden start with the native Roc engine."""
import argparse
import csv
import itertools
import json
import math
from fractions import Fraction
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FIELDS = ("permutation", "maiden", "seed", "samples", "win0", "win1", "win2", "abandoned", "unresolved")


def exact_study():
    ages = ("Figaro", "Caruso", "Isolde", "Rigoletto", "Tristan")
    for size in (2, 3):
        units = []
        if size == 3:
            with (ROOT / "benchmarks/opening-census/resolved.csv").open() as file:
                for row in csv.DictReader(file):
                    assert row["status"] == "exact" and int(row["unresolved"]) == 0
                    units.append(([row["slot" + str(k)] for k in range(3)],
                                  [Fraction(int(row["win" + str(k)]), int(row["units"])) for k in range(3)]))
        else:
            for pair in itertools.permutations(ages, 2):
                d = json.loads((ROOT / "benchmarks/duels" / ("-".join(pair) + "-winner600000.json")).read_text())
                assert int(d["unresolved"]) == 0
                units.append((list(pair), [Fraction(int(v), int(d["units"])) for v in d["won"]]))
        assert len(units) == len(set(tuple(pair) for pair, _ in units)) == (20 if size == 2 else 60)
        rules = {
            "first": lambda names: 0,
            "Figaro anywhere, otherwise first": lambda names: names.index("Figaro") if "Figaro" in names else 0,
            "Figaro in the first two, otherwise first": lambda names: names.index("Figaro") if "Figaro" in names[:2] else 0,
        }
        for label, pick in rules.items():
            matches = 0
            picked = gap = worst = Fraction(0)
            worst_case = None
            for names, probabilities in units:
                p = probabilities[pick(names)]
                loss = max(probabilities) - p
                matches += int(loss == 0)
                picked += p
                gap += loss
                if loss > worst:
                    worst, worst_case = loss, names
            print(size, label, matches, len(units), *(round(float(x) * 100, 4) for x in (picked/len(units), gap/len(units), worst)), worst_case)


def run(binary, output, count):
    rows = []
    for trio_index, trio in enumerate([("Figaro", "Rigel", "Rusch"), ("Isolde", "Tristan", "Caruso")]):
        for index, names in enumerate(itertools.permutations(trio)):
            seed = 47620031 + 100003 * (6 * trio_index + index)
            for maiden in ("-", *names):
                text = f"{seed} {count} base\n" + "".join(f"{name}|{3 if name == maiden else 0}|0|0\n" for name in names)
                with tempfile.NamedTemporaryFile(mode="w", suffix=".match") as file:
                    file.write(text)
                    file.flush()
                    result = json.loads(subprocess.check_output([binary.resolve(), "simulate", file.name]))
                won, abandoned, unresolved = [0, 0, 0], 0, 0
                for cell in result["joint"]:
                    outcome, n = cell["outcome"], cell["count"]
                    if outcome["status"] == "abandoned":
                        abandoned += n
                    elif outcome["status"] == "event-budget":
                        unresolved += n
                    else:
                        won[names.index(outcome["winner"])] += n
                assert sum(won) + abandoned + unresolved == count == result["samples"]
                rows.append(["/".join(names), maiden, seed, count, *won, abandoned, unresolved])
    with output.open("w") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(FIELDS)
        writer.writerows(rows)


def report(path):
    with path.open() as file:
        rows = list(csv.DictReader(file))
    assert len(rows) == 48
    control = {row["permutation"]: row for row in rows if row["maiden"] == "-"}
    by_horse = {}
    winners_changed = transitions = improved = 0
    confirmed_changes = confirmed_retentions = 0
    samples = int(rows[0]["samples"])
    assert all(int(row["samples"]) == samples for row in rows)
    half_width = math.sqrt(math.log(2 * 3 * len(rows) / .05) / (2 * samples))
    for row in rows:
        if row["maiden"] == "-":
            continue
        base = control[row["permutation"]]
        names = row["permutation"].split("/")
        assert base["seed"] == row["seed"] and base["samples"] == row["samples"]
        assert int(base["unresolved"]) == int(row["unresolved"]) == 0
        horse = row["maiden"]
        numbers = lambda r: [Fraction(int(r["win" + str(i)]), int(r["samples"])) for i in range(3)]
        old, new = numbers(base), numbers(row)
        k = names.index(horse)
        by_horse.setdefault(horse, []).append((old[k], new[k]))
        change = new.index(max(new)) != old.index(max(old))
        winners_changed += int(change)
        def separated(probs):
            first, second, _ = sorted(probs, reverse=True)
            return first - second > 2 * half_width
        if separated(old) and separated(new):
            confirmed_changes += int(change)
            confirmed_retentions += int(not change)
        transitions += int(old[k] != max(old) and new[k] == max(new))
        improved += int(new[k] > old[k])
    print("Number improved / favorite changed / promoted maiden", improved, winners_changed, transitions)
    print("Familywise 95% half-width (pp) / resolved changes / resolved retentions",
          round(100 * half_width, 5), confirmed_changes, confirmed_retentions)
    for horse, pair in by_horse.items():
        source=[p[0] for p in pair]; dest=[p[1] for p in pair]; diffs=[b-a for a,b in pair]
        print(horse, *(round(100*float(val), 3) for val in (sum(source)/6, sum(dest)/6, min(diffs), max(diffs))))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", type=Path)
    parser.add_argument("--csv", type=Path, default=ROOT / "benchmarks/simple-racing.csv")
    parser.add_argument("--count", type=int, default=32768)
    args = parser.parse_args()
    exact_study()
    if args.run:
        run(args.run, args.csv, args.count)
    if args.csv.exists():
        report(args.csv)
