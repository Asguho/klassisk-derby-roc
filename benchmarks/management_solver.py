#!/usr/bin/env python3
"""Drive the management solver study (research plan v2, Steps 4 and 7).

label       runs `derby solve-management` self-play shards in parallel, checkpointed
            under benchmarks/management-solver/raw-<binary sha16>/ with a manifest.
calibrate   G4: exhaustive truth (A only) against the online schedule on the same states.
tournament  paired `policy-study scan` blocks for two arms on identical seeds.
"""

import argparse
import csv
import fcntl
import gzip
import hashlib
import io
import json
import math
import os
import statistics
import subprocess
import sys
import threading
import time
import zlib
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from contextlib import contextmanager
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "benchmarks" / "management-solver"
ERROR_LIMIT = 0.005
REGRET_LIMIT_PP = 0.5
DEFAULT_SCHEDULE = "128 16 256 6 512 512 4 reseed"
TRUTH_SCHEDULE = "4096 0 0 0 0 0 0 reseed"
TRAINING_SEEDS = (1_000_000_000, 2_000_000_000)
CALIBRATION_FIRST = 2_000_000_000
VERIFICATION_SEEDS = (0, 1_000_000)
SCAN_BLOCK_LIMIT = 10_000
WALL_BUDGET_S = 1.5 * 3600
THROUGHPUT = 10
RACES = range(2, 11)
DEFAULT_FIELDS = (
    ("primary", "checklist", "checklist"),
    ("held-out", "protect-lead", "protect-lead"),
    ("held-out", "adaptive", "adaptive"),
    ("stress", "shares", "cash"),
    ("stress", "cash", "shares"),
    ("stress", "horses", "horses"),
)
BAD_SHARD = (OSError, EOFError, zlib.error, ValueError, KeyError, TypeError)


def now():
    return time.strftime("%Y-%m-%dT%H:%M:%S%z")


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def git_state():
    def git(*words):
        return subprocess.run(
            ["git", *words], cwd=ROOT, capture_output=True, check=True
        ).stdout

    untracked = git("ls-files", "--others", "--exclude-standard", "--", "src")
    return {
        "head": git("rev-parse", "HEAD").decode().strip(),
        "diff_sha256": hashlib.sha256(git("diff")).hexdigest(),
        "untracked_src_sha256": {
            name: sha256_file(ROOT / name) for name in untracked.decode().split()
        },
    }


@contextmanager
def exclusive(directory):
    directory.mkdir(parents=True, exist_ok=True)
    with open(directory / ".lock", "w") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise SystemExit(f"{directory} is locked by another driver") from None
        for stale in directory.glob("*.part"):
            stale.unlink()
        yield


def write_atomic(path, data):
    part = path.with_name(path.name + ".part")
    part.write_bytes(data)
    os.replace(part, path)


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    write_atomic(path, (json.dumps(value, indent=2) + "\n").encode())


# Live children, so an interrupt can stop them; `stopping` keeps new ones from starting meanwhile.
children = set()
children_lock = threading.Lock()
stopping = threading.Event()


def run_child(command, stdout_path):
    """Run one single-threaded binary; return exit code, wall and CPU seconds, stderr tail."""
    begin = time.monotonic()
    err_path = stdout_path.with_name(stdout_path.name + ".err.part")
    with open(stdout_path, "wb") as out, open(err_path, "wb") as err:
        with children_lock:
            if stopping.is_set():
                raise RuntimeError("interrupted")
            child = subprocess.Popen([str(w) for w in command], stdout=out, stderr=err)
            children.add(child)
        try:
            _, status, usage = os.wait4(child.pid, 0)
        finally:
            with children_lock:
                children.discard(child)
        child.returncode = os.waitstatus_to_exitcode(status)
    stderr = err_path.read_bytes()[-2000:].decode(errors="replace").strip()
    err_path.unlink()
    wall = time.monotonic() - begin
    return child.returncode, wall, usage.ru_utime + usage.ru_stime, stderr


def run_parallel(tasks, worker, jobs, describe):
    """Yield (task, result) as they finish, printing progress to stderr. An interrupt cancels the queued tasks
    and kills the running children before it propagates."""
    begin = time.monotonic()
    stopping.clear()
    pool = ThreadPoolExecutor(max_workers=jobs)
    try:
        futures = {pool.submit(worker, *task): task for task in tasks}
        for done, future in enumerate(as_completed(futures), 1):
            task = futures[future]
            result = future.result()
            elapsed = time.monotonic() - begin
            eta = elapsed / done * (len(tasks) - done)
            print(
                f"[{done}/{len(tasks)}] {describe(task, result)} "
                f"elapsed {elapsed:.0f}s eta {eta:.0f}s",
                file=sys.stderr,
                flush=True,
            )
            yield task, result
    except BaseException:
        with children_lock:
            stopping.set()
            for child in children:
                child.kill()
        pool.shutdown(wait=False, cancel_futures=True)
        raise
    pool.shutdown()


