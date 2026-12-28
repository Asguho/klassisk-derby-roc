"""Repeatable throughput and strength measurements. One independent seed per game."""

import argparse
import hashlib
import json
import platform
import sys
import time
from dataclasses import asdict, replace
from pathlib import Path

import numpy as np

from .checkpoints import Series
from .config import Mixing, Schedule
from .engine import STATUS, Games, Workers, mixed, reference, state_size
from .forecast import (
    entry_model,
    market_model,
    opening_model,
    order_model,
    planner_model,
    reply_model,
)
from .forecast import model as payout_model
from .league import PairedResults
from .search import BOTS, MANAGER, SPRINT, Lineup, Search, actor, network
from .weights import initial


def share_interval_from_counts(counts):
    # The seven possible integer utilities encode shares in sixths.
    shares = np.arange(7) / 6
    n = counts.sum()
    mean = (shares * counts).sum() / n
    d = 1.96 * np.sqrt(((shares - mean) ** 2 * counts).sum() / n / (n - 1))
    return {
        "mean": float(mean),
        "ci95": [float(max(0, mean - d)), float(min(1, mean + d))],
    }


class Standings:
    """Keep integer totals so results are independent of batch boundaries."""

    def __init__(self):
        self.outcomes = np.zeros(len(STATUS), np.int64)
        self.wins = np.zeros((3, 7), np.int64)
        self.focal = np.zeros((3, 7), np.int64)
        self.wealth = [0, 0, 0]
        self.digest = hashlib.sha256()

    def add(self, ids, rows):
        self.digest.update(rows.astype("<i4", copy=False))
        ok = rows[:, 7] == 0
        # Unsettled games count as zero for every player.
        shares = np.where(ok[:, None], rows[:, :3], 0)
        if not np.all(shares.sum(1) == ok * 6):
            raise RuntimeError("Invalid winning shares")
        self.outcomes += np.bincount(rows[:, 7], minlength=len(STATUS))
        physical = ids % 3
        for seat in range(3):
            self.wins[seat] += np.bincount(shares[:, seat], minlength=7)
            self.focal[seat] += np.bincount(shares[physical == seat, 0], minlength=7)
            self.wealth[seat] += int(rows[ok, 3 + seat].sum(dtype=np.int64))

    def report(self):
        settled = int(self.outcomes[0])
        sole = self.wins[:, 6].tolist()
        return {
            "outcomes": {STATUS[i]: int(n) for i, n in enumerate(self.outcomes) if n},
            "wins": [share_interval_from_counts(row) for row in self.wins],
            "focal_by_seat": [share_interval_from_counts(row) for row in self.focal],
            "sole_wins": sole,
            "ties": settled - sum(sole),
            "mean_wealth": [v / (settled * 6) for v in self.wealth]
            if settled
            else None,
            "data_sha256": self.digest.hexdigest(),
        }


def describe(seats, configs, compare=None, candidate=None):
    models = {}
    settings = {}
    used = list(zip(seats, configs))
    if compare is not None:
        used.append((compare, BOTS[compare] if isinstance(compare, str) else compare))
    for name, cfg in tuple(used):
        if isinstance(cfg, Schedule):
            used.extend((f"{name} from race {r}", p) for r, p in cfg.stages)
    for name, cfg in used:
        if cfg == 2:
            models["prior"] = initial()
        if cfg == 3:
            models["sprint"] = SPRINT
        if isinstance(cfg, Search):
            models[cfg.actor] = actor(cfg.actor)
            settings.setdefault(str(name), asdict(cfg))
            if cfg.mentor:
                models["mentor"] = market_model()
            elif cfg.neural:
                models["manager"] = MANAGER
            if cfg.opening:
                models["opening"] = opening_model()
                if cfg.opening == "response":
                    models["response"] = opening_model("response")[0]
            if cfg.planner:
                models["planner"] = planner_model()
            if cfg.proxy:
                models["replies"] = reply_model()
            if cfg.race_models:
                models["payout"] = payout_model()
            if cfg.uses_movement:
                models["movement"] = order_model()
            if cfg.registration:
                models["registration"] = entry_model()
            if cfg.uses_search:
                models[f"value{cfg.generation}"] = network(cfg.generation)
    if candidate is not None:
        models["candidate"] = np.asarray(candidate)
    digests = {
        k: hashlib.sha256(v.astype("<f4").tobytes()).hexdigest()
        for k, v in models.items()
    }
    if any(c == 1 or getattr(c, "replies", 0) for _, c in used):
        digests["bi_bundle"] = Path(reference().filename).stem.split("-")[-1]
    return settings, digests


