"""Summarize the output of scripts/train-native, including model fingerprints."""

import hashlib
import json
import platform
import sys
import zipfile
from pathlib import Path

import numpy as np

from .models import PLANNER, model_files


def reusable(path, arguments):
    """Check that the stage still has its outputs, including public training data."""
    try:
        weights = np.load(path, allow_pickle=False)
        if not isinstance(weights, np.ndarray) or not np.isfinite(weights).all():
            return False
        if "--per-race" in arguments and weights.shape != (9, *PLANNER):
            return False
        if "--save" in arguments:
            data = arguments[arguments.index("--save") + 1]
            files = {"x", "targets", "actual", "metadata"}
            if "--save-projection" in arguments:
                files.add("projected")
            with np.load(data, allow_pickle=False) as archive:
                if not files.issubset(archive.files):
                    return False
    except (OSError, EOFError, IndexError, TypeError, ValueError, zipfile.BadZipFile):
        return False
    return True


def summarize(directory):
    report = {
        "python": platform.python_version(),
        "numpy": np.__version__,
        "architecture": platform.machine(),
        "command": "scripts/train-native",
        "sha256": {},
        "validation": {},
    }
    for path in model_files(directory):
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if path.suffix == ".json":
            report.setdefault("profiles_sha256", {})[path.name] = digest
        else:
            report["sha256"][path.stem] = digest
    for name in ("value", "teacher", "improve"):
        rows = []
        for line in (directory / f"{name}.log").read_text().splitlines():
            if "held-out cross entropy" not in line:
                continue
            fields = line.split()
            rows.append(
                {
                    "epoch": int(fields[0]),
                    "cross_entropy": float(fields[6]),
                    "objective": float(fields[8]),
                    "brier": float(fields[10]),
                }
            )
        report["validation"][name] = min(rows, key=lambda a: a["objective"])
    for line in (directory / "improve.log").read_text().splitlines():
        if line.startswith("previous validation loss"):
            report["validation"]["improve"]["previous_cross_entropy"] = float(
                line.split()[-1]
            )
    return report


if __name__ == "__main__":
    if sys.argv[1] == "--reusable":
        sys.exit(0 if reusable(sys.argv[2], sys.argv[3:]) else 1)
    path = Path(sys.argv[1])
    output = json.dumps(summarize(path), indent=2)
    (path / "training.json").write_text(output + "\n")
    print(output)
