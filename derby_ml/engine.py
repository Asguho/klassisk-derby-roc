"""Opaque, copyable game states and zero-copy parallel tournaments."""

import ctypes as C
import os
from concurrent.futures import ThreadPoolExecutor, wait
from contextlib import AbstractContextManager
from functools import lru_cache
from threading import local

import numpy as np

from .convert import ROOT, convert
from .models import DEFAULT_BOT
from .weights import initial

PHASES = [
    "manage",
    "entry",
    "jockey",
    "bet",
    "insurance",
    "order",
    "fall",
    "card",
    "sale",
    "done",
    "frontier",
    "before_prizes",
    "draw",
]
STATUS = ["ok", "entry_credit", "missing_price", "no_survivors", "limit"]

BOTS = ["checklist", "bi", "prior"]
DEFAULT = initial()[None]
try:
    LIB = C.CDLL(str(ROOT / ".build/libderby.so"))
except OSError as exc:
    raise RuntimeError("Run scripts/native to build the Zig engine") from exc
ptr = C.c_void_p
size = C.c_size_t


def bind(name, result, *args):
    f = getattr(LIB, name)
    f.restype, f.argtypes = result, args
    return f


state_size = bind("game_size", size)()
reset = bind("reset", None, ptr, C.c_uint64)
options = bind("options", size, ptr, ptr)
step = bind("step", C.c_bool, ptr, C.c_uint16)
inspect = bind("inspect_game", None, ptr, ptr)
inspect_cards = bind("inspect_cards", None, ptr, ptr)
decision = bind("decision", C.c_uint16, ptr, C.c_uint8, ptr, ptr)
batch = bind("batch", None, ptr, size, ptr, ptr, ptr, ptr)


@lru_cache
def reference():
    try:
        path = convert()
    except FileNotFoundError as ex:
        raise FileNotFoundError(
            "The optional pass-4 BI bundle is missing. See research/BACKWARD_INDUCTION.md or select a built-in opponent."
        ) from ex
    return np.memmap(path, mode="r", dtype=np.uint64)


def mixed(ids):
    """SplitMix64 finalizer used by Roc bi-play."""
    x = np.asarray(ids, dtype=np.uint64)
    with np.errstate(over="ignore"):
        x = (x ^ (x >> 30)) * np.uint64(13787848793156543929)
        x = (x ^ (x >> 27)) * np.uint64(10723151780598845931)
    return x ^ (x >> 31)


class Game:
    def __init__(self, seed):
        self._data = np.empty(state_size, dtype=np.uint8)
        if not isinstance(seed, (int, np.integer)) or not 0 <= int(seed) < 2**64:
            raise ValueError("Invalid game seed")
        reset(self._data.ctypes.data, int(seed))

    def forks(self, seeds, workers=None):
        """Independent copies with new future streams and the same public history."""
        return Games._fork(self._data, None, seeds, workers)

    def copy(self):
        new = object.__new__(Game)
        new._data = self._data.copy()
        return new

    @property
    def state(self):
        out = np.zeros(216, np.int32)
        inspect(self._data.ctypes.data, out.ctypes.data)
        return out

    @property
    def cards(self):
        """Public deck distributions and outstanding effects in dense form."""
        out = np.zeros(155, np.int32)
        inspect_cards(self._data.ctypes.data, out.ctypes.data)
        return out

    @property
    def phase(self):
        return PHASES[self.state[0]]

    def public(self):
        """Named public observation, including the two deck distributions."""
        from .display import COLORS, HORSES, public

        s = self.state.tolist()
        result = public(s)
        buf = self.cards.tolist()
        for i, name in ((0, "galop"), (66, "chance")):
            result[name] = {
                "unknown": buf[i + 1 : i + 1 + buf[i]],
                "returns": buf[i + 34 : i + 34 + buf[i + 33]],
            }
        result.update(
            race=s[2],
            phase=PHASES[s[0]],
            actor=s[1] if s[0] < 9 else None,
            management_categories_used=[
                name
                for k, name in enumerate(("borrow", "repay", "buy", "sell"))
                if buf[135] & (1 << k)
            ],
            illness_card_held=bool(buf[132]),
            live_horses=[h for i, h in enumerate(HORSES) if buf[133] & (1 << i)],
            stretch=bool(buf[134]),
            trade_accepted=bool(buf[136]),
            tips={COLORS[i]: p for i, p in enumerate(buf[138:143]) if p != 3},
            pending_sale=HORSES[buf[137]] if buf[137] < 20 else None,
            invoices=[
                {"payer": buf[i], "payee": buf[i + 1], "amount": buf[i + 2]}
                for i in range(144, 144 + 3 * buf[143], 3)
            ],
            settling=bool(buf[153]),
            race_steps=buf[154],
        )
        return result

    def legal(self):
        out = np.empty(2048, np.uint16)
        n = options(self._data.ctypes.data, out.ctypes.data)
        return out[:n]

    def choose(self, bot=DEFAULT_BOT):
        if bot not in BOTS:
            from .search import choose

            return choose(self, bot)
        if self.state[0] >= 9:
            raise ValueError("Game ended")
        model = reference().ctypes.data if bot == "bi" else None
        return decision(
            self._data.ctypes.data, BOTS.index(bot), model, DEFAULT.ctypes.data
        )

    def apply(self, action):
        if (
            not isinstance(action, (int, np.integer))
            or not 0 <= int(action) <= 65535
            or not step(self._data.ctypes.data, int(action))
        ):
            raise ValueError(f"Illegal action {action} in {self.phase}")
        return self


