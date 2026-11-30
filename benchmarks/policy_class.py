"""Run and verify a pre-deal four-policy game using the normal Roc transitions.

All 64 ordered strategy triples are evaluated on common discovery seeds.
Run with "--until 96" to complete discovery only; "--until 512", "2048" or
"8192" extends its independent validation. Complete chunks are atomically
checkpointed. A process lock prevents concurrent drivers duplicating work.
"""

import argparse
from collections import Counter
import csv
from fractions import Fraction as F
import fcntl
import gzip
import hashlib
import io
import itertools
import json
import math
import os
import resource
import secrets
import time
from pathlib import Path
import statistics as st
import subprocess

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "benchmarks/overnight-policy"
ARMS = ("split-markers", "protect-lead", "company-shares", "horses")
TRIPLES = tuple(itertools.product(range(4), repeat=3))
TRAIN_SEED = 23753000000
FIT_N = 96
TIERS = (512, 2048, 8192)
CHUNK = 32


def atomic(path, data):
    temp = path.with_name(path.name + f".{os.getpid()}.part")
    temp.write_bytes(data)
    temp.replace(path)


def store_json(path, data):
    atomic(path, (json.dumps(data, indent=2) + "\n").encode())


def fingerprint(filename):
    return hashlib.sha256(filename.read_bytes()).hexdigest()


def parse(text, indices):
    rows = list(csv.reader(io.StringIO(text)))
    assert len(rows) == len(indices)
    output = []
    for i, row in enumerate(rows):
        assert len(row) == 8 and int(row[0]) == indices[i]
        frontier = int(row[-1])
        if frontier:
            assert 1 <= frontier <= 10 and row[1:7] == [""] * 6
            output.append(None)
        else:
            u = tuple(map(int, row[1:4]))
            assert all(0 <= x <= 6 for x in u) and sum(u) == 6
            output.append((u, tuple(map(int, row[4:7]))))
    return output


def holdout_indices():
    # Independent random 64-bit indices under the seeded-game model. Store the
    # entire validation bank before fitting so every result can be replayed.
    manifest = OUT / "holdout-indices.txt"
    if not manifest.exists():
        atomic(
            manifest,
            ("".join(f"{secrets.randbits(64)}\n" for _ in range(max(TIERS)))).encode(),
        )
    indices = list(map(int, manifest.read_text().splitlines()))
    assert len(indices) == max(TIERS) and all(0 <= i < 2**64 for i in indices)
    return indices, fingerprint(manifest)


def get(bank, key, indices, n, exe, cache, arms=ARMS, bulk=False):
    profiles = {}
    for p in sorted(key):
        name = "".join(map(str, p))
        results = []
        for i in range(0, n, CHUNK):
            size = min(CHUNK, n - i)
            block = indices[i : i + size]
            path = cache / f"{bank}-{name}-{i}-{size}.csv.gz"
            if path.exists():
                try:
                    data = gzip.decompress(path.read_bytes()).decode()
                    parsed = parse(data, block)
                except (
                    OSError,
                    EOFError,
                    UnicodeDecodeError,
                    AssertionError,
                    ValueError,
                ):
                    path.unlink()
            if not path.exists():
                command = [exe, "policy-class", *(arms[x] for x in p)]
                if bank == "train":
                    data = subprocess.check_output(
                        [*command, str(block[0]), str(size)], text=True
                    )
                elif bulk:
                    data = subprocess.check_output(
                        [
                            exe,
                            "policy-class-indices",
                            *(arms[x] for x in p),
                            ",".join(map(str, block)),
                        ],
                        text=True,
                    )
                else:
                    data = "".join(
                        subprocess.check_output([*command, str(idx), "1"], text=True)
                        for idx in block
                    )
                parsed = parse(data, block)
                atomic(path, gzip.compress(data.encode(), mtime=0))
            results.extend(parsed)
        profiles[p] = results
    return profiles