# ---------------------------------------------------------------- statistics


def t_quantile(p, df):
    """Student t quantile by the Cornish-Fisher expansion (error < 1e-3 for df >= 3)."""
    z = statistics.NormalDist().inv_cdf(p)
    terms = (
        (z**3 + z) / 4,
        (5 * z**5 + 16 * z**3 + 3 * z) / 96,
        (3 * z**7 + 19 * z**5 + 17 * z**3 - 15 * z) / 384,
        (79 * z**9 + 776 * z**7 + 1482 * z**5 - 1920 * z**3 - 945 * z) / 92160,
    )
    return z + sum(term / df ** (power + 1) for power, term in enumerate(terms))


def t_interval(values):
    n = len(values)
    mean = statistics.mean(values)
    if n < 2:
        return {"n": n, "mean": mean, "ci95": None}
    half = t_quantile(0.975, n - 1) * statistics.stdev(values) / math.sqrt(n)
    return {"n": n, "mean": mean, "ci95": [mean - half, mean + half]}


def wilson(share, n, z=1.959963984540054):
    """Wilson score interval for a mean of [0, 1] outcomes (split wins count fractionally)."""
    scale = 1 + z * z / n
    centre = (share + z * z / (2 * n)) / scale
    half = z * math.sqrt(share * (1 - share) / n + z * z / (4 * n * n)) / scale
    return [centre - half, centre + half]


def percentile(values, q):
    ordered = sorted(values)
    return ordered[max(0, math.ceil(q * len(ordered)) - 1)]


def win_rate(vector):
    """Mean utility of a trial vector: '0'-'6' sixths, 'x' (frontier) counts as 0."""
    return sum(int(c) for c in vector if c != "x") / (6 * len(vector))


# ---------------------------------------------------------------- labelling


def schedule_arg(text):
    words = text.split()
    if (
        len(words) != 8
        or not all(w.isdigit() for w in words[:7])
        or words[7] not in ("reseed", "carry")
    ):
        raise argparse.ArgumentTypeError(
            "expected 'N_A R_KEEP N_R B_TOP N_B N_C SUB_DEN reseed|carry'"
        )
    return " ".join(words)


def races_arg(text):
    lo, _, hi = text.partition("-")
    try:
        races = [int(lo), int(hi)]
    except ValueError:
        raise argparse.ArgumentTypeError("expected LO-HI") from None
    if not RACES[0] <= races[0] <= races[1] <= RACES[-1]:
        raise argparse.ArgumentTypeError("races must satisfy 2 <= LO <= HI <= 10")
    return races


def profile_text(path):
    text = path.read_text().strip()
    heads = [line.split()[0] for line in text.splitlines() if line.strip()]
    if "game" not in heads or "policies" not in heads:
        raise SystemExit(f"{path}: a profile needs 'game' and 'policies' lines")
    reserved = {"schedule", "analysis", "selfplay", "advice"} & set(heads)
    if reserved:
        raise SystemExit(f"{path}: the driver writes {sorted(reserved)} itself")
    return text


def shard_name(run, first, count, races):
    tail = f"-races{races[0]}-{races[1]}" if races else ""
    return f"{run}-{first}-{count}{tail}.jsonl.gz"


def solver_input(config, first, count, races):
    selfplay = ["selfplay", str(first), str(count), config["filter"]]
    if config["rotate"]:
        selfplay.append("rotate")
    if config["explore"]:
        selfplay += ["explore", str(config["explore"])]
    if races:
        selfplay += ["races", f"{races[0]}-{races[1]}"]
    lines = [
        f"schedule {config['schedule']}",
        f"analysis {config['analysis']}",
        " ".join(selfplay),
        config["profile"],
    ]
    return "\n".join(lines) + "\n"