class Workers(AbstractContextManager):
    """Reuse the same native worker threads across many batch operations.

    Pass the open pool as workers=pool. One contiguous range per worker
    minimizes scheduling overhead for short, uniform steps. Use more
    ranges per worker when individual searches have very different costs.
    """

    def __init__(self, count=None, *, ranges=1):
        if count is None:
            count = min(os.cpu_count() or 1, 12)
        if any(not isinstance(n, (int, np.integer)) or n < 1 for n in (count, ranges)):
            raise ValueError("Worker count and ranges must be positive integers")
        self._width = int(count)
        self._ranges = int(ranges)
        self._local = local()
        self._pool = ThreadPoolExecutor(
            self._width, initializer=setattr, initargs=(self._local, "active", True)
        )
        self._closed = False

    def __exit__(self, *exc):
        self._closed = True
        self._pool.shutdown(wait=True)

    def _run(self, fn, n):
        if self._closed:
            raise RuntimeError("The worker pool is closed")
        # A worker cannot wait for itself to become available.
        if self._width == 1 or n <= 1 or getattr(self._local, "active", False):
            fn(0, n)
            return
        parts = self._width * self._ranges
        step = (n + parts - 1) // parts
        futures = []
        try:
            for i in range(0, n, step):
                futures.append(self._pool.submit(fn, i, min(n, i + step)))
            for future in futures:
                future.result()
        except BaseException:
            # Never return a shared array while other ranges can still write it.
            wait(futures)
            raise


def parallel(fn, n, workers):
    if isinstance(workers, Workers):
        return workers._run(fn, n)
    if workers is not None and workers < 1:
        raise ValueError("Expected positive worker count")
    workers = min(workers or min(os.cpu_count() or 1, 12), n)
    if workers <= 1:
        fn(0, n)
        return
    with Workers(workers, ranges=8) as pool:
        pool._run(fn, n)


