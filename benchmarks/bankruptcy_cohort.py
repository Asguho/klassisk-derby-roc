#!/usr/bin/env python3
"""Compare the 256 confirmed-odds trajectories before and after bankruptcy continuation.

Example from a source checkout containing a restored R4 release and the new binary:

    python3 benchmarks/bankruptcy_cohort.py .build/derby-r4 .build/derby-r5 \
      --old-archive ../library-files/klassisk-derby-roc-r4.tar.gz \
      > benchmarks/bankruptcy-cohort.json

Both executable arguments use the public play CLI. The optional source archive
runs an instrumented copy of R4 to observe the four failed transfers. Only the
reported reason string can differ in those diagnostic replays.
"""

import argparse
import hashlib
import json
import subprocess
import tarfile
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MASK = (1 << 64) - 1
SEATS = [0, 1, 2]
SEEDS = {
    32: 16345094376826261024,
    55: 4909103979001675082,
    124: 6472161563119262343,
    171: 8304875017485290932,
}
# R4 diagnostic fields: stage, invoice, cash, debt, pot, horse/asset indices.
# Settlement invoices here are scheduled interest on the last debt row.
INVOICES = {
    32: ("settlement", 11000, 5100, 100000, 158400, [], [], []),
    55: ("settlement", 11000, 5800, 100000, 36000, [], [], []),
    124: ("settlement", 11000, 100, 100000, 77500, [], [], []),
    171: (
        "FinishRed(19)",
        16000,
        2400,
        90000,
        119000,
        [0, 3, 4, 5, 6, 7, 8, 9],
        [0],
        [3, 4, 5, 6, 7, 8, 9],
    ),
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def mixed_seed(index):
    value = 2023 + index
    value = ((value ^ (value >> 30)) * 13787848793156543929) & MASK
    value = ((value ^ (value >> 27)) * 10723151780598845931) & MASK
    return value ^ (value >> 31)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def run_game(exe, profile, diagnostic=False):
    cmd = [exe, profile] if diagnostic else [exe, "play", profile]
    return json.loads(subprocess.check_output(cmd))


def make_probe(archive, folder):
    # Extract regular source modules only, with no symlinks or archive paths.
    src = folder / "r4-diagnostic-src"
    src.mkdir()
    with tarfile.open(archive) as packed:
        for member in packed:
            name = Path(member.name)
            if (
                member.isfile()
                and name.parent.as_posix() == "klassisk-derby/src"
                and name.suffix == ".roc"
            ):
                (src / name.name).write_bytes(packed.extractfile(member).read())
    game = src / "Game.roc"
    content = game.read_text()
    insert = "\tfinish_payments :"
    require(content.count(insert) == 1, "Unrecognized R4 source")
    helper = r"""
    audit_bill = |w,seat,t| {
        acc = w.context.players.get(seat.to_u64()) ?? crash "bad seat"
        phase = Market.phase(w,seat,[]) ?? crash "no market"
        lots = phase.assets.map_with_index(|a,i| {a,i}).keep_if(|v| v.a.stock == Owned).map(|v| v.i)
        active = w.context.horses.keep_if(|h| h.owner == Player(seat) and h.in_race).map(|h| h.id)
        sick = w.context.horses.keep_if(|h| h.owner == Player(seat) and h.sick).map(|h| h.id)
        "|${Str.inspect(t.payer)}|${Str.inspect(t.payee)}|${t.amount.to_str()}|${acc.cash.to_str()}|${acc.debt.to_str()}|${w.context.pot.to_str()}|${Str.inspect(lots)}|${Str.inspect(active)}|${Str.inspect(sick)}"
    }
"""
    old_settlement = 'frontier: "Bankruptcy continuation requires a ruling for seat ${seat.to_str()}"'
    old_card = 'Insolvent(p, _) => return Ok(detail("Bankruptcy continuation requires a ruling for seat ${p.to_str()}"))'
    require(
        content.count(old_settlement) == content.count(old_card) == 1,
        "Expected the two R4 stop sites",
    )
    content = content.replace(insert, helper + insert)
    content = content.replace(
        old_settlement,
        'frontier: "settlement${audit_bill(pending.world,seat,pending.remaining.first() ?? crash "invoice")}"',
    )
    content = content.replace(
        old_card,
        """Insolvent(p, _) => {
            match sample.state.pending {
                Liquidate(_,_,bill) => return Ok(detail("${Str.inspect(bill.resume)}${audit_bill(sample.state.world,p,bill.amendment.transfers.first() ?? crash "invoice")}"))
                _ => return Err("Missing bill")
            }
        }""",
    )
    game.write_text(content)
    app = src / "AuditMain.roc"
    platform = (src / "Main.roc").read_text().splitlines()[0]
    app.write_text(
        platform
        + """
import pf.Path
import pf.Stdout
import Game
main! = |args| {
    arg = args.first() ?? return Err(Missing)
    input = Path.from_os_str(arg).read_utf8!()?
    result = Game.run(input).map_err(|e| Audit(e))?
    Stdout.line!(result)?
    Ok({})
}
"""
    )
    exe = folder / "r4-invoices"
    subprocess.run(
        [ROOT / "scripts/roc", "build", "--opt=dev", app, f"--output={exe}"],
        check=True,
        stdout=subprocess.PIPE,
    )
    return exe


def compare(index, archived, updated, profile, probe):
    for key in [
        "seed",
        "opening_deal",
        "first",
        "initial_toto",
        "policies",
        "invoice_order",
        "toto_strip",
    ]:
        require(archived[key] == updated[key], f"{index}: opening differs for {key}")
    require(archived["seed"] == mixed_seed(index), f"{index}: unexpected seed")
    require(
        updated["status"] == "sampled-terminal" and updated["completed_races"] == 10,
        f"{index}: current game did not finish",
    )
    require(sum(updated["utility_sixths"]) == 6, f"{index}: utility total")
    if index not in SEEDS:
        require(
            archived["status"] == "sampled-terminal", f"{index}: unexpected R4 frontier"
        )
        for key in [
            "completed_races",
            "history",
            "wealth_sixths",
            "utility_sixths",
            "final_toto",
        ]:
            require(
                archived[key] == updated[key],
                f"{index}: solvent trajectory changed in {key}",
            )
        require(updated["eliminated_seats"] == [], f"{index}: unexpected elimination")
        old_state = {k: v for k, v in archived.items() if k != "assumptions"}
        new_state = {
            k: v
            for k, v in updated.items()
            if k not in ("assumptions", "eliminated_seats")
        }
        require(
            old_state == new_state,
            f"{index}: unexpected solvent game output difference",
        )
        return None
    require(archived["seed"] == SEEDS[index], f"{index}: R4 frontier ID")
    require(
        archived["reason"] == "Bankruptcy continuation requires a ruling for seat 2"
        and archived["race"] == 10
        and archived["completed_races"] == 9,
        f"{index}: unexpected R4 bankruptcy",
    )
    require(
        updated["eliminated_seats"] == [2] and updated["utility_sixths"][2] == 0,
        f"{index}: eliminated stable can win or wrong eliminated seats",
    )
    prior = archived["history"]
    latest = updated["history"]
    if index == 171:
        observed = prior[-1]
        require(
            observed["result"] == "frontier"
            and observed["events"].endswith("RedCard(19)]"),
            f"{index}: different last observed red card",
        )
        final_race = next(
            row for row in latest if row.get("race") == 10 and "events" in row
        )
        require(
            final_race["events"].startswith(observed["events"][:-1]),
            f"{index}: race-ten cards or actions diverged before the unpaid bill",
        )
        prior = prior[:-1]
    require(
        latest[: len(prior)] == prior, f"{index}: pre-bankruptcy public prefix changed"
    )
    stage, amount, cash, debt, pot, lots, active, sick = INVOICES[index]
    # These four stables finish with no valuable title, no later income and
    # zero future interest charges. An additional principal advance preserves
    # net cash. Any partial collection of the first unpaid bill would lower it.
    require(
        updated["wealth_sixths"][2] == 6 * (cash - debt),
        f"{index}: unpaid debit or later charge changed the exited stable's residual estate",
    )
    if probe:
        diagnostic = run_game(probe, profile, diagnostic=True)
        reason = diagnostic.pop("reason")
        require(
            diagnostic == {k: v for k, v in archived.items() if k != "reason"},
            f"{index}: R4 instrumentation altered the run",
        )
        (
            prefix,
            payer,
            payee,
            amount_s,
            cash_s,
            debt_s,
            pot_s,
            lots_s,
            active_s,
            sick_s,
        ) = reason.split("|")
        require(
            (
                prefix,
                payer,
                payee,
                int(amount_s),
                int(cash_s),
                int(debt_s),
                int(pot_s),
                json.loads(lots_s),
                json.loads(active_s),
                json.loads(sick_s),
            )
            == (
                stage,
                "Player(2)",
                "Bank",
                amount,
                cash,
                debt,
                pot,
                lots,
                active,
                sick,
            ),
            f"{index}: R4 first invoice or holdings mismatch: {reason}",
        )
    if index == 171:
        checkpoint = {
            "round": observed["round"],
            "positions": observed["positions"],
            "event_before_stop": "RedCard(19)",
        }
    else:
        checkpoint = {
            "last_choice": prior[-1],
            "forced_sale_menu": prior[-2]["options"]
            if prior[-1].get("phase") == "sale-1"
            else None,
        }
    exits = [row for row in latest if row.get("bankrupt_seat") == 2]
    require(
        len(exits) == 1 and exits[0]["race"] == 10,
        f"{index}: expected one race-ten exit",
    )
    last = next(row for row in latest if row.get("race") == 10 and "result" in row)
    return {
        "zero_based_trial": index,
        "seed": archived["seed"],
        "race": 10,
        "seat": 2,
        "first_unpaid": {
            "cause": "stable fees (chance 19)"
            if stage == "FinishRed(19)"
            else "debt interest",
            "creditor": "Bank",
            "unpaid_checked_by_residual_estate": True,
            "amount_kr": amount,
            "cash_kr": cash,
            "debt_kr": debt,
            "available_credit_kr": 100000 - debt,
            "toto_kr": pot,
            "owned_lot_indices": lots,
            "racing_horse_ids": active,
            "sick_horse_ids": sick,
        },
        "r4_observation": checkpoint,
        "pre_stop_public_prefix_rows": len(prior),
        "current_race_10": {
            key: last[key]
            for key in ("result", "winner", "round", "odds", "entries")
            if key in last
        },
        "current": {
            key: updated[key]
            for key in (
                "eliminated_seats",
                "final_toto",
                "wealth_sixths",
                "utility_sixths",
            )
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("r4_executable", type=Path)
    parser.add_argument("current_executable", type=Path)
    parser.add_argument(
        "--old-archive",
        type=Path,
        help="recheck unpaid invoices against instrumented R4 source",
    )
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    old, new = args.r4_executable.resolve(), args.current_executable.resolve()
    with tempfile.TemporaryDirectory(prefix="derby-bankruptcy-") as temp:
        folder = Path(temp)
        probe = make_probe(args.old_archive, folder) if args.old_archive else None

        def trial(index):
            profile = folder / f"{index}.game"
            profile.write_text(
                f"game {mixed_seed(index)} 0 strict\npolicies cash shares horses\n"
            )
            a = run_game(old, profile)
            b = run_game(new, profile)
            return a, b, compare(index, a, b, profile, probe)

        old_util = [0, 0, 0]
        new_util = [0, 0, 0]
        old_pot = new_pot = same = 0
        affected = []
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            for a, b, case in pool.map(trial, range(256)):
                if case is None:
                    same += 1
                    old_pot += a["final_toto"]
                    old_util = [v + x for v, x in zip(old_util, a["utility_sixths"])]
                else:
                    affected.append(case)
                new_pot += b["final_toto"]
                new_util = [v + x for v, x in zip(new_util, b["utility_sixths"])]
    require(
        same == 252 and old_util == [267, 699, 546] and old_pot == 20541100,
        "Archived cohort failed to reproduce its previously reported totals",
    )
    report = {
        "fixed_policy_profile": "game 2023 0 strict; policies cash shares horses; absolute invoice order",
        "seed_generation": "Matchups.mix(2023 + zero_based_trial)",
        "sample_count": 256,
        "r4_scored": same,
        "current_scored": 256,
        "identical_complete_public_histories_and_estates": same,
        "r4_utility_sixths_scored": old_util,
        "current_utility_sixths": new_util,
        "r4_final_toto_sum_scored": old_pot,
        "current_final_toto_sum": new_pot,
        "r4_executable_sha256": digest(old),
        "current_executable_sha256": digest(new),
        "r4_probe_source_sha256": digest(args.old_archive) if probe else None,
        "bankrupt_games": affected,
    }
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
