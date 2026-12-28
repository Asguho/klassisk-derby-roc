"""Measure the value of competing decisions on the same public positions."""

import argparse
import ctypes as C
import hashlib
import json
import time
from dataclasses import replace
from pathlib import Path

import numpy as np

from .attribute import interval
from .benchmark import describe
from .config import Schedule
from .engine import PHASES, Games, bind, mixed, parallel, ptr, size
from .models import ESTIMATORS, LAYOUT
from .search import (
    BOTS,
    Lineup,
    Search,
    _Players,
    audit_draws,
    choose,
    network,
    stats_dtype,
    table,
)

review = bind(
    "review",
    None,
    ptr,
    C.POINTER(_Players),
    C.c_uint8,
    C.c_uint64,
    C.c_uint32,
    ptr,
    size,
    ptr,
)


class Judge:
    """One race with a frozen response model, or a full run with three bots."""

    def __init__(self, policy):
        self.full = not isinstance(policy, Search)
        if self.full:
            self.players = Lineup(policy)
            if 255 in self.players._roles:
                raise ValueError("Full continuations require three automatic players")
        else:
            self.players = Lineup([policy, None, None])

    def price(self, g, actions, samples, seed):
        if not 1 <= samples < 2**32 or not 0 <= seed < 2**64:
            raise ValueError("Invalid sample budget or seed")
        if self.full:
            scores = audit_draws(
                g, actions, samples, workers=1, seed=seed, lineup=self.players
            )
            return np.maximum(scores, 0).mean(axis=1), (scores < 0).sum(axis=1)
        if (
            not len(actions)
            or any(not isinstance(a, (int, np.integer)) for a in actions)
            or len(set(actions)) != len(actions)
            or not set(actions) <= set(g.legal())
        ):
            raise ValueError("Expected distinct legal actions")
        moves = np.ascontiguousarray(actions, dtype=np.uint16)
        stats = np.empty(len(moves), stats_dtype)
        review(
            g._data.ctypes.data,
            self.players._players,
            int(self.players._roles[0]),
            seed,
            samples,
            moves.ctypes.data,
            len(moves),
            stats.ctypes.data,
        )
        return stats["sum"] / samples, stats["failed"]


