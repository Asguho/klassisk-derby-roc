"""Win-probability estimates at arbitrary decision nodes and native match play."""

import ctypes as C
import math
from dataclasses import dataclass, replace
from functools import lru_cache

import numpy as np

from .config import SPRINTS, Schedule, Search
from .engine import BOTS as BASIC
from .engine import PHASES, Games, bind, mixed, parallel, ptr, reference, size, unsigned
from .forecast import RaceModels
from .models import (
    ACTOR,
    DEFAULT_BOT,
    ESTIMATORS,
    LAYOUT,
    MODELS,
    VALUE_FILES,
    checked,
    load,
    value_shape,
)
from .weights import initial

STRIDE = 11400714819323198485
SPRINT = load(MODELS / "sprint.npy", ACTOR)
MANAGER = load(MODELS / "manager.npy")


@lru_cache
def actor(name):
    if name == "sprint":
        return SPRINT
    if name in SPRINTS.values():
        return load(MODELS / f"{name}.npy", ACTOR)
    raise ValueError("Unknown actor")


@lru_cache
def network(generation):
    """The race-specific fits are optional for base training and generic play."""
    shape = value_shape(generation)
    name = VALUE_FILES[generation]
    try:
        return load(MODELS / name, shape)
    except FileNotFoundError as e:
        if generation < 3:
            raise
        raise FileNotFoundError(
            f"Missing {MODELS / name}. See research/NATIVE.md for the training command for this generation."
        ) from e


NET = network(1)
SECOND = network(2)


class _Players(C.Structure):
    """Borrowed pointers to the arrays owned by a Lineup."""

    _fields_ = [
        (name, ptr) for name in ("model", "params", "nets", "manager", "configs")
    ] + [("race", RaceModels), ("schedule", ptr)]


if (
    bind("config_size", size)() != Search().pack().nbytes
    or bind("network_rows", size)() != 9
    or bind("lineup_size", size)() != C.sizeof(_Players)
):
    raise RuntimeError("Stale search interface. Rebuild with scripts/native.")
arena = bind("arena", None, ptr, size, ptr, C.POINTER(_Players), ptr)
drive = bind("drive", None, ptr, size, ptr, C.POINTER(_Players), size, ptr)
seek_many = bind(
    "seek_many", None, ptr, size, ptr, C.POINTER(_Players), C.c_uint8, ptr, ptr, ptr
)
think = bind("think", C.c_uint16, ptr, ptr, ptr, ptr, ptr, ptr, C.POINTER(RaceModels))
evaluate = bind(
    "assess",
    None,
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
    C.c_uint64,
    C.c_uint32,
    C.c_uint8,
    ptr,
    size,
    ptr,
)
evaluate_many = bind(
    "assess_many",
    None,
    ptr,
    size,
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
    C.c_uint32,
    C.c_uint8,
    ptr,
    ptr,
    ptr,
    ptr,
)
stats_dtype = np.dtype([("sum", "f8"), ("square", "f8"), ("failed", "u4")], align=True)


