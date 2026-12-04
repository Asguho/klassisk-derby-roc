"""Tests for benchmarks/management_solver.py against a fake solver / scan binary."""

import contextlib
import fcntl
import gzip
import importlib.util
import io
import json
import os
import random
import signal
import stat
import tempfile
import threading
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("management_solver", ROOT / "benchmarks" / "management_solver.py")
ms = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ms)

# Emits the PLAN-v2 Step 3 JSON lines for `solve-management FILE` and the
# SimplePolicyStudy CSV rows for `scan ARM O1 O2 START COUNT`.
FAKE = r'''#!/usr/bin/env python3
import json, os, random, sys

def solve(path):
    words = {}
    for line in open(path).read().splitlines():
        if line.strip():
            words.setdefault(line.split()[0], line.split()[1:])
    schedule = words["schedule"]
    n_a, n_b, n_c, sub_den = int(schedule[0]), int(schedule[4]), int(schedule[5]), int(schedule[6])
    analysis = int(words["analysis"][0])
    selfplay = words["selfplay"]
    first, count = int(selfplay[0]), int(selfplay[1])
    lo, hi = 2, 10
    if "races" in selfplay:
        lo, hi = map(int, selfplay[selfplay.index("races") + 1].split("-"))
    error_every = int(os.environ.get("FAKE_ERROR_EVERY", "0"))
    n = 0
    for g in range(first, first + count):
        for race in range(lo, hi + 1):
            for seat in range(3):
                n += 1
                if error_every and n % error_every == 0:
                    print(json.dumps({"g": g, "race": race, "seat": seat, "error": "Payment frontier"}))
                    continue
                rng = random.Random(analysis * 1000003 + g * 31 + race * 3 + seat)
                decided = race == 10 and seat == 0
                k = 2 + race % 3
                succ = []
                for i in range(k):
                    p = 0.5 if decided else 0.2 + 0.1 * i
                    vec = "".join("6" if rng.random() < p else "0" for _ in range(n_a))
                    succ.append({"id": i, "code": "" if i == 0 else "R:%d" % i, "a": vec, "w": "0", "w2": "0"})
                if decided:
                    for s in succ:
                        s["a"] = succ[0]["a"]
                best = k - 1
                draw = lambda i, m: "".join("6" if rng.random() < 0.2 + 0.1 * i else "0" for _ in range(m))
                online = None
                if sub_den and (g + race + seat) % sub_den == 0:
                    online = {"shortlist": list(range(k)), "diag_in_sample_best": best, "best": best,
                              "b": {"n": n_b, "vec": {str(i): draw(i, n_b) for i in range(k)}},
                              "c": {"n": n_c, "vec": {str(i): draw(i, n_c) for i in sorted({best, 1, 0})}}}
                print(json.dumps({"g": g, "game_seed": g * 7, "deal": 0, "perm": 0, "race": race, "seat": seat,
                                  "order_pos": seat, "pseed": rng.getrandbits(63), "explored": False,
                                  "decided": decided, "features": {"race": race}, "succ": succ, "pass": 0,
                                  "policy": 1, "macros": {"pass": 0, "checklist": 1}, "online": online}))

def scan(arm, start, count):
    rows = []
    for i in range(start, start + count):
        if i % 500 == 499:
            rows.append("%d,%d,%d,,,,7" % (i, i * 7 + 1, i % 3))
            continue
        wins = 5 if arm == "solver" else 4
        utility = 6 if i % 10 < wins else 0
        rows.append("%d,%d,%d,%d,%d,0,0" % (i, i * 7 + 1, i % 3, utility, 6000 * (i % 7)))
    print("\n".join(rows))

if os.environ.get("FAKE_EXIT"):
    sys.exit(3)
if sys.argv[1] == "solve-management":
    solve(sys.argv[2])
elif sys.argv[1] == "scan":
    scan(sys.argv[2], int(sys.argv[5]), int(sys.argv[6]))
'''

PROFILE = """game 0 0 strict
policies checklist checklist checklist
toto-strip as-laid
cancel-income scheduled
invoice-order absolute
"""


