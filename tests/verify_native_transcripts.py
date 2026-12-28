"""Feed native play back into the original Roc trainer, including physical menus."""

import argparse
import json
import subprocess
import tempfile
from collections import Counter
from pathlib import Path

import numpy as np

from derby_ml.display import HORSES
from derby_ml.engine import Game, mixed
from derby_ml.position import answer_ids, resume
from derby_ml.search import choose


def compare(seed, bot, binary, save, counts):
    g = Game(seed)
    answers = []
    rng = np.random.default_rng(seed)
    races = []
    while g.state[0] < 9:
        phase = g.phase
        counts[phase] += 1
        a = int(rng.choice(g.legal())) if bot == "random" else choose(g, bot)
        answers.extend(answer_ids(g, a))
        g.apply(a)
        s = g.state.tolist()
        r, h, round_no, odds = s[158:162]
        if r > len(races):
            races.append(
                {
                    "race": r,
                    "winner": HORSES[h] if h < 20 else None,
                    "status": "played"
                    if h < 20
                    else "cancelled"
                    if h == 254
                    else "abandoned",
                    "round": round_no if h != 254 else None,
                    "odds": odds if h < 20 else None,
                    "toto": s[3],
                }
            )
    np.testing.assert_array_equal(g.state, resume(seed, answers).state)
    save.write_text(
        f"training 1 98\ngame {seed} 0 strict\npolicies checklist checklist checklist\n"
        + "".join(f"answer {a}\n" for a in answers)
    )
    result = subprocess.run(
        [binary, "training-menu", save], capture_output=True, text=True, check=True
    )
    ref = json.loads(result.stdout)
    if g.phase == "frontier":
        assert ref["status"] == "frontier", ref["status"]
        return False
    expected = {
        "answers_consumed": len(answers),
        "status": "terminal",
        "race_results": races,
        "toto": s[3],
        "utility_sixths": s[11:14],
        "wealth_sixths": s[8:11],
    }
    for key, v in expected.items():
        if ref[key] != v:
            raise AssertionError((key, v, ref[key]))
    return True


def run(args):
    counts = Counter()
    outcomes = Counter()
    errors = []
    with tempfile.TemporaryDirectory() as temp:
        save = Path(temp) / "trainer.game"
        for i in range(args.games):
            seed = int(mixed(args.first + i))
            bot = args.bots[i % len(args.bots)]
            try:
                status = compare(seed, bot, args.binary, save, counts)
            except (ValueError, AssertionError, subprocess.CalledProcessError) as err:
                failure = {
                    "seed": seed,
                    "bot": bot,
                    "error": str(getattr(err, "stderr", err))[:1000],
                }
                if len(errors) < 4:
                    print(failure, flush=True)
                errors.append(failure)
                continue
            outcomes["complete" if status else "unresolved"] += 1
    report = {
        "first": args.first,
        "games": args.games,
        "bots": args.bots,
        "decisions": counts,
        "outcomes": outcomes,
        "mismatches": len(errors),
        "failures": errors[:4],
    }
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(report)
    return bool(errors)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--binary", default=".build/derby")
    p.add_argument("--first", type=int, default=9850000000)
    p.add_argument("--games", type=int, default=90)
    p.add_argument("--bots", nargs="+", default=["random", "sprint", "search"])
    p.add_argument("--out", type=Path)
    raise SystemExit(run(p.parse_args()))
