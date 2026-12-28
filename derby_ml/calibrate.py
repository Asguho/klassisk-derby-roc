"""Check frozen win estimates at every market against actual game results."""

import argparse
import hashlib
import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from .config import Mixing
from .engine import STATUS, C, bind, mixed, parallel, ptr, size
from .models import ESTIMATORS, LAYOUT, MODELS, VALUE_FILES
from .search import BOTS, SPRINT, Lineup, _Players, network, table
from .value import forward, unpack

trace = bind(
    "trace_markets",
    None,
    ptr,
    size,
    ptr,
    ptr,
    C.POINTER(_Players),
    ptr,
    ptr,
    ptr,
    ptr,
    ptr,
)


@dataclass
class MarketViews:
    """Keep predictions and unmodified boards aligned when filtering games."""

    boards: np.ndarray
    projections: dict

    def __len__(self):
        return len(self.boards)

    def __getitem__(self, keep):
        return MarketViews(
            self.boards[keep], {k: v[keep] for k, v in self.projections.items()}
        )


def observe(ids, seats, workers=None, *, estimators=()):
    """Return field features and terminal results in role order.

    Each row corresponds to a whole game. If the last column of its result
    is nonzero, the game is unresolved and its feature rows are incomplete.
    """
    lineup = Lineup(seats)
    if 255 in lineup._roles:
        raise ValueError("Calibration requires three automatic players")
    ids = np.asarray(ids, dtype=np.uint64).reshape(-1)
    seeds = mixed(ids)
    rotation = (ids % 3).astype(np.uint8)
    policies = lineup._rotations[rotation]
    x = np.zeros((len(ids), 9, 3, 64), np.float32)
    layouts = {LAYOUT[ESTIMATORS[name]] for name in estimators}
    projections = {
        name: np.zeros_like(x) for name in layouts if name.startswith("projected")
    }
    result = np.empty((len(ids), 4), np.uint8)

    def simulate(i, j):
        trace(
            seeds[i:].ctypes.data,
            j - i,
            policies[i:].ctypes.data,
            rotation[i:].ctypes.data,
            lineup._players,
            x[i:].ctypes.data,
            result[i:].ctypes.data,
            SPRINT.ctypes.data,
            *(
                projections[k][i:].ctypes.data if k in projections else None
                for k in ("projected_self", "projected")
            ),
        )

    parallel(simulate, len(ids), workers)
    return MarketViews(x, projections) if projections else x, result


def features(x, stage, generation):
    """Recover the shared or symmetric layout from value.field's 10 substitutions."""
    rows = x[:, stage].copy()
    if generation <= 2:
        rows[:, :, 47] = (stage + 2) * np.float32(0.1)
        rows[:, :, 48:57] = 0
        rows[:, :, 48 + stage] = 1
    elif LAYOUT[generation].endswith("self"):
        rows[:, :, 47] = 0
    return rows


def predict(x, generation):
    layout = LAYOUT[generation]
    if layout.startswith("projected"):
        if not isinstance(x, MarketViews) or layout not in x.projections:
            raise ValueError("Collect projected market features for this estimator")
        x = x.projections[layout]
    elif isinstance(x, MarketViews):
        x = x.boards
    weights = table(network(generation))
    prob = np.empty(x.shape[:3], np.float32)
    for k, net in enumerate(weights):
        rows = features(x, k, generation)
        prob[:, k] = forward(
            rows, unpack(net), coupled=Mixing.from_features(LAYOUT[generation])
        )[2]
    return prob.astype(float)


def _log_features(prob):
    # A common additive shift of all three logits cancels in softmax.
    # This lets us work from probabilities without the unnormalized logits.
    x = np.zeros((*prob.shape, 2), float)
    x[:, :, 0] = np.log(np.maximum(prob, 1e-30))
    x[:, 0, 1] = 1
    return x


def _softmax(x, parameters, mask):
    logits = x @ parameters
    logits[mask] = -np.inf
    exp = np.exp(logits - logits.max(axis=1, keepdims=True))
    return exp / exp.sum(axis=1, keepdims=True)


def fit(prob, target):
    """Fit one scale and focal offset using Newton steps on multinomial loss."""
    if (
        len(prob) < 2
        or prob.shape != target.shape
        or prob.ndim != 2
        or prob.shape[1] != 3
    ):
        raise ValueError("Expected matched three-seat rows")
    x = _log_features(prob)
    mask = prob == 0
    if mask.all(1).any():
        raise ValueError("Every game needs a live player")
    center = np.array([1.0, 0.0])

    # A weak penalty toward identity keeps the Hessian invertible even
    # when the games have identical starting forecasts.
    def objective(theta):
        p = _softmax(x, theta, mask)
        return (
            -(target * np.log(np.maximum(p, 1e-100))).sum()
            + 0.5 * ((theta - center) ** 2).sum()
        )

    theta = center.copy()
    for _ in range(24):
        p = _softmax(x, theta, mask)
        grad = np.einsum("ni,nij->j", p - target, x) + theta - center
        centered = x - (p[:, :, None] * x).sum(1, keepdims=True)
        hessian = np.einsum("ni,nij,nik->jk", p, centered, centered) + np.eye(2)
        direction = np.linalg.solve(hessian, grad)
        loss = objective(theta)
        for step in range(16):
            proposal = np.clip(theta - direction * 0.5**step, [0.05, -4], [5, 4])
            if objective(proposal) <= loss:
                break
        else:
            break
        if np.max(np.abs(theta - proposal)) < 1e-9:
            break
        theta = proposal
    return tuple(map(float, theta))