@contextlib.contextmanager
def env(**values):
    saved = {k: os.environ.get(k) for k in values}
    os.environ.update(values)
    try:
        yield
    finally:
        for k, v in saved.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v


class DriverCase(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(dir=os.environ.get("TMPDIR")))
        self.binary = self.tmp / "fake-binary"
        self.binary.write_text(FAKE)
        self.binary.chmod(self.binary.stat().st_mode | stat.S_IXUSR)
        self.profile = self.tmp / "checklist.profile"
        self.profile.write_text(PROFILE)
        self.out = self.tmp / "out"

    def tearDown(self):
        import shutil

        shutil.rmtree(self.tmp)

    def run_driver(self, *argv):
        with contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
            ms.main([*argv, "--binary", str(self.binary), "--out", str(self.out), "--jobs", "4"])

    def raw(self):
        (raw,) = self.out.glob("raw-*")
        return raw


class LabelTest(DriverCase):
    def label(self, *extra):
        self.run_driver(
            "label", "--round", "1", "--first", "1000000000", "--games", "5", "--chunk", "2",
            "--schedule", "16 4 16 2 16 16 2 reseed", "--profile", str(self.profile), *extra,
        )

    def test_shards_manifest_and_summary(self):
        self.label()
        raw = self.raw()
        self.assertEqual(raw.name, "raw-" + ms.sha256_file(self.binary)[:16])
        names = sorted(p.name for p in raw.glob("*.jsonl.gz"))
        self.assertEqual(names, ["r1-1000000000-2.jsonl.gz", "r1-1000000002-2.jsonl.gz", "r1-1000000004-1.jsonl.gz"])
        self.assertEqual(list(raw.glob("*.part")), [])
        manifest = json.loads((raw / "manifest.json").read_text())
        self.assertEqual(manifest["binary_sha256"], ms.sha256_file(self.binary))
        invocation = manifest["invocations"][0]
        self.assertEqual(len(invocation["git"]["head"]), 40)
        self.assertEqual(len(invocation["git"]["diff_sha256"]), 64)
        self.assertEqual(invocation["states"], 5 * 9 * 3)
        self.assertEqual(invocation["seed_ranges"]["r1"], [[1000000000, 1000000001], [1000000002, 1000000003], [1000000004, 1000000004]])
        record = manifest["runs"]["r1"]["shards"]["r1-1000000000-2.jsonl.gz"]
        self.assertEqual(record["states"], 54)
        self.assertGreaterEqual(record["cpu_s"], 0)
        self.assertIn("started", record)
        self.assertEqual(manifest["runs"]["r1"]["config"]["schedule"], "16 4 16 2 16 16 2 reseed")

        summary = json.loads((self.out / "label-r1.json").read_text())
        self.assertEqual(summary["states"], 135)
        self.assertEqual(summary["error_lines"], 0)
        self.assertEqual(summary["duplicate_pseeds"], 0)
        self.assertEqual(summary["by_race"]["2"]["successors_mean"], 4)
        self.assertEqual(summary["by_race"]["10"]["decided_share"], 1 / 3)
        self.assertEqual(summary["by_race"]["3"]["successors_max"], 2)
        self.assertEqual(summary["timing"]["timed_shards"], 3)
        self.assertGreater(summary["timing"]["cpu_s_per_rollout"], 0)
        state = json.loads(gzip.decompress((raw / names[0]).read_bytes()).splitlines()[0])
        expected = 4 * 16 + (4 * 16 + 4 * 16 + 3 * 16 if state["online"] else 0)
        self.assertEqual(ms.rollouts(state, 16), expected)

    def test_finished_shards_are_skipped_and_corrupt_ones_rerun(self):
        self.label()
        with env(FAKE_EXIT="1"):
            self.label()  # every shard is already done, so the failing binary never runs
        corrupt = self.raw() / "r1-1000000002-2.jsonl.gz"
        corrupt.write_bytes(b"not gzip")
        self.label()
        self.assertEqual(len(gzip.decompress(corrupt.read_bytes()).splitlines()), 54)
        manifest = json.loads((self.raw() / "manifest.json").read_text())
        self.assertEqual([i["shards_run"] for i in manifest["invocations"]], [3, 0, 1])

    def test_error_lines_above_limit_fail_but_keep_shards(self):
        with env(FAKE_ERROR_EVERY="50"):
            with self.assertRaises(SystemExit) as caught:
                self.label()
        self.assertIn("exceed 0.5%", str(caught.exception.code))
        self.assertEqual(len(list(self.raw().glob("*.jsonl.gz"))), 3)

    def test_failed_binary_writes_no_shard(self):
        with env(FAKE_EXIT="1"):
            with self.assertRaises(SystemExit) as caught:
                self.label()
        self.assertIn("exit 3", str(caught.exception.code))
        self.assertEqual(sorted(p.name for p in self.raw().iterdir()), [".lock", "manifest.json"])

    def test_changed_configuration_is_refused(self):
        self.label()
        with self.assertRaises(SystemExit) as caught:
            self.label("--explore", "10")
        self.assertIn("different configuration", str(caught.exception.code))

    def test_lock_is_exclusive(self):
        raw = self.tmp / "out" / ("raw-" + ms.sha256_file(self.binary)[:16])
        raw.mkdir(parents=True)
        with open(raw / ".lock", "w") as handle:
            fcntl.flock(handle, fcntl.LOCK_EX)
            with self.assertRaises(SystemExit) as caught:
                self.label()
        self.assertIn("locked", str(caught.exception.code))

    def test_input_file_format(self):
        config = {"schedule": "1 2 3 4 5 6 7 carry", "analysis": 9, "profile": PROFILE.strip(),
                  "filter": "focal", "rotate": True, "explore": 10, "races": [8, 10]}
        text = ms.solver_input(config, 1100000000, 6, [8, 10])
        self.assertEqual(text.splitlines()[:3], [
            "schedule 1 2 3 4 5 6 7 carry", "analysis 9", "selfplay 1100000000 6 focal rotate explore 10 races 8-10",
        ])
        self.assertEqual(text.splitlines()[3:], PROFILE.strip().splitlines())

    def test_out_of_range_games_are_rejected(self):
        with self.assertRaises(SystemExit):
            self.run_driver("label", "--round", "1", "--first", "5", "--games", "2", "--profile", str(self.profile))


