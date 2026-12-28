"""Train a sequence of challengers, retaining only statistically supported gains."""

import argparse
import hashlib
import json
import shutil
from pathlib import Path
from statistics import NormalDist

import numpy as np

from . import backward, evolve, improve
from .config import SPRINTS, Mixing
from .engine import Workers
from .models import ACTOR, MODELS, VALUE_FILES, load, model_files, value_shape
from .search import BOTS, Lineup, Search


class PairedResults:
    """Streaming sufficient statistics for fractional wins in sixths."""

    def __init__(self):
        self.counts = np.zeros((7, 7), np.int64)
        self.unresolved = 0

    def add(self, incumbent, challenger):
        if len(incumbent) != len(challenger):
            raise ValueError("Need equal paired samples")
        old, new = (
            np.where(rows[:, 7] == 0, rows[:, 0], 0) for rows in (incumbent, challenger)
        )
        self.unresolved += int(
            np.count_nonzero((incumbent[:, 7] != 0) | (challenger[:, 7] != 0))
        )
        self.counts += np.bincount(old * 7 + new, minlength=49).reshape(7, 7)

    def report(self, rounds):
        """Bonferroni-adjusted approximate intervals over independent paired games."""
        n = int(self.counts.sum())
        if n < 6 or rounds < 1:
            raise ValueError("Need at least six games and one comparison")
        old, new = np.indices(self.counts.shape)
        delta = (new - old) / 6
        mean = (delta * self.counts).sum() / n
        se = np.sqrt(((delta - mean) ** 2 * self.counts).sum() / n / (n - 1))
        radius = NormalDist().inv_cdf(1 - 0.025 / rounds) * se
        low, high = mean - radius, mean + radius
        better = int(self.counts[new > old].sum())
        worse = int(self.counts[new < old].sum())
        return {
            "incumbent": float((old * self.counts).sum() / (6 * n)),
            "challenger": float((new * self.counts).sum() / (6 * n)),
            "change": float(mean),
            "paired_se": float(se),
            "adjusted_ci95": [float(max(-1, low)), float(min(1, high))],
            "better": better,
            "worse": worse,
            "unresolved_pairs": self.unresolved,
            "promote": bool(low > 0 and not self.unresolved and better + worse >= 30),
        }


def paired_test(incumbent, challenger, rounds):
    result = PairedResults()
    result.add(incumbent, challenger)
    return result.report(rounds)


