"""Import management positions and Roc training transcripts without a Roc runtime."""

from pathlib import Path

import numpy as np

from .display import DEBTS
from .engine import C, Game, bind, ptr, size

_management = bind("management", None, ptr, ptr, C.c_uint64)


_resume = bind("resume_training", size, ptr, C.c_uint64, C.c_int32, ptr, size)
_ids = bind("answer_ids", size, ptr, C.c_uint16, ptr)


def resume(seed, answers, pot=0):
    """Stop at the next nontrivial Roc decision after a list of menu indices."""
    game = Game(seed)
    answers = list(answers)
    if not 0 <= pot <= 10000000 or any(
        not isinstance(i, (int, np.integer)) or not 0 <= i < 2048 for i in answers
    ):
        raise ValueError("Invalid opening pot or answer index")
    indices = np.array(answers, np.uint16)
    n = _resume(game._data.ctypes.data, seed, pot, indices.ctypes.data, len(indices))
    if n != len(indices):
        raise ValueError(
            f"Illegal answer {answers[n]} at decision {n + 1} ({game.phase}, race {game.state[2]})"
        )
    return game


def answer_ids(game, action):
    """Roc training answers for one native decision at this position."""
    out = np.empty(2, np.uint16)
    if not isinstance(action, (int, np.integer)) or not 0 <= int(action) < 65536:
        raise ValueError("Invalid native action")
    n = _ids(game._data.ctypes.data, int(action), out.ctypes.data)
    if n > 2:
        raise ValueError("Action has no legal answer sequence")
    return out[:n].tolist()


def _rows(path):
    lines = [
        line.partition("#")[0].split() for line in Path(path).read_text().splitlines()
    ]
    lines = [row for row in lines if row]
    if not lines:
        raise ValueError("Empty position")
    return lines


def read(path, seed=0):
    lines = _rows(path)
    if lines[0][0] not in ("game", "training"):
        return _management_file(path, seed), seed, False
    seed, pot, answers = _parse_transcript(lines)
    return resume(seed, answers, pot), seed, True


def transcript(path):
    return _parse_transcript(_rows(path))


def _parse_transcript(lines):
    if lines[0][0] == "training":
        if len(lines[0]) != 3 or not all(i.isdecimal() for i in lines[0][1:]):
            raise ValueError("Invalid training header")
        lines = lines[1:]
    if (
        len(lines) < 2
        or len(lines[0]) != 4
        or lines[0][0] != "game"
        or lines[0][-1] != "strict"
        or len(lines[1]) != 4
        or lines[1][0] != "policies"
    ):
        raise ValueError("Expected a strict game and a policies row")
    seed, pot = map(int, lines[0][1:3])
    answers = []
    for row in lines[2:]:
        if not answers and row in (
            ["invoice-order", "absolute"],
            ["cancel-income", "scheduled"],
        ):
            continue
        if row[0] != "answer" or len(row) != 2:
            raise ValueError(f"Unsupported transcript row {row}")
        answers.append(int(row[1]))
    return seed, pot, answers


def load(path, seed=0):
    return read(path, seed)[0]


def _management_file(path, seed):
    rows = {}
    seats = []
    horses = {}
    for raw in Path(path).read_text().splitlines():
        for part in raw.partition("#")[0].split(";"):
            words = part.split()
            if not words:
                continue
            key, *args = words
            if key == "seat":
                seats.append(tuple(map(int, args)))
            elif key == "horse":
                h = int(args[0])
                if h in horses or not 0 <= h < 20:
                    raise ValueError("Repeated or invalid horse")
                horses[h] = args[1:]
            elif key in ("bi-advice", "models", "lookahead"):
                continue
            elif (
                key
                in (
                    "race",
                    "starter",
                    "order",
                    "exited",
                    "toto",
                    "companies",
                    "jockeys",
                    "bonds",
                    "illness-card",
                    "management",
                    "used",
                )
                and key not in rows
            ):
                rows[key] = args
            else:
                raise ValueError(f"Unexpected or repeated row {key}")
    if rows.get("used") or rows.get(
        "management", ["1", "grouped", "scheduled", "exclude-jockeys"]
    ) != ["1", "grouped", "scheduled", "exclude-jockeys"]:
        raise ValueError(
            "Expected the start of a management turn under the scheduled profile"
        )

    def one(name):
        if len(rows.get(name, [])) != 1:
            raise ValueError(f"Expected one {name}")
        return int(rows[name][0])

    starter = one("starter")
    race = one("race")
    pot = one("toto")
    if (
        not 0 <= starter < 3
        or not 2 <= race <= 10
        or len(seats) != 3
        or not 0 <= pot <= 10000000
    ):
        raise ValueError("Invalid starter, race, seats or Toto balance")
    exited = set(map(int, rows.get("exited", [])))
    if not exited < set(range(3)):
        raise ValueError("Invalid exited seats")
    order = [(starter + k) % 3 for k in range(3) if (starter + k) % 3 not in exited]
    remaining = list(map(int, rows.get("order", [])))
    if not remaining or order[-len(remaining) :] != remaining:
        raise ValueError(
            "Remaining managers must be a non-empty suffix of the turn order"
        )

    def owner(v):
        if v == "-":
            return 3
        if int(v) not in order:
            raise ValueError("Owner must be active")
        return int(v)

    s = np.zeros(93, np.int32)
    s[:4] = starter, remaining[0], race, pot
    s[6] = len(order) - len(remaining)
    s[29:72] = 3
    for name, i, n in [("companies", 20, 6), ("bonds", 36, 2), ("jockeys", 38, 5)]:
        vals = list(map(owner, rows.get(name, ["-"] * n)))
        if len(vals) != n or (
            name == "jockeys" and any(vals.count(p) > 1 for p in order)
        ):
            raise ValueError(f"Invalid {name}")
        s[29 + i : 29 + i + n] = vals
    total = 0
    for p, (cash, debt, shares) in enumerate(seats):
        if (
            not 0 <= cash <= 10000000
            or not 0 <= shares <= 10 - total
            or (shares and p in exited)
        ):
            raise ValueError("Inconsistent cash or shares")
        if debt and s[53] == p:
            raise ValueError("The private lender cannot owe debt")
        s[14 + p * 5 : 18 + p * 5] = cash, DEBTS.index(debt), shares, int(p in exited)
        s[55 + total : 55 + total + shares] = p
        total += shares
    for h, (who, wins, sick) in horses.items():
        if sick not in ("0", "1") or not 0 <= int(wins) <= (4 if h in (17, 18) else 5):
            raise ValueError("Invalid horse status")
        s[29 + h] = owner(who)
        s[72 + h] = int(wins)
        s[92] |= int(sick) << h
    held = rows.get("illness-card", ["auto"])
    if held not in (["auto"], ["held"]):
        raise ValueError("Use illness-card held or auto")
    s[7] = int(held == ["held"] or s[92] != 0)
    game = Game(seed)
    _management(game._data.ctypes.data, s.ctypes.data, seed)
    return game