BOTS = {
    "checklist": 0,
    "bi": 1,
    "prior": 2,
    "sprint": 3,
    **{key: Search(actor=value) for key, value in SPRINTS.items() if key != "sprint"},
    "gambit": Search(actor="sprint2", opening="sprint"),
    "rally": Search(actor="sprint3", trailing=True),
    "rally-v2": Search(actor="sprint3", trailing=True, opening="sprint"),
    "pace": Search(forecast=True),
    "tempo": Search(forecast=True, movement=1),
    "gallop": Search(actor="sprint2", opening="sprint", forecast=True, movement=1),
    "cruise": Search(forecast=True, movement=1, registration=True, neural=0.6),
    "relay": Search(forecast=True, registration=True),
    "neural": Search(neural=0.6),
    "stride": Search(neural=0.6, forecast=True),
    "tactician": Search(mentor=True, neural=0.65, forecast=True),
    "search": Search((32, 64, 32, 64, 16, 16, 32, 32, 32)),
    "deep": Search(
        (64, 96, 32, 128, 24, 24, 48, 64, 48),
        width=12,
        prior=0.4,
        neural=0.65,
        refine=96,
    ),
    "champion": Search(
        (72, 128, 48, 160, 32, 32, 64, 80, 48),
        width=20,
        prior=0.15,
        neural=0.4,
        refine=160,
        hedge=10,
        generation=2,
    ),
    "counter": Search(
        (96, 160, 40, 192, 32, 32, 64, 96, 64),
        width=24,
        checklist=True,
        prior=0,
        neural=0.35,
        refine=192,
        generation=2,
    ),
    "specialist": Search(
        (48, 128, 64, 160, 48, 32, 64, 80, 48),
        width=32,
        checklist=True,
        prior=0.15,
        neural=0.4,
        refine=256,
        replies=1,
        generation=2,
    ),
}
# The first three categories use the fixed order. Only a possible
# crossing of the finish line invokes the learned movement comparison.
BOTS["rally-v3"] = replace(
    BOTS["rally-v2"],
    forecast=True,
    order_schedule=((0, 0), (0, 0), (0, 0), (0, 1)),
)
BOTS["rally-v4"] = replace(BOTS["rally-v3"], opening="response")
BOTS["cruise-v2"] = replace(BOTS["cruise"], actor="sprint2", mentor=True, neural=0.65)
BOTS["express"] = replace(BOTS["cruise-v2"], planner=True, preselect=24)
BOTS["express-v2"] = replace(BOTS["express"], opening="sprint")
BOTS["pioneer"] = replace(BOTS["express"], opening="bi")
# Draw counts and model weights for quiet, early, late and finishing
# moves. The allocation study fits them on a separate block of deals.
BOTS["focus"] = replace(
    BOTS["cruise-v2"],
    sims=(0, 0, 0, 24, 0, 0, 0, 16, 16),
    movement=0,
    order_schedule=((0, 0), (0, 1), (2, 8), (64, 0)),
    generation=4,
    features="self",
    width=6,
    prior=0.32,
    refine=32,
    finalists=3,
)
BOTS["focus-v2"] = replace(
    BOTS["focus"],
    planner=True,
    preselect=24,
    opening="sprint",
    sims=(0, 0, 0, 48, 0, 0, 0, 24, 16),
    order_schedule=((0, 0), (0, 1), (24, 4), (96, 4)),
    split_until=3,
)
BOTS["focus-v3"] = replace(
    BOTS["focus-v2"],
    actor="sprint3",
    opening="response",
    trailing=True,
    generation=14,
    features="relative_self",
    order_schedule=((0, 0), (0, 1), (32, 4), (160, 4)),
    sims=(8, 0, 0, 128, 0, 0, 0, 40, 16),
    width=8,
    refine=48,
    prior=0.28,
)
BOTS["blitz"] = replace(
    BOTS["focus"],
    registration=False,
    sims=(12, 0, 0, 16, 0, 0, 0, 24, 16),
    order_schedule=((0, 0), (0, 1), (32, 2), (128, 8)),
)
BOTS["dash"] = replace(
    BOTS["blitz"],
    generation=5,
    features="field",
    checklist=True,
    registration=True,
    sims=(24, 0, 0, 96, 0, 0, 0, 64, 32),
    width=20,
    finalists=6,
    prior=0.3,
    refine=160,
    replies=1,
)
BOTS["dash-v2"] = replace(BOTS["dash"], trailing=True)
BOTS["flash"] = replace(BOTS["dash"], proxy=True, reply_width=12)
BOTS["grand"] = Search(
    (128, 256, 64, 384, 48, 64, 96, 160, 64),
    width=48,
    checklist=True,
    prior=0.1,
    neural=0.4,
    refine=448,
    replies=1,
    generation=2,
    finalists=8,
)
BOTS["elite"] = replace(BOTS["specialist"], balanced=True, finalists=10, refine=192)


