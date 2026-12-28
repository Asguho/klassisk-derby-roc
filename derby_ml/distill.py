"""Learn a listwise management policy that scores a market in one forward pass."""

import argparse
import hashlib
import json
import time
from pathlib import Path

import numpy as np

from .engine import C, Game, bind, mixed, parallel, ptr, reference, size
from .forecast import RaceModels, planner_model
from .models import PLAN_SHAPES as SHAPES
from .models import PLANNER, checked, load_planner
from .optim import Adam, pack, split
from .search import BOTS, Lineup, _Players, actor, choose

SEARCH_TEACHERS = {
    "dash": "bi",
    "surge": "bi",
    "focus-v2": "sprint-v2",
    "champion-v2": "sprint-v2",
}
TEACHERS = ("cruise-v2", "bi", *SEARCH_TEACHERS)
EXAMPLE = np.dtype([("x", "f4", (320,)), ("ids", "u1", (32, 4)), ("gaps", "f4", (32,))])
if bind("distill_size", size)() != EXAMPLE.itemsize:
    raise RuntimeError("The training interface changed. Rebuild with scripts/native.")
capture = bind("distill_set", None, ptr, size, ptr, ptr, C.POINTER(RaceModels), ptr)
capture_bi = bind("distill_bi", None, ptr, size, ptr, ptr, ptr)
capture_search = bind(
    "distill_search", None, ptr, size, size, C.POINTER(_Players), ptr, ptr, ptr
)
inspect = bind("planner_scores", C.c_bool, ptr, ptr, ptr, ptr, ptr)


def plan_scores(game, weights):
    """Return all legal actions, native scores and the model's actual inputs."""
    if game.phase != "manage":
        raise ValueError("Expected a live market")
    models = np.asarray(weights)
    if models.shape == (9, *PLANNER):
        models = models[game.state[2] - 2]
    model = checked(models, PLANNER)
    actions = game.legal()
    x = np.empty(320, np.float32)
    ids = np.empty((len(actions), 4), np.uint8)
    scores = np.empty(len(actions), np.float32)
    if not inspect(
        game._data.ctypes.data,
        model.ctypes.data,
        x.ctypes.data,
        ids.ctypes.data,
        scores.ctypes.data,
    ):
        raise ValueError("Expected a live market")
    return actions, scores, x, ids


def audit(path, games, seed, teacher="cruise-v2"):
    """Check all legal options in new games, keeping ties in menu order."""
    if not 1 <= games <= 10**7 or not 0 <= seed <= 10**7:
        raise ValueError("Invalid audit size or seed")
    if teacher not in TEACHERS:
        raise ValueError("Unknown teacher")
    model = load_planner(path)
    first = seed * 10**8 + 80000000
    ranks = np.zeros((9, 2048), dtype=np.int64)
    options = 0
    rival = SEARCH_TEACHERS.get(teacher)
    if rival:
        lineup = [teacher, rival, rival]
    elif teacher == "bi":
        lineup = ["sprint-v2", "bi", "bi"]
    else:
        lineup = ["sprint"] * 3
    for i, stream in enumerate(mixed(np.arange(games, dtype=np.uint64) + first)):
        g = Game(stream)
        while g.state[0] < 9:
            role = (int(g.state[1]) - i) % 3
            # Test response predictions on both BI seats in a fresh match.
            watch = role != 0 if teacher == "bi" else role == 0
            if g.phase == "manage" and watch:
                actions, scores, _, _ = plan_scores(g, model)
                action = choose(g, teacher)
                idx = np.flatnonzero(actions == action)[0]
                rank = np.count_nonzero(scores > scores[idx]) + np.count_nonzero(
                    scores[:idx] == scores[idx]
                )
                ranks[g.state[2] - 2, rank] += 1
                options += len(actions)
            else:
                action = choose(g, lineup[role])
            g.apply(action)
    counts = ranks.sum(0)
    return {
        "first": first,
        "games": games,
        "decisions": int(counts.sum()),
        "plans": options,
        "teacher": teacher,
        "other_decisions": lineup if rival or teacher == "bi" else "sprint",
        "model_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        "recall": {
            str(k): float(counts[:k].sum() / counts.sum())
            for k in (1, 3, 6, 12, 24, 48)
        },
        "top1_by_race": [
            float(row[0] / row.sum()) if row.sum() else None for row in ranks
        ],
    }


