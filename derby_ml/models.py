"""Shapes shared with the native evaluator. Check all weights before passing pointers."""

import os
from pathlib import Path

import numpy as np

from .config import BOOK_RIVALS, SPRINTS

MODELS = Path(os.environ.get("DERBY_MODELS", Path(__file__).parent / "models"))
DEFAULT_BOT = "champion-v2" if (MODELS / "self.npy").is_file() else "champion"
ACTOR = (10, 32)
PLAN_SHAPES = [(320, 64), (64,), (64, 64), (64,), (64, 128), (128,)]
PLANNER = (sum(int(np.prod(shape)) for shape in PLAN_SHAPES),)
VALUE = (3168,)
STAGES = (9, 3168)
# The generation number identifies a stored set of weights. The feature
# layout controls the corresponding native and Python evaluators.
VALUE_MODELS = {
    "first": (1, "standard"),
    "second": (2, "standard"),
    "backward": (3, "field"),
    "self": (4, "self"),
    "backward2": (5, "field"),
    "checklist": (6, "field"),
    "sprint-bi": (7, "field"),
    "sprint-self": (8, "self"),
    "sprint-checklist": (9, "field"),
    "sprint-relative": (11, "relative_self"),
    "sprint-relative-checklist": (12, "relative"),
    "sprint-relative-bi": (13, "relative"),
    "rally-self": (14, "relative_self"),
    "sprint-relative-center": (15, "relative_self"),
    "sprint-projected": (16, "projected_self"),
    "sprint-projected-checklist": (17, "projected"),
    "sprint-relative-checklist-center": (18, "relative"),
    "sprint-relative-bi-center": (19, "relative"),
}
ESTIMATORS = {name: index for name, (index, _) in VALUE_MODELS.items()}
VALUE_FILES = {i: f"{name}.npy" for name, i in ESTIMATORS.items()}
VALUE_FILES[1] = "value.npy"
LAYOUT = {index: layout for index, layout in VALUE_MODELS.values()}


def model_files(directory):
    """Use one list for deployment copies and training fingerprints."""
    for name in ("sprint.npy", "manager.npy", VALUE_FILES[1], VALUE_FILES[2]):
        yield directory / name
    optional = (
        *(v for k, v in VALUE_FILES.items() if k >= 3),
        *(f"{value}.npy" for value in SPRINTS.values() if value != "sprint"),
        "payout.npy",
        "registration.npy",
        "movement.npy",
        "mentor.npy",
        "planner.npy",
        "replies.npy",
        "opening.npy",
        "response.npy",
        *(f"advisor-{key}.json" for key in sorted(set(BOOK_RIVALS).union(ESTIMATORS))),
    )
    for name in optional:
        path = directory / name
        if path.is_file():
            yield path


def value_shape(generation):
    if generation not in VALUE_FILES:
        raise ValueError("Unknown value model")
    return STAGES if generation >= 3 else VALUE


def load(path, shape=VALUE):
    return checked(np.load(path, allow_pickle=False), shape)


def load_planner(path):
    """A shared market model or one model for each of the nine markets."""
    data = np.load(path, allow_pickle=False)
    return checked(data, PLANNER if data.ndim == 1 else (9, *PLANNER))


def checked(weights, shape):
    arr = np.ascontiguousarray(weights, np.float32)
    if arr.shape != shape or not np.isfinite(arr).all():
        raise ValueError(f"Expected finite weights of shape {shape}")
    return arr