BOTS["grand-v2"] = replace(BOTS["grand"], generation=3, features="field")
BOTS["sweep"] = replace(
    BOTS["grand"],
    generation=6,
    features="field",
    full_checklist=True,
    checklist=False,
    replies=0,
    forecast=True,
    hedge=10,
)
BOTS["sweep-v2"] = replace(
    BOTS["sweep"],
    sims=(224, 448, 96, 672, 64, 96, 160, 256, 96),
    width=72,
    finalists=16,
    refine=960,
    prior=0.055,
    split_until=3,
    opening="checklist",
)
BOTS["counter-v2"] = replace(BOTS["grand-v2"], replies=0)
BOTS["champion-v2"] = replace(
    BOTS["grand"], generation=4, features="self", checklist=False, replies=0, hedge=10
)
BOTS["ultra"] = replace(
    BOTS["grand-v2"],
    sims=(256, 512, 128, 768, 128, 96, 192, 320, 96),
    width=72,
    refine=1024,
    prior=0.06,
    finalists=16,
)
BOTS["summit"] = replace(
    BOTS["ultra"],
    generation=4,
    features="self",
    checklist=False,
    replies=0,
    forecast=True,
    hedge=10,
)
BOTS["apex"] = replace(
    BOTS["ultra"],
    sims=(512, 1024, 256, 1536, 256, 192, 384, 640, 192),
    width=96,
    refine=2048,
    finalists=24,
    forecast=True,
    prior=0.045,
    hedge=10,
)
# Most of the observed gain from a very wide market search came late.
BOTS["surge"] = Schedule(
    (
        (1, replace(BOTS["dash"], opening="bi", split_until=3)),
        (
            4,
            replace(
                BOTS["dash"],
                sims=(80, 192, 48, 256, 24, 0, 64, 144, 48),
                width=40,
                finalists=10,
                refine=384,
                prior=0.12,
            ),
        ),
        (9, replace(BOTS["ultra"], forecast=True)),
        (10, BOTS["apex"]),
    )
)
# Keep the race schedule and opening book, use the fast actor for market
# responses. This version can play without the original tree ensemble.
BOTS["wave"] = Schedule(
    tuple((r, replace(policy, replies=0)) for r, policy in BOTS["surge"].stages)
)


def table(weights):
    """Use one shared network or one per race boundary (2 through 10)."""
    weights = np.ascontiguousarray(weights, np.float32)
    if weights.shape not in ((3168,), (9, 3168)) or not np.isfinite(weights).all():
        raise ValueError("Expected finite weights of shape (3168,) or (9,3168)")
    return np.broadcast_to(weights, (9, 3168))


def choose(game, bot=DEFAULT_BOT, net=None):
    policy = BOTS[bot] if isinstance(bot, str) else bot
    if isinstance(policy, Schedule):
        policy = policy.at(int(game.state[2]))
    if isinstance(policy, int):
        if not 0 <= policy <= 3:
            raise ValueError("Unknown bot")
        if policy < 3:
            return game.choose(BASIC[policy])
    if game.state[0] >= 9:
        raise ValueError("Game ended")
    policy = Search() if policy == 3 else policy
    cfg = policy.pack()
    model = network(policy.generation) if net is None else table(net)
    if model.ndim == 2:
        model = model[min(8, int(game.state[2]) - 1)]
    return think(
        game._data.ctypes.data,
        actor(policy.actor).ctypes.data,
        model.ctypes.data,
        MANAGER.ctypes.data,
        cfg.ctypes.data,
        reference().ctypes.data if policy.replies else None,
        RaceModels.for_policies(policy),
    )


def continuation(checklist, bi, group_bets, features="standard", calibration=()):
    if bi and checklist:
        raise ValueError("Select either BI or checklist rollouts")
    cfg = Search(
        full_checklist=checklist,
        hedge=int(group_bets),
        replies=3 if bi else 0,
        features=features,
        calibration=calibration,
    ).pack()
    if bi:
        return cfg, reference().ctypes.data
    return cfg, None


def _settings(samples, depth, checklist, bi, grouped, generation, calibration):
    if generation is None:
        from .calibrate import defaults

        name, fit = defaults("bi" if bi else "checklist" if checklist else "sprint")
        generation = ESTIMATORS[name]
        if fit and not len(calibration):
            calibration = fit["parameters"]
    if (
        not isinstance(depth, (int, np.integer))
        or not isinstance(samples, (int, np.integer))
        or not 1 <= int(depth) <= 10
        or not 1 <= int(samples) <= 2**32 - 1
    ):
        raise ValueError("Expected positive samples and depth in 1..10")
    cfg, model = continuation(
        checklist,
        bi,
        grouped,
        LAYOUT.get(generation, "standard"),
        calibration,
    )
    return cfg, model, network(generation)


def _records(actions, mean, se, failed, samples):
    return [
        {
            "action": int(actions[i]),
            "win": float(mean[i]),
            "se": float(se[i]) if samples > 1 else None,
            "unresolved": int(failed[i]),
            "upper": float(mean[i] + failed[i] / samples),
        }
        for i in np.argsort(-mean, kind="stable")
    ]