def tournament(
    seats,
    first,
    games,
    workers,
    out=None,
    *,
    compare=None,
    candidate=None,
    actor_candidate=None,
    book_candidate=None,
    versus=False,
    field=False,
    self_play=False,
    coupled=False,
    batch=None,
    progress=False,
    timings=False,
    checkpoint=None,
    shard=None,
    merge_only=False,
):
    if games < 6 or games % 3:
        raise ValueError("Use at least six games and complete seat rotations")
    if not 0 <= first <= 2**64 - games:
        raise ValueError("The deal IDs must fit in unsigned 64-bit integers")
    if len(seats) != 3:
        raise ValueError("Choose exactly three bots")
    configs = [BOTS[s] if isinstance(s, str) else s for s in seats]
    if candidate is not None:
        if not isinstance(configs[0], Search) or not configs[0].uses_search:
            raise ValueError("A candidate value net requires a search bot in role zero")
        if sum((versus, field, self_play)) > 1:
            raise ValueError("Select just one feature layout")
        if coupled and versus:
            raise ValueError("Opponent pooling needs a race-specific value model")
        if versus or field or self_play:
            configs[0] = replace(
                configs[0],
                features="versus" if versus else "field" if field else "self",
            )
        if coupled:
            symmetric = configs[0].features.endswith("self")
            configs[0] = replace(
                configs[0], features=Mixing(coupled).features(symmetric)
            )
    elif versus or field or self_play or coupled:
        raise ValueError("Custom features require --candidate")
    settings, digests = describe(seats, configs, compare, candidate)
    if actor_candidate is not None:
        digests["actor_candidate"] = hashlib.sha256(
            np.asarray(actor_candidate, dtype="<f4").tobytes()
        ).hexdigest()
    if book_candidate is not None:
        digests["book_candidate"] = hashlib.sha256(
            np.asarray(book_candidate, dtype="<u2").tobytes()
        ).hexdigest()
    if batch is None:
        batch = min(games, 250000)
    if not isinstance(batch, int) or batch < 1:
        raise ValueError("The batch size must be a positive integer")
    if (shard is not None or merge_only) and checkpoint is None:
        raise ValueError("Use a checkpoint directory for sharding or merging")
    part, parts = (1, 1) if shard is None else shard
    if not 1 <= part <= parts <= (games + batch - 1) // batch:
        raise ValueError("Use a 1-based shard number and at least one batch per shard")
    if shard is not None and (out is not None or merge_only):
        raise ValueError(
            "Use --out or --merge-only on the full tournament after the shards finish"
        )
    players = Lineup(
        configs,
        role_nets=[candidate, None, None],
        role_actors=[actor_candidate, None, None],
        role_books=[book_candidate, None, None],
    )

    def series(lineup, names, policies):
        hashes = describe(names, policies)[1] if checkpoint is not None else None
        return Series(lineup, checkpoint, hashes, read_only=merge_only)

    trial = series(players, seats, configs)
    baseline = None
    if compare is not None:
        names = [compare, *seats[1:]]
        baseline = series(
            Lineup(names), names, [BOTS[s] if isinstance(s, str) else s for s in names]
        )
    standings = Standings()
    paired = PairedResults()
    baseline_digest = hashlib.sha256()
    start = first + batch * (part - 1)
    completed = 0
    with Workers(workers, ranges=8) as pool:
        for start_id in range(start, first + games, batch * parts):
            n = min(first + games - start_id, batch)
            ids = np.arange(n, dtype=np.uint64) + np.uint64(start_id)
            rows = trial.match(ids, pool)
            standings.add(ids, rows)
            if baseline:
                before = baseline.match(ids, pool)
                baseline_digest.update(before.astype("<i4", copy=False))
                paired.add(before, rows)
            completed += n
            if progress:
                label = (
                    f"{completed}/{games}"
                    if shard is None
                    else f"Shard {part}/{parts}, {completed}"
                )
                print(f"{label} games", file=sys.stderr, flush=True)
    if shard is not None:
        # A partial round may have unequal seat counts. Never promote from it.
        return {
            "shard": part,
            "shards": parts,
            "games": completed,
            "reused": trial.reused,
        }
    result = {
        "seats": list(map(str, seats)),
        "first": first,
        "games": games,
        "batch": min(games, batch),
        "workers": workers,
        "seconds": trial.seconds,
        **standings.report(),
        "settings": settings,
        "sha256": digests,
    }
    if baseline:
        result["comparison"] = {
            "baseline": str(compare),
            "baseline_seconds": baseline.seconds,
            "baseline_sha256": baseline_digest.hexdigest(),
            **paired.report(1),
        }
    if timings:
        result["cpu_seconds"] = trial.cpu
        if baseline:
            result["comparison"]["baseline_cpu_seconds"] = baseline.cpu
    if checkpoint is not None:
        result["reused_games"] = trial.reused
        if baseline:
            result["comparison"]["reused_games"] = baseline.reused
    if out:
        Path(out).parent.mkdir(exist_ok=True, parents=True)
        Path(out).write_text(json.dumps(result, indent=2) + "\n")
    return result