def discovery(data, exe, cache):
    cells = {
        p: [sum(r[0][i] for r in rows if r is not None) for i in range(3)]
        + [sum(r is None for r in rows)]
        for p, rows in data.items()
    }
    text = "\n".join(" ".join(map(str, cells[p])) for p in TRIPLES) + "\n"
    raw = cache / "training-sums.txt"
    atomic(raw, text.encode())
    fit = json.loads(subprocess.check_output([exe, raw], text=True))
    # Verify Roc's exhaustive grid choice and objective by independent NumPy contraction.
    import numpy as np

    grid = fit["grid"]
    mixes = np.array(
        [p for p in itertools.product(range(grid + 1), repeat=4) if sum(p) == grid]
    )
    matrix = np.array([cells[p] for p in TRIPLES]).reshape(4, 4, 4, 4)
    lo = matrix[:, :, :, :3]
    hi = lo + 6 * matrix[:, :, :, 3, None]
    costs = []
    for seat in range(3):
        # Draw two opponents' policy commitments independently as specified in each trial.
        order = tuple((seat + j) % 3 for j in range(3))
        lower = np.transpose(lo[:, :, :, seat], order)
        upper = np.transpose(hi[:, :, :, seat], order)
        lows = np.einsum("ik,jl,akl->ija", mixes, mixes, lower)
        highs = np.einsum("ik,jl,akl->ija", mixes, mixes, upper)
        baseline = np.einsum("qa,ija->qij", mixes, lows)
        upper_gain = (
            (grid - mixes[:, None, None, :]) * highs[None, :, :, :]
            + mixes[:, None, None, :] * lows[None, :, :, :]
            - baseline[:, :, :, None]
        )
        rotated = np.maximum(0, upper_gain.max(axis=3))
        costs.append(np.transpose(rotated, np.argsort(order)))
    max_gains = np.maximum.reduce(costs)
    assert fit["upper_regret"] == int(max_gains.min())
    assert fit["zero_primary_regret"] == int((max_gains == 0).sum())
    inds = tuple(
        next(i for i, row in enumerate(mixes) if list(row) == m) for m in fit["weights"]
    )
    assert max_gains[inds] == fit["upper_regret"]
    return {
        **fit,
        "arms": ARMS,
        "training_deals_per_triple": FIT_N,
        "per_profile": {"/".join(ARMS[x] for x in p): cells[p] for p in TRIPLES},
    }


def profile_weights(weights, seat=None, deviation=None):
    w = [[F(x, 4) for x in row] for row in weights]
    if seat is not None:
        w[seat] = [F(int(i == deviation)) for i in range(4)]
    return {
        p: math.prod(w[i][a] for i, a in enumerate(p))
        for p in TRIPLES
        if all(w[i][a] for i, a in enumerate(p))
    }


def bound_below(values, alpha, scale):
    # Under null E[X]<=m, E[1+lambda*(X-m)/(m+scale)]<=1. Mixture over
    # constant lambdas requires no distributional fit; seeds are independent.
    if scale == 0:
        return 0.0
    counts = Counter(values)
    low, high = -scale, scale
    for _ in range(42):
        m = (low + high) / 2
        logs = [
            sum(
                count * math.log1p(k * (x - m) / (m + scale))
                for x, count in counts.items()
            )
            for k in (0.0625, 0.125, 0.25, 0.5, 0.75, 0.9)
        ]
        mx = max(logs)
        log_e = mx + math.log(sum(math.exp(z - mx) for z in logs) / len(logs))
        if log_e > math.log(1 / alpha) + 1e-12:
            low = m
        else:
            high = m
    return low


