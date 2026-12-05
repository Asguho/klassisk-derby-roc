#!/usr/bin/env python3
"""Fit, export and check per-cell value functions for the approximate backward-induction solver.

Label files (plain or gzip, several shards per cell) start with '# features n1,...,nN', then rows
'GAME<TAB>SEAT<TAB>TARGET<TAB>f1,...,fN'. Each cell is fit with HistGradientBoostingRegressor, the iteration
count is chosen on games with game % 10 == 0, and the model is refit on all rows and exported as text that the
Roc evaluator reads (see export_model). predict() is the pure-Python reference for that evaluator.

  bi_fit.py fit --cell NAME --out MODEL.txt [--report REPORT.json] LABELFILE...
  bi_fit.py bundle --out BUNDLE.txt MODEL...
  bi_fit.py check MODEL.txt LABELFILE...
"""

import argparse
import gzip
import json
import sys
import time
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from sklearn.ensemble import HistGradientBoostingRegressor

HEADER = "# features "


@dataclass
class Labels:
    names: list[str]
    games: np.ndarray  # int64, one per row
    y: np.ndarray  # float64 targets in [0, 1]
    X: np.ndarray  # float64, rows x len(names)


@dataclass
class Model:
    cell: str
    names: list[str]
    base: float
    trees: list[list[tuple[int, float, int, int, float]]]  # nodes (F, THR, L, R, V); F == -1 marks a leaf


def open_text(path):
    with open(path, "rb") as f:
        gzipped = f.read(2) == b"\x1f\x8b"
    return gzip.open(path, "rt") if gzipped else open(path)


def read_labels(paths):
    names, games, targets, features = None, [], [], []
    for path in paths:
        with open_text(path) as f:
            header = f.readline().rstrip("\n")
            if not header.startswith(HEADER):
                raise ValueError(f"{path}: first line must start with {HEADER!r}")
            shard_names = header[len(HEADER):].split(",")
            if names is None:
                names = shard_names
            elif shard_names != names:
                raise ValueError(f"{path}: feature header differs from {paths[0]}")
            for number, line in enumerate(f, 2):
                if not line.strip():
                    continue
                fields = line.rstrip("\n").split("\t")
                if len(fields) != 4 or fields[3].count(",") != len(names) - 1:
                    raise ValueError(f"{path}:{number}: expected GAME, SEAT, TARGET and {len(names)} features")
                games.append(int(fields[0]))
                targets.append(float(fields[2]))
                features.append(fields[3])
    if not features:
        raise ValueError("no label rows")
    y = np.array(targets)
    if not ((y >= 0) & (y <= 1)).all():
        raise ValueError("targets must lie in [0, 1]")
    X = np.loadtxt(features, delimiter=",", dtype=np.float64, ndmin=2)
    return Labels(names, np.array(games, dtype=np.int64), y, X)


def validation_mask(games):
    return games % 10 == 0


def regressor(params, max_iter, random_state):
    return HistGradientBoostingRegressor(
        loss="squared_error", early_stopping=False, max_iter=max_iter, random_state=random_state, **params)


def mse(y, p):
    return float(np.mean((y - p) ** 2))


def calibration(y, p, bins=10):
    order = np.argsort(p, kind="stable")
    return [{"n": len(i), "mean_pred": float(p[i].mean()), "mean_target": float(y[i].mean())}
            for i in np.array_split(order, bins) if len(i)]


def fit(labels, params, max_iter, random_state=0, refit=True):
    """Choose the iteration count on held-out games, then refit on all rows (or, with refit=False, keep the
    probe trained without the held-out games, truncated to that count). Returns (estimator, report)."""
    valid = validation_mask(labels.games)
    if valid.all() or not valid.any():
        raise ValueError("need games both with and without game % 10 == 0 for the validation split")
    Xt, yt, Xv, yv = labels.X[~valid], labels.y[~valid], labels.X[valid], labels.y[valid]
    start = time.perf_counter()
    probe = regressor(params, max_iter, random_state).fit(Xt, yt)
    best_mse, best_iter, best_pred = np.inf, 0, None
    for i, pred in enumerate(probe.staged_predict(Xv), 1):
        if (m := mse(yv, pred)) < best_mse:
            best_mse, best_iter, best_pred = m, i, pred
    train_pred = next(p for i, p in enumerate(probe.staged_predict(Xt), 1) if i == best_iter)
    if refit:
        final = regressor(params, best_iter, random_state).fit(labels.X, labels.y)
    else:
        final = probe
        final._predictors = final._predictors[:best_iter]
    constant_mse = mse(yv, yt.mean())
    report = {
        "n_rows": len(labels.y),
        "n_games": int(np.unique(labels.games).size),
        "n_valid_rows": int(valid.sum()),
        "iterations": best_iter,
        "max_iter": max_iter,
        "train_mse": mse(yt, train_pred),
        "valid_mse": best_mse,
        "valid_r2": 1 - best_mse / float(np.var(yv)),
        "valid_brier": best_mse,
        "valid_brier_constant": constant_mse,
        "valid_brier_skill": 1 - best_mse / constant_mse,
        "mean_target": float(labels.y.mean()),
        "refit_mse": mse(labels.y, final.predict(labels.X)),
        "seconds": round(time.perf_counter() - start, 2),
        "params": params,
        "calibration": calibration(yv, best_pred),
    }
    return final, report