def _moments(stats, samples):
    # A frontier has unknown utility in [0,1]. Rank on the conservative bound.
    mean = stats["sum"] / samples
    se = np.sqrt(
        np.maximum(0, stats["square"] / samples - mean**2) / max(1, samples - 1)
    )
    if samples == 1:
        se.fill(np.nan)
    return mean, se


def rank(
    game,
    samples=128,
    depth=1,
    seed=98231,
    workers=None,
    checklist=False,
    group_bets=True,
    bi=False,
    generation=None,
    calibration=(),
    plan=0,
):
    """Estimate every action. Use plan draws to select its pre-race follow-up."""
    actions = game.legal()
    if (
        not len(actions)
        or not isinstance(seed, (int, np.integer))
        or not 0 <= int(seed) < 2**64
    ):
        raise ValueError("Expected a live game and an unsigned 64-bit stream")
    cfg, model, net = _settings(
        samples, depth, checklist, bi, group_bets, generation, calibration
    )
    stats = np.empty(len(actions), stats_dtype)
    if plan:
        from .planning import evaluate as plan_lines

        lines = plan_lines(
            game,
            actions,
            SPRINT,
            net,
            cfg,
            model,
            seed,
            plan,
            samples,
            depth,
            workers,
            stats,
        )
        mean, se = _moments(stats, samples)
        records = _records(actions, mean, se, stats["failed"], samples)
        return [row | lines[row["action"]] for row in records]
    if net.ndim == 2:
        net = net[min(8, int(game.state[2]) + depth - 2)]

    def run(i, j):
        evaluate(
            game._data.ctypes.data,
            SPRINT.ctypes.data,
            net.ctypes.data,
            cfg.ctypes.data,
            model,
            seed,
            samples,
            depth,
            actions[i:].ctypes.data,
            j - i,
            stats[i:].ctypes.data,
        )

    if group_bets and game.phase == "bet" and depth == 1:
        run(0, len(actions))
    else:
        parallel(run, len(actions), workers)
    mean, se = _moments(stats, samples)
    return _records(actions, mean, se, stats["failed"], samples)


@dataclass(frozen=True)
class BatchAdvice:
    """Ragged legal-order scores. Single draws have no standard error (NaN)."""

    offsets: np.ndarray
    actions: np.ndarray
    win: np.ndarray
    se: np.ndarray
    unresolved: np.ndarray
    best: np.ndarray
    samples: int

    def ranking(self, row):
        if not isinstance(row, (int, np.integer)) or not 0 <= row < len(self.best):
            raise IndexError("Game index out of range")
        region = slice(*self.offsets[row : row + 2])
        return _records(
            self.actions[region],
            self.win[region],
            self.se[region],
            self.unresolved[region],
            self.samples,
        )


def rank_batch(
    games,
    seeds=None,
    *,
    samples=128,
    depth=1,
    workers=None,
    checklist=False,
    bi=False,
    generation=None,
    calibration=(),
):
    """Score all legal alternatives without changing the batch.

    Provide one independent simulation seed per row, or use the fixed
    default streams. The returned best vector can be passed to Games.step.
    A finished row has an empty menu and receives the pause code -1.
    """
    if not isinstance(games, Games):
        raise TypeError("Expected a Games batch")
    if seeds is None:
        seeds = mixed(np.arange(len(games), dtype=np.uint64) + 98231)
    else:
        seeds = unsigned(seeds)
        if len(seeds) != len(games):
            raise ValueError("Supply one simulation stream per row")
    cfg, model, net = _settings(
        samples, depth, checklist, bi, True, generation, calibration
    )
    nets = np.ascontiguousarray(table(net))
    offsets, actions = games.legal(workers)
    stats = np.empty(len(actions), stats_dtype)
    best = np.empty(len(games), np.int32)

    def run(i, j):
        evaluate_many(
            games._states[i:].ctypes.data,
            j - i,
            SPRINT.ctypes.data,
            nets.ctypes.data,
            cfg.ctypes.data,
            model,
            seeds[i:].ctypes.data,
            samples,
            depth,
            offsets[i:].ctypes.data,
            actions.ctypes.data,
            stats.ctypes.data,
            best[i:].ctypes.data,
        )

    parallel(run, len(games), workers)
    mean, se = _moments(stats, samples)
    return BatchAdvice(
        offsets, actions, mean, se, stats["failed"].copy(), best, samples
    )