def assess(fit, n, exe, cache, indices, manifest):
    baseline = profile_weights(fit["weights"])
    changes = {
        (seat, a): profile_weights(fit["weights"], seat, a)
        for seat in range(3)
        for a in range(4)
    }
    key = set(baseline)
    for w in changes.values():
        key.update(w)
    bank = get("holdout-" + manifest[:12], key, indices, n, exe, cache)
    missing = sum(sum(r is None for r in rows) for rows in bank.values())
    seats = []
    for seat in range(3):

        def gain(vals, i):
            low = high = 0.0
            for p, w in vals.items():
                r = bank[p][i]
                if r is None:
                    low += min(0.0, w)
                    high += max(0.0, w)
                else:
                    v = w * r[0][seat] / 6
                    low += v
                    high += v
            return low, high

        sums = [gain({p: float(w) for p, w in baseline.items()}, i) for i in range(n)]
        probs = tuple(map(st.mean, zip(*sums)))
        absolute = math.sqrt(math.log(2 * 3 * len(TIERS) / 0.05) / (2 * n))
        out = []
        for a in range(4):
            other = changes[seat, a]
            delta = {
                p: float(other.get(p, 0) - baseline.get(p, 0))
                for p in key
                if other.get(p, 0) != baseline.get(p, 0)
            }
            events = [gain(delta, i) for i in range(n)]
            l, h = map(list, zip(*events))
            scale = 1 - fit["weights"][seat][a] / 4
            alpha = 0.05 / (2 * 12 * len(TIERS))
            limits = [
                bound_below(l, alpha, scale),
                -bound_below([-v for v in h], alpha, scale),
            ]
            expected_wealth_gain = None
            if not missing:
                expected_wealth_gain = st.mean(
                    sum(w * bank[p][i][1][seat] / 6 for p, w in delta.items())
                    for i in range(n)
                )
            out.append(
                dict(
                    policy=ARMS[a],
                    mean_gain=[st.mean(l), st.mean(h)],
                    simultaneous_95_gain=limits,
                    mean_wealth_gain_kr=expected_wealth_gain,
                )
            )
        reg = [max([0] + [v["simultaneous_95_gain"][k] for v in out]) for k in (0, 1)]
        seats.append(
            dict(
                seat=seat,
                baseline_mean=list(probs),
                simultaneous_95_win_probability=[
                    max(0, probs[0] - absolute),
                    min(1, probs[1] + absolute),
                ],
                pure_deviations=out,
                simultaneous_95_class_regret=reg,
                observed_class_regret=[
                    max([0] + [v["mean_gain"][k] for v in out]) for k in (0, 1)
                ],
            )
        )
    return dict(
        validation_deals=n,
        profiles_scored=len(bank),
        unknown_outcomes=missing,
        seats=seats,
        primary_epsilon_upper_95=max(
            s["simultaneous_95_class_regret"][1] for s in seats
        ),
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--until", type=int, choices=(FIT_N, *TIERS), default=512)
    parser.add_argument("--binary", type=Path, default=ROOT / ".build/overnight-policy")
    parser.add_argument(
        "--fit-binary", type=Path, default=ROOT / ".build/overnight-policy-fit"
    )
    args = parser.parse_args()
    OUT.mkdir(exist_ok=True)
    with (OUT / ".worker.lock").open("a+") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("A policy worker already holds the checkpoint lock.")
            return
        sim = args.binary.resolve()
        fitter = args.fit_binary.resolve()
        cache = OUT / ("raw-" + fingerprint(sim)[:16])
        cache.mkdir(exist_ok=True)
        indices, manifest = holdout_indices()
        began = time.monotonic()

        def timings():
            child = resource.getrusage(resource.RUSAGE_CHILDREN)
            own = resource.getrusage(resource.RUSAGE_SELF)
            return dict(
                wall_seconds=time.monotonic() - began,
                driver_cpu_seconds=own.ru_utime + own.ru_stime,
                child_cpu_seconds=child.ru_utime + child.ru_stime,
                peak_child_rss_kib=child.ru_maxrss,
                peak_driver_rss_kib=own.ru_maxrss,
            )

        train = get(
            "train", TRIPLES, range(TRAIN_SEED, TRAIN_SEED + FIT_N), FIT_N, sim, cache
        )
        fit = discovery(train, fitter, cache)
        result = dict(
            status="empirical-policy-class-primary",
            initial_pot=0,
            odds="strict",
            binary_sha256=fingerprint(sim),
            fit_sha256=fingerprint(fitter),
            training_seed=TRAIN_SEED,
            holdout_manifest_sha256=manifest,
            discovery=fit,
        )
        store_json(OUT / "discovery.json", result)
        store_json(OUT / "worker-timing.json", {"tier": "discovery", **timings()})
        print(
            "Discovery",
            fit["weights"],
            "empirical upper regret:",
            fit["upper_regret"],
            "/",
            fit["denominator"],
            flush=True,
        )
        for n in TIERS:
            if n > args.until:
                break
            result["holdout"] = assess(fit, n, sim, cache, indices, manifest)
            store_json(OUT / f"validation-{n}.json", result)
            store_json(OUT / "worker-timing.json", {"tier": n, **timings()})
            print(
                "Independent validation",
                n,
                "class regret upper",
                result["holdout"]["primary_epsilon_upper_95"],
                flush=True,
            )


if __name__ == "__main__":
    main()
