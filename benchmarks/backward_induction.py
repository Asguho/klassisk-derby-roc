#!/usr/bin/env python3
"""Approximate backward induction over management turns.

    python3 benchmarks/backward_induction.py states --out DIR --first F --games N [--models BUNDLE]
    python3 benchmarks/backward_induction.py fit    --states DIR --out PASS_DIR
    python3 benchmarks/backward_induction.py play   --models BUNDLE --seats bi checklist checklist --out FILE

`states` self-plays games and stores one snapshot per management turn, split by cell
(rR_mM: race R, M seats still to manage). `fit` labels and fits the cells backwards,
race 10 to 2 and M = 0..3 within a race, so every label uses only models already fitted
in this pass. `play` runs seat-rotated games of the fitted policy against fixed policies.
The Roc side is `derby bi FILE` (src/Backward.roc); fitting is benchmarks/bi_fit.py.
"""
import argparse
import concurrent.futures as cf
import gzip
import json
import math
import os
import subprocess
import sys
import tempfile
import time
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BINARY = ROOT / ".build" / "derby"
FIT_PYTHON = ROOT / ".venv" / "bin" / "python"
FIT_SCRIPT = ROOT / "benchmarks" / "bi_fit.py"
CELLS = [(race, rem) for race in range(10, 1, -1) for rem in range(4)]
TRAINING_GAMES = (1_000_000_000, 2_000_000_000)
EVALUATION_GAMES = (3_000_000_000, 4_000_000_000)


def cell_name(race, rem):
    return f"r{race}_m{rem}"


def run_bi(binary, text):
    """Run `derby bi` on an input text; return stdout."""
    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False) as fh:
        fh.write(text)
        path = fh.name
    try:
        r = subprocess.run([str(binary), "bi", path], capture_output=True, text=True)
    finally:
        os.unlink(path)
    if r.returncode != 0:
        raise RuntimeError(f"derby bi failed: {r.stderr.strip()[-2000:]}")
    return r.stdout


def models_line(bundle):
    return f"models {Path(bundle).resolve()}" if bundle else "models none"


def parallel_map(fn, items, jobs):
    with cf.ThreadPoolExecutor(jobs) as ex:
        yield from ex.map(fn, items)


# ---------------------------------------------------------------- states

def states(args):
    out = Path(args.out)
    (out / "shards").mkdir(parents=True, exist_ok=True)
    if not TRAINING_GAMES[0] <= args.first < args.first + args.games <= TRAINING_GAMES[1]:
        raise SystemExit("training games must lie in [1e9, 2e9)")
    blocks = [(g, min(args.chunk, args.first + args.games - g)) for g in range(args.first, args.first + args.games, args.chunk)]

    def shard(block):
        g, n = block
        path = out / "shards" / f"{g}-{n}.txt.gz"
        if path.exists():
            return path
        text = "\n".join([f"bi-states {g} {n}", f"explore {args.explore}", "behaviours " + " ".join(args.behaviours), models_line(args.models)])
        data = run_bi(args.binary, text)
        tmp = path.with_suffix(".part")
        tmp.write_bytes(gzip.compress(data.encode(), 6))
        tmp.rename(path)
        return path

    begin = time.time()
    paths = list(parallel_map(shard, blocks, args.jobs))
    writers = {}
    counts = defaultdict(int)
    for path in paths:
        for line in gzip.decompress(path.read_bytes()).decode().splitlines():
            race, rem, rest = line.split(" ", 2)
            name = cell_name(int(race), int(rem))
            if name not in writers:
                writers[name] = gzip.open(out / f"{name}.txt.gz", "wt", compresslevel=6)
            writers[name].write(rest + "\n")
            counts[name] += 1
    for w in writers.values():
        w.close()
    meta = {"first": args.first, "games": args.games, "explore": args.explore, "behaviours": args.behaviours,
            "models": str(args.models) if args.models else None, "cells": dict(sorted(counts.items())),
            "wall_s": round(time.time() - begin, 1)}
    (out / "states.json").write_text(json.dumps(meta, indent=2) + "\n")
    print(json.dumps(meta))


# ---------------------------------------------------------------- fit

def read_states(path, limit):
    rows = []
    with gzip.open(path, "rt") as fh:
        for line in fh:
            rows.append(line.rstrip("\n"))
            if limit and len(rows) >= limit:
                break
    return rows


def bundle(models, out):
    subprocess.run([str(FIT_PYTHON), str(FIT_SCRIPT), "bundle", "--out", str(out)] + [str(m) for m in models], check=True)


