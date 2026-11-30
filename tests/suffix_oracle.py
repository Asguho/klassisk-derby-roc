#!/usr/bin/env python3
"""Compare the branching solver against every deterministic physical queue.

The Roc executable supplies race rules in both paths. Python supplies an
independent, integer-only probability oracle and tests frontier bounds.
"""
from collections import Counter
from dataclasses import dataclass
from itertools import permutations
import json
import math
from pathlib import Path
import random
import subprocess
import sys
import tempfile

SEED = 20231127
HORSES = dict(Caruso=32, Tristan=32, Figaro=32, Isolde=32, Rigoletto=32, Orkan=36,
              Rapid=36, Comet=36, Vitesse=36, Rusch=36, Avalon=40, Whispering=40,
              Solitude=40, Pollux=44, Aldebaran=44, Castor=44, Rigel=44)


@dataclass
class Case:
    unknown: list
    bottom: list
    runners: list
    round: int
    cursor: int

    def request(self, mode, draws, budget, forced=None):
        unknown = self.unknown if forced is None else []
        bottom = self.bottom if forced is None else [*forced, *self.bottom]
        def deck(numbers):
            return " ".join(map(str, numbers)) or "-"
        return "\n".join([f"{self.round} {self.cursor} {draws} {budget} {mode}",
                          deck(unknown), deck(bottom), *self.runners]) + "\n"


def cases(rng):
    # Finishing case with exchangeable physical copies and a disqualification.
    for unknown in [[1, 2, 18], [18, 20, 15], [1, 12, 13, 14, 20], []]:
        yield Case(unknown, sorted(set(range(1, 21)) - set(unknown)),
                   ["Caruso|31|3|0", "Tristan|31|3|0", "Figaro|30|3|0"], 1, 1)
    for i in range(40):
        n = i % 6
        unseen = rng.sample(range(1, 21), n)
        if i % 3 == 0 and n >= 2:
            unseen = [12, 13, *rng.sample([c for c in range(1, 21) if c not in (12, 13)], n-2)]
        queue = sorted(set(range(1, 21)) - set(unseen))
        rng.shuffle(queue)
        runners = []
        for horse in rng.sample(list(HORSES), 3):
            pos = HORSES[horse] - rng.randint(1, 3 if i % 2 == 0 else 15)
            runners.append(f"{horse}|{pos}|{rng.randint(1,6)}|{rng.randrange(2)}")
        yield Case(unseen, queue, runners, rng.randint(1, 24), rng.randint(1, 3))


def unpack(reply):
    def rows(key):
        result = {r["event"]: int(r["weight"]) for r in reply[key]}
        assert len(result) == len(reply[key])
        assert all(c > 0 for c in result.values())
        return Counter(result)
    terminal, frontier = rows("terminal"), rows("frontier")
    denominator = int(reply["units"])
    assert sum(terminal.values()) + sum(frontier.values()) == denominator
    assert int(reply["unresolved"]) == sum(frontier.values())
    assert reply["status"] == ("bounded-conditional" if frontier else "exact-conditional")
    return terminal, frontier, denominator


def main():
    rng = random.Random(SEED)
    binary = Path(sys.argv[1]).resolve()
    totals = Counter()
    reasons = Counter()
    exact_cases = 0
    with tempfile.TemporaryDirectory() as tmp:
        request_path = Path(tmp) / "input.suffix"
        def run(text):
            request_path.write_text(text)
            raw = subprocess.run([binary, "bound", request_path], capture_output=True,
                                 timeout=10, check=False)
            if raw.returncode:
                raise AssertionError(f"{text}\n{raw.stderr.decode()}")
            totals["cli_invocations"] += 1
            return unpack(json.loads(raw.stdout))

        for case in cases(rng):
            totals["cases"] += 1
            denom = math.factorial(len(case.unknown))
            terminals, intrinsic = Counter(), Counter()
            for ordering in permutations(case.unknown):
                terminal, frontier, den = run(case.request("physical", 100, 1000, ordering))
                assert den == 1 and len(terminal) + len(frontier) == 1
                assert not {"node-budget","draw-depth"}.intersection(frontier)
                terminals.update(terminal)
                intrinsic.update(frontier)
                totals["physical_permutations"] += 1
            exact_cases += not intrinsic
            reasons.update(intrinsic)
            for mode in ["physical", "grouped"]:
                actual_term, actual_frontier, actual_den = run(case.request(mode, 100, 100_000))
                assert (actual_term, actual_frontier, actual_den) == (terminals, intrinsic, denom), case
                # Nested cuts allocate only a subset of the exact outcome mass.
                # Every uncovered unit can be assigned adversarially to a winner.
                for depth, budget in [(0, 100_000), (100, 0), (100, 3), (2, 100_000)]:
                    term, frontier, den = run(case.request(mode, depth, budget))
                    assert den == denom
                    assert not (term - terminals)
                    for event in terminals:
                        assert term[event] <= terminals[event] <= term[event] + sum(frontier.values())
                    # Stronger check: retained intrinsic frontier mass is a lower bound
                    # on that same event when both computational cutoffs are removed.
                    for reason, weight in frontier.items():
                        if reason not in ("draw-depth", "node-budget"):
                            assert weight <= intrinsic[reason]
                    totals["frontier_bounds_checked"] += 1
            if len(terminals) > 1:
                totals["several_terminal_outcomes"] += 1
            if intrinsic:
                totals["with_rule_frontier"] += 1
    print(json.dumps({"seed": SEED, **dict(totals), "exact_cases": exact_cases,
                      "reference_frontier_masses": dict(reasons)}, sort_keys=True))


if __name__ == "__main__":
    main()
