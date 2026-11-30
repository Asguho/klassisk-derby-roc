#!/usr/bin/env python3
"""Differential checks for rotated seats, legal public recommendations and outcomes."""

import argparse
import csv
import json
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def invoke(binary, *args):
    return json.loads(subprocess.check_output([binary, *args], text=True))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("study", type=Path)
    ap.add_argument("derby", type=Path)
    a = ap.parse_args()
    study = a.study.resolve()
    derby = a.derby.resolve()
    count = 0
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp) / "profile"
        for policy in (
            "cash",
            "shares",
            "horses",
            "adaptive",
            "finish-aware",
            "protect-lead",
        ):
            raw = subprocess.check_output(
                [study, "scan", policy, "cash", "horses", "87004350", "6"], text=True
            )
            for _, seed, seat, utility, wealth, toto, frontier in csv.reader(
                raw.splitlines()
            ):
                seat = int(seat)
                players = [""] * 3
                for j, name in enumerate((policy, "cash", "horses")):
                    players[(seat + j) % 3] = name
                path.write_text(f"game {seed} 0 strict\npolicies {' '.join(players)}\n")
                observed = invoke(derby, "play", path)
                assert observed["utility_sixths"][seat] == int(utility) and observed[
                    "wealth_sixths"
                ][seat] == int(wealth)
                assert int(frontier) == 0 and observed["final_toto"] == int(toto)
                count += 1
        path.write_text("training 1 400\ngame 79 0 strict\npolicies cash cash cash\n")
        found = False
        for _ in range(60):
            menu = invoke(derby, "training-menu", path)
            if menu["status"] != "menu":
                break
            for candidate in ("company-shares", "company-no-bets"):
                rec = invoke(study, "move", candidate, path)
                assert rec["label"] == next(
                    row["label"] for row in menu["actions"] if row["id"] == rec["id"]
                )
                if menu["phase"] == "bet" and candidate == "company-no-bets":
                    assert rec["label"] == "Place no bet"
                if rec["phase"].startswith("manage") and any(
                    name in rec["label"].lower()
                    for name in (
                        "galopstald",
                        "trænertjenesten",
                        "trainer",
                        "stable company",
                        "stable (slot",
                    )
                ):
                    found = True
            if found:
                break
            with path.open("a") as f:
                print("answer", menu["policy_action_id"], file=f)
        assert found, "Expected the seed-79 affordable fee company"
        example = invoke(
            study, "move", "split-markers", ROOT / "data/opening-betting-actions.game"
        )
        assert example["label"] == "100 kr. on Blue, 500 kr. on Blue, 1000 kr. on White"
        for c in ("company-shares", "company-no-bets", "split-markers"):
            result = invoke(study, "move", c, ROOT / "data/decision-live-exact.game")
            assert (result["seat"], result["race"], result["id"]) == (
                2,
                10,
                0 if c == "split-markers" else 1,
            )
            # Reproduce one independently selected full game entirely through public
            # menus. All choices are saved just as they would be in a player's session.
            record = next(
                csv.reader(
                    subprocess.check_output(
                        [study, "scan", c, "cash", "horses", "87004350", "1"], text=True
                    ).splitlines()
                )
            )
            seat = int(record[2])
            assert seat == 0
            path.write_text(
                f"training 1 400\ngame {record[1]} 0 strict\npolicies {'shares' if c == 'split-markers' else 'protect-lead'} cash horses\n"
            )
            for _ in range(500):
                menu = invoke(derby, "training-menu", path)
                if menu["status"] != "menu":
                    break
                move = (
                    invoke(study, "move", c, path)["id"]
                    if menu["seat"] == seat
                    else menu["policy_action_id"]
                )
                with path.open("a") as f:
                    print("answer", move, file=f)
            assert menu["status"] == "terminal" and menu["completed_races"] == 10
            assert (
                menu["utility_sixths"][seat],
                menu["wealth_sixths"][seat],
                menu["toto"],
            ) == tuple(map(int, record[3:6]))
    print(
        f"{count} rotated complete-game results matched the main CLI; three full public advisor replays matched, including the unaided split-marker policy."
    )


if __name__ == "__main__":
    main()
