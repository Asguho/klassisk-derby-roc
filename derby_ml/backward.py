"""Fit nine value networks backwards from the last race, by self-play or against fixed opponents."""

import argparse
import hashlib
import json
import time
from dataclasses import asdict, replace
from pathlib import Path

import numpy as np

from .config import Mixing, Search
from .engine import C, bind, mixed, parallel, ptr, reference, size
from .forecast import RaceModels
from .models import ACTOR, MODELS, checked, load
from .value import condition, fit, forward, unpack

snapshot_size = bind("snapshot_size", size)()
capture = bind(
    "collect_race_states",
    None,
    ptr,
    size,
    C.c_uint8,
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
    C.POINTER(RaceModels),
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
)
LABEL_ARGS = (ptr, size, C.c_uint8, ptr, ptr, C.c_uint32, C.c_uint8, ptr)
labels = bind("backward_labels", None, *LABEL_ARGS)


def metrics(y, p):
    return {
        "cross_entropy": float(-(y * np.log(p + 1e-12)).sum(1).mean()),
        "brier": float(((y - p) ** 2).sum(1).mean()),
    }


def train(args):
    if getattr(args, "project", False) and not getattr(args, "data", None):
        raise ValueError("--project requires a saved collection with projections")
    if getattr(args, "save_projection", False) and not getattr(args, "save", None):
        raise ValueError("--save-projection requires --save")
    if getattr(args, "data", None):
        if getattr(args, "match_policy", False):
            raise ValueError(
                "A saved dataset already contains frozen continuation targets"
            )
        return refit(args)
    if (
        not 2 <= args.games <= 10**8
        or not 1 <= args.samples < 2**32
        or not 0 <= args.trace <= 1
        or not 0 <= args.seed <= 10**7
    ):
        raise ValueError("Invalid game count, sample count, mixing weight or seed")
    exploration = getattr(args, "exploration", 3)
    if not isinstance(exploration, int) or not 0 <= exploration <= 100:
        raise ValueError("Exploration is an integer percentage from 0 to 100")
    start = time.perf_counter()
    manager = load(args.manager)
    raw = np.load(args.base, allow_pickle=False)
    staged = raw.ndim == 2
    table = checked(raw, (9, 3168) if staged else (3168,))
    model = np.ascontiguousarray(np.broadcast_to(table, (9, 3168)))
    checklist = getattr(args, "checklist", False)
    if checklist and args.self_play:
        raise ValueError("Choose either self-play or checklist opponents")
    actor = Search(
        (20, 40, 16, 48, 8, 8, 8, 24, 16),
        width=12,
        checklist=not (args.self_play or checklist),
        full_checklist=checklist,
        prior=0.4,
        neural=0.4,
        refine=32,
    )
    collector = getattr(args, "collector", None)
    if collector:
        from .search import BOTS

        actor = Search() if collector == "sprint" else BOTS.get(collector)
        if not isinstance(actor, Search):
            raise ValueError("Use Sprint or one fixed learned policy as the collector")
        if args.self_play and (actor.replies or actor.full_checklist):
            raise ValueError(
                "Self-play uses a collector without fixed opponent replies"
            )
        if checklist:
            actor = replace(actor, checklist=False, full_checklist=True, replies=0)
        elif actor.full_checklist:
            raise ValueError("Use --checklist with this collector")
    # A new generation can collect its own training positions. Select the
    # input representation by the predecessor, independently of the budget.
    actor = replace(
        actor,
        generation=(4 if args.self_play else 3) if staged else 2,
        features=("self" if args.self_play else "field") if staged else "standard",
    )
    if getattr(args, "base_coupled", False):
        if not staged:
            raise ValueError("Opponent pooling needs race-specific base weights")
        actor = replace(
            actor, features=Mixing(args.base_coupled).features(args.self_play)
        )
    policy_path = getattr(args, "policy", None) or MODELS / f"{actor.actor}.npy"
    policy = load(policy_path, ACTOR)
    cfg = actor.pack()
    race_models = RaceModels.for_policies(actor)
    ref = None if args.self_play or checklist else reference()
    x = np.empty((args.games, 9, 3, 64), np.float32)
    forecast = np.empty_like(x) if getattr(args, "save_projection", False) else None
    y = np.empty((args.games, 3), np.float32)
    old = np.empty((args.games, 9, 3), np.float32)
    # Opaque in-process state is never loaded from untrusted files.
    states = np.empty((args.games, 9, snapshot_size), np.uint8)
    seeds = mixed(np.arange(args.games, dtype=np.uint64) + args.seed * 10**8)
    for begin in range(0, args.games, 5000):

        def simulate(i, j, offset=begin):
            i += offset
            j += offset
            capture(
                seeds[i:].ctypes.data,
                j - i,
                exploration,
                policy.ctypes.data,
                model.ctypes.data,
                manager.ctypes.data,
                cfg.ctypes.data,
                ref.ctypes.data if ref is not None else None,
                race_models,
                states[i:].ctypes.data,
                x[i:].ctypes.data,
                old[i:].ctypes.data,
                y[i:].ctypes.data,
                forecast[i:].ctypes.data if forecast is not None else None,
            )

        n = min(5000, args.games - begin)
        parallel(simulate, n, args.workers)
        print(
            "games",
            begin + n,
            "seconds",
            round(time.perf_counter() - start, 1),
            flush=True,
        )
    keep = y[:, 0] >= 0
    if not keep.all():
        x, y, old, states = x[keep], y[keep], old[keep], states[keep]
        if forecast is not None:
            forecast = forecast[keep]
    nv = max(1, len(x) // 20)
    if nv == len(x) or len(x) < 2:
        raise ValueError("Need at least two resolved games")
    report = {
        "games": len(x),
        "excluded": args.games - len(x),
        "validation": nv,
        "samples": args.samples,
        "trace": args.trace,
        "seed": args.seed,
        "self_play": args.self_play,
        "opponents": "self" if args.self_play else "checklist" if checklist else "bi",
        "epochs": args.epochs,
        "collector": collector,
        "exploration_percent": exploration,
        "search": asdict(actor),
        "base_sha256": hashlib.sha256(Path(args.base).read_bytes()).hexdigest(),
        "focal_win": None
        if args.self_play
        else float((x[:, 0, :, 47] * y).sum(1).mean()),
        "stages": [],
    }
    if getattr(args, "save", None):
        report["policy_sha256"] = hashlib.sha256(
            Path(policy_path).read_bytes()
        ).hexdigest()

    labeler = labels
    controls = ()
    if getattr(args, "match_policy", False):
        report["match_policy"] = True
        labeler = bind(
            "backward_policy_labels",
            None,
            *LABEL_ARGS,
            ptr,
            ptr,
            ptr,
            ptr,
            C.POINTER(RaceModels),
        )
        controls = (
            model.ctypes.data,
            manager.ctypes.data,
            cfg.ctypes.data,
            ref.ctypes.data if ref is not None else None,
            race_models,
        )

    def generate_stage(stage, next_net):
        target = np.empty_like(y)

        def generate(i, j, k=stage, target=target, net=next_net):
            labeler(
                states[i:].ctypes.data,
                j - i,
                k,
                policy.ctypes.data,
                net.ctypes.data,
                args.samples,
                Mixing(getattr(args, "coupled", False)),
                target[i:].ctypes.data,
                *controls,
            )

        parallel(generate, len(x), args.workers)
        missing = target[:, 0] < 0
        target[missing] = y[missing]
        # Mix in actual terminal labels to correct for differences between
        # our search at the table and the cheap policy inside each branch.
        target *= 1 - args.trace
        target += args.trace * y
        return target, {
            "unsampled": int(missing.sum()),
            "base": metrics(y[:nv], old[:nv, stage]),
        }

    return _fit_all(args, start, x, y, report, generate_stage, forecast)


def refit(args):
    """Reuse fixed bootstrap targets to isolate changes to the learner."""
    if getattr(args, "save", None):
        raise ValueError("Cannot save and load a training collection in one run")
    start = time.perf_counter()
    with np.load(args.data, allow_pickle=False) as archive:
        source = json.loads(str(archive["metadata"]))
        projected = getattr(args, "project", False)
        if projected and "projected" not in archive:
            raise ValueError("Collect with --save-projection to fit this model")
        x = archive["projected" if projected else "x"]
        y, targets = archive["actual"], archive["targets"]
    n = len(y)
    if (
        n < 2
        or x.shape != (n, 9, 3, 64)
        or y.shape != (n, 3)
        or targets.shape != (n, 9, 3)
        or source["games"] != n
        or source["validation"] != max(1, n // 20)
        or any(
            a.dtype != np.float32 or not np.isfinite(a).all() for a in (x, y, targets)
        )
        or any(
            (a < 0).any() or not np.allclose(a.sum(-1), 1, atol=1e-4)
            for a in (y, targets)
        )
    ):
        raise ValueError("Invalid training collection")
    report = {k: source[k] for k in ("opponents", "self_play", "validation", "games")}
    if projected:
        report["projection"] = "self" if source["self_play"] else "checklist"
        report["policy_sha256"] = source["policy_sha256"]
    report.update(
        seed=args.seed,
        epochs=args.epochs,
        stages=[],
        source_model_sha256=source["model_sha256"],
        source_seed=source["seed"],
    )
    previous = {row["race"]: row["backward"] for row in source["stages"]}

    def from_archive(stage, _):
        return targets[:, stage].copy(), {"base": previous[stage + 2]}

    return _fit_all(args, start, x, y, report, from_archive)


def _fit_all(args, start, x, y, report, generate_stage, forecast=None):
    nv = report["validation"]
    method = getattr(args, "condition", None)
    if method:
        report["conditioning"] = method
    coupled = Mixing(getattr(args, "coupled", False))
    if coupled:
        report["coupled"] = True
        report["mixing"] = coupled.name.lower()
    rng = np.random.default_rng(args.seed)
    print(json.dumps(report), flush=True)
    opts = argparse.Namespace(out=None, epochs=args.epochs, batch=args.batch)
    nets = np.zeros((9, 3168), np.float32)
    archive = getattr(args, "save", None)
    if archive:
        targets = np.empty((len(x), 9, 3), np.float32)
    name = "backward" if report["opponents"] == "bi" else report["opponents"]
    path = Path(args.out) if args.out else Path(f".build/{name}.npy")
    if path.suffix != ".npy":
        path = Path(f"{path}.npy")
    path.parent.mkdir(parents=True, exist_ok=True)
    for stage in reversed(range(9)):
        target, result = generate_stage(stage, nets[min(8, stage + 1)])
        if archive:
            targets[:, stage] = target
        target[:nv] = y[:nv]
        print("race", stage + 2, flush=True)
        rows = x[:, stage].copy()
        inputs, fold = condition(rows, nv, method) if method else (rows, None)
        learned = fit(opts, rng, start, inputs, target, stages=1, coupled=coupled)
        nets[stage] = fold(learned) if fold else learned
        p = forward(rows[:nv], unpack(nets[stage]), coupled=coupled)[2]
        result.update(race=stage + 2, backward=metrics(y[:nv], p))
        report["stages"].append(result)
        print(json.dumps(result), flush=True)
    np.save(path, nets)
    report["model_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    if archive:
        # Only public features and regression targets leave the process.
        # Opaque native snapshots cannot be loaded from a training file.
        archive = Path(archive)
        archive.parent.mkdir(parents=True, exist_ok=True)
        extra = {} if forecast is None else {"projected": forecast}
        np.savez(
            archive,
            x=x,
            targets=targets,
            actual=y,
            metadata=json.dumps(report),
            **extra,
        )
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path)
    Mixing.options(p)
    Mixing.options(p, base=True)
    p.add_argument(
        "--condition",
        choices=["center", "whiten"],
        help="normalize using training rows only and fold the transform into the weights",
    )
    p.add_argument(
        "--data",
        type=Path,
        help="fit saved positions and fixed labels, skipping collection",
    )
    p.add_argument(
        "--save",
        type=Path,
        help="save public feature rows and soft labels for other value models",
    )
    p.add_argument(
        "--save-projection",
        action="store_true",
        help="also save the market predicted by the fast actor, with Checklist for fixed rivals",
    )
    p.add_argument(
        "--project",
        action="store_true",
        help="fit --data on the projected purchases with the original continuation targets",
    )
    p.add_argument(
        "--collector",
        help="use a named policy to generate training games, including sprint",
    )
    p.add_argument(
        "--match-policy",
        action="store_true",
        help="use the frozen collector at each in-race decision in every branch (costly for search)",
    )
    p.add_argument(
        "--exploration",
        type=int,
        default=3,
        metavar="PERCENT",
        help="randomize this percentage of learned management choices (0 for on-policy play)",
    )
    opponents = p.add_mutually_exclusive_group()
    opponents.add_argument(
        "--checklist",
        action="store_true",
        help="train against the fixed checklist in every phase without a BI bundle",
    )
    opponents.add_argument(
        "--self-play",
        action="store_true",
        help="use three learned players without the BI bundle",
    )
    p.add_argument("--games", type=int, default=100000)
    p.add_argument("--seed", type=int, default=846)
    p.add_argument("--samples", type=int, default=48)
    p.add_argument("--trace", type=float, default=0.2)
    p.add_argument("--workers", type=int, default=10)
    p.add_argument("--epochs", type=int, default=44)
    p.add_argument("--batch", type=int, default=1024)
    p.add_argument("--policy", help="override the collector’s fast policy")
    p.add_argument("--manager", default=MODELS / "manager.npy")
    p.add_argument("--base", default=MODELS / "second.npy")
    train(p.parse_args())