def _driver(policy):
    if policy in ("checklist", "sprint"):
        weights = SPRINT if policy == "sprint" else None
        return lambda games, turns, workers: games.advance(turns, weights, workers)
    return Lineup([policy] * 3).advance


def step_speed(n, workers, policy, steps):
    """Compare two identical live batches with a Python barrier after each move."""
    if min(n, workers, steps) < 1:
        raise ValueError("Use positive game, worker and step counts")
    advance = _driver(policy)
    seeds = mixed(np.arange(n, dtype=np.uint64) + 10_000_000_000)
    batches = [Games(seeds, workers) for _ in range(2)]
    elapsed = [0.0, 0.0]
    live = n
    decisions = 0
    with Workers(workers) as pool:
        for i in range(steps):
            decisions += live
            summaries = [None, None]
            for j in (i % 2, 1 - i % 2):
                start = time.perf_counter()
                if j:
                    summaries[j] = advance(batches[j], 1, pool)
                else:
                    with Workers(workers) as fresh:
                        summaries[j] = advance(batches[j], 1, fresh)
                elapsed[j] += time.perf_counter() - start
            if not np.array_equal(*summaries):
                raise AssertionError(f"Different summaries at decision {i + 1}")
            live = int((summaries[0][:, 0] < 9).sum())
            if not live:
                break
        # Compare whole terminal outcomes as well as the intermediate summaries.
        end = [advance(batch, None, pool) for batch in batches]
        if not np.array_equal(*end):
            raise AssertionError("Different terminal results")
    return {
        "platform": platform.platform(),
        "policy": policy,
        "games": n,
        "workers": workers,
        "steps": i + 1,
        "decisions": decisions,
        "live": live,
        "fresh_seconds": elapsed[0],
        "reused_seconds": elapsed[1],
        "summaries_checked": n * (i + 2),
        "terminal_sha256": hashlib.sha256(end[0].tobytes()).hexdigest(),
    }