def adjust(p, parameters):
    return np.stack(
        [
            _softmax(_log_features(p[:, k]), np.asarray(pair), p[:, k] == 0)
            for k, pair in enumerate(parameters)
        ],
        axis=1,
    )


def fingerprint(name):
    return hashlib.sha256(network(ESTIMATORS[name]).astype("<f4").tobytes()).hexdigest()


def sprint_fingerprint():
    return hashlib.sha256(SPRINT.astype("<f4").tobytes()).hexdigest()


def profile(x, result, seats, first, estimator):
    keep = result[:, 3] == 0
    raw = predict(x[keep], ESTIMATORS[estimator])
    y = result[keep, :3].astype(float) / 6
    coefficients = [fit(raw[:, k], y) for k in range(9)]
    return {
        "first": first,
        "games": len(x),
        "resolved": len(y),
        "estimator": estimator,
        "seats": seats,
        "sha256": fingerprint(estimator),
        "sprint_sha256": sprint_fingerprint(),
        "parameters": coefficients,
    }


def read_profile(path):
    report = json.loads(Path(path).read_text())
    calibration = report.get("calibration")
    if not calibration or calibration.get("estimator") not in ESTIMATORS:
        raise ValueError("Use a report from calibrate --fit")
    if fingerprint(calibration["estimator"]) != calibration.get("sha256"):
        raise ValueError("The calibration belongs to a different value network")
    return calibration


def defaults(rival, *, candidates=None):
    """Only apply a shipped correction to its original continuation and weights."""
    names = {
        "sprint": ("sprint-relative-center", "sprint-relative", "sprint-self"),
        "checklist": (
            "sprint-relative-checklist-center",
            "sprint-relative-checklist",
            "sprint-checklist",
            "checklist",
        ),
        "bi": ("sprint-relative-bi-center", "sprint-bi", "backward2", "backward"),
    }
    for name in names[rival] if candidates is None else candidates:
        if not (MODELS / VALUE_FILES[ESTIMATORS[name]]).is_file():
            continue
        # Older opening books use the original per-opponent estimates.
        # Store later calibrations per model so the old fits still replay.
        path = MODELS / f"advisor-{name}.json"
        if not path.is_file():
            path = MODELS / f"advisor-{rival}.json"
        if path.is_file():
            fit = json.loads(path.read_text())["calibration"]
            if (
                fit["estimator"] == name
                and fit["seats"] == ["sprint", rival, rival]
                and fit["sha256"] == fingerprint(name)
                and fit.get("sprint_sha256") == sprint_fingerprint()
            ):
                return name, fit
        return name, None
    return "second", None


def paired_mean(values):
    """One observation per independent game, including for repeated markets."""
    values = np.asarray(values, float)
    mean = float(values.mean())
    radius = float(1.96 * values.std(ddof=1) / np.sqrt(len(values)))
    return {"mean": mean, "ci95": [mean - radius, mean + radius]}


def reliability(p, y):
    """Average forecasts and outcomes in fixed deciles for the focal role."""
    bins = np.minimum((10 * p).astype(int), 9)
    rows = []
    error = 0
    for i in range(10):
        mask = bins == i
        if not mask.any():
            continue
        predicted, actual = float(p[mask].mean()), float(y[mask].mean())
        count = int(mask.sum())
        error += abs(predicted - actual) * count
        rows.append(
            {"decile": i, "count": count, "predicted": predicted, "actual": actual}
        )
    return {"mean": float(p.mean()), "ece": error / p.size, "deciles": rows}


def comparison(reference, seats, first, games):
    """Resolve the incumbent before collecting a new test set."""
    if reference in ESTIMATORS:
        return reference
    profile = read_profile(Path(reference))
    if list(profile["seats"]) != list(seats):
        raise ValueError("Incumbent calibration uses a different lineup")
    if profile["sprint_sha256"] != sprint_fingerprint():
        raise ValueError("Incumbent calibration uses a different Sprint policy")
    begin = profile["first"]
    if first < begin + profile["games"] and begin < first + games:
        raise ValueError("Test games overlap the incumbent calibration set")
    return profile