class Lineup:
    """Reusable policies for a batch. A None seat pauses for external input."""

    def __init__(
        self, seats, *, net=None, role_nets=None, role_actors=None, role_books=None
    ):
        if role_books is not None and len(role_books) != 3:
            raise ValueError("Supply three opening book overrides")
        if role_actors is not None and len(role_actors) != 3:
            raise ValueError("Supply three actor overrides")
        if len(seats) != 3 or (
            role_nets is not None and (len(role_nets) != 3 or net is not None)
        ):
            raise ValueError("Expected three roles and one source of model overrides")
        configs = [Search().pack(), Search().pack()]
        params = [initial(), SPRINT]
        networks = [NET, NET]
        roles = []
        policies = []
        routes = {}
        books = []

        def append_policy(p, custom=None, override=None, book=None):
            slot = len(params) + 2
            if book is not None:
                books.append((len(configs), p, book))
            configs.append(p.pack())
            policies.append(p)
            params.append(actor(p.actor) if custom is None else checked(custom, ACTOR))
            networks.append(network(p.generation) if override is None else override)
            return slot

        for role, seat in enumerate(seats):
            p = BOTS[seat] if isinstance(seat, str) else seat
            override = net if role_nets is None else role_nets[role]
            custom = role_actors[role] if role_actors is not None else None
            book = role_books[role] if role_books is not None else None
            if custom is not None:
                if p == 3:
                    p = Search()
                if not isinstance(p, Search):
                    raise ValueError(
                        "An actor override requires Sprint or a learned policy"
                    )
            if isinstance(p, int) and 0 <= p <= 3 or p is None:
                if book is not None:
                    raise ValueError(
                        "An opening override requires a bot with an opening book"
                    )
                if role_nets is not None and override is not None:
                    raise ValueError("A network override requires a search policy")
                roles.append(p if p is not None else 255)
            elif isinstance(p, Search):
                roles.append(append_policy(p, custom, override, book))
            elif isinstance(p, Schedule):
                if override is not None:
                    raise ValueError(
                        "Override the schedule's individual stages instead"
                    )
                route = np.empty(10, np.uint8)
                for start, stage in p.stages:
                    route[start - 1 :] = append_policy(
                        stage, book=book if start == 1 else None
                    )
                roles.append(int(route[0]))
                routes[roles[-1]] = route
            else:
                raise ValueError("Unknown player")
        self._roles = np.array(roles, np.uint8)
        self._rotations = np.stack([np.roll(self._roles, i) for i in range(3)])
        self._params = np.ascontiguousarray(params, np.float32)
        self._configs = np.ascontiguousarray(configs, np.uint32)
        self._networks = np.ascontiguousarray([table(w) for w in networks], np.float32)
        self._ref = (
            reference() if 1 in roles or any(p.replies for p in policies) else None
        )
        self._race = RaceModels.for_policies(*policies)
        for index, policy, book in books:
            slot = self._race.append_book(policy.opening, book)
            self._configs[index] = policy.pack(_book_slot=slot)
        self._schedule = None
        if routes:
            ids = np.arange(len(params) + 2, dtype=np.uint8)
            self._schedule = np.repeat(ids[:, None], 10, axis=1)
            for slot, route in routes.items():
                self._schedule[slot] = route
        self._players = _Players(
            self._ref.ctypes.data if self._ref is not None else None,
            self._params.ctypes.data,
            self._networks.ctypes.data,
            MANAGER.ctypes.data,
            self._configs.ctypes.data,
            self._race,
            self._schedule.ctypes.data if self._schedule is not None else None,
        )

    def variants(self, seeds, choices, population, workers=None):
        """Use a different trio of management weights per game, in physical seat order.

        choices[i, p] indexes the population for seat p on deal i. The three
        original policies still control race decisions, search and opening books.
        """
        if self._schedule is not None or not np.array_equal(self._roles, [4, 5, 6]):
            raise ValueError("A population match needs three configurable players")
        seeds = np.ascontiguousarray(seeds, np.uint64).reshape(-1)
        n = len(seeds)
        weights = np.ascontiguousarray(population, np.float32)
        if (
            weights.ndim != 3
            or weights.shape[1:] != ACTOR
            or not 1 <= len(weights) <= 256
            or not np.isfinite(weights).all()
        ):
            raise ValueError(
                "Expected 1..256 finite management policies of shape (10,32)"
            )
        ids = np.broadcast_to(np.asarray(choices), (n, 3))
        if (
            not np.issubdtype(ids.dtype, np.integer)
            or (ids < 0).any()
            or (ids >= len(weights)).any()
        ):
            raise ValueError("Unknown population member")
        ids = np.ascontiguousarray(ids, np.uint8)
        out = np.empty((n, 11), np.int32)
        run_variants = bind(
            "arena_variants", None, ptr, size, ptr, ptr, C.POINTER(_Players), ptr
        )

        def run(i, j):
            run_variants(
                seeds[i:].ctypes.data,
                j - i,
                ids[i:].ctypes.data,
                weights.ctypes.data,
                self._players,
                out[i:].ctypes.data,
            )

        parallel(run, n, workers)
        return out

    def advance(self, games, turns=10001, workers=None, *, rotation=0):
        """Advance each row to a paused seat, terminal state or turn budget.

        rotation maps role zero to a physical seat. Supply one seat for all
        rows or one per game. The summary columns use physical seat order.
        With turns=None the only stops are external seats and settlement.
        """
        if turns is None:
            turns = 2**64 - 1
        if (
            not isinstance(games, Games)
            or not isinstance(turns, (int, np.integer))
            or not 0 <= int(turns) < 2**64
        ):
            raise ValueError("Expected a Games batch and an unsigned turn count")
        indices = self._rotation(games, rotation)
        policies = self._rotations[indices]
        out = np.empty((len(games), 7), np.int32)

        def run(i, j):
            drive(
                games._states[i:].ctypes.data,
                j - i,
                policies[i:].ctypes.data,
                self._players,
                turns,
                out[i:].ctypes.data,
            )

        parallel(run, len(games), workers)
        return out

    @staticmethod
    def _rotation(games, rotation):
        indices = np.broadcast_to(rotation, (len(games),))
        if (
            not np.issubdtype(indices.dtype, np.integer)
            or (indices < 0).any()
            or (indices > 2).any()
        ):
            raise ValueError("Invalid rotation")
        return indices

    def seek(self, games, phase, race, workers=None, *, rotation=0, role=0):
        """Stop at a role's first matching decision, or as the race ends.

        Supply one race and rotation per row or broadcast scalars. A false
        mask entry means that decision was skipped or another seat paused.
        """
        if (
            not isinstance(games, Games)
            or phase not in PHASES[:9]
            or not isinstance(role, (int, np.integer))
            or not 0 <= role <= 2
        ):
            raise ValueError("Expected live games, a decision phase and role 0..2")
        indices = self._rotation(games, rotation)
        races = np.broadcast_to(race, (len(games),))
        if (
            not np.issubdtype(races.dtype, np.integer)
            or (races < 1).any()
            or (races > 10).any()
        ):
            raise ValueError("Expected race numbers in 1..10")
        races = np.ascontiguousarray(races, np.uint8)
        seats = ((indices + int(role)) % 3).astype(np.uint8)
        policies = self._rotations[indices]
        found = np.empty(len(games), np.bool_)

        def run(i, j):
            seek_many(
                games._states[i:].ctypes.data,
                j - i,
                policies[i:].ctypes.data,
                self._players,
                PHASES.index(phase),
                races[i:].ctypes.data,
                seats[i:].ctypes.data,
                found[i:].ctypes.data,
            )

        parallel(run, len(games), workers)
        return found

    def match(self, ids, workers=None):
        if 255 in self._roles:
            raise ValueError("A full tournament needs three automatic players")
        ids = np.asarray(ids, dtype=np.uint64).reshape(-1)
        seeds = mixed(ids)
        n = len(ids)
        rotation = (ids % 3).astype(int)
        policy = self._rotations[rotation]
        out = np.empty((n, 11), np.int32)

        def run(i, j):
            arena(
                seeds[i:].ctypes.data,
                j - i,
                policy[i:].ctypes.data,
                self._players,
                out[i:].ctypes.data,
            )

        parallel(run, n, workers)
        for k in (0, 3, 8):
            out[:, k : k + 3] = out[
                np.arange(n)[:, None], k + (rotation[:, None] + np.arange(3)) % 3
            ]
        return out