def check_lines(text, first, count, races):
    """Validate solver output; return (state lines, error lines)."""
    states = errors = 0
    for line in filter(str.strip, text.splitlines()):
        row = json.loads(line)
        if not first <= row["g"] < first + count:
            raise ValueError(f"game {row['g']} outside {first}+{count}")
        if "error" in row:
            errors += 1
            continue
        if races and not races[0] <= row["race"] <= races[1]:
            raise ValueError(f"race {row['race']} outside {races}")
        if not row["succ"] or row["policy"] is None:
            raise ValueError(f"state g={row['g']} race={row['race']} has no plans")
        states += 1
    return states, errors


def read_rows(path):
    return [json.loads(line) for line in gzip.decompress(path.read_bytes()).splitlines() if line.strip()]


def label_shard(binary, raw, config, first, count, races, name):
    spec = raw / (name + ".in.part")
    stdout = raw / (name + ".out.part")
    spec.write_text(solver_input(config, first, count, races))
    record = {"first": first, "count": count, "races": races, "started": now()}
    code, wall, cpu, stderr = run_child([binary, "solve-management", spec], stdout)
    spec.unlink()
    record.update(finished=now(), wall_s=round(wall, 3), cpu_s=round(cpu, 3))
    try:
        if code != 0:
            raise ValueError(f"exit {code}: {stderr}")
        text = stdout.read_text()
        record["states"], record["errors"] = check_lines(text, first, count, races)
        write_atomic(raw / name, gzip.compress(text.encode(), mtime=0))
    except BAD_SHARD as problem:
        record["failed"] = str(problem)
    finally:
        stdout.unlink()
    return record


def label_runs(binary, out, runs, jobs):
    """Label every shard of `runs` [(run, config, [(first, count, races)])] once.

    Returns (raw directory, manifest, per-run record lists for the planned shards).
    """
    digest = sha256_file(binary)
    raw = out / f"raw-{digest[:16]}"
    with exclusive(raw):
        manifest_path = raw / "manifest.json"
        manifest = (
            json.loads(manifest_path.read_text())
            if manifest_path.exists()
            else {"binary_sha256": digest, "runs": {}, "invocations": []}
        )
        invocation = {"binary": str(binary), "git": git_state(), "started": now()}
        planned = {}
        todo = []
        for run, config, shards in runs:
            entry = manifest["runs"].setdefault(run, {"config": config, "shards": {}})
            if entry["config"] != config:
                raise SystemExit(
                    f"run {run} in {raw} was labelled with a different configuration:\n"
                    f"{json.dumps(entry['config'], indent=2)}"
                )
            planned[run] = []
            for first, count, races in shards:
                name = shard_name(run, first, count, races)
                planned[run].append(name)
                path = raw / name
                if path.exists():
                    try:
                        text = gzip.decompress(path.read_bytes()).decode()
                        states, errors = check_lines(text, first, count, races)
                    except BAD_SHARD as problem:
                        print(f"discarding invalid {name}: {problem}", file=sys.stderr)
                        path.unlink()
                    else:
                        record = entry["shards"].setdefault(
                            name, {"first": first, "count": count, "races": races}
                        )
                        record.update(states=states, errors=errors)
                        continue
                todo.append((binary, raw, config, first, count, races, name))
        write_json(manifest_path, manifest)

        def describe(task, record):
            if "failed" in record:
                return f"{task[-1]} FAILED {record['failed'][:200]}"
            return f"{task[-1]} {record['states']} states {record['errors']} errors {record['wall_s']:.0f}s"

        runs_of = {name: run for run, names in planned.items() for name in names}
        for task, record in run_parallel(todo, label_shard, jobs, describe):
            manifest["runs"][runs_of[task[-1]]]["shards"][task[-1]] = record
            write_json(manifest_path, manifest)
        records = {
            run: [manifest["runs"][run]["shards"][name] for name in names]
            for run, names in planned.items()
        }
        invocation.update(
            finished=now(),
            shards_run=len(todo),
            failed=sum("failed" in r for rs in records.values() for r in rs),
            states=sum(r.get("states", 0) for rs in records.values() for r in rs),
            errors=sum(r.get("errors", 0) for rs in records.values() for r in rs),
            seed_ranges={
                run: sorted({(r["first"], r["first"] + r["count"] - 1) for r in rs})
                for run, rs in records.items()
            },
        )
        manifest["invocations"].append(invocation)
        write_json(manifest_path, manifest)
    return raw, manifest, records


def fail_on_problems(records):
    """Exit loudly on failed shards or an error-line share above ERROR_LIMIT (shards are kept)."""
    failed = [r for r in records if "failed" in r]
    if failed:
        raise SystemExit(
            f"{len(failed)} shard(s) failed, e.g. games {failed[0]['first']}+{failed[0]['count']}: "
            f"{failed[0]['failed'][:500]}"
        )
    states = sum(r["states"] for r in records)
    errors = sum(r["errors"] for r in records)
    if errors > ERROR_LIMIT * (states + errors):
        raise SystemExit(
            f"error lines {errors} of {states + errors} exceed {ERROR_LIMIT:.1%}; shards kept"
        )


