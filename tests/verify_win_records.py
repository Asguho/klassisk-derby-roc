"""Independent exhaustive verifier for the race-programme win-record projection."""
from collections import Counter
from math import factorial, prod

# Age and previous-win restrictions from the physical 2023 race programme.
AGES = [{2}, {2, 3, 4, 5}, {2, 3, 4, 5}, {3, 4, 5}, {2, 3, 4, 5},
        {3}, {2, 3, 4, 5}, {4}, {2, 3, 4, 5}, {2, 3, 4, 5}]
MAIDENS = {3, 5, 9}
EXPECTED = [(2, 6), (10, 111), (30, 996), (98, 7326), (228, 37841),
            (436, 140787), (1251, 643360), (2306, 2117655), (4604, 7025020),
            (10731, 23325785)]


def orbit_weight(groups):
    return prod(factorial(5) // prod(factorial(n) for n in Counter(group).values())
                for group in groups)


def enumerate_layers():
    # Canonicalize *after* changing each possible horse. The Roc
    # implementation increments only one representative per equal block.
    states = {((0, 0, 0, 0, 0),) * 4}
    for race, ages in enumerate(AGES, 1):
        following = set(states)
        for groups in states:
            for age in ages:
                i = age - 2
                counts = groups[i]
                for j, wins in enumerate(counts):
                    if (race in MAIDENS and wins > 0) or (race == 10 and wins == 0):
                        continue
                    updated = sorted(counts[:j] + (wins + 1,) + counts[j + 1:])
                    following.add(groups[:i] + (tuple(updated),) + groups[i + 1:])
        states = following
        yield len(states), sum(map(orbit_weight, states))


if __name__ == "__main__":
    layers = list(enumerate_layers())
    assert layers == EXPECTED, layers
    for race, (shapes, records) in enumerate(layers, 1):
        print(f"{race:2} {shapes:5} {records:9}")
