"""Initial economic priors and units for the policy search."""

import numpy as np


def initial():
    rows = []
    for r in range(1, 11):
        left = 11 - r
        race = [0, 2, 6, 7, 17, 10, 35, 20, 52, 30, 108][r]
        rows.append(
            [
                -min(6, 1.3 * left),
                17,
                7,
                18 if r >= 6 else 9,
                8,
                8 if r < 8 else 15,
                5,
                0.85,
                2,
                race,
                1,
                0,
                5 * left,
                5 * left + 2,
                7 * left,
                0,
                3 * left,
                min(5, left),
                0.32 if r < 10 else 0.1,
                0.04,
                2.5,
                0.14 * race,
                min(4, left),
                [0, 15, 12, 16, 24, 30, 30, 26, 22, 17, 9][r],
                1,
                4,
                3,
                min(4, left),
                1.65 if r < 7 else 0.6,
                0.55 if r < 7 else 0.15,
                0.06,
                -0.07,
            ]
        )
    return np.array(rows, np.float32)


SCALE = np.array(
    [
        3,
        8,
        6,
        8,
        5,
        6,
        5,
        0.3,
        0.9,
        12,
        3,
        3,
        10,
        10,
        12,
        4,
        6,
        1,
        0.25,
        0.12,
        3,
        8,
        1,
        10,
        0.4,
        6,
        5,
        1.4,
        1.3,
        0.65,
        0.25,
        0.075,
    ],
    np.float32,
)
