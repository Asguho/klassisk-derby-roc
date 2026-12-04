#!/usr/bin/env python3
"""Summarise what the online management solver chose, from solve-management shards.

    python3 benchmarks/management_solver_report.py RAW_DIR --run r1 [--run r2] --out benchmarks/management-solver-online.json

For every state with an online block it takes the selected plan (chosen on block B) and its unbiased
block-C gain over the checklist plan of the same state, and groups them by race and by plan type.
Stdlib only.
"""
import argparse
import gzip
import json
import math
import random
from collections import defaultdict
from pathlib import Path

AGES = {2: "2yo", 3: "3yo", 4: "4yo", 5: "5yo"}


def move_label(code):
    """One move code -> readable plan component."""
    parts = code.split(":")
    if parts[0] == "L":
        return "borrow"
    if parts[0] == "R":
        return "repay"
    verb = "buy" if parts[0] == "B" else "sell"
    kind = parts[1]
    if kind == "H":
        return "%s %s horse" % (verb, AGES.get(int(parts[3]), parts[3]))
    if kind == "S":
        return "%s share" % verb
    if kind == "C":
        return "%s %s" % (verb, parts[2])
    if kind == "Bond":
        return "%s bond %s" % (verb, parts[2])
    if kind == "J":
        return "%s star jockey" % verb
    return code


def plan_label(code):
    if code == "":
        return "pass"
    return " + ".join(sorted(move_label(m) for m in code.split("|")))


def mean_of(vec):
    return sum(0 if ch == "x" else int(ch) for ch in vec) / (6.0 * len(vec))


def cluster_ci(rows, reps, rng):
    """Mean of values with a bootstrap CI that resamples games. rows: list of (game, value)."""
    if not rows:
        return None
    by_game = defaultdict(list)
    for g, v in rows:
        by_game[g].append(v)
    games = list(by_game)
    est = sum(v for _, v in rows) / len(rows)
    if len(games) < 2:
        return {"estimate": est, "lo": None, "hi": None, "n": len(rows), "games": len(games)}
    boots = []
    for _ in range(reps):
        tot = 0.0
        cnt = 0
        for _ in games:
            vals = by_game[games[rng.randrange(len(games))]]
            tot += sum(vals)
            cnt += len(vals)
        boots.append(tot / cnt)
    boots.sort()
    return {"estimate": est, "lo": boots[int(0.025 * reps)], "hi": boots[int(0.975 * reps) - 1], "n": len(rows), "games": len(games)}


def load(raw, runs):
    for run in runs:
        for f in sorted(Path(raw).glob(run + "-*.jsonl.gz")):
            with gzip.open(f, "rt") as fh:
                for line in fh:
                    line = line.strip()
                    if line:
                        d = json.loads(line)
                        if "error" not in d:
                            yield run, d


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("raw")
    ap.add_argument("--run", action="append", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--reps", type=int, default=1000)
    args = ap.parse_args()
    rng = random.Random(7)

    states = 0
    by_race = defaultdict(list)          # race -> [(g, label, gain_pp, actions)]
    checklist_labels = defaultdict(lambda: defaultdict(int))
    for run, d in load(args.raw, args.run):
        states += 1
        codes = {s["id"]: s["code"] for s in d["succ"]}
        chk = d["macros"].get("checklist", d["policy"]) if d.get("macros") else d["policy"]
        checklist_labels[d["race"]][plan_label(codes[chk])] += 1
        o = d.get("online")
        if not o or d.get("decided"):
            continue
        cvec = o["c"]["vec"]
        best = o["best"]
        if str(best) not in cvec or str(chk) not in cvec:
            continue
        gain = 100.0 * (mean_of(cvec[str(best)]) - mean_of(cvec[str(chk)]))
        code = codes[best]
        n_actions = 0 if code == "" else len(code.split("|"))
        by_race[d["race"]].append((d["g"], plan_label(code), gain, n_actions, best == chk))

    out = {"runs": args.run, "states": states, "races": {}, "overall": {}}
    everything = []
    for race in sorted(by_race):
        rows = by_race[race]
        everything += rows
        labels = defaultdict(list)
        for g, lab, gain, _, _ in rows:
            labels[lab].append((g, gain))
        top = sorted(labels.items(), key=lambda kv: -len(kv[1]))[:8]
        chk_total = sum(checklist_labels[race].values())
        out["races"][str(race)] = {
            "online_states": len(rows),
            "gain_vs_checklist_pp": cluster_ci([(g, gain) for g, _, gain, _, _ in rows], args.reps, rng),
            "share_same_as_checklist": sum(1 for r in rows if r[4]) / len(rows),
            "share_two_actions": sum(1 for r in rows if r[3] == 2) / len(rows),
            "share_pass": sum(1 for r in rows if r[3] == 0) / len(rows),
            "top_choices": [
                {"plan": lab, "share": len(v) / len(rows), "mean_gain_pp": sum(x for _, x in v) / len(v), "n": len(v)}
                for lab, v in top
            ],
            "checklist_choices": sorted(
                ({"plan": k, "share": v / chk_total} for k, v in checklist_labels[race].items()), key=lambda r: -r["share"]
            )[:6],
        }
    comp = defaultdict(list)
    for g, lab, gain, _, _ in everything:
        for part in lab.split(" + "):
            comp[part].append((g, gain))
    out["overall"] = {
        "online_states": len(everything),
        "gain_vs_checklist_pp": cluster_ci([(g, gain) for g, _, gain, _, _ in everything], args.reps, rng),
        "share_same_as_checklist": sum(1 for r in everything if r[4]) / max(1, len(everything)),
        "share_two_actions": sum(1 for r in everything if r[3] == 2) / max(1, len(everything)),
        "component_frequency": sorted(
            ({"component": k, "share_of_best_plans": len(v) / len(everything)} for k, v in comp.items()),
            key=lambda r: -r["share_of_best_plans"],
        ),
    }
    Path(args.out).write_text(json.dumps(out, indent=2) + "\n")
    print("%d states, %d online; mean online gain vs checklist %.2f pp" % (
        states, len(everything), out["overall"]["gain_vs_checklist_pp"]["estimate"] if everything else math.nan))


if __name__ == "__main__":
    main()