def export_model(estimator, cell, names):
    """Text format: header lines, then per tree 'tree K' and K nodes 'F THR L R V' (root first, go left iff
    x[F] <= THR, leaf F=-1). Prediction = base + leaf values summed in tree order. Floats use repr()."""
    if not cell or any(c.isspace() for c in cell):
        raise ValueError(f"cell name must be non-empty without whitespace: {cell!r}")
    lines = ["bimodel 1", f"cell {cell}", f"features {len(names)}", "names " + ",".join(names),
             f"base {float(estimator._baseline_prediction.item())!r}", f"trees {len(estimator._predictors)}"]
    for (predictor,) in estimator._predictors:
        lines.append(f"tree {len(predictor.nodes)}")
        for node in predictor.nodes:
            if node["is_leaf"]:
                lines.append(f"-1 0 -1 -1 {float(node['value'])!r}")
            else:
                threshold = float(node["num_threshold"])
                if not np.isfinite(threshold):
                    raise ValueError("non-finite split threshold (missing values are not supported)")
                lines.append(f"{int(node['feature_idx'])} {threshold!r} {int(node['left'])} {int(node['right'])} 0")
    lines.append("end")
    return "\n".join(lines) + "\n"


def parse_models(text):
    """All models in a model file or bundle, in order."""
    lines = iter(text.splitlines())

    def field(key):
        parts = next(lines).split(" ", 1)
        if parts[0] != key or len(parts) != 2:
            raise ValueError(f"expected line '{key} ...', got {' '.join(parts)!r}")
        return parts[1]

    models = []
    for line in lines:
        if line != "bimodel 1":
            raise ValueError(f"expected 'bimodel 1', got {line!r}")
        cell = field("cell")
        n_features = int(field("features"))
        names = field("names").split(",")
        if len(names) != n_features:
            raise ValueError(f"cell {cell}: {len(names)} names for {n_features} features")
        base = float(field("base"))
        trees = []
        for _ in range(int(field("trees"))):
            size = int(field("tree"))
            tree = []
            for _ in range(size):
                f, thr, left, right, value = next(lines).split(" ")
                node = (int(f), float(thr), int(left), int(right), float(value))
                if not -1 <= node[0] < n_features or (node[0] >= 0 and not (0 < node[2] < size and 0 < node[3] < size)):
                    raise ValueError(f"cell {cell}: bad node {node}")
                tree.append(node)
            trees.append(tree)
        if next(lines) != "end":
            raise ValueError(f"cell {cell}: missing 'end'")
        models.append(Model(cell, names, base, trees))
    return models


def parse_model(text):
    models = parse_models(text)
    if len(models) != 1:
        raise ValueError(f"expected one model, found {len(models)}")
    return models[0]


def write_bundle(out, model_paths):
    texts = [Path(p).read_text() for p in model_paths]
    cells = [parse_model(t).cell for t in texts]
    if len(set(cells)) != len(cells):
        raise ValueError(f"duplicate cells in bundle: {cells}")
    Path(out).write_text("".join(texts))


def read_bundle(path):
    return {m.cell: m for m in parse_models(Path(path).read_text())}


def predict(model, rows):
    """Reference evaluator: float64 sum starting from base, adding one leaf per tree in order."""
    if isinstance(model, str):
        model = parse_model(model)
    out = []
    for row in rows:
        total = model.base
        for tree in model.trees:
            f, threshold, left, right, value = tree[0]
            while f >= 0:
                f, threshold, left, right, value = tree[left if float(row[f]) <= threshold else right]
            total += value
        out.append(total)
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("fit")
    p.add_argument("--cell", required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--report")
    p.add_argument("--max-iter", type=int, default=400)
    p.add_argument("--learning-rate", type=float, default=0.06)
    p.add_argument("--max-leaf-nodes", type=int, default=31)
    p.add_argument("--min-samples-leaf", type=int, default=40)
    p.add_argument("--l2-regularization", type=float, default=1.0)
    p.add_argument("--max-bins", type=int, default=255)
    p.add_argument("--random-state", type=int, default=0)
    p.add_argument("--no-refit", action="store_true", help="export the probe (trained without the held-out games) instead of refitting")
    p.add_argument("labels", nargs="+")
    p = commands.add_parser("bundle")
    p.add_argument("--out", required=True)
    p.add_argument("models", nargs="+")
    p = commands.add_parser("check")
    p.add_argument("model")
    p.add_argument("labels", nargs="+")
    args = parser.parse_args(argv)

    if args.command == "fit":
        labels = read_labels(args.labels)
        params = {"learning_rate": args.learning_rate, "max_leaf_nodes": args.max_leaf_nodes,
                  "min_samples_leaf": args.min_samples_leaf, "l2_regularization": args.l2_regularization,
                  "max_bins": args.max_bins}
        estimator, report = fit(labels, params, args.max_iter, args.random_state, refit=not args.no_refit)
        Path(args.out).write_text(export_model(estimator, args.cell, labels.names))
        report = {"cell": args.cell, **report}
        if args.report:
            Path(args.report).write_text(json.dumps(report, indent=2) + "\n")
        summary = {k: v for k, v in report.items() if k not in ("calibration", "params")}
        print(" ".join(f"{k}={v:.6g}" if isinstance(v, float) else f"{k}={v}" for k, v in summary.items()))
        print("calibration (validation deciles): n mean_pred mean_target")
        for b in report["calibration"]:
            print(f"  {b['n']} {b['mean_pred']:.4f} {b['mean_target']:.4f}")
    elif args.command == "bundle":
        write_bundle(args.out, args.models)
        print(f"wrote {len(args.models)} models to {args.out}")
    else:
        model = parse_model(Path(args.model).read_text())
        labels = read_labels(args.labels)
        if labels.names != model.names:
            raise SystemExit("label feature names differ from the model's")
        predictions = predict(model, labels.X.tolist())
        error = sum((p - y) ** 2 for p, y in zip(predictions, labels.y.tolist())) / len(predictions)
        print(f"cell={model.cell} rows={len(predictions)} trees={len(model.trees)} mse={error!r}")


if __name__ == "__main__":
    sys.exit(main())