def rollouts(state, n_r):
    count = sum(len(s["a"]) for s in state["succ"])
    online = state["online"]
    if online:
        count += len(online["shortlist"]) * n_r
        count += sum(len(v) for v in online["b"]["vec"].values())
        count += sum(len(v) for v in online["c"]["vec"].values())
    return count


def label_summary(rows, records, schedule):
    states = [r for r in rows if "error" not in r]
    errors = [r for r in rows if "error" in r]
    n_r = int(schedule.split()[2])
    by_race = {}
    for race in sorted({s["race"] for s in states}):
        group = [s for s in states if s["race"] == race]
        sizes = [len(s["succ"]) for s in group]
        by_race[str(race)] = {
            "states": len(group),
            "successors_mean": statistics.mean(sizes),
            "successors_max": max(sizes),
            "decided_share": sum(s["decided"] for s in group) / len(group),
            "explored": sum(s["explored"] for s in group),
            "online": sum(s["online"] is not None for s in group),
            "rollouts_per_state": statistics.mean(rollouts(s, n_r) for s in group),
        }
    timed = [r for r in records if "cpu_s" in r]
    cpu = sum(r["cpu_s"] for r in timed)
    timed_games = sum(r["count"] for r in timed)
    timed_states = sum(r["states"] for r in timed)
    cpu_per_game = cpu / timed_games if timed_games else None
    total_rollouts = sum(rollouts(s, n_r) for s in states)
    pseeds = Counter(s["pseed"] for s in states)
    return {
        "games": sum(r["count"] for r in records),
        "states": len(states),
        "error_lines": len(errors),
        "error_share": len(errors) / len(rows) if rows else 0,
        "error_messages": dict(Counter(e["error"] for e in errors).most_common(5)),
        "duplicate_pseeds": sum(c - 1 for c in pseeds.values() if c > 1),
        "decided_share": sum(s["decided"] for s in states) / len(states) if states else None,
        "online_states": sum(s["online"] is not None for s in states),
        "by_race": by_race,
        "timing": {
            "timed_shards": len(timed),
            "cpu_s": cpu,
            "wall_s_per_shard_max": max((r["wall_s"] for r in timed), default=None),
            "cpu_s_per_state": cpu / timed_states if timed_states else None,
            "cpu_s_per_game": cpu_per_game,
            "cpu_s_per_rollout": cpu / total_rollouts
            if total_rollouts and len(timed) == len(records)
            else None,
            "games_within_budget": math.floor(WALL_BUDGET_S * THROUGHPUT / cpu_per_game)
            if cpu_per_game
            else None,
            "budget_assumption": f"{WALL_BUDGET_S / 3600:g} h wall at {THROUGHPUT}x throughput",
        },
    }


def label(args):
    if args.games < 1 or args.chunk < 1:
        raise SystemExit("--games and --chunk must be positive")
    if not args.round.isalnum():
        raise SystemExit("--round must be alphanumeric (it names the shard files)")
    if not TRAINING_SEEDS[0] <= args.first <= args.first + args.games <= TRAINING_SEEDS[1]:
        raise SystemExit(f"training games must lie in [{TRAINING_SEEDS[0]}, {TRAINING_SEEDS[1]})")
    config = {
        "schedule": args.schedule,
        "analysis": args.analysis,
        "profile": profile_text(args.profile),
        "filter": "focal" if args.focal_rotate else "all",
        "rotate": args.focal_rotate,
        "explore": args.explore,
        "races": args.races,
    }
    end = args.first + args.games
    shards = [
        (first, min(args.chunk, end - first), args.races)
        for first in range(args.first, end, args.chunk)
    ]
    run = f"r{args.round}"
    raw, manifest, records = label_runs(args.binary, args.out, [(run, config, shards)], args.jobs)
    finished = {
        name: r
        for name, r in manifest["runs"][run]["shards"].items()
        if "failed" not in r and (raw / name).exists()
    }
    rows = [row for name in finished for row in read_rows(raw / name)]
    summary = {
        "run": run,
        "binary_sha256": manifest["binary_sha256"],
        "raw": str(raw.relative_to(ROOT)) if raw.is_relative_to(ROOT) else str(raw),
        "config": config,
        "git": manifest["invocations"][-1]["git"],
        **label_summary(rows, list(finished.values()), args.schedule),
    }
    write_json(args.out / f"label-{run}.json", summary)
    print(json.dumps({k: summary[k] for k in ("states", "error_lines", "decided_share")}))
    fail_on_problems(records[run])


