"""Array operations shared by the value and race networks."""

import numpy as np


def pack(params):
    return np.concatenate([p.ravel() for p in params]).astype(np.float32)


def split(weights, shapes):
    result = []
    for shape in shapes:
        n = int(np.prod(shape))
        result.append(weights[:n].reshape(shape))
        weights = weights[n:]
    if len(weights):
        raise ValueError("Extra network parameters")
    return result


class Adam:
    def __init__(self, params):
        self.params = params
        self.moment = [np.zeros_like(p) for p in params]
        self.variance = [np.zeros_like(p) for p in params]
        self.steps = 0

    def step(self, grads, rate):
        self.steps += 1
        scale = rate * np.sqrt(1 - 0.999**self.steps) / (1 - 0.9**self.steps)
        for param, g, m, v in zip(
            self.params, grads, self.moment, self.variance, strict=True
        ):
            m *= 0.9
            m += 0.1 * g
            v *= 0.999
            v += 0.001 * g * g
            param -= (scale * m) / (np.sqrt(v) + 1.0e-8)
