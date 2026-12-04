#!/usr/bin/env python3
"""End-to-end tests of the action list seen by a player, including every physical plan."""

import argparse
import csv
import io
import itertools
import json
import math
import subprocess
import tempfile
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data"
CHIPS = (100, 200, 500, 1000)
DEBT = (
    0,
    2000,
    4000,
    8000,
    12000,
    18000,
    24000,
    30000,
    40000,
    50000,
    60000,
    70000,
    80000,
    90000,
    100000,
)


def close(x, y, error=2e-8):
    assert math.isclose(x, y, abs_tol=error, rel_tol=error), (x, y)


def table(binary, path):
    return json.loads(
        subprocess.check_output([binary, "actions", path], text=True, cwd=ROOT)
    )


def structure(t):
    rows = t["actions"]
    assert t["legal_action_count"] == len(rows) > 0
    ids = [r["id"] for r in rows]
    assert len(set(ids)) == len(ids)
    baseline = next(r for r in rows if r["id"] == t["reference_id"])
    assert t["recommended_id"] is None or t["recommended_id"] in ids
    for row in rows:
        assert row["label"].strip()
        low, high = row["win_interval"]
        assert 0 <= low <= high <= 1, row
        if row["win_probability"] is not None:
            assert low - 1e-12 <= row["win_probability"] <= high + 1e-12
        dlo, dhi = row["delta_interval_pp"]
        assert -100 - 1e-8 <= dlo <= dhi + 1e-8 <= 100 + 1e-8, row
        if row["delta_pp"] is not None:
            assert dlo - 1e-7 <= row["delta_pp"] <= dhi + 1e-7, row
            if (
                row["win_probability"] is not None
                and baseline["win_probability"] is not None
            ):
                close(
                    row["delta_pp"],
                    100 * (row["win_probability"] - baseline["win_probability"]),
                )
    close(baseline["delta_pp"], 0)
    assert baseline["delta_interval_pp"] == [0, 0]
    return rows, baseline


def legal_bets(colors, cash):
    return [
        b
        for b in itertools.product(range(-1, colors), repeat=4)
        if sum(chip for chip, dest in zip(CHIPS, b) if dest >= 0) <= cash
    ]