# ---------------------------------------------------------------- calibration (G4)


def run_key(prefix, config):
    digest = hashlib.sha256(json.dumps(config, sort_keys=True).encode()).hexdigest()
    return f"{prefix}-{digest[:8]}"


def state_key(state):
    return state["g"], state["race"], state["seat"]


def calibration_summary(truth_rows, online_rows):
    """G4 metrics. Regret is measured against a reference chosen on the first half of the truth trials and scored,
    like the online pick, on the second half: the maximum of many noisy truth means is biased upward, so a regret
    taken against max(truth) would be positive even for a perfect pick (the max-based value is reported as a
    diagnostic). Gains use the full truth vectors."""
    truth = {state_key(s): s for s in truth_rows if "error" not in s}
    measured = []
    decided = 0
    for state in online_rows:
        if "error" in state:
            continue
        reference = truth.pop(state_key(state), None)
        if reference is None:
            raise SystemExit(f"state {state_key(state)} is missing from the truth run")
        codes = [(s["id"], s["code"]) for s in state["succ"]]
        if codes != [(s["id"], s["code"]) for s in reference["succ"]]:
            raise SystemExit(f"state {state_key(state)} has different successors in the truth run")
        if state["online"] is None:
            raise SystemExit(f"state {state_key(state)} was not solved online (SUB_DEN must be 1)")
        if reference["decided"]:
            decided += 1
            continue
        exact = {s["id"]: win_rate(s["a"]) for s in reference["succ"]}
        half = len(reference["succ"][0]["a"]) // 2
        if half == 0:
            raise SystemExit("the truth run needs at least 2 trials to split")
        choose = {s["id"]: win_rate(s["a"][:half]) for s in reference["succ"]}
        score = {s["id"]: win_rate(s["a"][half:]) for s in reference["succ"]}
        top = max(choose, key=lambda i: (choose[i], -i))
        screen = {s["id"]: win_rate(s["a"]) for s in state["succ"]}
        online = state["online"]
        best, policy, pick = online["best"], state["policy"], online["diag_in_sample_best"]
        c = online["c"]["vec"]
        measured.append(
            {
                "regret_pp": 100 * (score[top] - score[best]),
                "max_based_regret_pp": 100 * (max(exact.values()) - exact[best]),
                "policy_regret_pp": 100 * (score[top] - score[policy]),
                "c_gain_pp": 100 * (win_rate(c[str(best)]) - win_rate(c[str(policy)])),
                "truth_gain_pp": 100 * (exact[best] - exact[policy]),
                "in_sample_a_gain_pp": 100 * (screen[pick] - screen[policy]),
                "in_sample_truth_gain_pp": 100 * (exact[pick] - exact[policy]),
            }
        )
    if not measured:
        raise SystemExit("no undecided states to calibrate on")
    regrets = [m["regret_pp"] for m in measured]
    mean_regret = statistics.mean(regrets)

    def mean(key):
        return statistics.mean(m[key] for m in measured)

    return {
        "states": len(measured) + decided,
        "decided_excluded": decided,
        "truth_states_without_online_match": len(truth),
        "undecided_states": len(measured),
        "regret_pp_mean": mean_regret,
        "regret_pp_ci95": t_interval(regrets)["ci95"],
        "regret_pp_p90": percentile(regrets, 0.9),
        "share_regret_at_most_1pp": sum(r <= 1 for r in regrets) / len(regrets),
        "regret_note": "reference = argmax on the first half of the truth trials; reference and online pick "
        "scored on the second half (unbiased; a single state can be negative)",
        "max_based_regret_pp_mean": mean("max_based_regret_pp"),
        "policy_regret_pp_mean": mean("policy_regret_pp"),
        "c_gain_pp_mean": mean("c_gain_pp"),
        "truth_gain_pp_mean": mean("truth_gain_pp"),
        "c_bias_pp": t_interval([m["c_gain_pp"] - m["truth_gain_pp"] for m in measured]),
        "in_sample_a_gain_pp_mean": mean("in_sample_a_gain_pp"),
        "in_sample_truth_gain_pp_mean": mean("in_sample_truth_gain_pp"),
        "in_sample_note": "R vectors are not emitted, so the in-sample gain is measured on block A "
        "for the A+R pick (diag_in_sample_best)",
        "gate": {"regret_pp_mean_limit": REGRET_LIMIT_PP, "passed": mean_regret <= REGRET_LIMIT_PP},
    }