def compare_lineups(incumbent, challenger, first, games, rounds, workers, batch=250000):
    """Keep only one block of each side, even for long promotion matches."""
    if batch < 1:
        raise ValueError("The promotion batch size must be positive")
    paired = PairedResults()
    before, after = hashlib.sha256(), hashlib.sha256()
    with Workers(workers, ranges=8) as pool:
        for offset in range(0, games, batch):
            ids = np.arange(min(games - offset, batch), dtype=np.uint64) + np.uint64(
                first + offset
            )
            old = incumbent.match(ids, pool)
            new = challenger.match(ids, pool)
            before.update(old.astype("<i4", copy=False))
            after.update(new.astype("<i4", copy=False))
            paired.add(old, new)
    return {
        **paired.report(rounds),
        "old_results_sha256": before.hexdigest(),
        "new_results_sha256": after.hexdigest(),
    }


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def compete(args):
    cfg = BOTS[args.bot]
    style = args.bot if args.bot in evolve.STYLES else None
    actor_training = args.bot in SPRINTS or style is not None
    if actor_training:
        if cfg == 3:
            cfg = Search()
        if args.search:
            raise ValueError("Fast policies evolve without lookahead")
    elif not isinstance(cfg, Search) or not cfg.uses_search:
        raise ValueError("Choose an evolvable actor or a search policy for the league")
    if args.matches < 6 or args.matches % 3 or args.matches >= 10**8:
        raise ValueError("Use at least six games and complete seat rotations")
    batch = getattr(args, "batch", 250000)
    if batch < 1:
        raise ValueError("The promotion batch size must be positive")
    if not 0 <= args.seed <= 10**7 or not 1 <= args.rounds <= 1000:
        raise ValueError("Invalid training seed or round count")
    if args.challenger and args.rounds != 1:
        raise ValueError("Use one round when supplying a fixed challenger")
    name = f"{cfg.actor}.npy" if actor_training else VALUE_FILES[cfg.generation]
    staged = cfg.generation >= 3
    shape = ACTOR if actor_training else value_shape(cfg.generation)
    if not args.challenger and staged and args.search:
        raise ValueError("The race-specific trainer already uses search")
    if args.collector and (args.challenger or not staged or actor_training):
        raise ValueError("A collector applies to race-specific training only")
    if args.seed + args.rounds - 1 > 10**7:
        raise ValueError("The final seed exceeds the training range")
    incumbent = Path(args.base) if args.base else MODELS / name
    out = Path(args.out)
    out.mkdir(exist_ok=True, parents=True)
    records = []
    baseline = load(incumbent, shape)
    report = {
        "bot": args.bot,
        "opponents": args.opponents,
        "rounds": args.rounds,
        "seed": args.seed,
        "test_games_per_round": args.matches,
        "initial_sha256": digest(incumbent),
        "training": None
        if args.challenger
        else {
            "trainer": "backward" if staged else "improve",
            "collector": args.collector,
            "games": args.games,
            "samples": args.samples,
            "epochs": args.epochs,
            "trace": args.trace,
            "search": bool(args.search or staged),
            "workers": args.workers,
        },
        "evaluations": records,
    }
    if actor_training and not args.challenger:
        if args.generations * args.deals * args.pairs >= 10**8:
            raise ValueError(
                "Each round must fit in its own 100-million-deal training block"
            )
        report["training"] = {
            "trainer": "evolve",
            "style": style,
            "generations": args.generations,
            "pairs": args.pairs,
            "deals_per_pair": args.deals,
            "workers": args.workers,
        }
    for i in range(args.rounds):
        seed = args.seed + i
        if args.challenger:
            candidate = Path(args.challenger)
        else:
            candidate = out / f"gen-{seed}.npy"
            trainer = backward if staged else improve
            if candidate.resolve() == incumbent.resolve():
                raise ValueError(
                    "Candidate would overwrite the incumbent. Use a fresh output directory or seed."
                )
            if actor_training:
                evolve.train(
                    argparse.Namespace(
                        start=incumbent,
                        style=style,
                        seed=seed,
                        workers=args.workers,
                        games=args.deals,
                        generations=args.generations,
                        pairs=args.pairs,
                        out=out / f"pool-{seed}",
                        average=candidate,
                    )
                )
            else:
                trainer.train(
                    argparse.Namespace(
                        seed=seed,
                        base=incumbent,
                        policy=MODELS / f"{cfg.actor}.npy",
                        manager=MODELS / "manager.npy",
                        games=args.games,
                        epochs=args.epochs,
                        batch=1024 if staged else 4096,
                        self_play=cfg.features.endswith("self"),
                        coupled=Mixing.from_features(cfg.features),
                        base_coupled=Mixing.from_features(cfg.features),
                        checklist=cfg.full_checklist,
                        collector=args.collector,
                        workers=args.workers,
                        trace=args.trace,
                        samples=args.samples,
                        search=args.search,
                        out=candidate,
                    )
                )
        contender = load(candidate, shape)
        first = 10**16 + seed * 10**8
        rivals = [cfg, cfg] if args.opponents == "incumbent" else [args.opponents] * 2
        seats = [cfg, *rivals]
        frozen = [baseline, baseline] if args.opponents == "incumbent" else [None, None]
        key = "role_actors" if actor_training else "role_nets"
        old = Lineup(seats, **{key: [baseline, *frozen]})
        new = Lineup(seats, **{key: [contender, *frozen]})
        result = compare_lineups(
            old, new, first, args.matches, args.rounds, args.workers, batch
        )
        result.update(
            first=first,
            round=i + 1,
            candidate_sha256=digest(candidate),
            incumbent_sha256=digest(incumbent),
        )
        if result["promote"]:
            incumbent = candidate
            baseline = contender
        records.append(result)
        print(json.dumps(result), flush=True)
        report["selected_sha256"] = digest(incumbent)
        (out / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    # Keep a complete, playable set separate from the distribution.
    target = out / "models"
    target.mkdir(exist_ok=True)
    for path in model_files(MODELS):
        src = incumbent if path.name == name else path
        dest = target / path.name
        if src.resolve() != dest.resolve():
            shutil.copyfile(src, dest)
    print(f"Selected model directory {target}", flush=True)
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", required=True)
    p.add_argument("--rounds", type=int, default=1)
    p.add_argument(
        "--bot",
        choices=list(SPRINTS)
        + list(evolve.STYLES)
        + [s for s, cfg in BOTS.items() if isinstance(cfg, Search) and cfg.uses_search],
        default="search",
    )
    p.add_argument(
        "--opponents",
        choices=["incumbent", "bi", "sprint", "checklist"],
        default="incumbent",
    )
    p.add_argument("--matches", type=int, default=3000)
    p.add_argument(
        "--batch",
        type=int,
        default=250000,
        help="maximum games per batch for each side of a promotion match",
    )
    p.add_argument("--base")
    p.add_argument("--challenger", help="test an existing network and skip training")
    p.add_argument(
        "--collector",
        help="use the named search settings for race-specific training games",
    )
    p.add_argument("--games", type=int, default=150000)
    actor = p.add_argument_group("Fast policy evolution")
    actor.add_argument("--generations", type=int, default=800)
    actor.add_argument(
        "--deals", type=int, default=96, help="paired games per perturbation"
    )
    actor.add_argument(
        "--pairs", type=int, default=96, help="perturbation pairs per generation"
    )
    p.add_argument("--samples", type=int, default=12)
    p.add_argument("--epochs", type=int, default=18)
    p.add_argument(
        "--search", action="store_true", help="use lookahead during training"
    )
    p.add_argument("--trace", type=float, default=0.65)
    p.add_argument("--seed", type=int, default=1301)
    p.add_argument("--workers", type=int, default=10)
    compete(p.parse_args())