def evaluate(x, result, estimators, calibration=None, *, reference=None):
    keep = result[:, 3] == 0
    if keep.sum() < 2:
        raise ValueError("Calibration needs at least two resolved games")
    if not keep.all():
        x = x[keep]
    y = result[keep, :3].astype(float) / 6
    candidates = {name: (name, None) for name in estimators}
    if isinstance(reference, dict):
        candidates = {"incumbent": (reference["estimator"], reference), **candidates}
    elif reference is not None:
        candidates = {reference: (reference, None), **candidates}
    report = {
        "outcomes": {
            STATUS[i]: int(n) for i, n in enumerate(np.bincount(result[:, 3])) if n
        },
        "resolved": len(x),
        "actual": y.mean(0).tolist(),
        "baseline": next(iter(candidates)),
        "estimators": {},
    }
    if isinstance(reference, dict):
        report["incumbent"] = reference
    if calibration:
        report["calibration"] = calibration
        candidates["adjusted"] = (calibration["estimator"], calibration)
    for name, (base, correction) in candidates.items():
        p = predict(x, ESTIMATORS[base])
        if correction:
            p = adjust(p, correction["parameters"])
        loss = -(y[:, None, :] * np.log(np.maximum(1e-12, p))).sum(2)
        brier = ((y[:, None, :] - p) ** 2).sum(2)
        if name == report["baseline"]:
            baseline, baseline_brier, baseline_focal = loss, brier, p[:, :, 0]
        report["estimators"][name] = {
            "sha256": fingerprint(base),
            "cross_entropy": paired_mean(loss.mean(1)),
            "brier": paired_mean(brier.mean(1)),
            "loss_minus_baseline": paired_mean((loss - baseline).mean(1)),
            "focal": reliability(
                p[:, :, 0], np.broadcast_to(y[:, 0, None], loss.shape)
            ),
            "stages": [
                {
                    "race": k + 2,
                    "cross_entropy": float(loss[:, k].mean()),
                    "brier": float(brier[:, k].mean()),
                    "focal": float(p[:, k, 0].mean()),
                    "ece": reliability(p[:, k, 0], y[:, 0])["ece"],
                }
                for k in range(9)
            ],
        }
        if reference is not None:
            actual = y[:, 0, None]
            focal_gain = (p[:, :, 0] - actual) ** 2 - (baseline_focal - actual) ** 2
            report["estimators"][name].update(
                brier_minus_baseline=paired_mean((brier - baseline_brier).mean(1)),
                focal_mse_minus_baseline=paired_mean(focal_gain.mean(1)),
            )
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seats", nargs=3, choices=BOTS, default=["stride"] * 3)
    parser.add_argument(
        "--estimators", nargs="+", choices=ESTIMATORS, default=["second", "self"]
    )
    parser.add_argument("--first", type=int, default=9500000000)
    parser.add_argument("--games", type=int, default=6000)
    parser.add_argument("--workers", type=int, default=10)
    parser.add_argument("--out", type=Path)
    parser.add_argument(
        "--against",
        help="compare paired errors with a frozen profile file or an unadjusted estimator",
    )
    parser.add_argument(
        "--save-profile",
        type=Path,
        help="write only the fitted correction for deployment",
    )
    parser.add_argument(
        "--fit",
        choices=ESTIMATORS,
        help="fit nine scale and offset pairs on the first block, then evaluate on fresh games",
    )
    parser.add_argument(
        "--test-first",
        type=int,
        help="first ID of a disjoint test block of the same size, required with --fit",
    )
    args = parser.parse_args()
    if args.save_profile and not args.fit:
        parser.error("--save-profile requires --fit")
    if args.games < 6 or args.games % 3 or not 0 <= args.first <= 2**64 - args.games:
        parser.error(
            "Use complete seat rotations, at least six games and valid uint64 IDs"
        )
    if bool(args.fit) != (args.test_first is not None):
        parser.error("--fit and --test-first must be used together")
    if args.fit and (
        not 0 <= args.test_first <= 2**64 - args.games
        or abs(args.test_first - args.first) < args.games
    ):
        parser.error("Use a disjoint block of test games with valid IDs")

    def collect(first, estimators):
        return observe(
            np.arange(first, first + args.games, dtype=np.uint64),
            args.seats,
            args.workers,
            estimators=estimators,
        )

    calibration = None
    first = args.first
    incumbent = None
    if args.against:
        incumbent = comparison(
            args.against, args.seats, args.test_first if args.fit else first, args.games
        )
    if args.fit:
        calibration = profile(*collect(first, [args.fit]), args.seats, first, args.fit)
        first = args.test_first
        args.estimators = list(dict.fromkeys([args.fit, *args.estimators]))
    required = list(args.estimators)
    if incumbent is not None:
        required.append(
            incumbent["estimator"] if isinstance(incumbent, dict) else incumbent
        )
    x, result = collect(first, required)
    report = {
        "seats": args.seats,
        "games": args.games,
        "first": first,
        "results_sha256": hashlib.sha256(result.tobytes()).hexdigest(),
        **evaluate(x, result, args.estimators, calibration, reference=incumbent),
    }
    output = json.dumps(report, indent=2)
    if args.save_profile:
        args.save_profile.parent.mkdir(parents=True, exist_ok=True)
        args.save_profile.write_text(
            json.dumps({"calibration": calibration}, indent=2) + "\n"
        )
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(output + "\n")
    print(output)
