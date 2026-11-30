#!/usr/bin/env python3
"""Run the restricted Roc purchase-response tournament and validate its selections."""

import argparse
import gzip
import hashlib
import json
import statistics
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from simple_policy_study import BENCH, ROOT, bands

ARMS = ("pass", "Rusch", "Rapid", "Vitesse", "stable", "trainer", "star", "share")
SOURCE = ROOT / "data/purchase-replies-race2.training"


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("binary", type=Path)
    p.add_argument("--jobs", type=int, default=4)
    p.add_argument(
        "--cached-fits",
        type=Path,
        help="reuse saved fit JSON for this source and schedule",
    )
    args = p.parse_args()
    exe = args.binary.resolve()
    digest = hashlib.sha256(exe.read_bytes()).hexdigest()
    cache = args.cached_fits or ROOT / ".build" / "purchase-reply-market" / digest
    cache.mkdir(parents=True, exist_ok=True)

    def command(cmds, file):
        path = cache / file
        if not path.exists():
            output = subprocess.check_output([exe, *cmds, SOURCE])
            value = json.loads(output)
            tmp = path.with_suffix(".tmp")
            tmp.write_bytes(output)
            tmp.replace(path)
            return value
        return json.loads(path.read_bytes())

    def fit(x):
        return command(["fit", x], x + ".json")

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        trees = list(pool.map(fit, ARMS))

    def best(options, seat):
        k = f"p{seat}"
        return max(options, key=lambda m: (m["score"]["u"][k], m["score"]["w"][k]))[
            "arm"
        ]

    def missing(row):
        return sum(row["u"].values()) == 0

    def verify_rows(rows):
        assert [v["key"] for v in rows] == list(range(1940040000, 1940040768))
        assert all(sum(r["u"].values()) in (0, 6) for r in rows)

    leaves = 0
    unknown_training = {"third": 0, "second": 0, "first": 0}
    for x, t in zip(ARMS, trees, strict=True):
        assert t["arm"] == x and t["chosen_second"] == best(t["second"], 1)
        for y in t["second"]:
            assert y["chosen_reply"] == best(y["third"], 2)
            for z in y["third"]:
                unknown_training["third"] += 96 - sum(z["score"]["u"].values()) // 6
                unique = ("stable", "trainer", "Rusch", "Rapid", "Vitesse")
                owned = [a for a in (x, y["arm"], z["arm"]) if a in unique]
                assert len(owned) == len(set(owned))
            leaves += len(y["third"])
            unknown_training["second"] += 192 - sum(y["score"]["u"].values()) // 6
        unknown_training["first"] += 256 - sum(t["score"]["u"].values()) // 6
        assert t["chosen_third"] == next(
            y["chosen_reply"] for y in t["second"] if y["arm"] == t["chosen_second"]
        )
        verify_rows(t["held"])
        verify_rows(t["pass_pass"])
    with tempfile.TemporaryDirectory() as tmp:
        file = Path(tmp) / "scores"
        file.write_text(
            "".join(
                f"{t['arm']} {t['score']['u']['p0']} {t['score']['w']['p0']}\n"
                for t in trees
            )
        )
        chosen = subprocess.check_output([exe, "rank", file], text=True).strip()
    assert chosen == best(trees, 0)
    root = trees[ARMS.index(chosen)]
    y0 = root["chosen_second"]
    z0 = root["chosen_third"]
    last = next(row for row in root["second"] if row["arm"] == y0)
    pairs = sorted(
        {(y["arm"], y["chosen_reply"]) for y in root["second"]}
        | {(y0, z["arm"]) for z in last["third"]}
    )

    def audit(pair):
        y, z = pair
        rows = command(["audit", chosen, y, z], f"audit-{chosen}-{y}-{z}.json")
        verify_rows(rows)
        return pair, rows

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        audit_rows = dict(pool.map(audit, pairs))
    assert audit_rows[y0, z0] == root["held"]

    def rate(rs, seat):
        low = statistics.mean(r["u"][f"p{seat}"] / 6 for r in rs)
        return [low, low + sum(missing(r) for r in rs) / len(rs)]

    def difference(rs, ref, seat):
        if rs is ref:
            return {"delta_bounds": [0, 0], "simultaneous_95": [0, 0]}
        k = f"p{seat}"
        lo = []
        hi = []
        for a, b in zip(rs, ref, strict=True):
            assert a["key"] == b["key"]
            d = (a["u"][k] - b["u"][k]) / 6
            lo.append(d - int(missing(b)))
            hi.append(d + int(missing(a)))
        return {
            "delta_bounds": [statistics.mean(lo), statistics.mean(hi)],
            "simultaneous_95": bands(lo, hi, 40),
        }

    focal = {}
    for t in trees:
        focal[t["arm"]] = {
            "rivals": [t["chosen_second"], t["chosen_third"]],
            "focal_credit": t["credit"],
            "held_missing": sum(missing(r) for r in t["held"]),
            "pass_pass_missing": sum(missing(r) for r in t["pass_pass"]),
            "fit_win_lower": t["score"]["u"]["p0"] / (6 * 256),
            "held_win": [rate(t["held"], i) for i in range(3)],
            "held_focal_wealth": statistics.mean(
                r["w"]["p0"] / 6 for r in t["held"] if not missing(r)
            ),
            "pass_pass_focal_win": rate(t["pass_pass"], 0),
            "rival_reply_minus_pass_pass": difference(t["held"], t["pass_pass"], 0),
            "minus_fitted_focal": difference(t["held"], root["held"], 0),
            "minus_Rusch": difference(t["held"], trees[1]["held"], 0),
        }
    rival_audits = {}
    for seat, opts in [
        (1, [(y["arm"], y["chosen_reply"]) for y in root["second"]]),
        (2, [(y0, z["arm"]) for z in last["third"]]),
    ]:
        rival_audits[f"p{seat}"] = [
            {
                "branch": pair,
                "own_win": rate(audit_rows[pair], seat),
                "minus_selected": difference(
                    audit_rows[pair], audit_rows[y0, z0], seat
                ),
            }
            for pair in opts
        ]
    summary = {
        "opening_seed": 194,
        "fitted_focal": chosen,
        "legal_terminal_purchase_profiles": leaves,
        "rival1_infosets": len(trees),
        "rival2_infosets": sum(len(t["second"]) for t in trees),
        "unknown_training": unknown_training,
        "unknown_audit": sum(missing(r) for vals in audit_rows.values() for r in vals),
        "seeds": {
            "third": [1940010000, 96],
            "second": [1940020000, 192],
            "first": [1940030000, 256],
            "test": [1940040000, 768],
        },
        "sampled_full_continuations": leaves * 96
        + sum(len(t["second"]) for t in trees) * 192
        + len(trees) * (256 + 2 * 768)
        + len(pairs) * 768,
        "focal": focal,
        "conditional_rival_audits": rival_audits,
        "engine_sha256": digest,
    }
    (BENCH / "purchase_reply_market_results.json").write_text(
        json.dumps(summary, indent=2) + "\n"
    )
    raw = {
        "trees": trees,
        "deviations": {f"{y}/{z}": v for (y, z), v in audit_rows.items()},
    }
    (BENCH / "purchase_reply_market_raw.json.gz").write_bytes(
        gzip.compress(json.dumps(raw, separators=(",", ":")).encode(), mtime=0)
    )
    print(
        "selected",
        chosen,
        "legal acquisition profiles",
        leaves,
        "scored games",
        summary["sampled_full_continuations"],
    )


if __name__ == "__main__":
    main()