def play(seeds, bots=("checklist",) * 3, workers=None, params=DEFAULT):
    """Return utility and wealth in sixths, pot, status, and share counts."""
    seeds = np.ascontiguousarray(seeds, np.uint64).reshape(-1)
    n = len(seeds)
    if isinstance(bots[0], str):
        bots = [BOTS.index(b) for b in bots]
    policies = np.asarray(bots)
    params = np.ascontiguousarray(params, np.float32)
    if (
        not np.isfinite(params).all()
        or params.ndim != 3
        or params.shape[1:] != (10, 32)
        or len(params) > 254
    ):
        raise ValueError("Expected up to 254 policies of shape (10,32)")
    if not np.isin(policies, np.arange(2 + len(params))).all():
        raise ValueError("Unknown policy")
    policies = np.ascontiguousarray(np.broadcast_to(policies, (n, 3)), np.uint8)
    model = reference().ctypes.data if 1 in policies else None
    out = np.empty((n, 11), np.int32)

    def run(i, j):
        batch(
            seeds[i:].ctypes.data,
            j - i,
            policies[i:].ctypes.data,
            model,
            params.ctypes.data,
            out[i:].ctypes.data,
        )

    parallel(run, n, workers)
    return out


start_many = bind("start_many", None, ptr, ptr, size)
reset_rows = bind("reset_rows", None, ptr, ptr, ptr, size)
fork_many = bind("fork_many", None, ptr, ptr, ptr, ptr, size)
tick = bind("tick", None, ptr, size, ptr, size, ptr)


observe_many = bind("observe_many", None, ptr, size, ptr)
observe_full = bind("observe_full", None, ptr, size, ptr)
menu_lengths = bind("menu_lengths", None, ptr, size, ptr)
menu_write = bind("menu_write", C.c_bool, ptr, size, ptr, ptr)
preflight = bind("preflight", None, ptr, size, ptr, ptr)
apply_many = bind("apply_many", None, ptr, size, ptr)


def unsigned(values, name="seeds"):
    values = (
        np.asarray(values)
        if isinstance(values, np.ndarray)
        else np.asarray(values, dtype=object)
    )
    if values.dtype == object:
        if not all(
            isinstance(v, (int, np.integer))
            and not isinstance(v, (bool, np.bool_))
            and 0 <= int(v) < 2**64
            for v in values.flat
        ):
            raise ValueError(f"Expected unsigned integer {name}")
    elif values.dtype.kind not in "ui" or (
        values.dtype.kind == "i" and (values < 0).any()
    ):
        raise ValueError(f"Expected unsigned integer {name}")
    return np.ascontiguousarray(values, np.uint64).reshape(-1)