def speed(n, workers, policy):
    if n <= 0:
        raise ValueError("Use at least one game")
    seeds = mixed(np.arange(n, dtype=np.uint64) + 10_000_000_000)
    advance = _driver(policy)
    start = time.perf_counter()
    games = Games(seeds, workers)
    allocated = time.perf_counter()
    mid = advance(games, 50, workers)
    end = advance(games, None, workers)
    seconds = time.perf_counter() - start
    assert np.all(end[:, 0] >= 9)
    return {
        "platform": platform.platform(),
        "workers": workers,
        "bytes_per_game": state_size,
        "games": n,
        "policy": policy,
        "initialization": allocated - start,
        "state_bytes": n * state_size,
        "live_after_50": int((mid[:, 0] < 9).sum()),
        "seconds": seconds,
        "games_per_second": n / seconds,
        "outcomes": {
            STATUS[i]: int(v) for i, v in enumerate(np.bincount(end[:, 3])) if v
        },
    }


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument(
        "--seats", nargs=3, choices=BOTS, default=["search", "sprint", "sprint"]
    )
    p.add_argument("--first", type=int, default=8000000000)
    p.add_argument("--games", type=int, default=3000)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--out")
    p.add_argument(
        "--checkpoint",
        type=Path,
        help="save or reuse each completed batch of results in this directory",
    )
    mode = p.add_mutually_exclusive_group()
    mode.add_argument(
        "--shard",
        type=int,
        nargs=2,
        metavar=("INDEX", "COUNT"),
        help="fill one of COUNT interleaved sets of batches, numbered from 1",
    )
    mode.add_argument(
        "--merge-only",
        action="store_true",
        help="read a complete set of saved batches without simulating missing ones",
    )
    p.add_argument(
        "--batch",
        type=int,
        help="cap tournament memory at this many games per batch (default 250000)",
    )
    p.add_argument(
        "--progress",
        action="store_true",
        help="report completed tournament batches to stderr",
    )
    p.add_argument(
        "--timings",
        action="store_true",
        help="measure process CPU seconds separately for each side of a tournament",
    )
    p.add_argument(
        "--compare", choices=BOTS, help="change role zero to this bot on the same deals"
    )
    p.add_argument(
        "--candidate", help="override the focal search value network with a .npy file"
    )
    p.add_argument(
        "--actor",
        help="override the focal Sprint or search actor with evolved .npy weights",
    )
    p.add_argument(
        "--book", help="override only the focal bot's opening book with a .npy file"
    )
    p.add_argument(
        "--field",
        action="store_true",
        help="use the race-specific features of a backward-trained network",
    )
    p.add_argument(
        "--versus",
        action="store_true",
        help="use the focal seat feature of a versus-trained network",
    )
    p.add_argument(
        "--speed", choices=BOTS, help="run a batch with this policy in all three seats"
    )
    p.add_argument(
        "--steps",
        type=int,
        help="with --speed, compare fresh and reused workers for this many single-decision advances",
    )
    p.add_argument(
        "--self-play", action="store_true", help="use symmetric race-specific features"
    )
    Mixing.options(p)
    args = p.parse_args()
    if args.steps is not None and (not args.speed or args.steps <= 0):
        p.error("Use --steps with --speed and a positive step count")
    if args.speed:
        if args.checkpoint or args.shard or args.merge_only:
            p.error("Checkpointing requires a tournament")
        if args.actor or args.candidate or args.book:
            p.error("Use --seats to test custom weights")
        if args.batch is not None or args.progress or args.timings:
            p.error(
                "--speed measures one live batch, so --batch, --progress and --timings are tournament-only"
            )
        if args.steps:
            result = step_speed(args.games, args.workers, args.speed, args.steps)
        else:
            result = speed(args.games, args.workers, args.speed)
        if args.out:
            Path(args.out).parent.mkdir(exist_ok=True, parents=True)
            Path(args.out).write_text(json.dumps(result, indent=2) + "\n")
    else:
        result = tournament(
            args.seats,
            args.first,
            args.games,
            args.workers,
            args.out,
            batch=args.batch,
            progress=args.progress,
            timings=args.timings,
            checkpoint=args.checkpoint,
            shard=args.shard,
            merge_only=args.merge_only,
            compare=args.compare,
            candidate=np.load(args.candidate) if args.candidate else None,
            actor_candidate=np.load(args.actor) if args.actor else None,
            book_candidate=np.load(args.book, allow_pickle=False)
            if args.book
            else None,
            versus=args.versus,
            field=args.field,
            self_play=args.self_play,
            coupled=args.coupled,
        )
    print(json.dumps(result, indent=2))