def fit(args):
    work = Path(args.out)
    (work / "labels").mkdir(parents=True, exist_ok=True)
    (work / "models").mkdir(parents=True, exist_ok=True)
    states_dir = Path(args.states)
    fitted = sorted((work / "models").glob("r*_m*.txt"), key=lambda p: p.name)
    reports = {}
    report_path = work / "fit.json"
    if report_path.exists():
        reports = json.loads(report_path.read_text())
    races = set(range(args.lo, args.hi + 1))
    for race, rem in CELLS:
        if race not in races:
            continue
        name = cell_name(race, rem)
        model = work / "models" / f"{name}.txt"
        if model.exists():
            continue
        current = work / "bundle.txt"
        if fitted:
            bundle(fitted, current)
        rows = read_states(states_dir / f"{name}.txt.gz", args.max_states)
        blocks = [rows[i:i + args.chunk] for i in range(0, len(rows), args.chunk)]
        begin = time.time()

        def label(item):
            i, block = item
            path = work / "labels" / f"{name}-{i:05d}.tsv.gz"
            if path.exists():
                return path
            sims = args.sims if rem == 0 else args.sims_play
            head = ["bi-label", models_line(current if fitted else None), f"cell {race} {rem}", f"sims {sims}", f"seed {args.seed}"]
            data = run_bi(args.binary, "\n".join(head + ["state " + r for r in block]))
            tmp = path.with_suffix(".part")
            tmp.write_bytes(gzip.compress(data.encode(), 6))
            tmp.rename(path)
            return path

        labels = list(parallel_map(label, list(enumerate(blocks)), args.jobs))
        label_s = time.time() - begin
        rep = work / "reports" / f"{name}.json"
        rep.parent.mkdir(exist_ok=True)
        cmd = [str(FIT_PYTHON), str(FIT_SCRIPT), "fit", "--cell", name, "--out", str(model), "--report", str(rep)] + args.fit_args + [str(p) for p in labels]
        subprocess.run(cmd, check=True)
        r = json.loads(rep.read_text())
        r.update({"states": len(rows), "label_wall_s": round(label_s, 1), "fit_wall_s": round(time.time() - begin - label_s, 1)})
        reports[name] = r
        report_path.write_text(json.dumps(reports, indent=2) + "\n")
        fitted.append(model)
        print(f"{name}: {len(rows)} states, label {label_s:.0f}s, " + ", ".join(f"{k}={r[k]}" for k in ("valid_r2", "valid_mse", "n_iter") if k in r), flush=True)
    bundle(sorted((work / "models").glob("r*_m*.txt")), work / "bundle.txt")


# ---------------------------------------------------------------- validate

def validate(args):
    """Model prediction against games finished by the models themselves, on held-out states."""
    states_dir = Path(args.states)
    out = {}
    cells = [c for c in CELLS if c[0] in set(args.races)]
    for race, rem in cells:
        name = cell_name(race, rem)
        path = states_dir / f"{name}.txt.gz"
        if not path.exists():
            continue
        rows = read_states(path, args.per_cell)
        blocks = [rows[i:i + args.chunk] for i in range(0, len(rows), args.chunk)]

        def shard(block):
            head = ["bi-rollout", models_line(args.models), f"trials {args.trials}", f"seed {args.seed}"]
            return run_bi(args.binary, "\n".join(head + ["state " + r for r in block]))

        pairs = []
        actors = []
        for text in parallel_map(shard, blocks, args.jobs):
            for line in text.strip().splitlines()[1:]:
                v = line.split(",")
                actor = int(v[3])
                pred, mean = [float(x) for x in v[4:7]], [float(x) for x in v[7:10]]
                pairs += list(zip(pred, mean))
                if actor >= 0:
                    actors.append((pred[actor], mean[actor]))
        n = len(pairs)
        mse = sum((p - m) ** 2 for p, m in pairs) / n
        bias = sum(p - m for p, m in pairs) / n
        # Sampling noise of the rollout means: E[m(1-m)]/trials bounds what mse can reach.
        noise = sum(m * (1 - m) for _, m in pairs) / n / args.trials
        bins = defaultdict(list)
        for p, m in pairs:
            bins[min(9, int(p * 10))].append((p, m))
        out[name] = {"seat_rows": n, "mse": round(mse, 5), "noise_floor": round(noise, 5), "rmse_excess": round(math.sqrt(max(0.0, mse - noise)), 4),
                     "bias": round(bias, 4),
                     "actor_bias": round(sum(p - m for p, m in actors) / len(actors), 4) if actors else None,
                     "calibration": [[k, len(v), round(sum(p for p, _ in v) / len(v), 3), round(sum(m for _, m in v) / len(v), 3)] for k, v in sorted(bins.items())]}
        print(name, json.dumps({k: out[name][k] for k in ("seat_rows", "mse", "noise_floor", "rmse_excess", "actor_bias")}), flush=True)
    Path(args.out).write_text(json.dumps(out, indent=2) + "\n")