def payoff(bets, outcomes):
    u = [0, 0, 0]
    w = [0, 0, 0]
    for weight, winner, mult, *base in outcomes:
        final = base.copy()
        if winner >= 0:
            for i, b in enumerate(bets):
                final[i] += sum(
                    (mult * (c == winner) - 1) * chip
                    for c, chip in zip(b, CHIPS)
                    if c >= 0
                )
        top = max(final)
        for i in range(3):
            u[i] += weight * (6 // final.count(top)) * (final[i] == top)
            w[i] += weight * final[i]
    return list(zip(u, w))


def sequential_value(history, legal, outcomes):
    seat = len(history)
    if seat == 3:
        return payoff(history, outcomes)
    continuations = (
        sequential_value(history + (bet,), legal, outcomes) for bet in legal[seat]
    )
    return max(continuations, key=lambda v: v[seat])


def bets_test(binary, folder):
    tested = 0
    for colors, cash, mode in [
        (3, [1800, 0, 0], "best-response"),
        (5, [1800, 0, 0], "best-response"),
        (2, [300, 100, 200], "sequential"),
    ]:
        outcomes = [
            (j + 1, j, 2 + j, 5500 + 100 * (j % 2), 5600, 5450) for j in range(colors)
        ]
        outcomes.append((1, -1, 0, 5500, 5500, 5500))
        path = folder / "kernel.txt"
        path.write_text(
            "\n".join(
                [mode, " ".join(map(str, cash)), str(colors)]
                + [" ".join(map(str, row)) for row in outcomes]
            )
            + "\n"
        )
        t = table(binary, path)
        rows, baseline = structure(t)
        legal = [legal_bets(colors, amount) for amount in cash]
        assert t["seat"] == 0 and t["race"] is None
        assert len(rows) == len(legal[0])
        mass = sum(row[0] for row in outcomes)

        expected = {}
        for bet in legal[0]:
            if mode == "best-response":
                value = payoff([bet, (-1,) * 4, (-1,) * 4], outcomes)
            else:
                value = sequential_value((bet,), legal, outcomes)
            expected[bet] = value[0]
        found = {tuple(row["chips"]): row for row in rows}
        assert set(found) == set(expected)
        for bet, (u, w) in expected.items():
            row = found[bet]
            p = float(Fraction(u, 6 * mass))
            close(row["win_probability"], p)
            for endpoint in row["win_interval"]:
                close(endpoint, p)
            exact = Fraction(u, 6 * mass)
            for side in ("lower", "upper"):
                assert (
                    Fraction(
                        int(row[f"win_{side}_numerator"]), int(t["win_denominator"])
                    )
                    == exact
                )
                assert Fraction(
                    int(row[f"wealth_{side}_numerator"]), int(t["wealth_denominator"])
                ) == Fraction(w, mass)
                difference = exact - Fraction(expected[(-1,) * 4][0], 6 * mass)
                assert (
                    Fraction(
                        int(row[f"delta_{side}_numerator"]), int(t["win_denominator"])
                    )
                    == difference
                )
        refbet = tuple(baseline["chips"])
        assert refbet == (-1,) * 4
        winning = max(expected.values())
        chosen = next(r for r in rows if r["id"] == t["recommended_id"])
        assert expected[tuple(chosen["chips"])] == winning
        tested += len(rows)
    return tested


def management_plans(used):
    # Independently reconstruct exactly the slots on data/management-advice.txt.
    horses = json.loads((DATA / "horses.json").read_text())
    owners = {0: 0, 1: 1, 2: 2, 8: 1, 10: 0, 13: 2}
    lots = [
        (
            h["value_kr_0_to_5_wins"][int(h["id"] in (0, 8, 13))],
            owners.get(h["id"], -1),
            "horse",
        )
        for h in horses
    ]
    lots.extend(
        zip(
            [2000, 6000, 10000, 10000, 25000, 50000],
            [-1, 2, -1, -1, -1, -1],
            ["company"] * 6,
        )
    )
    lots.extend((6000, o, "share") for o in [0, 1, 1] + [-1] * 7)
    lots.extend([(25000, -1, "bond"), (50000, -1, "bond")] + [(5000, -1, "jockey")] * 5)
    all_plans = {}

    def recurse(moves, cash, debt, stock, used_types):
        all_plans[moves] = (
            cash,
            debt,
            sum(o == 0 for o, (_, _, k) in zip(stock, lots) if k == "share"),
        )
        if len(used_types) == 2:
            return

        def take(move, next_cash, next_debt, owners_after):
            if move[0] not in used_types:
                recurse(
                    moves + (move,),
                    next_cash,
                    next_debt,
                    owners_after,
                    used_types | {move[0]},
                )

        if debt < 100000 and stock[24] != 0:
            raised = DEBT[DEBT.index(debt) + 1]
            take(("borrow",), cash + raised - debt, raised, stock)
        for target in DEBT:
            if target < debt and debt - target <= cash:
                take(("repay", target), cash - debt + target, target, stock)
        for i, (price, _, kind) in enumerate(lots):
            if stock[i] == 0:
                new = stock.copy()
                new[i] = -1
                take(("sell", i), cash + price, debt, new)
            elif stock[i] == -1:
                if kind == "jockey" and any(stock[n] == 0 for n in range(38, 43)):
                    continue
                if i == 24 and debt > 0:
                    continue
                cost = price // 2 if kind == "horse" and stock[25] == 0 else price
                if cost <= cash:
                    new = stock.copy()
                    new[i] = 0
                    take(("buy", i), cash - cost, debt, new)

    recurse((), 12000, 4000, [o for _, o, _ in lots], set(used))
    return all_plans


def move_tuple(m):
    k = m["type"]
    return (
        (k, m["slot"])
        if k in ("buy", "sell")
        else ((k, m["remaining_debt"]) if k == "repay" else (k,))
    )


def management_test(binary, folder):
    original = (DATA / "management-advice.txt").read_text()
    for used in [(), ("buy",), ("borrow", "sell")]:
        source = original.replace("202311 128 0", "202311 2 1").replace(
            "\nused\n", "\nused " + " ".join(used) + "\n"
        )
        path = folder / "management.txt"
        path.write_text(source)
        observed = table(binary, path)
        rows, baseline = structure(observed)
        gold = management_plans(used)
        assert observed["samples_per_action"] == 2
        if not used:
            assert len(gold) == 409
            assert observed["distinct_evaluated_successors"] == 208
        assert observed["seat"] == 0 and observed["race"] == 9
        assert baseline["moves"] == []
        keys = {tuple(move_tuple(m) for m in r["moves"]): r for r in rows}
        assert len(keys) == len(rows) and set(keys) == set(gold), (
            len(keys),
            len(gold),
            set(gold) - set(keys),
        )
        for key, row in keys.items():
            if "after_plan" in row:
                state = row["after_plan"]
                assert (state["cash"], state["debt"], state["toto_shares"]) == gold[key]
        assert table(binary, path) == observed, (
            "same analysis seed should reproduce the table"
        )


def near_finish(binary):
    for name, seat, strengths, choice in [
        ("played-final.game", 2, [Fraction(4291, 18720), Fraction(14111, 14560)], 1),
        ("missing-runner.game", 1, [1, 1], 0),
    ]:
        seen = table(binary, DATA / name)
        rows, ref = structure(seen)
        assert seen["seat"] == seat and seen["race"] == 10 and len(rows) == 2
        ordered = sorted(rows, key=lambda r: r["id"])
        assert (
            ref["id"] == ordered[0]["id"]
            and seen["recommended_id"] == ordered[choice]["id"]
        )
        for row, p in zip(ordered, strengths):
            for bound in ("win_lower_numerator", "win_upper_numerator"):
                assert Fraction(int(row[bound]), int(seen["win_denominator"])) == p
            close(row["win_probability"], float(p))
            for x in row["win_interval"]:
                close(x, float(p))
        if name == "played-final.game":
            close(ordered[1]["delta_pp"], 100 * float(strengths[1] - strengths[0]))
        else:
            wealth = [
                Fraction(
                    int(r["wealth_lower_numerator"]), int(seen["wealth_denominator"])
                )
                for r in ordered
            ]
            assert wealth[0] - wealth[1] == Fraction(728200, 819)
    live_source = DATA / "decision-live-exact.game"
    live = table(binary, live_source)
    menu = json.loads(
        subprocess.check_output([binary, "training-menu", live_source], text=True)
    )
    assert live["phase"] == "order-13" and live["answers_consumed"] == 193
    assert live["seat"] == 2 and live["recommended_id"] == 1
    assert (
        live["status"] == "exact-conditional"
        and live["scope"] == "live-final-race-decision"
    )
    assert [(r["id"], r["label"]) for r in live["actions"]] == [
        (r["id"], r["label"]) for r in menu["actions"]
    ]
    assert [
        Fraction(int(r["win_lower_numerator"]), int(live["win_denominator"]))
        for r in live["actions"]
    ] == [Fraction(4291, 18720), Fraction(14111, 14560)]
    chance = table(binary, DATA / "played-exact.game")
    assert chance["status"] == "no-decision" and chance["seat"] is None
    assert chance["legal_action_count"] == 0 and chance["actions"] == []
    jockey = table(binary, DATA / "jockey.final")
    rows, _ = structure(jockey)
    control = json.loads(
        subprocess.check_output([binary, "finale", DATA / "jockey.final"], text=True)
    )
    assert jockey["seat"] == 0 and len(rows) == 2, control
    alternatives = control["alternatives"]
    for row, result in zip(sorted(rows, key=lambda x: x["id"]), alternatives):
        expected = Fraction(
            int(result["win_lower_numerators"][0]), int(control["denominator"])
        )
        close(row["win_probability"], float(expected))
    assert sorted(round(row["win_probability"]) for row in rows) == [0, 1]
    chosen = next(r for r in rows if r["id"] == jockey["recommended_id"])
    assert chosen["win_probability"] == 1


def final_inputs(binary):
    # Constrained three-color stake: each of the colors or pass for the 100 kr. chip.
    # Each remaining marker individually exceeds the 100 kr. budget.
    bounded = table(binary, DATA / "prebet.financial")
    rows, ref = structure(bounded)
    assert bounded["scope"] == "public-final-betting-and-race"
    assert (
        bounded["recommended_id"] is None and bounded["status"] == "bounded-conditional"
    )
    assert {tuple(r["chips"]) for r in rows} == set(legal_bets(3, 100))
    assert all(r["win_probability"] is None for r in rows)
    assert ref["win_interval"] == [0, 1] and ref["delta_interval_pp"] == [0, 0]

    cancelled = table(binary, DATA / "cancelled-share-contest.txt")
    rows, ref = structure(cancelled)
    assert len(rows) == 186 and ref["win_probability"] == 0
    chosen = next(r for r in rows if r["id"] == cancelled["recommended_id"])
    assert "buy toto share" in chosen["label"].lower()
    assert chosen["win_probability"] == 1 and chosen["delta_interval_pp"] == [100, 100]


def registration(binary):
    t = table(binary, DATA / "entry-registration.game")
    rows, ref = structure(t)
    assert t["phase"] == "registration" and len(rows) == 2
    assert ref["win_probability"] == 1 and ref["win_interval"] == [1, 1]
    entry = next(row for row in rows if row["id"] != ref["id"])
    assert entry["win_probability"] is None and entry["win_interval"] == [0, 1]
    assert entry["delta_pp"] is None and entry["delta_interval_pp"] == [-100, 0]
    assert t["recommended_id"] in (None, ref["id"])


def training_test(binary, folder):
    path = folder / "training.game"
    header = "training 1 1984\ngame 2023 0 strict\npolicies cash shares horses\n"
    seats = []
    for i in range(4):
        path.write_text(header + "answer 1\n" * i)
        t = table(binary, path)
        rows, _ = structure(t)
        assert t["race"] == 1
        if i < 3:
            assert len(rows) == 2 and len({row["label"] for row in rows}) == 2
            seats.append(t["seat"])
        else:
            assert len(rows) == 256
            assert len(set(seats)) == 3
            assert t["seat"] in seats
    path.write_text(header + "answer 999999\n")
    invalid = subprocess.run(
        [binary, "actions", path], check=False, text=True, capture_output=True
    )
    assert invalid.returncode != 0 and invalid.stderr.strip()


def training_replay(binary, folder):
    # Independently replay all actual menus, including same-owner race decisions,
    # before comparing the complete-pot and wealth results with the game simulator.
    path = folder / "replay-training.game"
    source = DATA / "three-stables.game"
    path.write_text("training 1 103\n" + source.read_text())
    play = json.loads(subprocess.check_output([binary, "play", source], text=True))
    for count in range(500):
        menu = json.loads(
            subprocess.check_output([binary, "training-menu", path], text=True)
        )
        assert menu["answers_consumed"] == count
        if menu["status"] == "terminal":
            break
        assert menu["status"] == "menu" and len(menu["actions"]) > 1
        assert menu["policy_action_id"] in {r["id"] for r in menu["actions"]}
        with path.open("a") as f:
            print("answer", menu["policy_action_id"], file=f)
    else:
        raise AssertionError("Expected this fixed seed to reach race ten")
    assert count == 67 and menu["completed_races"] == play["completed_races"] == 10
    completed = table(binary, path)
    assert completed["status"] == "terminal" and completed["actions"] == []
    assert completed["recommended_id"] is None and completed["reference_id"] is None
    for key in ("wealth_sixths", "utility_sixths"):
        assert menu[key] == play[key]
    assert menu["toto"] == play["final_toto"]
    assert menu["active_seats"] == [
        i for i in range(3) if i not in play["eliminated_seats"]
    ]


def trainer_wrapper(wrapper, binary, folder):
    # Exercise the public shell driver in a fresh state file, then resume it.
    path = folder / "persist.game"
    cmd = [wrapper, "train", path, "--engine", binary, "--seat", "all"]
    new_game = [
        "--seed",
        "2023",
        "--samples",
        "1",
        "--analysis-seed",
        "1984",
    ]

    def run(lines, create=False):
        result = subprocess.run(
            cmd + (new_game if create else []),
            check=False,
            input=lines,
            text=True,
            capture_output=True,
            timeout=180,
        )
        assert result.returncode == 0, result.stderr
        return result.stdout

    first = run("999999\nhint\n1\nundo\n1\nquit\n", create=True)
    assert "Recommendation" in first or "recommend" in first.lower()
    assert "Use a listed move ID" in first
    answers = lambda: [
        ln for ln in path.read_text().splitlines() if ln.startswith("answer ")
    ]
    assert answers() == ["answer 1"]
    resumed = run("play 0\nquit\n")
    assert answers() == ["answer 1", "answer 0"]
    assert "Evaluating legal moves" not in resumed
    raw = subprocess.check_output(
        [wrapper, "--csv", "actions", DATA / "played-final.game"], text=True
    )
    csv_rows = list(csv.DictReader(io.StringIO(raw)))
    assert (
        len(csv_rows) == 2 and len(set(map(tuple, (r.values() for r in csv_rows)))) == 2
    )


def solve_management_test(binary, folder):
    """The solver values every distinct plan of an advice position and matches its policy plan."""
    advice = folder / "solve-advice.txt"
    advice.write_text("schedule 8 16 8 6 8 8 0 reseed\nanalysis 1\n" + (DATA / "management-advice.txt").read_text())
    state = json.loads(subprocess.check_output([binary, "solve-management", advice], text=True, cwd=ROOT))
    ids = [s["id"] for s in state["succ"]]
    assert ids == list(range(len(ids))) and state["succ"][0]["code"] == "" and state["pass"] == 0
    assert all(len(s["a"]) == 8 for s in state["succ"])
    assert state["succ"][state["policy"]]["code"] == "R:0|B:S", state["policy"]
    assert state["online"]["best"] in ids and set(state["online"]["c"]["vec"]) == {
        str(i) for i in (state["online"]["best"], state["policy"], state["macros"]["checklist"], 0)
    }
    assert all(state["succ"][b["succ"]]["code"].count("B:H:") == 1 for b in state["horse_buys"])
    broken = folder / "solve-broken.txt"
    broken.write_text(
        "schedule 2 16 2 6 2 2 0 reseed\nanalysis 1\nselfplay 1000000000 1 all races 2-2\n"
        "game 0 0 strict\npolicies checklist checklist checklist\nchoose 3 manage1 0 999\n"
    )
    (line,) = subprocess.check_output([binary, "solve-management", broken], text=True, cwd=ROOT).splitlines()
    assert json.loads(line)["error"].startswith("Illegal choice index 999"), line


def main():
    p = argparse.ArgumentParser()
    p.add_argument("binary", type=Path)
    p.add_argument(
        "--wrapper", type=Path, help="also exercise the train shell and CSV formatting"
    )
    args = p.parse_args()
    exe = args.binary.resolve()
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        count = bets_test(exe, folder)
        management_test(exe, folder)
        near_finish(exe)
        final_inputs(exe)
        registration(exe)
        training_test(exe, folder)
        training_replay(exe, folder)
        solve_management_test(exe, folder)
        if args.wrapper:
            trainer_wrapper(args.wrapper.resolve(), exe, folder)
    print(
        f"{count} betting allocations, independent management enumeration, and exact replay action values agree."
    )


if __name__ == "__main__":
    main()
