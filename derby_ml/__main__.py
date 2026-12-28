"""Play a game, compare moves, or serve the browser game."""

import argparse
import json

from .display import label
from .engine import PHASES, STATUS, Game
from .exact import POLICIES, solve
from .models import ESTIMATORS
from .search import BOTS, DEFAULT_BOT, Lineup, choose, confirm, playoff, rank


def main():
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""Measure play with benchmark, calibrate, attribute, allocation, study, endings or verify.
Use train to rebuild all base models and test to check the native engine.
Train individual models with evolve, value, teacher, improve, backward, siblings, forecast, registration, movement, distill or opening.
Run promotion tests with league. Further experiments include versus, heads and mentor.
Use ./derby ml COMMAND --help for options.""",
    )
    sub = parser.add_subparsers(dest="cmd", required=True)
    bots = sub.add_parser("bots", help="list installed players by playing style")
    bots.add_argument(
        "--all", action="store_true", help="explain missing dependencies too"
    )
    bots.add_argument(
        "--json", action="store_true", help="show machine-readable settings"
    )
    web = sub.add_parser("serve")
    web.add_argument(
        "--resume",
        metavar="FILE",
        help="resume a saved .game transcript at the next human decision",
    )
    web.add_argument("--port", type=int, default=8080)
    web.add_argument("--bot", choices=BOTS, default=DEFAULT_BOT)
    web.add_argument("--samples", type=int, default=128)
    play = sub.add_parser("play")
    advice = sub.add_parser("advise")
    for p in (play, advice):
        p.add_argument(
            "--position",
            help="read a bi-advice position or strict Roc training transcript",
        )
        p.add_argument("--seed", type=int, default=42)
        p.add_argument(
            "--seats", nargs=3, choices=BOTS, default=["champion", "sprint", "sprint"]
        )
        p.add_argument(
            "--moves",
            type=int,
            nargs="*",
            default=[],
            help="replay action codes from play",
        )
    advice.add_argument("--seat", type=int, choices=range(3))
    advice.add_argument("--race", type=int, choices=range(1, 11), default=1)
    advice.add_argument(
        "--phase", choices=PHASES[:9], help="stop at the next decision of this kind"
    )
    advice.add_argument(
        "--forecast",
        action="store_true",
        help="show track-only win and payout predictions at the next wager",
    )
    advice.add_argument(
        "--estimator",
        choices=ESTIMATORS,
        help="explicit value model at the next market (default matches --opponents)",
    )
    advice.add_argument(
        "--calibration",
        metavar="REPORT",
        help="apply the value model and fitted correction from calibrate --fit",
    )
    advice.add_argument("--depth", type=int, choices=range(1, 11), default=1)
    advice.add_argument("--samples", type=int, default=256)
    advice.add_argument("--workers", type=int, help="parallel evaluation workers")
    advice.add_argument("--top", type=int, default=10)
    advice.add_argument(
        "--plan",
        type=int,
        default=0,
        metavar="DRAWS",
        help="optimize later entries, jockey, tickets and insurance on separate pilot draws before ranking each choice",
    )
    advice.add_argument(
        "--exact",
        type=int,
        default=0,
        metavar="NODES",
        help="try a full public game tree in race 10, falling back to sampling on cutoff",
    )
    advice.add_argument(
        "--exact-policy",
        choices=POLICIES,
        default="maxn",
        help="optimize all seats, fix Sprint, or optimize only the acting seat against fixed opponents",
    )
    advice.add_argument(
        "--opponents",
        choices=["sprint", "checklist", "bi"],
        default="sprint",
        help="opponent style in rollouts, separate from the seats used to reach a position",
    )
    advice.add_argument(
        "--confirm",
        type=int,
        default=0,
        help="independent full-game samples for each displayed finalist",
    )
    advice.add_argument(
        "--control",
        type=int,
        default=0,
        metavar="K",
        help="use K extra next-market forecasts per full confirmation draw to reduce variance",
    )
    advice.add_argument(
        "--confirm-seats",
        nargs=3,
        choices=BOTS,
        help="full-game policies after each finalist, in order from the actor clockwise",
    )
    advice.add_argument(
        "--playoff",
        type=int,
        default=0,
        metavar="GAMES",
        help="full-game budget for successive halving from all actions to --top finalists",
    )
    advice.add_argument(
        "--certify",
        type=int,
        default=0,
        metavar="GAMES",
        help="full-game budget to bound how far the selected move can be from best, at 95%% confidence",
    )
    advice.add_argument(
        "--scenario",
        nargs=3,
        action="append",
        choices=BOTS,
        metavar=("ACTOR", "RIVAL_1", "RIVAL_2"),
        help="repeat with --certify to minimize worst-case regret across two or more lineups",
    )
    advice.add_argument(
        "--tolerance",
        type=float,
        default=0.0,
        metavar="GAP",
        help="stop certification when the win-share loss is at most GAP, for example 0.01",
    )
    args = parser.parse_args()
    if args.cmd == "bots":
        from .catalog import catalog

        rows = list(catalog(args.all))
        if args.json:
            print(json.dumps(rows, indent=2))
            return
        group = None
        for row in rows:
            if row["group"] != group:
                group = row["group"]
                print(group)
            name = row["name"]
            tags = ["search" if row["search"] else "fixed policy"]
            if row["requires_bi"]:
                tags.append("uses BI")
            if name == DEFAULT_BOT:
                tags.append("browser default")
            if row["missing"]:
                tags.append("missing " + ", ".join(row["missing"]))
            print(f"  {name:<20} " + " · ".join(tags))
        return
    if args.cmd == "serve":
        from .server import serve

        if args.samples < 1:
            parser.error("Expected at least one sample")
        return serve(args.port, args.bot, args.samples, args.resume)
    if args.cmd == "advise":
        calibration = None
        if args.calibration:
            from .calibrate import read_profile

            calibration = read_profile(args.calibration)
            if args.estimator and args.estimator != calibration["estimator"]:
                parser.error("--estimator must agree with the calibration report")
            args.estimator = calibration["estimator"]
        if not args.estimator:
            from .calibrate import defaults

            args.estimator, calibration = defaults(args.opponents)
        if args.workers is not None and args.workers < 1:
            parser.error("Use a positive number of workers")
        if args.playoff < 0 or args.certify < 0 or not 0 <= args.tolerance <= 1:
            parser.error("Use nonnegative budgets and a tolerance in [0,1]")
        if args.playoff and args.certify:
            parser.error(
                "Choose either --playoff or --certify to compare the whole legal menu"
            )
        if args.plan:
            if not 1 <= args.plan < 2**32:
                parser.error("--plan requires a positive 32-bit pilot budget")
            if args.phase and args.phase not in PHASES[:4]:
                parser.error("--plan starts at management, entry, jockey or betting")
            if args.scenario:
                parser.error(
                    "A fixed plan needs one reply policy. Use --opponents or omit --plan for multiple scenarios."
                )
        if args.tolerance and not args.certify:
            parser.error("--tolerance needs --certify GAMES")
        if args.scenario:
            if not args.certify or args.exact:
                parser.error("--scenario requires --certify and full-game sampling")
            if (
                len(set(map(tuple, args.scenario))) != len(args.scenario)
                or len(args.scenario) < 2
            ):
                parser.error("Use --scenario for at least two distinct lineups")
            if args.confirm_seats and not args.confirm:
                parser.error(
                    "With scenarios, --confirm-seats applies only to --confirm"
                )
        if args.confirm_seats and not (args.confirm or args.playoff or args.certify):
            parser.error("--confirm-seats needs --confirm, --playoff or --certify")
        if args.control and not (0 < args.control < 2**32 and args.confirm >= 2):
            parser.error(
                "--control needs a positive 32-bit K and --confirm of at least two"
            )
        if (
            args.top < 1
            or args.exact < 0
            or args.confirm < 0
            or args.confirm == 1
            or args.samples < 1
        ):
            parser.error(
                "Use positive samples and top count, a nonnegative node budget, and either zero or at least two confirmation samples"
            )
        if args.exact:
            args.race = 10
            if args.exact_policy == "best-vs-checklist" and args.phase in (
                "manage",
                "entry",
                "jockey",
            ):
                parser.error(
                    "Exact Checklist responses start at betting, after jockey selection"
                )
        elif args.exact_policy != "maxn":
            parser.error("--exact-policy needs --exact NODES")
        if args.forecast:
            if args.phase not in (None, "bet"):
                parser.error("--forecast requires the betting phase")
            args.phase = "bet"
    training = False
    if args.position:
        from .position import answer_ids, read

        g, args.seed, training = read(args.position, args.seed)
    else:
        g = Game(args.seed)
    moves = []
    while g.state[0] < 9:
        s = g.state.tolist()
        seat = s[1]
        if len(moves) < len(args.moves):
            a = args.moves[len(moves)]
            if a not in g.legal():
                parser.error(f"Invalid action at decision {len(moves)}")
        elif (
            args.cmd == "advise"
            and s[2] >= args.race
            and (not args.phase or g.phase == args.phase)
            and (not args.plan or g.phase in PHASES[:4])
            and (args.exact_policy != "best-vs-checklist" or s[0] >= 3)
            and (
                args.seat
                if args.seat is not None
                else (seat if args.position or args.moves else 0)
            )
            == seat
            and len(g.legal()) > 1
        ):
            checklist = args.opponents == "checklist"
            bi = args.opponents == "bi"
            exact = {}
            if args.exact:
                exact = solve(g, args.exact, continuation=args.exact_policy)
                for interval in exact.get("bounds", ()):
                    interval["label"] = label(s, interval["action"])
                    if training:
                        interval["answer_ids"] = answer_ids(g, interval["action"])
            solved = exact.get("complete", False)
            rows = (
                exact.pop("ranking")
                if solved
                else rank(
                    g,
                    args.samples,
                    args.depth,
                    checklist=checklist,
                    bi=bi,
                    workers=args.workers,
                    generation=ESTIMATORS[args.estimator],
                    calibration=calibration["parameters"] if calibration else (),
                    plan=args.plan,
                )
            )
            style = (
                "sprint for the actor, checklist for both opponents"
                if checklist
                else "sprint for all seats"
            )
            if bi:
                style = "sprint for the actor, pass-4 BI for both opponents"
            planning = None
            if args.plan and not solved:
                from .planning import FrozenPlans, explain, final_bound

                planned_rows = rows
                planning = {
                    "pilot_draws": args.plan,
                    "lines": sum(row["alternatives"] for row in rows),
                    "objective": "Next market win share, or the actual result if the game ends.",
                    "evaluation": "Freeze the selected pre-race choices, then evaluate on independent draws. Replan if the opponents diverge.",
                    "opponents": args.opponents,
                    "jockey_stream": 0,
                }
            count = len(rows)
            bracket = None
            certificate = None
            lineup = Lineup(args.confirm_seats) if args.confirm_seats else None
            frozen = None
            if planning and (args.playoff or args.certify or args.confirm):
                planning["confirmation"] = (
                    "Keep each selected line through the actor's last planned action. "
                    "The confirmation policies take over after that move."
                )
                frozen = FrozenPlans(
                    g,
                    rows if args.playoff or args.certify else rows[: args.top],
                    args.opponents,
                    lineup=lineup,
                )
                lineup = frozen
            if args.scenario:
                from .confidence import robust

                if args.certify < count * len(args.scenario):
                    parser.error(
                        "Supply one or more full games per legal move and scenario"
                    )
                certificate = robust(
                    g,
                    rows,
                    args.scenario,
                    args.certify,
                    tolerance=args.tolerance,
                    workers=args.workers,
                )
                rows = certificate.pop("ranking")
                certificate["interpretation"] = (
                    "regret_upper bounds the largest loss to any scenario's best action. "
                    "minimax_gap_upper bounds the excess loss over the best single action "
                    "chosen before knowing the scenario. The tolerance applies to the latter."
                )
            elif args.certify and not solved:
                from .confidence import certify

                if args.certify < count:
                    parser.error(
                        f"--certify needs at least {count} games to cover the legal moves"
                    )
                certificate = certify(
                    g,
                    rows,
                    args.certify,
                    tolerance=args.tolerance,
                    workers=args.workers,
                    lineup=lineup,
                    checklist=checklist if not lineup else False,
                    bi=bi if not lineup else False,
                )
                rows = certificate.pop("ranking")
                certificate["policy"] = args.confirm_seats or style
                certificate["interpretation"] = (
                    "The regret bound covers every legal move under this continuation. "
                    "It assumes independent draws, allows stopping early and treats unresolved games conservatively."
                )
                if planning:
                    certificate["interpretation"] += (
                        " The bound compares one frozen plan per root action. Other follow-ups could do better."
                    )
            if args.playoff and not solved:
                bracket = playoff(
                    g,
                    rows,
                    args.playoff,
                    args.top,
                    workers=args.workers,
                    lineup=lineup,
                    checklist=checklist if not lineup else False,
                    bi=bi if not lineup else False,
                )
                rows = bracket.pop("ranking")
                bracket["policy"] = args.confirm_seats or style
            if planning and s[2] == 10:
                planning["all_lines_bound"] = final_bound(
                    g, planned_rows, args.plan, args.samples, rows[0]["action"]
                )
                planning["interpretation"] = (
                    "The fixed-sample bound compares this line with all legal pre-race "
                    "combinations under the original planning policies. Sprint handles "
                    "later decisions for the actor. A custom confirmation lineup is separate."
                )
            if args.confirm:
                control = None
                if args.control:
                    from .controls import Control

                    control = Control(
                        args.control,
                        args.opponents,
                        ESTIMATORS[args.estimator],
                        tuple(calibration["parameters"]) if calibration else (),
                    )
                stream = 0x9CC2D339
                if planning:
                    stream = (
                        0x6B390007
                        + int(bool(args.playoff))
                        + 2 * int(bool(args.certify))
                    )
                audit = confirm(
                    g,
                    [row["action"] for row in rows[: args.top]],
                    args.confirm,
                    seed=stream,
                    checklist=checklist if not lineup else False,
                    bi=bi if not lineup else False,
                    lineup=lineup,
                    workers=args.workers,
                    control=control,
                )
                for row, test in zip(rows, audit):
                    row["confirmation"] = test
            for row in rows[: args.top]:
                if planning:
                    row["line"] = (
                        frozen.line(row["action"])
                        if frozen
                        else explain(g, row, args.opponents)
                    )
                if training:
                    row["answer_ids"] = answer_ids(g, row["action"])
                row["label"] = label(s, row["action"])
            track = {}
            if args.control:
                track["control"] = {
                    "extra_per_full_draw": args.control,
                    "opponents": args.opponents,
                    "estimator": args.estimator if s[2] < 10 else None,
                    "calibration": calibration if s[2] < 10 else None,
                    "interpretation": (
                        "A fixed correction estimates the same full-game results. "
                        "Ratios below one indicate lower sample variance. The paired "
                        "95% bounds cover this family separately from the raw bounds."
                    ),
                }
            if args.forecast:
                from .forecast import estimate

                track["race_forecast"] = estimate(g)
            print(
                json.dumps(
                    {
                        "seed": args.seed,
                        "race": s[2],
                        "phase": g.phase,
                        "seat": seat,
                        "moves": moves,
                        "public": g.public(),
                        **track,
                        "method": "exact"
                        if solved
                        else "minimax_regret"
                        if args.scenario
                        else "confidence_sequence"
                        if certificate
                        else "successive_halving"
                        if bracket
                        else "pre_race_planning"
                        if planning
                        else "monte_carlo",
                        "playoff": bracket,
                        "certificate": certificate,
                        "exact_search": exact or None,
                        "planning": planning,
                        "estimator": args.estimator
                        if not solved and args.depth + s[2] <= 10
                        else None,
                        "calibration": calibration
                        if not solved and args.depth + s[2] <= 10
                        else None,
                        "samples": 0 if solved else args.samples,
                        "depth": None if solved else args.depth,
                        "confirmation_samples": args.confirm,
                        "confirmed_improvements": [
                            row["action"]
                            for row in rows[: args.top]
                            if row["confirmation"]["simultaneous_ci95"][0] > 0
                        ]
                        if args.confirm
                        else None,
                        "confirmation_comparison": "Each difference is relative to the preselected first action. Simultaneous 95% Hoeffding intervals cover all displayed differences under the stated continuation, including unresolved ranges."
                        if args.confirm
                        else None,
                        "confirmation_policy": (args.confirm_seats or style)
                        if args.confirm
                        else None,
                        "continuation": POLICIES[args.exact_policy]
                        if solved
                        else "Selected line through the actor's last planned action, then "
                        + style
                        if planning
                        else args.scenario
                        if args.scenario
                        else style,
                        "count": count,
                        "ranking": rows[: args.top],
                    },
                    indent=2,
                )
            )
            return
        else:
            a = choose(g, args.seats[seat])
        if args.cmd == "play" and len(g.legal()) > 1:
            print(f"Race {s[2]:2}   seat {seat}   {g.phase:10} {a:5}   {label(s, a)}")
        g.apply(a)
        moves.append(a)
    if len(args.moves) > len(moves):
        parser.error("Extra moves after the game ended")
    s = g.state.tolist()
    print(
        json.dumps(
            {
                "seed": args.seed,
                "moves": moves,
                "status": STATUS[s[4]],
                "wealth_sixths": s[8:11],
                "utility_sixths": s[11:14] if g.phase == "done" else None,
                "pot": s[3],
            }
        )
    )


if __name__ == "__main__":
    try:
        main()
    except (ValueError, FileNotFoundError) as error:
        raise SystemExit(str(error)) from error