def collect(games, seed, workers, teacher="cruise-v2", *, progress=False):
    if not 3 <= games <= 80000000 or not 0 <= seed <= 10**7:
        raise ValueError("Invalid training size or random seed")
    if teacher not in TEACHERS:
        raise ValueError("Unknown teacher")
    searching = teacher in SEARCH_TEACHERS
    if searching:
        rival = SEARCH_TEACHERS[teacher]
        lineup = Lineup([teacher, rival, rival])
        collector = capture_search
        args = (
            lineup._players,
            lineup._roles.ctypes.data,
            planner_model().ctypes.data,
        )
    elif teacher == "bi":
        collector = capture_bi
        args = (actor("sprint2").ctypes.data, reference().ctypes.data)
    else:
        collector = capture
        bot = BOTS[teacher]
        cfg = bot.pack()
        args = (
            actor(bot.actor).ctypes.data,
            cfg.ctypes.data,
            RaceModels.for_policies(bot),
        )
    seeds = mixed(np.arange(games, dtype=np.uint64) + seed * 10**8)
    rows = np.empty((games, 9), dtype=EXAMPLE)

    step = 600 if searching else 5000
    for offset in range(0, games, step):

        def generate(i, j, offset=offset):
            begin = offset + i
            extra = (begin,) if searching else ()
            collector(
                seeds[begin:].ctypes.data,
                j - i,
                *extra,
                *args,
                rows[begin:].ctypes.data,
            )

        count = min(games - offset, step)
        parallel(generate, count, workers)
        if progress:
            print(f"{offset + count}/{games} games", flush=True)
    keep = rows["gaps"][:, 0, 0] == 0
    return rows if keep.all() else rows[keep]


def _softmax(z):
    p = np.exp(z - z.max(axis=1, keepdims=True))
    return p / p.sum(axis=1, keepdims=True)


def forward(x, params):
    a, b, c, d, z, bias = params
    h = np.maximum(0, x @ a + b)
    y = np.maximum(0, h @ c + d)
    return h, y, y @ z + bias


def gather(out, ids, mask):
    # Four additive contributions per legal plan. The same operation may
    # appear more than once, including a pass with two zero tokens.
    terms = out[np.arange(len(out))[:, None, None], ids].sum(axis=-1)
    return np.where(mask, terms, -1e30)


def scatter(diff, ids):
    # This is the transpose of gather. Repeated indices must accumulate.
    indices = ids + np.arange(len(ids))[:, None, None] * 128
    return (
        np.bincount(
            indices.ravel(),
            weights=np.repeat(diff.ravel(), 4),
            minlength=len(ids) * 128,
        )
        .reshape(-1, 128)
        .astype(diff.dtype)
    )


def gradients(x, ids, targets, mask, params):
    h, y, prices = forward(x, params)
    p = _softmax(gather(prices, ids, mask))
    dz = scatter((p - targets) / len(x), ids)
    dy = (dz @ params[4].T) * (y > 0)
    dh = (dy @ params[2].T) * (h > 0)
    return [x.T @ dh, dh.sum(0), h.T @ dy, dy.sum(0), y.T @ dz, dz.sum(0)]


def evaluate(rows, params):
    records = rows.reshape(-1)
    totals = np.zeros(4)
    for i in range(0, len(records), 4096):
        part = records[i : i + 4096]
        prices = forward(part["x"], params)[2]
        scores = gather(prices, part["ids"], part["gaps"] > -1e20)
        ix = scores.argmax(1)
        totals += [
            (ix == 0).sum(),
            (np.sum(scores > scores[:, :1], axis=1) < 6).sum(),
            -part["gaps"][np.arange(len(part)), ix].sum(dtype=float),
            -np.log(np.maximum(_softmax(scores)[:, 0], 1e-30)).sum(dtype=float),
        ]
    return dict(
        zip(
            ("agreement", "top_six", "mean_score_loss", "cross_entropy"),
            (totals / len(records)).tolist(),
        )
    )


def fit_partition(dataset, args, block, start, hard, initial, race=None):
    """Fit one scorer. The same complete games supply each validation split."""
    report = {}
    if race is not None:
        report["race"] = race
        print("Race", race, flush=True)
    test, valid, train_rows = (
        dataset[:block],
        dataset[block : 2 * block],
        dataset[2 * block :].reshape(-1),
    )
    rng = np.random.default_rng(args.seed if race is None else [args.seed, race])
    params = (
        split(initial.copy(), SHAPES)
        if initial is not None
        else [
            rng.normal(0, np.sqrt(2 / s[0]), s).astype("f")
            if len(s) == 2
            else np.zeros(s, "f")
            for s in SHAPES
        ]
    )
    optimizer = Adam(params)
    mask = train_rows["gaps"] > -1e20
    # Search exposes a single decision. With a full scoring teacher we
    # can also learn the relative margins between competing plans.
    if hard:
        targets = np.zeros_like(train_rows["gaps"])
        targets[:, 0] = 1
    else:
        targets = _softmax(train_rows["gaps"] / np.float32(args.temperature))
        targets *= 0.65
        targets[:, 0] += 0.35

    def criterion(metrics):
        return 1 - metrics["agreement"] if hard else metrics["mean_score_loss"]

    best = float("inf")
    if initial is not None:
        metrics = evaluate(valid, params)
        best = criterion(metrics)
        chosen = initial
        report.update(epoch=0, selected=metrics, initial=metrics)
    for epoch in range(1, args.epochs + 1):
        order = rng.permutation(len(train_rows))
        rate = (0.002 if initial is None else 0.0007) * (
            0.1 + 0.9 * np.cos(np.pi * (epoch - 1) / (2 * args.epochs)) ** 2
        )
        for begin in range(0, len(order), args.batch):
            ix = order[begin : begin + args.batch]
            rows = train_rows[ix]
            grads = gradients(rows["x"], rows["ids"], targets[ix], mask[ix], params)
            optimizer.step(grads, rate)
        metrics = evaluate(valid, params)
        print(
            epoch, round(time.monotonic() - start, 1), json.dumps(metrics), flush=True
        )
        loss = criterion(metrics)
        if loss < best:
            chosen = pack(params)
            best = loss
            report.update(epoch=epoch, selected=metrics)
    report["test"] = evaluate(test, split(chosen, SHAPES))
    return chosen, report