def match(
    ids,
    seats,
    workers=None,
    net=None,
    *,
    role_nets=None,
    role_actors=None,
    role_books=None,
):
    """Rotate roles across physical seats. Return results in role order.

    Optional sequences of three actors, value networks and books follow the roles
    through rotations. Each None entry preserves the corresponding default.
    """
    return Lineup(
        seats,
        net=net,
        role_nets=role_nets,
        role_actors=role_actors,
        role_books=role_books,
    ).match(ids, workers)


audit_lineup = bind(
    "audit_lineup",
    None,
    ptr,
    C.c_uint16,
    C.c_uint64,
    size,
    ptr,
    C.POINTER(_Players),
    ptr,
)
paired = bind(
    "audit",
    None,
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
    C.c_uint64,
    C.c_uint32,
    C.c_uint8,
    C.c_uint16,
    ptr,
)


def audit_draws(
    game,
    actions,
    samples=4096,
    depth=10,
    seed=0x9CC2D339,
    workers=None,
    checklist=False,
    bi=False,
    lineup=None,
    *,
    generation=2,
    calibration=(),
):
    """Paired utilities, with negative entries for unresolved continuations."""
    from .planning import FrozenPlans

    actions = list(actions)
    if any(not isinstance(a, (int, np.integer)) for a in actions):
        raise ValueError("Expected integer action codes")
    actions = list(map(int, actions))
    if (
        not actions
        or not set(actions) <= set(game.legal())
        or len(set(actions)) != len(actions)
    ):
        raise ValueError("Expected distinct legal actions")
    if not 1 <= samples <= 2**32 - 1 or not 1 <= depth <= 10:
        raise ValueError("Expected at least one sample and depth in 1..10")
    if isinstance(lineup, FrozenPlans):
        positions = lineup.positions(game, actions)
        lineup = lineup.after
    else:
        positions = [(game, a) for a in actions]
    if lineup is not None:
        if (
            checklist
            or bi
            or depth != 10
            or not isinstance(lineup, Lineup)
            or 255 in lineup._roles
        ):
            raise ValueError(
                "A full-game audit needs one complete lineup and no other rollout settings"
            )
        policies = lineup._rotations[int(game.state[1])]
    cfg, model, net = _settings(
        samples, depth, checklist, bi, False, generation, calibration
    )
    if net.ndim == 2:
        net = net[min(8, int(game.state[2]) + depth - 2)]
    draws = np.empty((len(actions), samples), np.float32)

    def run(i, j):
        stream = (int(seed) + i * STRIDE) % (1 << 64)
        for k, (position, a) in enumerate(positions):
            if lineup is not None:
                audit_lineup(
                    position._data.ctypes.data,
                    a,
                    stream,
                    j - i,
                    policies.ctypes.data,
                    lineup._players,
                    draws[k, i:].ctypes.data,
                )
                continue
            paired(
                game._data.ctypes.data,
                SPRINT.ctypes.data,
                net.ctypes.data,
                cfg.ctypes.data,
                model,
                stream,
                j - i,
                depth,
                a,
                draws[k, i:].ctypes.data,
            )

    parallel(run, samples, workers)
    return draws


