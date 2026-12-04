"""Synthetic checks for benchmarks/bi_fit.py (run: .venv/bin/python -m unittest tests/test_bi_fit.py)."""

import gzip
import json
import random
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "benchmarks"))
import bi_fit  # noqa: E402

NAMES = [f"f{i}" for i in range(20)]
PARAMS = {"learning_rate": 0.1, "max_leaf_nodes": 15, "min_samples_leaf": 20, "l2_regularization": 1.0,
          "max_bins": 255}


def synthetic_rows(n_games=1000, seed=7):
    """Three seats per game; target is a clipped nonlinear function of integer features plus noise."""
    rng = random.Random(seed)
    rows = []
    for game in range(n_games):
        for seat in range(3):
            x = [rng.randint(-50, 50) for _ in range(18)] + [rng.randint(-10**9, 10**9), seat]
            signal = 0.5 + 0.004 * x[0] + 0.15 * (x[1] > 10) - 0.002 * abs(x[2]) * (x[3] < 0) + 1e-10 * x[18]
            target = min(1.0, max(0.0, signal + rng.gauss(0, 0.05)))
            rows.append((game, seat, target, x))
    return rows


def label_text(rows, names=NAMES):
    lines = [f"# features {','.join(names)}"]
    lines += [f"{g}\t{s}\t{t!r}\t{','.join(map(str, x))}" for g, s, t, x in rows]
    return "\n".join(lines) + "\n"


class BiFitTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.dir = Path(cls.tmp.name)
        cls.rows = synthetic_rows()
        half = len(cls.rows) // 2
        (cls.dir / "a.tsv").write_text(label_text(cls.rows[:half]))
        with gzip.open(cls.dir / "b.tsv.gz", "wt") as f:
            f.write(label_text(cls.rows[half:]))
        cls.shards = [cls.dir / "a.tsv", cls.dir / "b.tsv.gz"]
        cls.labels = bi_fit.read_labels(cls.shards)
        cls.estimator, cls.report = bi_fit.fit(cls.labels, PARAMS, max_iter=80)
        cls.text = bi_fit.export_model(cls.estimator, "r10_m0", NAMES)
        cls.model = bi_fit.parse_model(cls.text)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_reads_plain_and_gzip_shards(self):
        self.assertEqual(self.labels.names, NAMES)
        self.assertEqual(self.labels.X.shape, (3000, 20))
        self.assertEqual(self.labels.games.tolist(), [r[0] for r in self.rows])
        self.assertEqual(self.labels.y.tolist(), [r[2] for r in self.rows])
        self.assertEqual(self.labels.X[:, 18].tolist(), [float(r[3][18]) for r in self.rows])

    def test_header_mismatch_is_rejected(self):
        other = self.dir / "other.tsv"
        other.write_text(label_text(self.rows[:3], names=NAMES[::-1]))
        with self.assertRaisesRegex(ValueError, "header differs"):
            bi_fit.read_labels([self.shards[0], other])

    def test_short_row_is_rejected(self):
        bad = self.dir / "bad.tsv"
        bad.write_text(label_text(self.rows[:2]) + "5\t0\t0.5\t1,2,3\n")
        with self.assertRaisesRegex(ValueError, "bad.tsv:4"):
            bi_fit.read_labels([bad])

    def test_validation_split_is_grouped_by_game(self):
        valid = bi_fit.validation_mask(self.labels.games)
        valid_games = set(self.labels.games[valid].tolist())
        train_games = set(self.labels.games[~valid].tolist())
        self.assertFalse(valid_games & train_games)
        self.assertEqual(len(valid_games), 100)
        self.assertEqual(self.report["n_valid_rows"], 300)

    def test_report(self):
        r = self.report
        self.assertEqual((r["n_rows"], r["n_games"]), (3000, 1000))
        self.assertEqual(r["iterations"], self.estimator.n_iter_)
        self.assertLessEqual(r["iterations"], 80)
        self.assertGreater(r["valid_r2"], 0.3)
        self.assertLess(r["valid_brier"], r["valid_brier_constant"])
        self.assertEqual(sum(b["n"] for b in r["calibration"]), 300)
        self.assertEqual(len(r["calibration"]), 10)

    def test_export_round_trip(self):
        self.assertEqual(self.model.cell, "r10_m0")
        self.assertEqual(self.model.names, NAMES)
        self.assertEqual(len(self.model.trees), self.estimator.n_iter_)
        self.assertEqual(bi_fit.export_model(self.estimator, "r10_m0", NAMES), self.text)
        nodes = self.estimator._predictors[0][0].nodes
        split = next(n for n in nodes if not n["is_leaf"])
        self.assertIn(float(split["num_threshold"]), {node[1] for node in self.model.trees[0]})

    def test_pure_python_matches_sklearn_exactly(self):
        rng = np.random.default_rng(3)
        X = np.column_stack([rng.integers(-60, 60, (2000, 18)), rng.integers(-10**9, 10**9, (2000, 1)),
                             rng.integers(0, 3, (2000, 1))]).astype(np.float64)
        thresholds = [(f, thr) for tree in self.model.trees for f, thr, *_ in tree if f >= 0]
        for i, (f, thr) in enumerate(thresholds[:2000]):
            X[i, f] = thr  # rows sitting exactly on a split threshold pin down the '<=' direction
        expected = self.estimator.predict(X).tolist()
        self.assertEqual(bi_fit.predict(self.model, X.tolist()), expected)
        self.assertEqual(bi_fit.predict(self.text, X[:5].tolist()), expected[:5])

    def test_bundle_round_trip(self):
        second = bi_fit.export_model(self.estimator, "r9_m1", NAMES)
        paths = [self.dir / "m1.txt", self.dir / "m2.txt"]
        paths[0].write_text(self.text)
        paths[1].write_text(second)
        bundle = self.dir / "bundle.txt"
        bi_fit.write_bundle(bundle, paths)
        self.assertEqual(bundle.read_text(), self.text + second)
        models = bi_fit.read_bundle(bundle)
        self.assertEqual(list(models), ["r10_m0", "r9_m1"])
        self.assertEqual(models["r10_m0"], self.model)
        with self.assertRaisesRegex(ValueError, "duplicate"):
            bi_fit.write_bundle(bundle, [paths[0], paths[0]])

    def test_cli_end_to_end(self):
        model, report, bundle = self.dir / "cli.txt", self.dir / "cli.json", self.dir / "cli-bundle.txt"
        script = str(ROOT / "benchmarks" / "bi_fit.py")
        out = subprocess.run([sys.executable, script, "fit", "--cell", "r10_m0", "--out", str(model),
                              "--report", str(report), "--max-iter", "60", *map(str, self.shards)],
                             check=True, capture_output=True, text=True).stdout
        self.assertIn("iterations=", out)
        stats = json.loads(report.read_text())
        self.assertEqual(stats["cell"], "r10_m0")
        self.assertEqual(stats["params"]["max_leaf_nodes"], 31)
        out = subprocess.run([sys.executable, script, "check", str(model), *map(str, self.shards)],
                             check=True, capture_output=True, text=True).stdout
        self.assertAlmostEqual(float(out.split("mse=")[1]), stats["refit_mse"], places=12)
        subprocess.run([sys.executable, script, "bundle", "--out", str(bundle), str(model)],
                       check=True, capture_output=True)
        self.assertEqual(bundle.read_text(), model.read_text())


if __name__ == "__main__":
    unittest.main()