def state(vectors, online=None, decided=False):
    """A calibration state of game 1, race 2, seat 0 whose policy plan is successor 0."""
    return {"g": 1, "race": 2, "seat": 0, "policy": 0, "decided": decided, "online": online,
            "succ": [{"id": i, "code": str(i), "a": v} for i, v in enumerate(vectors)]}


class CalibrationTest(DriverCase):
    def test_end_to_end(self):
        self.run_driver(
            "calibrate", "--games", "2", "--schedule", "32 4 32 2 64 64 4 reseed",
            "--truth-schedule", "512 0 0 0 0 0 0 reseed", "--profile", str(self.profile),
        )
        summary = json.loads((self.out / "calibration.json").read_text())
        self.assertEqual(summary["states"], 2 * 9 * 3)
        self.assertEqual(summary["decided_excluded"], 2)
        self.assertEqual(summary["online"]["schedule"], "32 4 32 2 64 64 1 reseed")
        self.assertEqual(summary["truth_states_without_online_match"], 0)
        self.assertIn("passed", summary["gate"])
        runs = {p.name.rsplit("-", 4)[0] for p in self.raw().glob("*.jsonl.gz")}
        self.assertEqual(sorted(r[:-9] for r in runs), ["cal-online", "cal-truth"])
        self.assertEqual(len(list(self.raw().glob("*.jsonl.gz"))), 2 * 2 * 9)

    def test_metrics_on_known_vectors(self):
        # truth (each half alike): id0 50%, id1 75%, id2 100%; online best = 1 (regret 25 pp); in-sample pick = 2.
        truth = [state(["60606060", "66606660", "66666666"])]
        online = {"best": 1, "diag_in_sample_best": 2, "c": {"vec": {"0": "06", "1": "66"}}}
        screen = state(["0000", "0000", "6666"], online)
        result = ms.calibration_summary(truth, [screen])
        self.assertAlmostEqual(result["regret_pp_mean"], 25)
        self.assertAlmostEqual(result["policy_regret_pp_mean"], 50)
        self.assertAlmostEqual(result["c_gain_pp_mean"], 50)
        self.assertAlmostEqual(result["truth_gain_pp_mean"], 25)
        self.assertAlmostEqual(result["c_bias_pp"]["mean"], 25)
        self.assertAlmostEqual(result["in_sample_a_gain_pp_mean"], 100)
        self.assertAlmostEqual(result["in_sample_truth_gain_pp_mean"], 50)
        self.assertEqual(result["share_regret_at_most_1pp"], 0)
        self.assertFalse(result["gate"]["passed"])

    def test_perfect_pick_has_no_regret_on_average(self):
        # 50 equally good plans: whatever the online solver picks, its true regret is 0. Against the maximum of
        # the noisy truth means it would look several pp worse; against a split-half reference it does not.
        rng = random.Random(4)
        truth, online = [], []
        for g in range(300):
            vectors = ["".join("6" if rng.random() < 0.33 else "0" for _ in range(512)) for _ in range(50)]
            truth.append(dict(state(vectors), g=g))
            pick = {"best": 7, "diag_in_sample_best": 7, "c": {"vec": {"7": "6", "0": "6"}}}
            online.append(dict(state(["0"] * 50, pick), g=g))
        result = ms.calibration_summary(truth, online)
        self.assertLess(abs(result["regret_pp_mean"]), 1.0)
        self.assertGreater(result["max_based_regret_pp_mean"], 3.0)

    def test_mismatched_successors_are_refused(self):
        a = {"g": 1, "race": 2, "seat": 0, "policy": 0, "decided": False,
             "online": {"best": 0, "diag_in_sample_best": 0, "c": {"vec": {"0": "6"}}},
             "succ": [{"id": 0, "code": "", "a": "6"}]}
        b = json.loads(json.dumps(a))
        b["succ"][0]["code"] = "R:3"
        with self.assertRaises(SystemExit):
            ms.calibration_summary([b], [a])