def collect(
    seats,
    policies,
    judge,
    phase,
    first,
    n,
    samples,
    workers,
    *,
    races=None,
    progress=False,
    timings=False,
    overrides=None,
):
    """One observation per deal. Preserve physical seat rotation and pair all draws."""
    if not policies or len(seats) != 3 or phase not in PHASES[:9]:
        raise ValueError("Need policies, three seats and a decision phase")
    if n < 1 or not 1 <= samples < 2**32 or not 0 <= first <= 2**63 - n:
        raise ValueError("Invalid game count, sample budget or start")
    if races is None:
        races = list(range(2 if phase == "manage" else 1, 11))
    if not len(races) or any(not 1 <= r <= 10 for r in races):
        raise ValueError("Expected race numbers in 1..10")
    overrides = overrides or {}
    if any(not isinstance(policies.get(name), Search) for name in overrides):
        raise ValueError("A candidate requires a matching search policy")
    players = [(policy, overrides.get(name)) for name, policy in policies.items()]
    collector = Lineup(seats)
    if 255 in collector._roles:
        raise ValueError("Position collection requires three automatic players")
    reviewer = Judge(judge)
    ids = np.arange(n, dtype=np.uint64) + first
    target = np.asarray(races)[(np.arange(n) // 3) % len(races)]
    streams = mixed(ids ^ np.uint64(0xAFF31306DE758602))
    choices = np.zeros((n, len(policies)), np.uint16)
    means = np.zeros_like(choices, np.float64)
    failed = np.zeros_like(choices, np.uint32)
    sizes = np.zeros(n, np.int32)
    remaining = np.full(n, -1, np.int8) if phase == "manage" else None
    costs = np.zeros_like(choices, np.int64) if timings else None
    steps = 3 * len(races) * max(1, 270 // (3 * len(races)))
    for offset in range(0, n, steps):
        ix = slice(offset, min(offset + steps, n))
        games = Games(mixed(ids[ix]), workers)
        found = collector.seek(games, phase, target[ix], workers, rotation=ids[ix] % 3)

        def evaluate(i, j, games=games, found=found, offset=offset):
            for k in range(i, j):
                if not found[k]:
                    continue
                g = games[k]
                row = k + offset
                sizes[row] = len(g.legal())
                if sizes[row] <= 1:
                    continue
                if remaining is not None:
                    state = g.state
                    remaining[row] = 2 - state[6] - state[17:28:5].sum()
                for col, (policy, weights) in enumerate(players):
                    if timings:
                        start = time.thread_time_ns()
                    choices[row, col] = choose(g, policy, weights)
                    if timings:
                        costs[row, col] = time.thread_time_ns() - start
                moves, inv = np.unique(choices[row], return_inverse=True)
                values, failures = reviewer.price(g, moves, samples, int(streams[row]))
                means[row] = values[inv]
                failed[row] = failures[inv]

        parallel(evaluate, len(games), workers)
        if progress:
            print(f"{ix.stop}/{n} games", flush=True)
    result = {
        "races": target,
        "choices": choices,
        "means": means,
        "unresolved": failed,
        "sizes": sizes,
    }
    if remaining is not None:
        result["managers_left"] = remaining
    if timings:
        result["cpu_ns"] = costs
    return result


def wager_sweep(policy, budgets):
    """Compare equal numbers of draws with three nested sets of tickets."""
    settings = {}
    for draws in budgets:
        if not 1 <= draws < 2**32:
            raise ValueError("Invalid betting budget")
        base = replace(
            policy,
            sims=(*policy.sims[:3], draws, *policy.sims[4:]),
            first=1,
            opening="",
            hedge=0,
            split_until=0,
        )
        settings[f"single-{draws}"] = base
        settings[f"split-{draws}"] = replace(base, split_until=10)
        settings[f"all-{draws}"] = replace(base, hedge=1)
    return settings


def value_sweep(estimators, draws, seats):
    """Isolate the value model while keeping the full action menu and policies fixed."""
    if not 1 <= draws < 2**32:
        raise ValueError("Expected a positive number of draws per candidate")
    if (
        len(seats) != 3
        or seats[0] != "sprint"
        or seats[1] != seats[2]
        or seats[1] not in ("sprint", "checklist", "bi")
    ):
        raise ValueError(
            "Use Sprint with two Sprint, Checklist or BI opponents for --full"
        )
    if len(set(estimators)) != len(estimators) or not estimators:
        raise ValueError("Choose distinct value models")
    return {
        f"value-{name}": Search(
            sims=(draws,) * 9,
            width=2048,
            prior=0,
            hedge=1,
            generation=ESTIMATORS[name],
            features=LAYOUT[ESTIMATORS[name]],
            full_checklist=seats[1] == "checklist",
            replies=3 if seats[1] == "bi" else 0,
        )
        for name in estimators
    }


def summarize(data, policies):
    names = list(policies)
    relevant = data["sizes"] > 1
    complete = relevant & (data["unresolved"] == 0).all(axis=1)

    def group(mask):
        means, actions = data["means"][mask], data["choices"][mask]
        if len(means) < 2:
            return {"positions": len(means)}
        result = {}
        for j, name in enumerate(names):
            result[name] = {
                "mean": float(means[:, j].mean()),
                "different": int(np.count_nonzero(actions[:, j] != actions[:, 0])),
                **interval(means[:, j] - means[:, 0], max(1, len(names) - 1)),
            }
            if "cpu_ns" in data:
                costs = data["cpu_ns"][mask, j] / 1e6
                result[name]["cpu_ms"] = {
                    "mean": float(costs.mean()),
                    "median": float(np.median(costs)),
                    "p95": float(np.percentile(costs, 95)),
                }
        return {"positions": len(means), "policies": result}

    report = {
        "baseline": names[0],
        "missing": int(np.count_nonzero(data["sizes"] == 0)),
        "forced": int(np.count_nonzero(data["sizes"] == 1)),
        "unresolved": int(np.count_nonzero(relevant & ~complete)),
        "overall": group(complete),
        "by_race": {
            int(r): group(complete & (data["races"] == r))
            for r in np.unique(data["races"])
        },
    }
    if "managers_left" in data:
        report["by_managers_left"] = {
            k: group(complete & (data["managers_left"] == k)) for k in range(3)
        }
    return report


def candidates(paths, expected=None):
    """Load new networks separately from installed policies and all continuations."""
    overrides = {}
    for path in paths:
        name = f"candidate-{path.stem}"
        if name in overrides:
            raise ValueError("Choose different file names for each candidate")
        overrides[name] = table(np.load(path, allow_pickle=False))
    if expected is not None and fingerprints(overrides) != expected:
        raise ValueError(
            "Supply the original --candidate files with matching names and weights"
        )
    return overrides


def fingerprints(overrides):
    return {
        name: hashlib.sha256(weights.astype("<f4").tobytes()).hexdigest()
        for name, weights in overrides.items()
    }


def run(args, policies, judge, overrides=None):
    data = collect(
        args.seats,
        policies,
        judge,
        args.phase,
        args.first,
        args.games,
        args.samples,
        args.workers,
        races=args.races,
        progress=args.progress,
        timings=getattr(args, "timings", False),
        overrides=overrides,
    )
    if args.save:
        args.save.parent.mkdir(exist_ok=True, parents=True)
        np.savez(args.save, **data, policies=list(policies))
    labels = [*args.seats, *policies]
    configs = [*(BOTS[s] for s in args.seats), *policies.values()]
    if isinstance(judge, Search):
        labels.append("review")
        configs.append(judge)
    else:
        labels.extend(judge)
        configs.extend([BOTS[s] for s in judge])
    settings, digests = describe(labels, configs)
    if overrides:
        digests.update(fingerprints(overrides))
    if isinstance(judge, Search):
        net = network(judge.generation)
        digests[f"value{judge.generation}"] = hashlib.sha256(
            net.astype("<f4").tobytes()
        ).hexdigest()
    report = {
        "seats": args.seats,
        "first": args.first,
        "games": args.games,
        "samples": args.samples,
        "phase": args.phase,
        "races": args.races,
        "continuation": "next_market_or_terminal"
        if isinstance(judge, Search)
        else list(judge),
        **summarize(data, policies),
        "settings": settings,
        "sha256": digests,
    }
    if overrides:
        report["overrides"] = list(overrides)
    print(json.dumps(report["overall"], indent=2))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    return report


def restore(report):
    """Rebuild the competing policies and judge with the installed weights."""
    settings = report["settings"]

    def policy(name):
        if name in settings:
            return Search(**settings[name])
        prefix = f"{name} from race "
        stages = sorted(
            (int(key[len(prefix) :]), Search(**config))
            for key, config in settings.items()
            if key.startswith(prefix)
        )
        if stages:
            return Schedule(tuple(stages))
        if name in BOTS and isinstance(BOTS[name], int):
            return BOTS[name]
        raise ValueError(f"No recorded settings for {name}")

    proposals = {name: policy(name) for name in report["overall"]["policies"]}
    judge = report["continuation"]
    if judge == "next_market_or_terminal":
        judge = policy("review")
    elif (
        not isinstance(judge, list)
        or len(judge) != 3
        or any(s not in BOTS for s in judge)
    ):
        raise ValueError("Invalid recorded continuation")
    return proposals, judge


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--seats", nargs=3, choices=BOTS)
    p.add_argument(
        "--from-report",
        type=Path,
        help="reuse a previous study's decision settings with the installed weights",
    )
    p.add_argument(
        "--policies",
        nargs="+",
        choices=BOTS,
    )
    p.add_argument("--phase", choices=PHASES[:9])
    p.add_argument(
        "--estimators",
        nargs="+",
        choices=ESTIMATORS,
        help="compare value models on the full menu, then play chosen moves to settlement with --full",
    )
    p.add_argument(
        "--draws",
        type=int,
        help="one-race simulations per legal action for --estimators (default 64)",
    )
    p.add_argument(
        "--candidate",
        type=Path,
        action="append",
        default=[],
        help="also try a .npy network with the first estimator's feature layout and budget (repeatable)",
    )
    p.add_argument(
        "--timings",
        action="store_true",
        help="measure CPU time for each policy decision",
    )
    p.add_argument(
        "--wager-budgets",
        type=int,
        nargs="+",
        help="For bets, compare the judge's single-colour, full-stake split and unrestricted searches first",
    )
    p.add_argument("--races", type=int, nargs="+")
    p.add_argument("--games", type=int)
    p.add_argument("--samples", type=int)
    p.add_argument("--first", type=int)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--progress", action="store_true")
    p.add_argument("--out", type=Path, default=Path(".build/study.json"))
    p.add_argument("--save", type=Path)
    p.add_argument(
        "--plan",
        type=int,
        default=0,
        help="Search the focal registration and bet after market replies, with this draw count",
    )
    g = p.add_mutually_exclusive_group()
    g.add_argument(
        "--judge",
        choices=[s for s, c in BOTS.items() if isinstance(c, Search)],
        help="Use this policy's rollout settings and value network to price all proposals",
    )
    g.add_argument(
        "--full",
        nargs=3,
        choices=BOTS,
        help="Continue to the end of the game with these three policies, focal seat first",
    )
    args = p.parse_args()
    if args.draws is not None and not args.estimators:
        p.error("--draws requires --estimators")
    if args.candidate and not (args.estimators or args.from_report):
        p.error("--candidate requires --estimators or an existing --from-report study")
    if args.from_report:
        if any(
            (
                args.full,
                args.plan,
                args.judge,
                args.policies,
                args.wager_budgets,
                args.estimators,
            )
        ):
            p.error("--from-report already supplies the policies and judge")
        if args.out.resolve() == args.from_report.resolve():
            p.error("Use a different output path to preserve the input report")
        report = json.loads(args.from_report.read_text())
        try:
            for key in ("first", "games", "samples", "races", "phase", "seats"):
                if getattr(args, key) is None:
                    setattr(args, key, report[key])
            policies, judge = restore(report)
            expected = {
                key: report["sha256"][key] for key in report.get("overrides", [])
            }
            overrides = candidates(args.candidate, expected)
        except (KeyError, OSError, TypeError, ValueError) as exc:
            p.error(f"Cannot restore study ({exc})")
        run(args, policies, judge, overrides)
        return
    args.games = 540 if args.games is None else args.games
    args.samples = 1024 if args.samples is None else args.samples
    args.first = 13200000000 if args.first is None else args.first
    args.phase = args.phase or "manage"
    args.seats = args.seats or ["sprint"] * 3
    if args.estimators:
        if args.judge or args.wager_budgets or args.plan:
            p.error("Use --full to test value models against independent game results")
        judge = args.full or args.seats
        try:
            policies = value_sweep(
                args.estimators, 64 if args.draws is None else args.draws, judge
            )
            overrides = candidates(args.candidate)
            template = next(iter(policies.values()))
            policies.update(dict.fromkeys(overrides, template))
        except (OSError, ValueError) as exc:
            p.error(str(exc))
        policies.update({name: BOTS[name] for name in args.policies or []})
        run(args, policies, judge, overrides)
        return
    args.policies = args.policies or [
        "sprint",
        "sprint-v2",
        "pace",
        "cruise-v2",
        "focus",
    ]
    args.judge = args.judge or "champion-v2"
    if args.full and args.plan:
        p.error("--plan applies only to one-race estimates")
    if len(set(args.policies)) != len(args.policies):
        p.error("Supply distinct policy names")
    policies = {}
    if args.wager_budgets:
        if args.phase != "bet" or args.full:
            p.error("Use --wager-budgets with --phase bet and a one-race judge")
        policies.update(wager_sweep(BOTS[args.judge], args.wager_budgets))
    policies.update({name: BOTS[name] for name in args.policies})
    run(args, policies, args.full or replace(BOTS[args.judge], plan=args.plan))


if __name__ == "__main__":
    main()