def calibrate(args):
    if args.first < CALIBRATION_FIRST or args.games < 1:
        raise SystemExit(f"calibration needs --games >= 1 starting at or after {CALIBRATION_FIRST}")
    words = args.schedule.split()
    online_schedule = " ".join(words[:6] + ["1"] + words[7:])
    base = {
        "profile": profile_text(args.profile),
        "filter": "all",
        "rotate": False,
        "explore": 0,
        "races": None,
    }
    truth_config = dict(base, schedule=args.truth_schedule, analysis=args.truth_analysis)
    online_config = dict(base, schedule=online_schedule, analysis=args.analysis)
    if args.truth_analysis == args.analysis:
        raise SystemExit("the truth run needs an independent --truth-analysis seed")
    shards = [
        (g, 1, [race, race]) for g in range(args.first, args.first + args.games) for race in RACES
    ]
    truth_run = run_key("cal-truth", truth_config)
    online_run = run_key("cal-online", online_config)
    raw, manifest, records = label_runs(
        args.binary,
        args.out,
        [(truth_run, truth_config, shards), (online_run, online_config, shards)],
        args.jobs,
    )
    fail_on_problems(records[truth_run] + records[online_run])

    def rows(run):
        return [
            row for first, count, races in shards for row in read_rows(raw / shard_name(run, first, count, races))
        ]

    summary = {
        "binary_sha256": manifest["binary_sha256"],
        "games": [args.first, args.first + args.games - 1],
        "truth": {"run": truth_run, "schedule": args.truth_schedule, "analysis": args.truth_analysis},
        "online": {"run": online_run, "schedule": online_schedule, "analysis": args.analysis},
        "git": manifest["invocations"][-1]["git"],
        **calibration_summary(rows(truth_run), rows(online_run)),
    }
    write_json(args.out / "calibration.json", summary)
    print(json.dumps({k: summary[k] for k in ("undecided_states", "regret_pp_mean", "gate")}))
    if not summary["gate"]["passed"]:
        raise SystemExit(
            f"G4 failed: mean regret {summary['regret_pp_mean']:.3f} pp > {REGRET_LIMIT_PP} pp"
        )


# ---------------------------------------------------------------- tournament (Step 7)

SCAN_HEADER = (
    "field",
    "arm",
    "index",
    "seed",
    "seat",
    "utility_sixths",
    "wealth_sixths",
    "toto",
    "frontier_race",
)


def check_scan(text, start, count):
    """Parse `scan` CSV rows: index, seed, seat, utility, wealth, toto (None if frontier), frontier race."""
    rows = list(csv.reader(text.splitlines()))
    if len(rows) != count:
        raise ValueError(f"{len(rows)} rows, expected {count}")
    parsed = []
    for offset, row in enumerate(rows):
        if len(row) != 7:
            raise ValueError(f"row {offset} has {len(row)} columns")
        index, seed, seat, frontier = int(row[0]), int(row[1]), int(row[2]), int(row[6])
        if index != start + offset or seat != index % 3:
            raise ValueError(f"row {offset}: index {index} seat {seat}")
        if (row[3] == "") != (frontier != 0):
            raise ValueError(f"row {offset}: utility and frontier disagree")
        utility, wealth, toto = (int(v) if v else None for v in row[3:6])
        if utility is not None and not 0 <= utility <= 6:
            raise ValueError(f"row {offset}: utility {utility}")
        parsed.append((index, seed, seat, utility, wealth, toto, frontier))
    return parsed


def scan_block(binary, cache, arm, o1, o2, start, count, name, strip="as-laid"):
    stdout = cache / (name + ".out.part")
    extra = [] if strip == "as-laid" else [strip]
    code, wall, cpu, stderr = run_child([binary, "scan", arm, o1, o2, start, count] + extra, stdout)
    try:
        if code != 0:
            raise ValueError(f"exit {code}: {stderr}")
        text = stdout.read_text()
        rows = check_scan(text, start, count)
        write_atomic(cache / name, gzip.compress(text.encode(), mtime=0))
        return {"rows": rows, "wall_s": wall, "cpu_s": cpu}
    except BAD_SHARD as problem:
        return {"failed": str(problem), "wall_s": wall, "cpu_s": cpu}
    finally:
        stdout.unlink()