def confirm(
    game,
    actions,
    samples=4096,
    depth=10,
    seed=0x9CC2D339,
    workers=None,
    checklist=False,
    bi=False,
    lineup=None,
    *,
    control=None,
):
    """Use a fresh stream to audit a fixed shortlist, preserving the original order.

    Deltas compare each move against the *preselected* first action. They do
    not use the highest result of the audit as the reference.

    A custom Lineup plays every decision after the supplied root action
    until final settlement. Role zero always belongs to the root actor.
    A Control adds a second estimate using paired short forecasts. It
    leaves these raw samples and the preselected order unchanged.
    """
    if samples < 2:
        raise ValueError("Expected at least two confirmation samples")
    actions = list(actions)
    draws = audit_draws(
        game, actions, samples, depth, seed, workers, checklist, bi, lineup
    )
    result = paired_confirmation(actions, draws)
    if control is not None:
        if depth != 10:
            raise ValueError("Control variates require full-game confirmation")
        for row, adjusted in zip(
            result,
            control.estimate(game, actions, draws, seed, workers, lineup),
            strict=True,
        ):
            row["control_variate"] = adjusted
    return result


def paired_confirmation(actions, draws):
    """Simultaneous comparisons to the first, independently selected action."""
    samples = draws.shape[1]
    if samples < 2 or draws.shape[0] != len(actions) or not len(actions):
        raise ValueError("Expected at least two paired draws per candidate")
    actions = list(map(int, actions))
    missing = draws < 0
    low = np.maximum(0, draws).astype(float)
    high = low + missing
    # Each paired difference lies in [-1,1]. Apply a one-sided Hoeffding
    # bound at both endpoints of the unresolved range, with a union bound
    # over all comparisons to the fixed, independently selected first move.
    radius = math.sqrt(2 * math.log(40 * max(1, len(actions) - 1)) / samples)
    result = []
    for i, a in enumerate(actions):
        delta = low[i] - low[0]
        known = ~(missing[0] | missing[i])
        interval = (
            [0.0, 0.0]
            if not i
            else [
                max(-1.0, float((low[i] - high[0]).mean()) - radius),
                min(1.0, float((high[i] - low[0]).mean()) + radius),
            ]
        )
        result.append(
            {
                "action": a,
                "win": float(low[i].mean()),
                "upper": float(high[i].mean()),
                "unresolved": int(missing[i].sum()),
                "difference": float(delta.mean()),
                "simultaneous_ci95": interval,
                "better": int(((delta > 0) & known).sum()),
                "worse": int(((delta < 0) & known).sum()),
                "equal": int(((delta == 0) & known).sum()),
                "unresolved_pairs": int((~known).sum()),
                "paired_se": float(delta.std(ddof=1) / np.sqrt(samples))
                if known.all()
                else None,
            }
        )
    return result


