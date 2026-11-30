"""Reproducible public tournament search, one checkpoint per opening or prefix."""
import argparse
import fcntl
from fractions import Fraction
import hashlib
import itertools
import json
from pathlib import Path
import subprocess
import tempfile

from native_measure import measure

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "benchmarks/overnight-roots"
REPLAY = ROOT / "data/decision-live-exact.game"
DENOMS = ("win_lower_numerators", "win_upper_numerators")


def save(file, value):
    temp = file.with_suffix(".partial")
    temp.write_text(json.dumps(value, separators=(",", ":")) + "\n")
    temp.replace(file)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def opening(seed):
    return f"training 1 1\ngame {seed} 0 strict\npolicies cash cash cash\n"


def inspect(menu, filename, transcript):
    filename.write_text(transcript)
    raw = subprocess.check_output([menu, "training-menu", filename])
    return json.loads(raw)


def openings(menu, path):
    file = OUT / ("deals-" + digest(menu.read_bytes())[:16] + ".json")
    if file.exists():
        return json.loads(file.read_text())
    deals = {}
    for seed in range(20000):
        row = inspect(menu, path, opening(seed))
        state = row["state"]
        assert row["race"] == 1 and row["phase"] == "entry"
        horses = tuple(next(h["name"] for h in state["horses"]
                            if h["owner"] == f"Player({seat})") for seat in range(3))
        starter = state["seat_order"][0]
        deals.setdefault((*horses, starter), dict(horses=horses, starter=starter, seed=seed))
        if len(deals) == 180:
            break
    all_horses = {h for entry in deals.values() for h in entry["horses"]}
    expected = {(*hs, i) for hs in itertools.permutations(all_horses, 3) for i in range(3)}
    assert len(all_horses) == 5 and len(deals) == 180 and deals.keys() == expected
    data = [deals[k] for k in sorted(deals)]
    save(file, data)
    return data


def bounds(row):
    d = int(row["denominator"])
    low, high = [[Fraction(int(x), d) for x in row[k]] for k in DENOMS]
    assert len(low) == len(high) == 3 and sum(low) <= 1
    assert all(0 <= x <= y <= 1 for x, y in zip(low, high))
    # Bounds remain valid if an all-bankrupt history awards no winner.
    lows = low
    highs = [min(x, 1 - sum(low) + low[i]) for i, x in enumerate(high)]
    return lows, highs


def run_one(binary, case, transcript, file, depth, nodes, dest):
    identifier = digest(transcript.encode())
    checkpoint = dest / f"{case}-d{depth}-n{nodes}-{identifier[:12]}.json"
    if checkpoint.exists():
        row = json.loads(checkpoint.read_text())
        assert row["input_sha256"] == identifier
    else:
        file.write_text(transcript)
        raw, wall, cpu, peak = measure(binary, [str(file), str(depth), str(nodes)])
        row = json.loads(raw)
        assert row["scope"] == "tournament-public-continuation"
        assert row["node_limit"] == nodes and row["depth_limit"] == depth
        assert 0 <= row["stats"]["visited"] <= nodes
        bounds(row)
        row.update(input_sha256=identifier, wall_s=wall, cpu_s=cpu, peak_sampled_KiB=peak)
        save(checkpoint, row)
    return row


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("task", choices=["openings", "prefixes"])
    p.add_argument("--nodes", type=int, default=64)
    p.add_argument("--depth", type=int, default=100)
    p.add_argument("--menu", type=Path, default=ROOT / ".build/derby-r6")
    p.add_argument("--solver", type=Path, default=ROOT / ".build/tournament-bound")
    p.add_argument("--answers", help="comma-separated public answer counts, or all")
    args = p.parse_args()
    assert args.nodes > 0 and args.depth > 0
    OUT.mkdir(exist_ok=True)
    # Snapshot the executable. A concurrent rebuild cannot mix search algorithms.
    with tempfile.TemporaryDirectory() as scratch:
        scratch = Path(scratch)
        binary, file = scratch / "solver", scratch / "input.game"
        payload = args.solver.read_bytes()
        fingerprint = digest(payload)
        binary.write_bytes(payload)
        binary.chmod(0o700)
        dest = OUT / fingerprint[:16]
        dest.mkdir(exist_ok=True)
        with (dest / (args.task + ".lock")).open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            if args.task == "openings":
                data = openings(args.menu, file)
                cases = [(f"deal-{i:03d}", opening(d["seed"])) for i, d in enumerate(data)]
            else:
                lines = REPLAY.read_text().splitlines(keepends=True)
                header = next(i for i, line in enumerate(lines) if line.startswith("answer "))
                assert all(line.startswith("answer ") for line in lines[header:])
                length = len(lines) - header
                if args.answers == "all":
                    counts = list(range(length, -1, -1))
                elif args.answers:
                    counts = sorted(set(map(int, args.answers.split(","))), reverse=True)
                else:
                    counts = [length, *range(length-1, length-16, -1), 169, 165, 160, 142, 100, 45, 0]
                    counts = sorted(set(counts), reverse=True)
                assert all(0 <= n <= length for n in counts)
                cases = [(f"prefix-{i:03d}", "".join(lines[:header+i])) for i in counts]
            entries = []
            for case, transcript in cases:
                row = run_one(binary, case, transcript, file, args.depth, args.nodes, dest)
                lo, hi = bounds(row)
                entries.append(dict(case=case, race=row["race"], phase=row["phase"],
                                    seat=row["seat"], status=row["status"], action=row["root_action_id"],
                                    lower=list(map(str, lo)), upper=list(map(str, hi)),
                                    visited=row["stats"]["visited"], terminal=row["stats"]["terminal"],
                                    boundaries=row["stats"]["boundaries"],
                                    cpu_s=row["cpu_s"], peak_sampled_KiB=row["peak_sampled_KiB"]))
            paired = [(list(map(Fraction, e["lower"])), list(map(Fraction, e["upper"]))) for e in entries]
            summary = dict(task=args.task, solver_sha256=fingerprint, nodes=args.nodes, depth=args.depth,
                           count=len(entries), positive_information=sum(any(y-x < 1 for x,y in zip(lo,hi)) for lo,hi in paired),
                           primary_exact=sum(lo == hi for lo,hi in paired),
                           visited=sum(e["visited"] for e in entries), terminal=sum(e["terminal"] for e in entries),
                           cpu_s=sum(e["cpu_s"] for e in entries), peak_sampled_KiB=max(e["peak_sampled_KiB"] for e in entries))
            if args.task == "openings":
                assert len(entries) == 180
                summary["mean_lower"] = [str(sum(x[0][i] for x in paired)/180) for i in range(3)]
                summary["mean_upper"] = [str(sum(x[1][i] for x in paired)/180) for i in range(3)]
            name = f"{args.task}-d{args.depth}-n{args.nodes}"
            if args.task == "prefixes":
                name += "-" + digest(",".join(e["case"] for e in entries).encode())[:8]
            save(dest / (name + "-summary.json"), dict(**summary, entries=entries))
            print(json.dumps(summary), flush=True)


if __name__ == "__main__":
    main()
