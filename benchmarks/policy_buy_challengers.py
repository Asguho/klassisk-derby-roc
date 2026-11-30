"""Evaluate five targeted purchase substitutions against a frozen four-policy profile.

Uses independent opening draws and conditional weighting over opponent choices;
the normal whole-game Roc transition worker produces every payoff.
"""

import argparse
import fcntl
import itertools
import math
from pathlib import Path
import secrets
import statistics
import sys

from policy_class import (
    ARMS,
    ROOT,
    OUT,
    atomic,
    bound_below,
    fingerprint,
    get,
    profile_weights,
    store_json,
)
import json

BUY = ("trial-three", "trial-four", "trial-both", "star-early", "fund-share")
POLICIES = ARMS + BUY
LEVELS = (256, 1024, 4096)
TOTAL = len(LEVELS) * 2 * 3 * len(BUY) * 2
TARGET = OUT / "buying"


def frozen_mixtures(prior):
    base = profile_weights(prior["discovery"]["weights"])
    responses = {}
    for seat, b in itertools.product(range(3), (0, *range(len(ARMS), len(POLICIES)))):
        alt = {}
        for p, w in base.items():
            key = p[:seat] + (b,) + p[seat + 1 :]
            alt[key] = alt.get(key, 0) + w
        responses[seat, b] = alt
    return base, responses


def measure(bank, base, responses, n):
    records = []
    comparisons = (
        (seat, b, alt, label, control)
        for (seat, b), alt in responses.items()
        if b >= len(ARMS)
        for label, control in (
            ("incumbent", base),
            ("split-markers", responses[seat, 0]),
        )
    )
    for seat, b, alt, label, control in comparisons:
        lo = []
        hi = []
        wealth = []
        missing = False
        flips = 0
        d = dict(alt)
        for p, w in control.items():
            d[p] = d.get(p, 0) - w
        d = [(p, float(w)) for p, w in d.items() if w]
        for i in range(n):
            low = high = change = 0.0
            for p, w in d:
                outcome = bank[p][i]
                if outcome is None:
                    low += min(0.0, w)
                    high += max(0.0, w)
                    missing = True
                else:
                    utility, kr = outcome
                    low += w * utility[seat] / 6
                    high += w * utility[seat] / 6
                    change += w * kr[seat] / 6
            lo.append(low)
            hi.append(high)
            wealth.append(change)
            if low > 0 or high < 0:
                flips += 1
        alpha = 0.05 / TOTAL
        records.append(
            dict(
                seat=seat,
                purchase=POLICIES[b],
                compared_to=label,
                observed_gain=[statistics.mean(lo), statistics.mean(hi)],
                simultaneous_95_gain=[
                    bound_below(lo, alpha, 1),
                    -bound_below([-x for x in hi], alpha, 1),
                ],
                changed_utility_deals=flips,
                mean_wealth_gain_kr=None if missing else statistics.mean(wealth),
            )
        )
    return records


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--until", type=int, default=256, choices=LEVELS)
    p.add_argument("--binary", type=Path, default=ROOT / ".build/overnight-buying")
    args = p.parse_args()
    exe = args.binary.resolve()
    TARGET.mkdir(exist_ok=True, parents=True)
    with (TARGET / ".worker.lock").open("a+") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("A buying challenger worker is already active.")
            return
        manifest = TARGET / "holdout-indices.txt"
        if not manifest.exists():
            atomic(
                manifest,
                (
                    "".join(f"{secrets.randbits(64)}\n" for _ in range(max(LEVELS)))
                ).encode(),
            )
        indices = list(map(int, manifest.read_text().splitlines()))
        assert len(indices) == max(LEVELS)
        sig = fingerprint(manifest)
        prior = json.loads((OUT / "discovery.json").read_text())
        base, responses = frozen_mixtures(prior)
        keys = set(base)
        for a in responses.values():
            keys.update(a)
        cache = TARGET / ("raw-" + fingerprint(exe)[:16])
        cache.mkdir(exist_ok=True)
        for n in LEVELS:
            if n > args.until:
                break
            bank = get(
                "buy-" + sig[:12], keys, indices, n, exe, cache, POLICIES, bulk=True
            )
            records = measure(bank, base, responses, n)
            result = dict(
                status="out-of-class-unilateral-policy-challenge",
                deals=n,
                binary_sha256=fingerprint(exe),
                manifest_sha256=sig,
                discovery_weights=prior["discovery"]["weights"],
                policies=POLICIES,
                distinct_profiles=len(keys),
                unresolved=sum(r is None for rows in bank.values() for r in rows),
                all_comparisons=records,
            )
            store_json(TARGET / f"challenge-{n}.json", result)
            from policy_report import render

            render()
            print(
                "Buying challengers",
                n,
                "certified improvements",
                [
                    (r["seat"], r["purchase"], r["compared_to"])
                    for r in records
                    if r["simultaneous_95_gain"][0] > 0
                ],
                flush=True,
            )


if __name__ == "__main__":
    main()