# ---------------------------------------------------------------- play

def play(args):
    end = args.first + args.count
    if not EVALUATION_GAMES[0] <= args.first < end <= EVALUATION_GAMES[1]:
        raise SystemExit("evaluation games must lie in [3e9, 4e9)")
    blocks = [(g, min(args.chunk, end - g)) for g in range(args.first, end, args.chunk)]

    def shard(block):
        g, n = block
        text = "\n".join([f"bi-play {g} {n}", "seats " + " ".join(args.seats), "rotate", models_line(args.models)])
        return run_bi(args.binary, text)

    rows = []
    for out in parallel_map(shard, blocks, args.jobs):
        lines = out.strip().splitlines()
        for line in lines[1:]:
            g, focal, u0, u1, u2, frontier, toto, s0, s1, s2, w0, w1, w2 = line.split(",")
            rows.append((int(g), int(focal), [int(u0), int(u1), int(u2)], int(frontier), int(toto), [int(s0), int(s1), int(s2)], [int(w0), int(w1), int(w2)]))
    summary = summarize(rows, args.seats)
    Path(args.out).write_text(json.dumps({"seats": args.seats, "models": str(args.models), "first": args.first, "count": args.count,
                                          "summary": summary, "games": [list(r) for r in rows]}) + "\n")
    print(json.dumps({"seats": args.seats, **summary}))


def horse_ages(binary):
    rows = json.loads(subprocess.run([str(binary), "horses"], capture_output=True, text=True, check=True).stdout)
    return {h["name"]: h["age"] for h in rows}


def turn_parts(before, after, ages):
    """Readable components of one management turn from the traced holdings."""
    def field(text, key):
        m = text.split(f"{key} ", 1)[1].split(" ", 1)[0]
        return m
    def items(text, key):
        v = text.split(" horses", 1)[1] if key == "horses" else field(text, key)
        return set(filter(None, v.strip().split("/")))
    parts = []
    for c in sorted(items(after, "companies") - items(before, "companies")):
        parts.append(f"buy {c}")
    for c in sorted(items(before, "companies") - items(after, "companies")):
        parts.append(f"sell {c}")
    hb, ha = items(before, "horses"), items(after, "horses")
    for h in sorted(ha - hb):
        parts.append(f"buy {ages.get(h, '?')}yo horse")
    for h in sorted(hb - ha):
        parts.append(f"sell {ages.get(h, '?')}yo horse")
    for key, word in (("shares", "share"), ("bonds", "bond"), ("star", "star jockey")):
        d = int(field(after, key)) - int(field(before, key))
        if d > 0:
            parts.append(f"buy {word}")
        elif d < 0:
            parts.append(f"sell {word}")
    d = int(field(after, "debt")) - int(field(before, "debt"))
    if d > 0:
        parts.append("borrow")
    elif d < 0:
        parts.append("repay")
    return parts or ["pass"]


def traces(args):
    """What the focal policy does, race by race, from traced games."""
    end = args.first + args.count
    blocks = [(g, min(args.chunk, end - g)) for g in range(args.first, end, args.chunk)]

    def shard(block):
        g, n = block
        return run_bi(args.binary, "\n".join([f"bi-play {g} {n}", "seats " + " ".join(args.seats), "rotate", "trace", models_line(args.models)]))

    ages = horse_ages(args.binary)
    focal_name = None
    by_race = defaultdict(lambda: defaultdict(int))
    turns = defaultdict(int)
    for text in parallel_map(shard, blocks, args.jobs):
        for line in text.splitlines():
            if not line.startswith("# race"):
                continue
            head, rest = line[2:].split(": ", 1)
            _, race, _, seat, how = head.split(" ", 4)
            before, after = rest.split(" -> ")
            focal_name = focal_name or args.focal
            if how != args.focal:
                continue
            turns[int(race)] += 1
            for part in set(turn_parts(before, after, ages)):
                by_race[int(race)][part] += 1
    out = {str(r): {"turns": turns[r], "share_of_turns": {k: round(v / turns[r], 3) for k, v in sorted(by_race[r].items(), key=lambda kv: -kv[1])}} for r in sorted(by_race)}
    Path(args.out).write_text(json.dumps({"seats": args.seats, "focal": args.focal, "games": args.count, "races": out}, indent=2) + "\n")
    for r in sorted(out, key=int):
        top = ", ".join(f"{k} {v:.0%}" for k, v in list(out[r]["share_of_turns"].items())[:6])
        print(f"race {r}: {top}")


