"""List playable policies and explain local model dependencies."""

from .config import Schedule, Search
from .convert import BUNDLE
from .models import MODELS, VALUE_FILES
from .search import BOTS

GROUPS = {
    "Quick play": (
        "sprint-v3",
        "rally-v4",
        "gallop",
        "express-v2",
        "focus-v2",
        "focus-v3",
    ),
    "General search": ("search", "champion", "champion-v2", "summit"),
    "Trained against Checklist": ("sweep", "sweep-v2"),
    "Trained against BI": (
        "pioneer",
        "counter-v2",
        "wave",
        "flash",
        "dash",
        "dash-v2",
        "grand-v2",
        "surge",
        "ultra",
        "apex",
    ),
    "Original players": ("checklist", "bi"),
}
GROUPS["Earlier experiments"] = tuple(
    name for name in BOTS if not any(name in group for group in GROUPS.values())
)


def requirements(policy):
    """Report each stage's dependencies, including the optional reference trees."""
    if isinstance(policy, Schedule):
        return set().union(*(requirements(stage) for _, stage in policy.stages))
    if not isinstance(policy, Search):
        return {BUNDLE} if policy == 1 else set()
    required = {MODELS / VALUE_FILES[policy.generation], MODELS / f"{policy.actor}.npy"}
    if policy.replies:
        required.add(BUNDLE)
    for enabled, model in [
        (policy.race_models, "payout"),
        (policy.registration, "registration"),
        (policy.mentor, "mentor"),
        (policy.planner, "planner"),
        (policy.proxy, "replies"),
        (policy.opening, "opening"),
        (policy.opening == "response", "response"),
        (policy.uses_movement, "movement"),
    ]:
        if enabled:
            required.add(MODELS / f"{model}.npy")
    return required


def catalog(include_missing=False):
    for group, names in GROUPS.items():
        for name in names:
            policy = BOTS[name]
            files = requirements(policy)
            missing = sorted(
                "pass-4 BI bundle" if path == BUNDLE else path.name
                for path in files
                if not path.is_file()
            )
            if include_missing or not missing:
                yield {
                    "name": name,
                    "group": group,
                    "search": bool(getattr(policy, "uses_search", False)),
                    "requires_bi": BUNDLE in files,
                    "missing": missing,
                }


def installed():
    groups = {}
    for bot in catalog():
        groups.setdefault(bot["group"], []).append(bot["name"])
    return groups