def arm_stats(rows):
    shares = [(r[3] or 0) / 6 for r in rows]
    resolved = [r for r in rows if r[3] is not None]
    share = statistics.mean(shares)
    frontiers = len(rows) - len(resolved)
    return {
        "games": len(rows),
        "frontiers": frontiers,
        "win_share": share,
        "wilson95": wilson(share, len(rows)),
        "win_share_if_frontiers_won": share + frontiers / len(rows),
        "mean_wealth_kr_resolved": statistics.mean(r[4] / 6 for r in resolved) if resolved else None,
    }


def paired(candidate, baseline):
    return t_interval([((a[3] or 0) - (b[3] or 0)) / 6 for a, b in zip(candidate, baseline)])


def tournament_summary(fields, arms, data):
    """data[field name][arm] = rows sorted by index; frontiers score 0 (bounds reported)."""
    candidate, baseline = arms
    report = {}
    for role, o1, o2 in fields:
        field = f"{o1}/{o2}"
        a, b = data[field][candidate], data[field][baseline]
        if [r[:3] for r in a] != [r[:3] for r in b]:
            raise SystemExit(f"{field}: the two arms were not played on identical seeds and seats")
        seats = {}
        for seat in range(3):
            sa = [r for r in a if r[2] == seat]
            sb = [r for r in b if r[2] == seat]
            seats[str(seat)] = {
                candidate: arm_stats(sa),
                baseline: arm_stats(sb),
                "paired_difference": paired(sa, sb),
            }
        report[field] = {
            "role": role,
            candidate: arm_stats(a),
            baseline: arm_stats(b),
            "paired_difference": paired(a, b),
            "seats": seats,
        }

    def ci(field):
        return report[field]["paired_difference"]["ci95"]

    names = [f"{o1}/{o2}" for _, o1, o2 in fields]
    losses = [f for f in names if ci(f)[1] < 0]
    primary = [f for f in names if report[f]["role"] == "primary"]
    held_out_losses = [f for f in losses if report[f]["role"] == "held-out"]
    return report, {
        "rule": "primary paired CI excludes 0 upward and no held-out field shows a significant loss",
        "primary_gain_significant": bool(primary) and all(ci(f)[0] > 0 for f in primary),
        "held_out_losses": held_out_losses,
        "field_dependent": losses,
        "accepted": bool(primary)
        and all(ci(f)[0] > 0 for f in primary)
        and not held_out_losses,
    }


def tournament(args):
    end = args.start + args.count
    if not VERIFICATION_SEEDS[0] <= args.start < end <= VERIFICATION_SEEDS[1]:
        raise SystemExit(f"scan indices must lie in [{VERIFICATION_SEEDS[0]}, {VERIFICATION_SEEDS[1]})")
    if not 0 < args.block <= SCAN_BLOCK_LIMIT:
        raise SystemExit(f"--block must be in 1..{SCAN_BLOCK_LIMIT}")
    fields = [tuple(f) for f in args.field] if args.field else list(DEFAULT_FIELDS)
    digest = sha256_file(args.binary)
    cache = args.out / (f"tournament-{digest[:16]}" + ("" if args.strip == "as-laid" else f"-{args.strip}"))
    blocks = [(s, min(args.block, end - s)) for s in range(args.start, end, args.block)]
    data = {f"{o1}/{o2}": {arm: [] for arm in args.arms} for _, o1, o2 in fields}
    begin = time.monotonic()
    cpu = 0.0
    failures = []
    with exclusive(cache):
        git = git_state()
        todo = []
        for _, o1, o2 in fields:
            for arm in args.arms:
                for start, count in blocks:
                    name = f"{arm}_{o1}_{o2}_{start}_{count}.csv.gz"
                    path = cache / name
                    if path.exists():
                        try:
                            rows = check_scan(gzip.decompress(path.read_bytes()).decode(), start, count)
                        except BAD_SHARD as problem:
                            print(f"discarding invalid {name}: {problem}", file=sys.stderr)
                            path.unlink()
                        else:
                            data[f"{o1}/{o2}"][arm].extend(rows)
                            continue
                    todo.append((args.binary, cache, arm, o1, o2, start, count, name, args.strip))

        def describe(task, result):
            return f"{task[7]} " + ("FAILED " + result["failed"][:200] if "failed" in result else "ok")

        for task, result in run_parallel(todo, scan_block, args.jobs, describe):
            cpu += result["cpu_s"]
            if "failed" in result:
                failures.append((task[7], result["failed"]))
            else:
                data[f"{task[3]}/{task[4]}"][task[2]].extend(result["rows"])
    if failures:
        raise SystemExit(f"{len(failures)} scan block(s) failed, e.g. {failures[0][0]}: {failures[0][1][:500]}")
    for arms in data.values():
        for rows in arms.values():
            rows.sort()
    report, acceptance = tournament_summary(fields, args.arms, data)
    buffer = io.StringIO()
    writer = csv.writer(buffer, lineterminator="\n")
    writer.writerow(SCAN_HEADER)
    for field, arms in data.items():
        for arm, rows in arms.items():
            writer.writerows((field, arm, *("" if v is None else v for v in r)) for r in rows)
    write_atomic(args.out / "tournament-games.csv.gz", gzip.compress(buffer.getvalue().encode(), mtime=0))
    summary = {
        "binary": str(args.binary),
        "binary_sha256": digest,
        "git": git,
        "arms": {"candidate": args.arms[0], "baseline": args.arms[1]},
        "indices": [args.start, end - 1],
        "block": args.block,
        "toto_strip": args.strip,
        "seat_rotation": "focal seat = index % 3; game seed = Matchups.mix(index)",
        "scoring": "win share in [0, 1] (split wins 1/k); frontiers score 0, upper bound reported",
        "fields": report,
        "acceptance": acceptance,
        "timing": {"wall_s": time.monotonic() - begin, "cpu_s_new_blocks": cpu, "blocks_run": len(todo)},
    }
    write_json(args.out / "tournament.json", summary)
    print(json.dumps(acceptance))


