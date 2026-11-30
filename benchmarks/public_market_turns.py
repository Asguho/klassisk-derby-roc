"""Check every reached management menu of one full game plus a solved final."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from native_measure import measure

ROOT = Path(__file__).resolve().parents[1]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--market", type=Path, default=ROOT / ".build/public-market-advice")
    cli.add_argument("--solver", type=Path, default=ROOT / ".build/tournament-bound")
    cli.add_argument("--menu", type=Path, default=ROOT / ".build/derby-r6")
    cli.add_argument("--census-only", action="store_true")
    args = cli.parse_args()
    source = (ROOT / "data/decision-live-exact.game").read_text().splitlines(keepends=True)
    base = next(i for i, line in enumerate(source) if line.startswith("answer "))
    cases = []
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp) / "prefix.game"
        for i in range(len(source)-base+1):
            f.write_text("".join(source[:base+i]))
            meta = json.loads(subprocess.check_output([args.menu, "training-menu", f]))
            if not meta["phase"].startswith("manage"):
                continue
            raw, wall, cpu, peak = measure(args.market, [str(f)])
            row = json.loads(raw)
            assert row["actions"] == meta["legal_action_count"]
            assert row["paths"] >= row["worlds"] >= 1
            row.update(answers=i, wall=wall, cpu=cpu, peak_KiB=peak)
            cases.append(row)
        totals = {key: sum(r[key] for r in cases) for key in ("paths","worlds")}
        result = dict(cases=cases, totals=totals)
        if not args.census_only:
            # Decline entry and management at every public decision for nine
            # races. At the final manager in race ten no horses have any wins.
            transcript = "training 1 1\ngame 5 0 strict\npolicies cash cash cash\n"
            managers = 0
            for step in range(200):
                f.write_text(transcript)
                meta = json.loads(subprocess.check_output([args.menu, "training-menu", f]))
                if meta["race"] == 10 and meta["phase"] == "manage1":
                    managers += 1
                    if managers == 3:
                        break
                assert meta["phase"] in {"manage1", "entry"}
                transcript += "answer 0\n"
            assert managers == 3
            merged = json.loads(subprocess.check_output([args.market, f, "80", "1000000"]))
            raw = json.loads(subprocess.check_output([args.solver, f, "80", "1000000", "no-memo"]))
            assert merged["primary_vector_exact"] and raw["status"] == "exact-conditional"
            assert merged["win_lower"] == raw["win_lower_numerators"]
            assert merged["chosen"] == raw["root_action_id"]
            assert len(merged["actions"]) == len(raw["actions"]) == meta["legal_action_count"]
            for a,b in zip(merged["actions"], raw["actions"]):
                assert a["id"] == b["id"] and a["label"] == b["label"]
                assert a["win_lower"] == b["win_lower_numerators"] == a["win_upper"] == b["win_upper_numerators"]
                assert a["wealth_lower"] == b["wealth_lower_numerators"] == a["wealth_upper"] == b["wealth_upper_numerators"]
            result["differential"] = dict(answers=step, chosen=merged["chosen"], branches_verified=len(merged["actions"]), compressed_visits=merged["visited"], ordinary_visits=raw["stats"]["visited"], root=merged)
    out = ROOT / "benchmarks" / ("public-market-census.json" if args.census_only else "public-market-turns.json")
    out.write_text(json.dumps(result, indent=2)+"\n")
    print(out, len(cases), totals, "differential", "differential" in result)

if __name__ == "__main__":
    main()