class Games:
    """Many live games. A row stays at its current decision between advances."""

    def __init__(self, seeds, workers=None):
        seeds = unsigned(seeds)
        self._states = np.empty((len(seeds), state_size), np.uint8)
        self.reset(seeds, workers=workers)

    def _rows(self, rows):
        indices = unsigned(rows, "row indices")
        if (indices >= len(self)).any():
            raise IndexError("Game index out of range")
        return indices

    def reset(self, seeds, rows=None, workers=None):
        """Deal new games in place. Supply one seed per distinct selected row."""
        seeds = unsigned(seeds)
        if rows is not None:
            rows = self._rows(rows)
            if (rows[1:] <= rows[:-1]).any() and len(np.unique(rows)) != len(rows):
                raise ValueError("Reset indices must be distinct")
        if len(seeds) != (len(self) if rows is None else len(rows)):
            raise ValueError("Supply one seed per row")

        def initialize(i, j):
            if rows is None:
                start_many(self._states[i:].ctypes.data, seeds[i:].ctypes.data, j - i)
            else:
                reset_rows(
                    self._states.ctypes.data,
                    rows[i:].ctypes.data,
                    seeds[i:].ctypes.data,
                    j - i,
                )

        # Starting a worker pool costs more than initializing small batches.
        if len(seeds) < 32768 and workers is None:
            workers = 1
        parallel(initialize, len(seeds), workers)

    def fork(self, rows, seeds, workers=None):
        """Copy selected positions with replacement and install a new stream per copy."""
        return self._fork(self._states, self._rows(rows), seeds, workers)

    @classmethod
    def _fork(cls, source, rows, seeds, workers):
        seeds = unsigned(seeds)
        if rows is not None and len(rows) != len(seeds):
            raise ValueError("Supply one stream per copy")
        result = object.__new__(cls)
        result._states = np.empty((len(seeds), state_size), np.uint8)

        def copy(i, j):
            fork_many(
                result._states[i:].ctypes.data,
                source.ctypes.data,
                None if rows is None else rows[i:].ctypes.data,
                seeds[i:].ctypes.data,
                j - i,
            )

        if len(seeds) < 32768 and workers is None:
            workers = 1
        parallel(copy, len(seeds), workers)
        return result

    def __len__(self):
        return len(self._states)

    def __getitem__(self, i):
        if isinstance(i, slice):
            if i.step not in (1, None):
                raise IndexError("Expected a contiguous slice")
            window = object.__new__(Games)
            window._states = self._states[i]
            return window
        if not isinstance(i, (int, np.integer)):
            raise IndexError("One game index required")
        game = object.__new__(Game)
        game._data = self._states[i]
        if game._data.shape != (state_size,):
            raise IndexError("One game index required")
        return game

    def observe(self, workers=None, *, with_cards=False):
        """One dense Game.state per row, optionally followed by Game.cards."""
        observe = observe_full if with_cards else observe_many
        out = np.zeros((len(self), 371 if with_cards else 216), np.int32)

        def run(i, j):
            observe(self._states[i:].ctypes.data, j - i, out[i:].ctypes.data)

        parallel(run, len(self), workers)
        return out

    def legal(self, workers=None):
        """Return offsets and packed legal actions. Finished rows have zero length."""
        offsets = np.zeros(len(self) + 1, dtype=np.uintp)

        def counts(i, j):
            menu_lengths(
                self._states[i:].ctypes.data, j - i, offsets[i + 1 :].ctypes.data
            )

        parallel(counts, len(self), workers)
        np.cumsum(offsets, out=offsets)
        actions = np.empty(int(offsets[-1]), np.uint16)

        def write(i, j):
            if not menu_write(
                self._states[i:].ctypes.data,
                j - i,
                offsets[i:].ctypes.data,
                actions.ctypes.data,
            ):
                raise RuntimeError("The slab changed during menu generation")

        parallel(write, len(self), workers)
        return offsets, actions

    def step(self, actions, workers=None):
        """Apply one action per game. Use -1 to pause, including for finished rows.

        All rows are checked before any are changed. As with individual Game
        objects, callers must not mutate overlapping views concurrently.
        """
        moves = np.asarray(actions)
        if (
            moves.shape != (len(self),)
            or not np.issubdtype(moves.dtype, np.integer)
            or (moves < -1).any()
            or (moves >= 65535).any()
        ):
            raise ValueError("Expected one integer action or -1 per game")
        moves = np.array(moves, np.uint16, copy=True, order="C")
        ok = np.empty(len(self), np.uint8)

        def validate(i, j):
            preflight(
                self._states[i:].ctypes.data,
                j - i,
                moves[i:].ctypes.data,
                ok[i:].ctypes.data,
            )

        parallel(validate, len(self), workers)
        if not ok.all():
            i = int(ok.argmin())
            raise ValueError(f"Illegal action {int(moves[i])} at row {i}")

        def commit(i, j):
            apply_many(self._states[i:].ctypes.data, j - i, moves[i:].ctypes.data)

        parallel(commit, len(self), workers)
        return self

    def advance(self, turns=1, policy=None, workers=None):
        """Play up to turns decisions in each row, or to the end with turns=None.

        Omitting policy selects the checklist.
        """
        if turns is None:
            turns = 2**64 - 1
        if not isinstance(turns, (int, np.integer)) or not 0 <= int(turns) < 2**64:
            raise ValueError("Invalid turn count")
        params = None
        if policy is not None:
            policy = np.ascontiguousarray(policy, np.float32)
            if policy.shape != (10, 32) or not np.isfinite(policy).all():
                raise ValueError("Expected policy of shape (10,32)")
            params = policy.ctypes.data
        out = np.empty((len(self), 7), np.int32)

        def run(i, j):
            tick(
                self._states[i:].ctypes.data,
                j - i,
                params,
                turns,
                out[i:].ctypes.data,
            )

        parallel(run, len(self), workers)
        return out