# ---------------------------------------------------------------- CLI


def parser():
    top = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = top.add_subparsers(dest="command", required=True)

    def common(sub, binary):
        sub.add_argument("--binary", type=Path, default=ROOT / ".build" / binary)
        sub.add_argument("--jobs", type=int, default=14)
        sub.add_argument("--out", type=Path, default=OUT)

    lab = commands.add_parser("label", help="self-play labelling shards")
    common(lab, "derby")
    lab.add_argument("--round", required=True, help="round label, e.g. 1")
    lab.add_argument("--first", type=int, required=True)
    lab.add_argument("--games", type=int, required=True)
    lab.add_argument("--chunk", type=int, default=6, help="games per shard")
    lab.add_argument("--schedule", type=schedule_arg, default=DEFAULT_SCHEDULE)
    lab.add_argument("--analysis", type=int, default=1)
    lab.add_argument("--profile", type=Path, required=True)
    lab.add_argument("--focal-rotate", action="store_true", help="seat filter focal, rotate policies[0]")
    lab.add_argument("--explore", type=int, default=0, metavar="DEN")
    lab.add_argument("--races", type=races_arg, default=None, metavar="LO-HI")
    lab.set_defaults(run=label)

    cal = commands.add_parser("calibrate", help="G4 regret of the online pick against exhaustive truth")
    common(cal, "derby")
    cal.add_argument("--first", type=int, default=CALIBRATION_FIRST)
    cal.add_argument("--games", type=int, default=2)
    cal.add_argument("--schedule", type=schedule_arg, default=DEFAULT_SCHEDULE, help="online schedule; SUB_DEN is forced to 1")
    cal.add_argument("--truth-schedule", type=schedule_arg, default=TRUTH_SCHEDULE)
    cal.add_argument("--analysis", type=int, default=1)
    cal.add_argument("--truth-analysis", type=int, default=2)
    cal.add_argument("--profile", type=Path, required=True)
    cal.set_defaults(run=calibrate)

    tour = commands.add_parser("tournament", help="paired scan tournaments")
    common(tour, "policy-study")
    tour.add_argument("--arms", nargs=2, default=["solver", "checklist"], metavar=("CANDIDATE", "BASELINE"))
    tour.add_argument("--field", nargs=3, action="append", metavar=("ROLE", "O1", "O2"), help="repeatable; default: the plan's six fields")
    tour.add_argument("--start", type=int, default=0)
    tour.add_argument("--count", type=int, default=30_000)
    tour.add_argument("--block", type=int, default=1_000)
    tour.add_argument("--strip", choices=["as-laid", "upright"], default="as-laid", help="Toto colour strip orientation")
    tour.set_defaults(run=tournament)
    return top


def main(argv=None):
    args = parser().parse_args(argv)
    args.binary = args.binary.resolve()
    args.out = args.out.resolve()
    if args.jobs < 1:
        raise SystemExit("--jobs must be positive")
    args.run(args)


if __name__ == "__main__":
    main()