class TournamentTest(DriverCase):
    def tournament(self):
        self.run_driver(
            "tournament", "--start", "0", "--count", "600", "--block", "250",
            "--field", "primary", "checklist", "checklist", "--field", "held-out", "adaptive", "adaptive",
        )

    def test_summary(self):
        self.tournament()
        summary = json.loads((self.out / "tournament.json").read_text())
        field = summary["fields"]["checklist/checklist"]
        solver, checklist = field["solver"], field["checklist"]
        self.assertEqual(solver["games"], 600)
        self.assertEqual(solver["frontiers"], 1)  # index 499
        self.assertAlmostEqual(solver["win_share"], 300 / 600)  # index 499 would have lost anyway
        self.assertAlmostEqual(checklist["win_share"], 240 / 600)
        self.assertAlmostEqual(solver["win_share_if_frontiers_won"], 301 / 600)
        low, high = solver["wilson95"]
        self.assertTrue(low < 0.5 < high and high - low < 0.09)
        diff = field["paired_difference"]
        self.assertEqual(diff["n"], 600)
        self.assertAlmostEqual(diff["mean"], 0.1)
        self.assertTrue(0 < diff["ci95"][0] < 0.1 < diff["ci95"][1])
        self.assertEqual(sum(field["seats"][s]["solver"]["games"] for s in "012"), 600)
        self.assertIsNotNone(field["seats"]["1"]["paired_difference"]["ci95"])
        self.assertEqual(summary["acceptance"]["accepted"], True)
        self.assertEqual(summary["acceptance"]["field_dependent"], [])
        with gzip.open(self.out / "tournament-games.csv.gz", "rt") as handle:
            lines = handle.read().splitlines()
        self.assertEqual(lines[0], ",".join(ms.SCAN_HEADER))
        self.assertEqual(len(lines), 1 + 2 * 2 * 600)
        self.assertIn("checklist/checklist,checklist,499,3494,1,,,,7", lines)
        cache = next(self.out.glob("tournament-*"))
        self.assertEqual(len(list(cache.glob("*.csv.gz"))), 2 * 2 * 3)

    def test_cached_blocks_are_reused(self):
        self.tournament()
        with env(FAKE_EXIT="1"):
            self.tournament()
        summary = json.loads((self.out / "tournament.json").read_text())
        self.assertEqual(summary["timing"]["blocks_run"], 0)

    def test_failed_scan_is_loud(self):
        with env(FAKE_EXIT="1"):
            with self.assertRaises(SystemExit) as caught:
                self.tournament()
        self.assertIn("exit 3", str(caught.exception.code))

    def test_scan_rows_are_validated(self):
        good = "0,1,0,6,60,0,0\n1,8,1,,,,9"
        self.assertEqual(ms.check_scan(good, 0, 2)[1], (1, 8, 1, None, None, None, 9))
        for bad in ("0,1,0,6,60,0,0", "0,1,1,6,60,0,0\n1,8,1,0,0,0,0", "0,1,0,,60,0,0\n1,8,1,0,0,0,0", "0,1,0,7,60,0,0\n1,8,1,0,0,0,0"):
            with self.assertRaises(ValueError):
                ms.check_scan(bad, 0, 2)

    def test_significant_held_out_loss_blocks_acceptance(self):
        def rows(wins):
            return [(i, i, i % 3, 6 if i % 10 < wins else 0, 0, 0, 0) for i in range(300)]

        data = {"checklist/checklist": {"solver": rows(5), "checklist": rows(4)},
                "adaptive/adaptive": {"solver": rows(3), "checklist": rows(5)}}
        fields = [("primary", "checklist", "checklist"), ("held-out", "adaptive", "adaptive")]
        _, acceptance = ms.tournament_summary(fields, ["solver", "checklist"], data)
        self.assertTrue(acceptance["primary_gain_significant"])
        self.assertEqual(acceptance["held_out_losses"], ["adaptive/adaptive"])
        self.assertFalse(acceptance["accepted"])


