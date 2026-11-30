#!/usr/bin/env python3
"""Extract pay-relevant cells from the exact track kernels, then run the Roc betting solver."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import csv
import gzip
import json
from math import factorial
from pathlib import Path
import subprocess
import tempfile

from native_measure import measure

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "benchmarks/duel-betting.json"
NAMES = ["Figaro", "Tristan"]
D = factorial(20)


def packet_for(order):
    source = ROOT / f"benchmarks/duels/{'-'.join(order)}-joint600000.json"
    packet = json.loads(source.read_text())
    assert packet["status"] == "exact-conditional" and int(packet["unresolved"]) == 0
    assert packet["order"] == order and int(packet["units"]) == D
    return packet


def extract(packet):
    names = sorted(packet["order"])
    counts = Counter()
    for item in packet["joint"]:
        o = item["outcome"]
        lame = sum(1 << names.index(n) for n in o["lame"])
        if o["status"] == "won":
            winner = names.index(o["winner"])
            runner = names.index(o["runner_up"]) if o["runner_up"] else -1
            quote = "A" if runner == -1 else ("U" if o["gross_odds"] in (None, 0) else str(o["gross_odds"]))
        else:
            assert o["status"] == "abandoned"
            winner, runner, quote = -1, -1, "R"
        counts[winner, quote, runner, lame] += int(item["mass"])
    assert sum(counts.values()) == D
    return counts


def fixture(order, cells, odds, cash, wealth, exposure):
    names = sorted(order)
    header = [f"# color IDs are {names[0]} (0), {names[1]} (1); data are an exact track projection",
              *names, str(names.index(order[0])), " ".join(map(str, odds)),
              " ".join(map(str, cash)), " ".join(map(str, wealth)), " ".join(map(str, exposure))]
    return "\n".join(header + [f"{weight} {w} {q} {r} {h}" for (w, q, r, h), weight in sorted(cells.items())]) + "\n"


def check(cells, row):
    result = row["result"]
    assert result["mass_denominator"] == D
    assert result["win_denominator"] == 6 * D
    assert sum(result["winner_and_refund_mass"]) == D
    coefficients = []
    for color in (0, 1):
        const = sum(n * (int(q) if w == color and q.isnumeric() else 0)
                    - n * (w >= 0) for (w, q, _, _), n in cells.items())
        unmarked = sum(n for (w, q, _, _), n in cells.items() if w == color and q == "U")
        absent = sum(n for (w, q, _, _), n in cells.items() if w == color and q == "A")
        coefficients.append([const, unmarked, absent])
    assert result["net_per_kr_constant_unmarked_absent"] == coefficients
    u, a = row["odds"]
    utility = result["optimal"]["win_numerators"][0]
    for key in ["optimal", "root_ev_max_with_replies", "root_pass_with_replies"]:
        item = result[key]
        assert len(item["chips"]) == 3 and sum(item["win_numerators"]) == 6 * D
        assert utility >= item["win_numerators"][0]
        wealth, wins = [0] * 3, [0] * 3
        for (w, quote, r, h), weight in cells.items():
            vals = list(row["wealth"])
            for seat in range(3):
                amounts = list(zip([100, 200, 500, 1000], item["chips"][seat], strict=True))
                posted = sum(n for n, color in amounts if color >= 0)
                assert posted <= row["cash"][seat]
                odds = u if quote == "U" else a if quote == "A" else 0 if quote == "R" else int(quote)
                if w >= 0:
                    vals[seat] += sum(n * odds for n, color in amounts if color == w) - posted
                if w == seat:
                    vals[seat] += row["exposure"][0]
                if r == seat:
                    vals[seat] += row["exposure"][1]
                if h & (1 << seat):
                    vals[seat] -= row["exposure"][2]
            best = max(vals)
            for seat, value in enumerate(vals):
                wins[seat] += weight * (6 // vals.count(best) if value == best else 0)
                wealth[seat] += weight * value
        assert item["wealth_numerators"] == wealth and item["win_numerators"] == wins


def cases():
    cash = [1800] * 3
    for lead in [-20000, -5000, -1000, 0, 1000, 5000, 20000]:
        yield f"flat-{lead}", [2, 2], cash, [100000 + lead, 100000, 100000], [0, 0, 0]
    for odds in [[0, 0], [2, 10], [10, 2], [20, 20]]:
        yield f"odds-{odds[0]}-{odds[1]}", odds, cash, [100000] * 3, [0, 0, 0]
    for lead in [-8000, 0, 8000]:
        yield f"owners-{lead}", [2, 2], cash, [100000 + lead, 100000, 195000], [102000, 25000, 4000]
    yield "asymmetric-cash", [2, 2], [1800, 300, 500], [99000, 100000, 100000], [0, 0, 0]


def schedule(binary, order):
    slug = "-".join(order).lower()
    # Reproduce the archived 2/2 sensitivity profile independently of the live examples.
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp) / "sensitivity.bets"
        path.write_text(fixture(order, extract(packet_for(order)), [2, 2], [1800]*3, [100000]*3, [0]*3))
        raw, wall, cpu, rss = measure(binary, ["leads", str(path)])
    rows = list(csv.DictReader(raw.splitlines()))
    assert rows[0]["lead_from"] == "-inf" and rows[-1]["lead_to"] == "+inf"
    for i, row in enumerate(rows):
        if i:
            assert int(row["lead_from"]) == int(rows[i-1]["lead_to"]) + 1
        assert sum(int(row[f"win{k}"]) for k in range(3)) == 6*D
    (ROOT / f"benchmarks/{slug}-bet-leads.csv.gz").write_bytes(
        gzip.compress((raw + "\n").encode(), mtime=0))
    stats = dict(order=order, ranges=len(rows), wall_s=wall, cpu_s=cpu, peak_rss_kib=rss)
    print("lead family", stats, flush=True)
    return stats


def check_schedule(order, records):
    slug = "-".join(order).lower()
    with gzip.open(ROOT / f"benchmarks/{slug}-bet-leads.csv.gz", "rt") as f:
        rows = list(csv.DictReader(f))
    assert len(rows) > 1000 and rows[0]["lead_from"] == "-inf" and rows[-1]["lead_to"] == "+inf"
    for n, row in enumerate(rows):
        if n:
            assert int(row["lead_from"]) == int(rows[n-1]["lead_to"]) + 1
        assert sum(int(row[f"win{i}"]) for i in range(3)) == 6 * D
    for c in records:
        if c["order"] != order or not c["experiment"].startswith("flat-"):
            continue
        lead = c["wealth"][0] - 100000
        cell = next(r for r in rows if float(r["lead_from"]) <= lead <= float(r["lead_to"]))
        opt = c["result"]["optimal"]
        for seat, col in enumerate(("first_color_second_color_chips_0","chips_1","chips_2")):
            assert cell[col] == "".join({0:"F",1:"S",-1:"-"}[i] for i in opt["chips"][seat])
            assert int(cell[f"win{seat}"]) == opt["win_numerators"][seat]
        assert int(cell["wealth0_at_zero"]) + lead*D == opt["wealth_numerators"][0]


def all_pairs(binary, tmp):
    answers = []
    for path in sorted((ROOT / "benchmarks/duels").glob("*-joint600000.json")):
        order = json.loads(path.read_text())["order"]
        cells = extract(packet_for(order))
        cash, wealth, odds, awards = [1800]*3, [100000]*3, [2,2], [0]*3
        case = tmp / "pair.bets"
        case.write_text(fixture(order, cells, odds, cash, wealth, awards))
        raw, wall, cpu, rss = measure(binary, [str(case)])
        row = dict(order=order, experiment="age-two-equal-wealth", odds=odds, cash=cash, wealth=wealth, exposure=awards,
                   result=json.loads(raw), wall_s=wall, cpu_s=cpu, peak_rss_kib=rss)
        check(cells, row)
        answers.append(row)
    assert len(answers) == 20
    (ROOT / "benchmarks/duel-betting-all-pairs.json").write_text(json.dumps(answers, indent=2) + "\n")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--binary", type=Path)
    p.add_argument("--verify", action="store_true", help="verify the persisted full checkpoint")
    p.add_argument("--leads", action="store_true", help="also derive exact optimal allocations at every integer seat-zero lead")
    p.add_argument("--all-pairs", action="store_true", help="evaluate every ordered age-two grid at equal wealth")
    args = p.parse_args()
    if args.verify:
        results = json.loads(OUT.read_text())
        assert len(results) == 2 * len(list(cases()))
        for record in results:
            check(extract(packet_for(record["order"])), record)
        if args.all_pairs:
            pairs = json.loads((ROOT / "benchmarks/duel-betting-all-pairs.json").read_text())
            assert len(pairs) == len({tuple(c["order"]) for c in pairs}) == 20
            for c in pairs:
                check(extract(packet_for(c["order"])), c)
        if args.leads:
            for order in [NAMES, NAMES[::-1]]:
                check_schedule(order, results)
        print(f"Verified all {len(results)} saved experiments.")
        return
    results = []
    with tempfile.TemporaryDirectory() as temp:
        binpath = args.binary.resolve() if args.binary else Path(temp) / "duel-bets"
        if not args.binary:
            subprocess.run([ROOT / "scripts/roc", "build", "--opt=speed", f"--output={binpath}",
                            ROOT / "src/DuelBettingBench.roc"], check=True, cwd=ROOT)
        for order in [NAMES, NAMES[::-1]]:
            cells = extract(packet_for(order))
            for label, odds, cash, wealth, exposure in cases():
                doc = fixture(order, cells, odds, cash, wealth, exposure)
                file = Path(temp) / "case.bets"
                file.write_text(doc)
                if label == "flat-0":
                    (ROOT / f"data/{'-'.join(order).lower()}.bets").write_text(fixture(order, cells, (0, 0), cash, wealth, exposure))
                raw, wall, cpu, rss = measure(binpath, [str(file)])
                row = dict(order=order, experiment=label, odds=odds, cash=cash, wealth=wealth, exposure=exposure,
                           result=json.loads(raw), wall_s=wall, cpu_s=cpu, peak_rss_kib=rss)
                check(cells, row)
                results.append(row)
                print(order[0], label, row["result"]["optimal"]["chips"][0], f"{wall:.2f}s", flush=True)
                with tempfile.NamedTemporaryFile("w", dir=OUT.parent, delete=False) as output:
                    json.dump(results, output, indent=2)
                    output.write("\n")
                Path(output.name).replace(OUT)

        if args.all_pairs:
            all_pairs(binpath, Path(temp))
        if args.leads:
            with ThreadPoolExecutor(max_workers=2) as pool:
                stats = list(pool.map(lambda names: schedule(binpath, names), [NAMES, NAMES[::-1]]))
            (ROOT / "benchmarks/duel-betting-leads.json").write_text(json.dumps(stats, indent=2) + "\n")
            for order in [NAMES, NAMES[::-1]]:
                check_schedule(order, results)


if __name__ == "__main__":
    main()
