"""Use independent next-market forecasts to reduce full-game sampling noise."""

import math
from dataclasses import dataclass

import numpy as np

from .planning import FrozenPlans
from .search import STRIDE, audit_draws


@dataclass(frozen=True)
class Control:
    """Choose one cheap forecast policy before looking at the audit outcomes."""

    extra: int
    opponents: str = "sprint"
    generation: int | None = None
    calibration: tuple = ()

    def __post_init__(self):
        if not isinstance(self.extra, int) or not 1 <= self.extra < 2**32:
            raise ValueError("Expected a positive 32-bit number of extra forecasts")
        if self.opponents not in ("sprint", "checklist", "bi"):
            raise ValueError("Unknown control policy")

    def estimate(self, game, actions, draws, seed, workers, lineup):
        n = draws.shape[1]
        positions = (
            [(root, [a]) for root, a in lineup.positions(game, actions)]
            if isinstance(lineup, FrozenPlans)
            else [(game, actions)]
        )

        def predict(block):
            rows = [
                audit_draws(
                    root,
                    choices,
                    n,
                    depth=1,
                    seed=(int(seed) + block * n * STRIDE) % (1 << 64),
                    workers=workers,
                    bi=self.opponents == "bi",
                    checklist=self.opponents == "checklist",
                    generation=self.generation,
                    calibration=self.calibration,
                )
                for root, choices in positions
            ]
            forecast = np.concatenate(rows)
            # Apply the same fixed imputation to paired and extra proxies.
            # Unresolved full settlements are bounded separately below.
            forecast[forecast < 0] = 0.5
            return forecast

        paired = predict(0)
        extra = np.zeros_like(paired, dtype=float)
        for block in range(1, self.extra + 1):
            extra += predict(block)
        return summarize(draws, paired, extra / self.extra, self.extra)


def _radius(d, width, comparisons):
    """Simultaneous one-sided empirical Bernstein bound for paired differences.

    Scale by the known range width. Predict each observation by the past
    mean (initially zero). For residual x in [-1,1] and 0 < f < 1,
    exp(f*x - (-log(1-f)-f)*x*x) <= 1 + f*x. Centering the linear term
    at the true mean therefore gives a nonnegative supermartingale.
    Mix fixed stakes and split the error across comparisons and tails.
    """
    n = len(d)
    prior = np.zeros(n)
    prior[1:] = np.cumsum(d[:-1]) / np.arange(1, n)
    variation = np.square((d - prior) / width).sum()
    stakes = 0.9 * 0.5 ** np.arange(14)
    penalty = (-np.log1p(-stakes) - stakes) * variation
    threshold = math.log(40 * comparisons * len(stakes))
    lo, hi = 0.0, width
    for _ in range(36):
        delta = (lo + hi) / 2
        if np.logaddexp.reduce(stakes * (n * delta / width) - penalty) >= threshold:
            hi = delta
        else:
            lo = delta
    return hi


def summarize(draws, paired, extra_mean, extra):
    """Correct each full draw Y by K/(K+1) times (mean(C_extra) - C_paired).

    The control term has expectation zero even for a biased model. Its
    coefficient is fixed in advance, with no fitting on the scored outcomes.
    Do not clip the corrected observations or their means to [0,1].
    """
    if (
        draws.ndim != 2
        or not len(draws)
        or draws.shape[1] < 2
        or paired.shape != draws.shape
        or extra_mean.shape != draws.shape
        or extra < 1
        or not np.all(np.isfinite(draws) & (draws <= 1))
        or not np.all((paired >= 0) & (paired <= 1))
        or not np.all((extra_mean >= 0) & (extra_mean <= 1))
    ):
        raise ValueError("Expected aligned bounded full draws and forecasts")
    beta = extra / (extra + 1)
    raw = np.maximum(0, draws).astype(float)
    low = raw + beta * (extra_mean.astype(float) - paired)
    high = low + (draws < 0)
    width = 2 + 4 * beta
    n = draws.shape[1]

    def se(x):
        return float(x.std(ddof=1) / math.sqrt(n))

    def ratio(estimate, baseline):
        return (estimate / baseline) ** 2 if baseline else None

    result = []
    for i, row in enumerate(low):
        complete = (draws[i] >= 0).all()
        resolved = complete and (draws[0] >= 0).all()
        raw_se = se(raw[i]) if complete else None
        adjusted_se = se(row) if complete else None
        paired_se = se(row - low[0]) if resolved else None
        baseline = se(raw[i] - raw[0]) if resolved else None
        if i:
            worst, best = row - high[0], high[i] - low[0]
            m = len(draws) - 1
            left = float(worst.mean()) - _radius(worst, width, m)
            right = float(best.mean()) + _radius(best, width, m)
            interval = np.clip([left, right], -1, 1).tolist()
        else:
            interval = [0.0, 0.0]
        result.append(
            {
                "win": float(row.mean()),
                "upper": float(high[i].mean()),
                "raw_se": raw_se,
                "se": adjusted_se,
                "variance_ratio": ratio(adjusted_se, raw_se),
                "difference": float((row - low[0]).mean())
                if resolved or not i
                else None,
                "paired_se": paired_se,
                "paired_variance_ratio": ratio(paired_se, baseline),
                "simultaneous_ci95": interval,
            }
        )
    return result