class RobustnessTest(unittest.TestCase):
    def test_output_without_states_is_valid(self):
        self.assertEqual(ms.check_lines("\n", 1000000000, 1, None), (0, 0))
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "empty.jsonl.gz"
            path.write_bytes(gzip.compress(b"\n"))
            self.assertEqual(ms.read_rows(path), [])

    def test_interrupt_kills_running_children_and_cancels_queued_tasks(self):
        with tempfile.TemporaryDirectory() as tmp:
            started = []

            def worker(k):
                started.append(k)
                return ms.run_child(["sleep", "5"], Path(tmp) / f"{k}.out")

            threading.Timer(0.5, os.kill, (os.getpid(), signal.SIGINT)).start()
            begin = time.monotonic()
            with contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(KeyboardInterrupt):
                    for _ in ms.run_parallel([(k,) for k in range(4)], worker, 2, lambda task, result: ""):
                        pass
            self.assertLess(time.monotonic() - begin, 2.5)
            time.sleep(0.3)
            self.assertEqual(sorted(started), [0, 1])
            self.assertEqual(ms.children, set())


class StatisticsTest(unittest.TestCase):
    def test_t_quantile(self):
        for df, expected in ((10, 2.228139), (30, 2.042272), (1000, 1.962339)):
            self.assertAlmostEqual(ms.t_quantile(0.975, df), expected, places=3)

    def test_wilson(self):
        low, high = ms.wilson(0.5, 100)
        self.assertAlmostEqual(low, 0.403832, places=5)
        self.assertAlmostEqual(high, 0.596168, places=5)

    def test_win_rate_and_percentile(self):
        self.assertAlmostEqual(ms.win_rate("063x"), (6 + 3) / 24)
        self.assertEqual(ms.percentile([5, 1, 3, 2, 4, 6, 7, 8, 9, 10], 0.9), 9)


if __name__ == "__main__":
    unittest.main()
