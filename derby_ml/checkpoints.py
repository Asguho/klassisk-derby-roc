"""Reusable blocks of tournament results, never native states or model pointers."""

import hashlib
import json
import os
import tempfile
import time
import zipfile
from pathlib import Path

import numpy as np

from .engine import LIB


def identity(players, digests):
    """Include the effective lineups after any per-role weight overrides."""
    digest = hashlib.sha256(b"derby-tournament-v1")
    digest.update(Path(LIB._name).read_bytes())
    digest.update(json.dumps(digests, sort_keys=True).encode())
    for array in (
        players._roles,
        players._params,
        players._configs,
        players._networks,
        players._schedule,
        getattr(players._race, "_opening", None),
    ):
        if array is not None:
            digest.update(str(array.shape).encode())
            digest.update(array.tobytes())
    return digest.hexdigest()


def checksum(key, rows, timing):
    digest = hashlib.sha256(key.encode())
    digest.update(rows)
    digest.update(timing)
    return digest.hexdigest()


def read(path, key, count):
    try:
        with np.load(path, allow_pickle=False) as archive:
            rows, timing = archive["rows"], archive["timing"]
            if (
                rows.shape != (count, 11)
                or rows.dtype != np.dtype("<i4")
                or not rows.flags.c_contiguous
                or timing.dtype != np.dtype("<f8")
                or timing.shape != (2,)
                or not np.isfinite(timing).all()
                or (timing < 0).any()
                or archive["sha256"].item() != checksum(key, rows, timing)
            ):
                raise ValueError("Block failed validation")
    except (
        OSError,
        EOFError,
        KeyError,
        TypeError,
        ValueError,
        zipfile.BadZipFile,
    ) as exc:
        raise ValueError(f"Invalid tournament checkpoint {path}") from exc
    return rows, timing


def write(path, key, rows, timing):
    # A reader sees either a complete result or a missing block, even if a
    # worker is interrupted. Concurrent producers have distinct temp files.
    path.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        draft = Path(temp.name)
    try:
        with draft.open("wb") as stream:
            np.savez(
                stream, rows=rows, timing=timing, sha256=checksum(key, rows, timing)
            )
        os.replace(draft, path)
    finally:
        draft.unlink(missing_ok=True)


class Series:
    """Run or replay contiguous deal ranges for one lineup in input order."""

    def __init__(self, players, directory=None, digests=None, *, read_only=False):
        self.players = players
        self.seconds = self.cpu = 0.0
        self.reused = 0
        self.directory = None
        self.read_only = read_only
        if directory is not None:
            self.directory = Path(directory) / identity(players, digests)

    def match(self, ids, workers):
        if self.directory is not None:
            path = self.directory / f"{ids[0]}-{len(ids)}.npz"
            key = f"{self.directory.name}/{path.name}"
            if path.exists():
                rows, timing = read(path, key, len(ids))
                self.reused += len(rows)
                self.seconds += float(timing[0])
                self.cpu += float(timing[1])
                return rows
            if self.read_only:
                raise ValueError(f"Missing tournament checkpoint {path}")
        started, used = time.perf_counter(), time.process_time()
        rows = self.players.match(ids, workers)
        cpu = time.process_time() - used
        wall = time.perf_counter() - started
        self.seconds += wall
        self.cpu += cpu
        if self.directory is not None:
            write(path, key, rows, np.array([wall, cpu], dtype="<f8"))
        return rows
