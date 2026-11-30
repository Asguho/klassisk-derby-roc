"""Summarise a reached regular-management comparison from the Roc actions command."""
import argparse
import csv
import json
import math
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "data" / "horse-purchase-race2.training"


def confirmation(table):
    """Two-sided fixed-fraction paired bound, Rusch vs passing only."""
    r = next(r for r in table["actions"] if r["label"].startswith("buy Rusch ("))
    ref = table["actions"][table["reference_id"]]
    n = r["trials"]
    assert n == r["paired_complete"] == 512
    diff = (r["seats"][0]["utility_sixths_sum_resolved"] - ref["seats"][0]["utility_sixths_sum_resolved"]) / 6
    square_bound = r["paired_gains"] + r["paired_losses"]
    fraction = 0.25
    quadratic = fraction + math.log1p(-fraction)

    def lower_endpoint(sign):
        bound = -100.0
        for i in range(-10000, 10001):
            x = i / 10000
            scale = 1 + abs(x)
            total = (sign * diff - n * x) / scale
            squares = (square_bound - 2 * x * sign * diff + n * x*x) / (scale*scale)
            if fraction*total + quadratic*squares > math.log(40) + 1e-10:
                bound = i / 100
        return bound

    return dict(samples=n, paired_gain_pp=100*diff/n, lower_pp=lower_endpoint(1),
                upper_pp=-lower_endpoint(-1), improvements=r["paired_gains"],
                losses=r["paired_losses"], unresolved=r["unresolved"])


def summarize(table):
    assert table["phase"] == "manage2" and table["race"] == 2 and table["seat"] == 0
    assert table["state"]["pot"] == 20000 and len(table["actions"]) == 30
    portfolio = table["state"]["seats"][0]
    assert (portfolio["cash"], portfolio["debt"]) == (8000, 0)
    pool = {h["name"]: h for h in table["state"]["horses"]}
    offered = {n for n, h in pool.items() if h["owner"] == "Bank" and h["value_kr"] <= portfolio["cash"]}
    counted = set()
    rows = []
    for a in table["actions"]:
        match = re.match(r"buy (.+?) \(slot \d+\)", a["label"])
        name = match.group(1) if match else None
        h = pool.get(name)
        if h:
            counted.add(name)
        assert a["trials"] == 512 and a["unresolved"] == 0 and a["paired_complete"] == 512
        utility = sum(s["utility_sixths_sum_resolved"] for s in a["seats"])
        assert utility == 6 * a["trials"]
        assert abs(a["paired_delta_pp_complete"] - a["delta_pp"]) < 1e-10
        label = re.sub(r"(?<=\)) for [0-9]+ kr$", "", a["label"])
        if label.startswith("borrow "):
            label = "borrow one step"
        rows.append(dict(id=a["id"], action=label,
                         horse=name if h else "", age=h["age"] if h else "",
                         price_kr=h["value_kr"] if h else "", trials=a["trials"],
                         win_sixths_sum=a["seats"][0]["utility_sixths_sum_resolved"],
                         win_rate=a["win_probability"], difference_pp=a["delta_pp"],
                         simultaneous_low_pp=a["delta_interval_pp"][0], simultaneous_high_pp=a["delta_interval_pp"][1],
                         standard_error_paired_pp=a["paired_standard_error_pp_complete"],
                         paired_better=a["paired_gains"], paired_worse=a["paired_losses"],
                         mean_final_wealth_kr=a["expected_final_wealth_kr"]))
    assert counted == offered and len(counted) == 10
    return rows


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--binary", default=ROOT / "derby", type=Path)
    cli.add_argument("--table", type=Path, help="Read a saved Roc table instead of rerunning rollouts")
    cli.add_argument('--confirm', action='store_true', help='Run the independent seed block and print the prespecified Rusch contrast')
    args = cli.parse_args()
    if args.table:
        raw = args.table.read_text()
    elif args.confirm:
        from tempfile import TemporaryDirectory
        with TemporaryDirectory() as tmp:
            holdout = Path(tmp) / "holdout.training"
            holdout.write_text(FIXTURE.read_text().replace("training 512 4791302", "training 512 83164729"))
            raw = subprocess.check_output([args.binary.resolve(), "actions", holdout], text=True)
    else:
        raw = subprocess.check_output([args.binary.resolve(), "actions", FIXTURE], text=True)
    table = json.loads(raw)
    assert int(table["analysis_seed"]) == (83164729 if args.confirm else 4791302)
    rows = summarize(table)
    if args.confirm:
        print(json.dumps(confirmation(table), indent=2))
        sys.exit(0)
    writer = csv.DictWriter(sys.stdout, fieldnames=rows[0], lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
