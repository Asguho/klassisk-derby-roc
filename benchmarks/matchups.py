"""Measure the compiled Roc race simulator. Python only aggregates its JSON counts."""
import argparse
import csv
import gzip
import io
import itertools
import json
import tempfile
from pathlib import Path

from native_measure import measure


def conditions():
    for trio in [("Figaro", "Caruso", "Tristan"), ("Figaro", "Rigel", "Aldebaran")]:
        for lineup in itertools.permutations(trio):
            yield "base", lineup
    for profile in (
        "simulator-bends", "printed-stretch", "effective-stretch", "no-chain",
        "extra-finish-draw", "named-follower", "programme-repeat",
        "extra-stretch-skip", "release-skip-early",
    ):
        yield profile, ("Figaro", "Rigel", "Aldebaran")
    # Follow-up after the first two trios, preserving their trial seeds.
    for lineup in itertools.permutations(("Figaro", "Rose Room", "Castor")):
        yield "base", lineup


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("executable", type=Path)
    parser.add_argument("--trials", type=int, default=30000)
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parent)
    args = parser.parse_args()
    args.output.mkdir(exist_ok=True, parents=True)
    summary = []
    raw = io.StringIO()
    for i, (profile, trio) in enumerate(conditions()):
        seed = 20231123 + i * 1000003
        request = f"{seed} {args.trials} {profile}\n" + "\n".join(trio) + "\n"
        with tempfile.NamedTemporaryFile(mode="w", suffix=".match") as src:
            src.write(request)
            src.flush()
            output, wall, cpu, memory = measure(args.executable.resolve(), ["simulate", src.name])
        packet = json.loads(output)
        assert packet["ordered_horses"] == list(trio) and packet["samples"] == args.trials
        assert sum(row["count"] for row in packet["joint"]) == args.trials
        raw.write(output + "\n")
        wins = dict.fromkeys(trio, 0)
        unresolved = abandoned = no_odds = 0
        for row in packet["joint"]:
            result, n = row["outcome"], row["count"]
            if result["status"] == "event-budget":
                unresolved += n
            elif result["status"] == "abandoned":
                abandoned += n
            else:
                wins[result["winner"]] += n
                if result["gross_odds"] is None:
                    no_odds += n
        hist = dict(packet["ordinary_moves_before_each_draw"])
        draws = packet["galop_draws"] + packet["chance_draws"]
        assert sum(hist.values()) == draws
        summary.append(dict(profile=profile, seed=seed, lineup="/".join(trio), trials=args.trials,
                            wins0=wins[trio[0]], wins1=wins[trio[1]], wins2=wins[trio[2]],
                            abandoned=abandoned, censored=unresolved, unknown_odds=no_odds,
                            galop=packet["galop_draws"], chance=packet["chance_draws"],
                            ordinary_moves=packet["immediate_ordinary_moves"],
                            forced_turns=packet["turn_dispatches"], zero_move_draws=hist.get(0, 0),
                            max_moves_before_draw=max(hist), joint_cells=len(packet["joint"]),
                            wall_s=f"{wall:.6f}", cpu_s=f"{cpu:.6f}", peak_KiB=memory))
    (args.output/"matchup-joint.jsonl.gz").write_bytes(gzip.compress(raw.getvalue().encode(), mtime=0))
    with (args.output/"matchup-summary.csv").open("w") as fp:
        writer = csv.DictWriter(fp, fieldnames=summary[0])
        writer.writeheader()
        writer.writerows(summary)


if __name__ == "__main__":
    main()