def summarize(rows, seats):
    """Win share of each role (focal = role 0) with a normal 95% interval."""
    out = {}
    for role in range(3):
        vals = [r[2][(r[1] + role) % 3] / 6 for r in rows]
        n = len(vals)
        mean = sum(vals) / n
        sd = math.sqrt(sum((v - mean) ** 2 for v in vals) / (n - 1)) if n > 1 else 0.0
        out[f"role{role}_{seats[role]}"] = {"win": round(mean, 4), "ci95": [round(mean - 1.96 * sd / math.sqrt(n), 4), round(mean + 1.96 * sd / math.sqrt(n), 4)]}
    out["games"] = len(rows)
    out["frontier"] = sum(r[3] for r in rows)
    pots = sorted(r[4] for r in rows if not r[3])
    q = lambda f: pots[min(len(pots) - 1, int(f * len(pots)))]
    out["final_toto"] = {"mean": round(sum(pots) / len(pots)), "p10": q(0.1), "median": q(0.5), "p90": q(0.9)}
    done = [r for r in rows if not r[3]]
    def quantiles(xs):
        xs = sorted(xs)
        return {"p10": xs[int(0.1 * len(xs))], "median": xs[len(xs) // 2], "p90": xs[min(len(xs) - 1, int(0.9 * len(xs)))]}
    # Final wealth in kr. (after Toto payout): each role, and the game's winner.
    for role in range(3):
        out[f"role{role}_wealth"] = quantiles([r[6][(r[1] + role) % 3] for r in done])
    out["winner_wealth"] = quantiles([max(r[6]) for r in done])
    # Shares held by each role at the end (focal seat = role 0).
    for role in range(3):
        out[f"role{role}_shares_mean"] = round(sum(r[5][(r[1] + role) % 3] for r in rows) / len(rows), 2)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--binary", type=Path, default=BINARY)
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    sub = ap.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("states")
    s.add_argument("--out", required=True)
    s.add_argument("--first", type=int, default=TRAINING_GAMES[0])
    s.add_argument("--games", type=int, required=True)
    s.add_argument("--chunk", type=int, default=250)
    s.add_argument("--explore", type=int, default=8, help="a turn is a uniformly random plan with chance 1/DEN")
    s.add_argument("--behaviours", nargs="+", default=["checklist", "solver", "shares", "horses", "cash", "random"])
    s.add_argument("--models", type=Path)
    s.set_defaults(run=states)

    f = sub.add_parser("fit")
    f.add_argument("--states", required=True)
    f.add_argument("--out", required=True)
    f.add_argument("--sims", type=int, default=32, help="sampled races per post-management state (M = 0)")
    f.add_argument("--sims-play", type=int, default=16, help="sampled races after the remaining managers play (M > 0)")
    f.add_argument("--seed", type=int, required=True, help="use a new seed every pass")
    f.add_argument("--chunk", type=int, default=500)
    f.add_argument("--max-states", type=int, default=0)
    f.add_argument("--lo", type=int, default=2)
    f.add_argument("--hi", type=int, default=10)
    f.add_argument("--fit-args", nargs=argparse.REMAINDER, default=[])
    f.set_defaults(run=fit)

    v = sub.add_parser("validate")
    v.add_argument("--states", required=True)
    v.add_argument("--models", type=Path, required=True)
    v.add_argument("--races", type=int, nargs="+", default=list(range(2, 11)))
    v.add_argument("--per-cell", type=int, default=200)
    v.add_argument("--trials", type=int, default=64)
    v.add_argument("--seed", type=int, default=777)
    v.add_argument("--chunk", type=int, default=10)
    v.add_argument("--out", required=True)
    v.set_defaults(run=validate)

    t = sub.add_parser("traces")
    t.add_argument("--models", type=Path)
    t.add_argument("--seats", nargs=3, required=True)
    t.add_argument("--focal", default="Greedy", help="traced behaviour name to summarise, e.g. Greedy or Look(6, 32)")
    t.add_argument("--first", type=int, default=EVALUATION_GAMES[0] + 500_000)
    t.add_argument("--count", type=int, default=1500)
    t.add_argument("--chunk", type=int, default=50)
    t.add_argument("--out", required=True)
    t.set_defaults(run=traces)

    p = sub.add_parser("play")
    p.add_argument("--models", type=Path)
    p.add_argument("--seats", nargs=3, required=True)
    p.add_argument("--first", type=int, default=EVALUATION_GAMES[0])
    p.add_argument("--count", type=int, default=6000)
    p.add_argument("--chunk", type=int, default=200)
    p.add_argument("--out", required=True)
    p.set_defaults(run=play)

    args = ap.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