def train(args):
    if (
        args.batch < 1
        or args.epochs < 1
        or not 0 < args.temperature <= 1000
        or not 0 <= args.seed <= 10**7
        or (args.data and args.save)
    ):
        raise ValueError("Invalid training settings")
    start = time.monotonic()
    if args.data:
        dataset = np.load(args.data, allow_pickle=False)
    else:
        dataset = collect(
            args.games, args.seed, args.workers, args.teacher, progress=True
        )
    if (
        dataset.dtype != EXAMPLE
        or dataset.ndim != 2
        or dataset.shape[1] != 9
        or len(dataset) < 3
        or (dataset["ids"] >= 128).any()
        or not np.isfinite(dataset["x"]).all()
        or not np.isfinite(dataset["gaps"]).all()
        or (dataset["gaps"][:, :, 0] != 0).any()
        or (dataset["gaps"] > 0).any()
    ):
        raise ValueError("Invalid market training data")
    if args.save:
        args.save.parent.mkdir(exist_ok=True, parents=True)
        np.save(args.save, dataset)
    # Hold out complete games before flattening markets or fitting separate heads.
    block = max(1, len(dataset) // 20)
    hard = args.teacher in SEARCH_TEACHERS or args.hard
    initial = load_planner(args.base) if args.base else None
    if initial is not None and initial.ndim == 2 and not args.per_race:
        raise ValueError("A race-specific starting model requires --per-race")
    report = {
        "teacher": args.teacher,
        "games": len(dataset),
        "validation": block,
        "test_games": block,
        "epochs": args.epochs,
        "seed": args.seed,
        "temperature": None if hard else args.temperature,
        "train_decisions": (len(dataset) - 2 * block) * 9,
    }
    if args.teacher in SEARCH_TEACHERS:
        report["rival"] = SEARCH_TEACHERS[args.teacher]
        report["proposal_sha256"] = hashlib.sha256(
            planner_model().astype("<f4").tobytes()
        ).hexdigest()
    if hard:
        report["loss"] = "imitation"
    if initial is not None:
        report["base_sha256"] = hashlib.sha256(args.base.read_bytes()).hexdigest()
    print(json.dumps(report), flush=True)
    if args.per_race:
        heads, detail = [], []
        for j in range(9):
            base = initial[j] if initial is not None and initial.ndim == 2 else initial
            weights, metrics = fit_partition(
                dataset[:, j].copy(), args, block, start, hard, base, j + 2
            )
            heads.append(weights)
            detail.append(metrics)
        chosen = np.stack(heads)
        report["stages"] = detail
        report["test"] = {
            k: float(np.mean([d["test"][k] for d in detail])) for k in detail[0]["test"]
        }
    else:
        chosen, metrics = fit_partition(dataset, args, block, start, hard, initial)
        report.update(metrics)
    path = args.out.with_suffix(".npy")
    path.parent.mkdir(parents=True, exist_ok=True)
    np.save(path, chosen)
    report["model_sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix(".json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report["test"]))
    return report


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--out", type=Path)
    p.add_argument("--teacher", choices=TEACHERS, default="cruise-v2")
    p.add_argument(
        "--audit",
        type=Path,
        help="check the model on every legal plan of fresh markets",
    )
    p.add_argument(
        "--data", type=Path, help="reuse a collection of public management choices"
    )
    p.add_argument(
        "--base", type=Path, help="start from an existing shared or staged planner"
    )
    p.add_argument(
        "--per-race", action="store_true", help="fit one network for each market"
    )
    p.add_argument(
        "--hard", action="store_true", help="imitate only the teacher's choice"
    )
    p.add_argument("--save", type=Path, help="write a replayable .npy collection")
    p.add_argument("--games", type=int, default=60000)
    p.add_argument("--seed", type=int, default=1188)
    p.add_argument("--epochs", type=int, default=36)
    p.add_argument("--batch", type=int, default=1024)
    p.add_argument("--temperature", type=float, default=2)
    p.add_argument("--workers", type=int, default=10)
    args = p.parse_args()
    if args.audit:
        if args.out and args.out.suffix != ".json":
            p.error("Use a .json output path for the audit")
        result = json.dumps(
            audit(args.audit, args.games, args.seed, args.teacher), indent=2
        )
        if args.out:
            args.out.parent.mkdir(parents=True, exist_ok=True)
            args.out.write_text(result + "\n")
        print(result)
    else:
        args.out = args.out or Path(".build/planner.npy")
        train(args)