def playoff(
    game,
    screening,
    budget,
    top=4,
    *,
    seed=0x70D3832A,
    workers=None,
    lineup=None,
    checklist=False,
    bi=False,
):
    """Successive halving over *all* choices with a fixed full-game budget.

    The initial ranking breaks exact ties. Every live candidate sees all
    of the same scenarios in a round. Finalists keep their earlier draws,
    so a separate confirmation is appropriate for uncertainty estimates.
    """
    if (
        not isinstance(budget, (int, np.integer))
        or not isinstance(top, (int, np.integer))
        or top < 1
    ):
        raise ValueError("Expected an integer budget and a positive finalist count")
    rows = {r["action"]: r for r in screening}
    if not rows or len(rows) != len(screening) or set(rows) != set(game.legal()):
        raise ValueError("The initial ranking must cover the whole legal menu once")
    remaining = list(rows)
    sizes = [len(rows)]
    while sizes[-1] > top:
        sizes.append(max(int(top), (sizes[-1] + 1) // 2))
    if sizes[-1] == 1 and len(sizes) > 1:
        sizes.pop()
    minimum = 2 * sum(sizes)
    if budget < minimum:
        raise ValueError(
            f"Use a budget of at least {minimum} full games for this position"
        )
    score = dict.fromkeys(remaining, 0.0)
    missing = dict.fromkeys(remaining, 0)
    spent = 0
    draws = 0
    history = []
    for i, n in enumerate(sizes):
        samples = max(2, (budget - spent) // (len(sizes) - i) // n)
        # With a tiny budget, reserve two samples per remaining candidate.
        samples = min(samples, (budget - spent - 2 * sum(sizes[i + 1 :])) // n)
        stream = (int(seed) + draws * STRIDE) % (1 << 64)
        audit = confirm(
            game,
            remaining,
            samples,
            seed=stream,
            workers=workers,
            lineup=lineup,
            checklist=checklist,
            bi=bi,
        )
        for r in audit:
            a = r["action"]
            score[a] += r["win"] * samples
            missing[a] += r["unresolved"]
        remaining.sort(key=lambda a: -score[a])
        spent += n * samples
        draws += samples
        history.append(
            {
                "actions": n,
                "new_samples_each": samples,
                "leader": remaining[0],
                "unresolved": sum(r["unresolved"] for r in audit),
            }
        )
        remaining = remaining[: sizes[i + 1] if i + 1 < len(sizes) else int(top)]
    return {
        "budget": int(budget),
        "spent": int(spent),
        "samples_per_finalist": int(draws),
        "rounds": history,
        "ranking": [
            {
                "action": a,
                "win": score[a] / draws,
                "upper": (score[a] + missing[a]) / draws,
                "unresolved": missing[a],
                "screening": rows[a],
            }
            for a in remaining
        ],
    }
