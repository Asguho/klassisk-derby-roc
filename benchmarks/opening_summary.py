"""Combine checked prefix and queue-tail checkpoints, including missing and bounded lineups."""
import argparse
import csv
import itertools
import json
import math
from pathlib import Path

from opening_census import NAMES


def rows(directory):
    units = math.factorial(20)
    for names in itertools.permutations(NAMES,3):
        paths = list(directory.glob("-".join(names)+"-cap*.json"))
        possible = [json.loads(p.read_text()) for p in paths]
        if not possible:
            yield [*names, "pending",units,0,0,0,0,units,0,0,0,0,0,0,0]
            continue
        base = min(possible,key=lambda x:int(x["open"]))
        assert int(base["units"]) == units and tuple(base["lineup"]) == names
        won = list(map(int,base["won_and_abandoned"]))
        unknown = int(base["open"])
        add = directory/("-".join(names)+"-tail.json")
        cpu = base["cpu_s"]
        tail_open = 0
        if add.exists() and not base["capped"] and unknown:
            t = json.loads(add.read_text())
            assert int(t["eligible_permutations"]) == unknown
            won = [v+int(plus) for v,plus in zip(won,t["tail_wins_and_abandoned"])]
            tail_open = unknown
            unknown = int(t["cycle"])
            cpu += t["cpu_s"]
        assert sum(won)+unknown == units
        yield [*names, "exact" if not unknown else "bounded", units,*won,unknown,tail_open,
               cpu,base["peak_KiB"],base["arcs"],max(base["level_sizes"]),base["cached_rows"],base["mechanical_states"]]


if __name__=="__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--directory",type=Path,default=Path(__file__).with_name("opening-census"))
    parser.add_argument("--require-complete",action="store_true")
    opt = parser.parse_args()
    result = list(rows(opt.directory))
    with (opt.directory/"resolved.csv").open("w") as f:
        writer = csv.writer(f)
        writer.writerow(["slot0","slot1","slot2","status","units","win0","win1","win2","abandoned","unresolved",
                         "queue_mass_resolved_or_cycled","cpu_s","peak_KiB","arcs","peak_states","cached_rows","mechanical_states"])
        writer.writerows(result)
    exact = sum(row[3]=="exact" for row in result)
    bounded = sum(row[3]=="bounded" for row in result)
    print(f"{exact} exact, {bounded} bounded, {60-exact-bounded} pending")
    if opt.require_complete:
        assert exact == 60
