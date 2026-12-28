"""Search budgets serialized to native/search.zig Config."""

from dataclasses import dataclass
from enum import IntEnum

import numpy as np

SPRINTS = {"sprint": "sprint", "sprint-v2": "sprint2", "sprint-v3": "sprint3"}
BOOK_RIVALS = ("sprint", "checklist", "bi")
OPENINGS = ("", *BOOK_RIVALS, "response")
FEATURES = (
    "standard",
    "versus",
    "field",
    "self",
    "coupled",
    "coupled_self",
    "relative",
    "relative_self",
    "projected",
    "projected_self",
)


class Mixing(IntEnum):
    """How the market value network combines hidden units across seats."""

    LOCAL = 0
    MEAN = 1
    RELATIVE = 2

    @classmethod
    def from_features(cls, name):
        if name in ("projected", "projected_self"):
            return cls.RELATIVE
        return cls(max(0, FEATURES.index(name) // 2 - 1))

    def features(self, symmetric):
        return FEATURES[2 + 2 * self + int(symmetric)]

    @classmethod
    def options(cls, parser, *, base=False):
        flags = parser.add_mutually_exclusive_group()
        prefix = "base-" if base else ""
        dest = "base_coupled" if base else "coupled"
        for flag, kind, help_text in [
            ("coupled", cls.MEAN, "pool the two rivals' hidden activations"),
            (
                "relative",
                cls.RELATIVE,
                "compare each activation with the strongest rival",
            ),
        ]:
            flags.add_argument(
                f"--{prefix}{flag}",
                dest=dest,
                action="store_const",
                default=cls.LOCAL,
                const=kind,
                help=("for the predecessor, " if base else "") + help_text,
            )


@dataclass(frozen=True)
class Search:
    sims: tuple = (0,) * 9
    width: int = 6
    first: int = 1
    checklist: bool = False
    prior: float = 1.0
    neural: float = 0.0
    refine: int = 0
    hedge: int = 0
    replies: int = 0
    generation: int = 1
    plan: int = 0
    screen: int = 0
    features: str = "standard"
    balanced: bool = False
    finalists: int = 4
    joint: int = 0
    forecast: bool = False
    registration: bool = False
    mentor: bool = False
    halving: bool = False
    full_checklist: bool = False
    movement: int = 0
    order_schedule: tuple = ()
    calibration: tuple = ()
    actor: str = "sprint"
    planner: bool = False
    preselect: int = 0
    plan_from: int = 1
    opening: str = ""
    split_until: int = 0
    proxy: bool = False
    reply_width: int = 0
    complete_plan: bool = False
    endgame_nodes: int = 0
    trailing: bool = False

    @property
    def race_models(self):
        return 2 if self.registration else int(self.forecast)

    @property
    def uses_search(self):
        return any(self.sims) or any(row[0] for row in self.order_schedule)

    @property
    def uses_movement(self):
        return bool(self.movement) or any(row[1] for row in self.order_schedule)

    def pack(self, *, _book_slot=None):
        if self.order_schedule and (
            len(self.order_schedule) != 4
            or any(
                not isinstance(row, (list, tuple)) or len(row) != 2
                for row in self.order_schedule
            )
            or self.movement
            or len(self.sims) != 9
            or self.sims[5]
        ):
            raise ValueError(
                "Supply four (draws, prior) budgets instead of fixed order settings"
            )
        schedule = [v for pair in self.order_schedule for v in pair] or [0] * 8
        counts = (
            *self.sims,
            self.width,
            self.first,
            self.refine,
            self.hedge,
            self.replies,
            self.generation,
            self.plan,
            self.screen,
            self.finalists,
            self.joint,
            self.movement,
            self.preselect,
            self.plan_from,
            self.split_until,
            self.reply_width,
            self.endgame_nodes,
            *schedule,
        )
        if any(
            not isinstance(x, (int, np.integer)) or not 0 <= x < 2**32 for x in counts
        ):
            raise ValueError("Expected unsigned 32-bit search budgets")
        if not (0 <= self.hedge <= 10 and 0 <= self.prior <= 1e6):
            raise ValueError("Invalid wager threshold or prior weight")
        if len(self.sims) != 9 or min(self.sims) < 0 or not 1 <= self.width <= 2048:
            raise ValueError("Invalid search budgets")
        if not (
            1 <= self.first <= 10
            and self.replies in (0, 1, 2, 3)
            and 1 <= self.generation <= 255
            and 0 <= self.neural <= 1
            and 1 <= self.plan_from <= 10
            and self.opening in OPENINGS
            and self.split_until <= 10
            and (not self.split_until or self.sims[3])
            and (
                not self.reply_width
                or (self.reply_width <= 64 and self.proxy and self.replies in (1, 2))
            )
            and (not self.complete_plan or self.plan or self.joint)
            and self.preselect <= 2048
            and (not self.preselect or self.neural > 0)
            and (not self.planner or not self.neural or self.preselect)
            and self.actor in SPRINTS.values()
            and self.features in FEATURES
            and 1 <= self.finalists <= 2048
            and 0 <= self.joint <= 10
            and all(
                isinstance(v, (bool, np.bool_))
                for v in (
                    self.trailing,
                    self.balanced,
                    self.checklist,
                    self.forecast,
                    self.registration,
                    self.mentor,
                    self.planner,
                    self.proxy,
                    self.complete_plan,
                    self.halving,
                    self.full_checklist,
                )
            )
            and (not self.full_checklist or (self.replies == 0 and not self.proxy))
            and (not self.mentor or self.neural > 0)
            and (
                not self.halving
                or (
                    2 <= self.finalists <= 64
                    and 4 <= self.refine <= (2**32 - 1) // self.finalists
                )
            )
        ):
            raise ValueError("Invalid search options")
        cfg = np.array(
            [
                *self.sims,
                self.width,
                self.first,
                2 if self.full_checklist else self.checklist,
                0,
                0,
                self.refine,
                self.hedge,
                self.replies,
                self.plan,
                self.screen,
                FEATURES.index(self.features),
                self.balanced,
                self.finalists,
                self.joint,
                self.race_models,
                self.mentor,
                self.halving,
                self.movement,
                bool(self.order_schedule),
                *schedule,
                self.planner,
                self.preselect,
                self.plan_from,
                OPENINGS.index(self.opening) if _book_slot is None else _book_slot,
                self.split_until,
                self.proxy,
                self.reply_width,
                self.complete_plan,
                self.endgame_nodes,
                self.trailing,
                *([0] * 18),
            ],
            np.uint32,
        )
        cfg.view(np.float32)[12:14] = self.prior, self.neural
        if len(self.calibration):
            correction = np.asarray(self.calibration, np.float32)
            if (
                correction.shape != (9, 2)
                or not np.isfinite(correction).all()
                or not (correction[:, 0] > 0).all()
                or np.max(np.abs(correction)) > 10
            ):
                raise ValueError(
                    "Expected nine finite (scale, offset) pairs with positive scale and magnitudes at most ten"
                )
            cfg.view(np.float32)[-18:] = correction.ravel()
        return cfg


@dataclass(frozen=True)
class Schedule:
    """Choose one complete policy per race. A stage lasts until the next start."""

    stages: tuple[tuple[int, Search], ...]

    def __post_init__(self):
        object.__setattr__(self, "stages", tuple((r, p) for r, p in self.stages))
        previous = 0
        for start, policy in self.stages:
            if (
                not isinstance(start, int)
                or not previous < start <= 10
                or not isinstance(policy, Search)
            ):
                raise ValueError("Use learned policies in increasing race order")
            previous = start
        if not self.stages or self.stages[0][0] != 1:
            raise ValueError("A schedule must start at race one")

    def at(self, race):
        if not 1 <= race <= 10:
            raise ValueError("Expected race 1..10")
        return next(policy for start, policy in reversed(self.stages) if start <= race)

    @property
    def uses_search(self):
        return any(policy.uses_search for _, policy in self.stages)

    @property
    def replies(self):
        return any(policy.replies for _, policy in self.stages)
