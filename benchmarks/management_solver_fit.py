"""Fit the management decision list and horse order from solve-management shards, and emit SolverRules.roc.

fit:  python3 benchmarks/management_solver_fit.py fit (SHARD | RAW_DIR --run NAME...)... [--out FIT_JSON]
emit: python3 benchmarks/management_solver_fit.py emit [--fit FIT_JSON] --out engine/SolverRules.roc

A directory is read only through its `--run` shards (e.g. `--run r1` reads r1-*.jsonl.gz), because label and
calibrate write every run of one binary into the same raw directory.

Every gain is in percentage points of P(win) against the checklist successor of the same state, computed from
the paired per-trial block-A vectors ('0'-'6' utility sixths, 'x' frontier). A frontier trial scores 0, as in
the solver's own selection and in the tournaments; frontier counts are reported separately.
"""

import argparse
import functools
import gzip
import json
import math
import random
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_FIT = ROOT / "benchmarks/management-solver/fit.json"
FOLDS = 5
MAX_DEPTH = 3
MAX_LIST = 3
PRUNE_PP = [0.0, 0.05, 0.1, 0.25, 0.5]
QUANTILES = 9
TRAINING_SEEDS = (1_000_000_000, 2_000_000_000)
# Feature names as written by Features.of; the exploratory tables need them.
CASH, RANK, OWN_3YO, OWN_4YO = "cash", "rank", "sound_3yo", "sound_4yo"
CASH_BANDS = [2000, 5000, 10000, 20000, 50000]
# Horse macros: which horse purchases qualify, and the cash the macro keeps after buying (Macros.roc).
HORSE_MACROS = {
    "h3": (lambda b: b["age"] == 3, 1000),
    "h4": (lambda b: b["age"] == 4, 1500),
    "winner": (lambda b: b["wins"] >= 1, 0),
}
# Macros the fitter derives from a state's successors (Macros.roc), so shards written before they existed are valued
# too. Neither depends on the horse order: a loan's purpose only asks whether some cover horse is affordable.
DERIVED_MACROS = ("company", "borrow_company")
COMPANIES = ("Trainer", "Stable")  # Macros.company, in preference order
COVER = ((3, 6, 1000), (4, 8, 1500))  # Macros.cover: (age, last race, cash kept)
REPAY_RESERVE = 2000  # Macros.repay


@functools.lru_cache(maxsize=None)
def horse_table(path=ROOT / "engine/HorseData.roc"):
    """(name, age, purchase) per horse id, read from HorseData.all."""
    ages = {"Two": 2, "Three": 3, "Four": 4, "Five": 5}
    rows = re.findall(r'name: "([^"]+)", color: \w+, lane: (\w+),.*purchase: Known\((\d+)\)', path.read_text())
    assert len(rows) == 20, "HorseData.all should list 20 horses with known prices"
    return [(name, ages[lane], int(price)) for name, lane, price in rows]


def horse_value(purchase, wins):
    """HorseData.value: the price of a horse with `wins` wins."""
    if wins > 5 or (wins == 5 and purchase == 15000):
        raise ValueError(f"no known value for a {purchase} kr. horse with {wins} wins")
    return 5 * purchase if wins == 5 and purchase in (2000, 10000) else (1 + wins) * purchase


@functools.lru_cache(maxsize=None)
def economy_table(path=ROOT / "engine/Economy.roc"):
    """(Economy.debts, Economy.company_price by company name)."""
    text = path.read_text()
    debts = [int(d) for d in re.search(r"\bdebts = \[([\d, ]+)\]", text).group(1).split(",")]
    block = re.search(r"company_price = \|c\| match c \{(.*?)\}", text, re.S).group(1)
    prices = {name.strip(): int(price) for names, price in re.findall(r"([\w |]+) => (\d+)", block)
              for name in names.split("|")}
    return debts, prices


def derived_macros(j):
    """Successor ids of DERIVED_MACROS in solve-management line j, from its successor codes and features:
    company buys the Trainer, else the Stable, then repays keeping 2,000; borrow_company borrows one step and then buys
    the Trainer, else the Stable, unless the loan is what makes a cover horse affordable (borrow_h's case)."""
    f = j["features"]
    debts, prices = economy_table()
    horses = {name: (age, purchase) for name, age, purchase in horse_table()}

    def end(moves):
        """A plan's end state: the final debt and the cards traded. Borrowing and repaying move cash by exactly the
        debt change, so this identifies the successor even when its canonical code orders the moves differently
        (e.g. 'L|R:2000' for 'R:2000'). None when the plan borrows beyond the ladder."""
        debt, cards = f["debt"], []
        for m in moves:
            if m == "L":
                row = debts.index(debt) + 1
                if row == len(debts):
                    return None
                debt = debts[row]
            elif m.startswith("R:"):
                debt = int(m[2:])
            else:
                cards.append(m)
        return debt, tuple(sorted(cards))

    codes = [s["code"].split("|") if s["code"] else [] for s in j["succ"]]
    ids = {}
    for s, moves in zip(j["succ"], codes):
        key = end(moves)
        ids[key] = None if key in ids else s["id"]

    def legal(moves):
        return end(moves) in ids

    def successor(moves):
        i = ids[end(moves)]
        if i is None:
            raise ValueError(f"state g={j['g']} race={j['race']}: two successors end like {moves}")
        return i

    horse_buys = {m for moves in codes for m in moves if m.startswith("B:H:")}

    def horse_price(card):
        _, _, name, _, wins = card.split(":")
        value = horse_value(horses[name][1], int(wins))
        return value // 2 if f["agency"] else value

    def cover_affordable(moves, cash):
        return any(
            f["race"] <= last and f[f"sound_{age}yo"] == 0 and any(
                horses[card.split(":")[2]][0] == age and legal(moves + [card]) and cash - horse_price(card) >= reserve
                for card in horse_buys)
            for age, last, reserve in COVER)

    def repay(cash, debt):
        return [f"R:{row}" for row in debts if row < debt and cash - (debt - row) >= REPAY_RESERVE][:1]

    out = {}
    company = next((c for c in COMPANIES if legal([f"B:C:{c}"])), None)
    if company:
        out["company"] = successor([f"B:C:{company}"] + repay(f["cash"] - prices[company], f["debt"]))
    if legal(["L"]):
        loan = end(["L"])[0] - f["debt"]
        if cover_affordable([], f["cash"]) or not cover_affordable(["L"], f["cash"] + loan):
            company = next((c for c in COMPANIES if legal(["L", f"B:C:{c}"])), None)
            if company:
                out["borrow_company"] = successor(["L", f"B:C:{company}"])
    return out


class Vec:
    """A per-trial utility vector, summed: a frontier trial ('x') scores 0."""

    __slots__ = ("total", "n", "frontiers")

    def __init__(self, a):
        self.n = len(a)
        self.frontiers = a.count("x")
        self.total = sum(int(c) * a.count(c) for c in "123456")


def pair_gain(x, y):
    """Mean of x - y over the trials of both (same streams), in pp."""
    assert x.n == y.n, "paired vectors must have the same trials"
    return (x.total - y.total) * 100 / (6 * x.n) if x.n else 0.0


def moves(code):
    """A plan code as its move multiset: canonical codes list a plan's moves in Economy.unique's order, not in the
    order a macro plays them, so plans are compared by the moves they contain."""
    return tuple(sorted(code.split("|"))) if code else ()


class State:
    __slots__ = ("g", "perm", "race", "seat", "features", "succ", "by_moves", "base_macros", "macros", "horse_buys",
                 "checklist", "online", "explored", "decided", "gain", "wealth")

    def __init__(self, j):
        self.g, self.perm, self.race, self.seat = j["g"], j["perm"], j["race"], j["seat"]
        self.features = j["features"]
        self.explored, self.decided = j["explored"], j["decided"]
        self.succ = {}
        self.by_moves = {}
        for s in j["succ"]:
            self.succ[s["id"]] = (Vec(s["a"]), int(s.get("w", 0)), s["code"])
            self.by_moves[moves(s["code"])] = s["id"]
        self.base_macros = dict(j["macros"])
        derived = derived_macros(j)
        for m in DERIVED_MACROS:
            if m in self.base_macros and self.base_macros[m] != derived.get(m):
                raise ValueError(f"state g={self.g} race={self.race} seat={self.seat}: the solver's {m} successor "
                                 f"{self.base_macros[m]} is not the derived {derived.get(m)}")
        self.base_macros.update(derived)
        self.macros = dict(self.base_macros)
        self.horse_buys = j["horse_buys"]
        self.checklist = self.macros["checklist"]
        self.online = j.get("online")
        self.gain = {}
        self.wealth = {}

    def vec(self, i):
        return self.succ[i][0]

    def apply_order(self, order):
        """Point the horse macros at their plan under horse preference `order`, then recompute the gains."""
        self.macros = dict(self.base_macros)
        remap_horse_macros(self, order)
        self.set_gains()

    def set_gains(self):
        base_vec, base_w, _ = self.succ[self.checklist]
        n = base_vec.n or 1
        self.gain, self.wealth = {}, {}
        for m, i in self.macros.items():
            v, w, _ = self.succ[i]
            self.gain[m] = 0.0 if i == self.checklist else pair_gain(v, base_vec)
            self.wealth[m] = (w - base_w) / (6 * n)


def parse_line(line):
    j = json.loads(line)
    return None if "error" in j else State(j)


def load(paths, runs=()):
    """States of the given shard files, and of each directory's shards of the given runs. Refuses states outside
    the training seed range and repeated (g, race, seat) states, so calibration or relabelled runs cannot mix in."""
    files = []
    for p in map(Path, paths):
        if not p.is_dir():
            files.append(p)
            continue
        if not runs:
            raise SystemExit(f"{p} is a directory: name the runs to read with --run")
        for run in runs:
            found = sorted(p.glob(f"{run}-*.jsonl.gz"))
            if not found:
                raise SystemExit(f"{p} has no shards of run {run}")
            files += found
    states, errors, seen = [], 0, set()
    for f in files:
        opener = gzip.open if f.suffix == ".gz" else open
        with opener(f, "rt") as h:
            for line in h:
                if line.strip():
                    s = parse_line(line)
                    if s is None:
                        errors += 1
                        continue
                    if not TRAINING_SEEDS[0] <= s.g < TRAINING_SEEDS[1]:
                        raise SystemExit(f"{f}: game {s.g} is outside the training range {TRAINING_SEEDS}")
                    key = (s.g, s.race, s.seat)
                    if key in seen:
                        raise SystemExit(f"{f}: state (g, race, seat) = {key} appears twice")
                    seen.add(key)
                    states.append(s)
    return states, errors, [str(f) for f in files]


def is_test(s):
    return s.perm % 4 == 3


def fold(s):
    return s.g % FOLDS


# ---------------------------------------------------------------- statistics


def cluster_bootstrap(rows, stat, reps, seed, level=0.95):
    """rows: (cluster, tuple of numbers). stat maps the summed tuple to the estimate (None when undefined)."""
    width = len(rows[0][1]) if rows else 0
    by = {}
    for c, t in rows:
        acc = by.setdefault(c, [0.0] * width)
        for k, x in enumerate(t):
            acc[k] += x
    clusters = list(by.values())
    if not clusters:
        return {"estimate": None, "lo": None, "hi": None, "n": 0, "clusters": 0}
    total = [sum(c[k] for c in clusters) for k in range(width)]
    rng = random.Random(seed)
    draws = []
    for _ in range(reps):
        acc = [0.0] * width
        for c in rng.choices(clusters, k=len(clusters)):
            for k in range(width):
                acc[k] += c[k]
        v = stat(acc)
        if v is not None:
            draws.append(v)
    draws.sort()
    tail = (1 - level) / 2
    pick = lambda q: draws[min(len(draws) - 1, int(q * len(draws)))] if draws else None
    return {"estimate": stat(total), "lo": pick(tail), "hi": pick(1 - tail), "n": len(rows), "clusters": len(clusters)}


def ratio(t):
    return t[0] / t[1] if t[1] else None


def mean_ci(rows, reps, seed):
    """rows: (cluster, value)."""
    return cluster_bootstrap([(c, (v, 1.0)) for c, v in rows], ratio, reps, seed)


def cluster_test(rows):
    """Cluster-robust mean, SE and two-sided normal p-value; rows: (cluster, value)."""
    by = {}
    for c, v in rows:
        acc = by.setdefault(c, [0.0, 0])
        acc[0] += v
        acc[1] += 1
    n = sum(a[1] for a in by.values())
    if n == 0:
        return {"n": 0, "mean": None, "se": None, "p": 1.0}
    mu = sum(a[0] for a in by.values()) / n
    k = len(by)
    if k < 2:
        return {"n": n, "mean": mu, "se": None, "p": 1.0}
    se = math.sqrt(k / (k - 1) * sum((a[0] - mu * a[1]) ** 2 for a in by.values())) / n
    p = 1.0 if se == 0 else math.erfc(abs(mu / se) / math.sqrt(2))
    return {"n": n, "mean": mu, "se": se, "p": p}


def bh(ps):
    """Benjamini-Hochberg q-values in input order."""
    order = sorted(range(len(ps)), key=lambda i: ps[i])
    q = [0.0] * len(ps)
    running = 1.0
    for rank in range(len(ps), 0, -1):
        i = order[rank - 1]
        running = min(running, ps[i] * len(ps) / rank)
        q[i] = running
    return q


# ---------------------------------------------------------------- horse order


def horse_token(move, by_name):
    """(id, age, wins) when move is a horse buy 'B:H:<name>:<age>:<wins>'."""
    parts = move.split(":")
    if len(parts) != 5 or parts[:2] != ["B", "H"]:
        return None
    hid = by_name[parts[2]]
    return hid, int(parts[3]), int(parts[4])


def horse_pairs(states, horses):
    """Paired A-gain of 'buy h' over 'buy h2' for plans identical apart from the bought horse (same age)."""
    by_name = {name: i for i, (name, _, _) in enumerate(horses)}
    obs = {}
    for s in states:
        groups = {}
        for plan, i in s.by_moves.items():
            buys = [(m, horse_token(m, by_name)) for m in plan]
            buys = [(m, t) for m, t in buys if t]
            if len(buys) != 1:
                continue
            move, (hid, age, _) = buys[0]
            assert horses[hid][1] == age, f"move code age disagrees with HorseData for {move}"
            template = tuple(sorted([m for m in plan if m != move] + [f"B:H:{age}"]))
            groups.setdefault(template, []).append((hid, i))
        for members in groups.values():
            for a in range(len(members)):
                for b in range(a + 1, len(members)):
                    (h, i), (h2, i2) = sorted([members[a], members[b]])
                    obs.setdefault((h, h2), []).append((s.g, pair_gain(s.vec(i), s.vec(i2))))
    return obs


def learn_horse_order(states, horses, reps, seed):
    obs = horse_pairs(states, horses)
    pairs = {}
    for (h, h2), rows in sorted(obs.items()):
        pairs[(h, h2)] = mean_ci(rows, reps, seed + 31 * h + h2)
    order, by_age = [], {}
    for age in sorted({a for _, a, _ in horses}):
        ids = [i for i, (_, a, _) in enumerate(horses) if a == age]

        def vs(h, h2):
            if (h, h2) in pairs:
                return pairs[(h, h2)]
            c = pairs.get((h2, h))
            return c and {"estimate": -c["estimate"], "lo": -c["hi"], "hi": -c["lo"]}

        score = {}
        for h in ids:
            gains = [vs(h, h2)["estimate"] for h2 in ids if h2 != h and vs(h, h2)]
            if gains:
                score[h] = sum(gains) / len(gains)
        ranked = sorted(score, key=lambda h: (-score[h], h))
        blocks = [[]]
        for up, down in zip([None] + ranked, ranked):
            c = up is not None and vs(up, down)
            if c and c["lo"] > 0:
                blocks.append([])
            blocks[-1].append(down)
        blocks.append([h for h in ids if h not in score])
        age_order = [h for block in blocks for h in sorted(block)]
        order += age_order
        by_age[str(age)] = {"order": age_order, "score_pp": {horses[h][0]: score[h] for h in score}}
    table = [
        {"a": horses[h][0], "b": horses[h2][0], "gain_pp": c["estimate"], "lo": c["lo"], "hi": c["hi"],
         "n": c["n"], "games": c["clusters"]}
        for (h, h2), c in pairs.items()
    ]
    return order, by_age, table


def remap_horse_macros(s, order):
    """Point h3/h4/winner at the plan the macro plays under `order`: the first qualifying horse purchase in that
    order that keeps the macro's reserve, followed by S. The solver emits every horse purchase's cash after the
    buy (agency price included) and the successor of 'buy it, then S', so this is exact."""
    rank = {h: k for k, h in enumerate(order)}
    for m, (qualifies, reserve) in HORSE_MACROS.items():
        if m not in s.macros:
            continue
        fits = [b for b in s.horse_buys if qualifies(b) and b["cash_after"] >= reserve]
        assert fits, f"state g={s.g} race={s.race}: macro {m} applies but no horse purchase qualifies"
        s.macros[m] = min(fits, key=lambda b: rank[b["horse"]])["succ"]


# ---------------------------------------------------------------- decision tree


def candidates(states):
    names = sorted({m for s in states for m in s.gain} - {"checklist"})
    return names


def pattern_sums(states, names):
    sums = {}
    for s in states:
        key = tuple(m in s.gain for m in names)
        row = sums.setdefault(key, [0.0] * len(names))
        for k, m in enumerate(names):
            if key[k]:
                row[k] += s.gain[m]
    return sums


def greedy_list(sums, names):
    """Up to MAX_LIST macros, each chosen for its gain on the states no earlier macro applies to."""
    remaining = list(sums.items())
    chosen, total = [], 0.0
    while len(chosen) < MAX_LIST and remaining:
        best, best_v = None, 1e-9
        for k in range(len(names)):
            if k in chosen:
                continue
            v = sum(row[k] for key, row in remaining if key[k])
            if v > best_v:
                best, best_v = k, v
        if best is None:
            break
        chosen.append(best)
        total += best_v
        remaining = [(key, row) for key, row in remaining if not key[best]]
    return [names[k] for k in chosen], total


def list_macro(gain, macro_list):
    """The first applicable macro of the list; checklist always applies."""
    return next((m for m in macro_list if m in gain), "checklist")


def list_gain(gain, macro_list):
    return gain.get(list_macro(gain, macro_list), 0.0)


def thresholds(values):
    distinct = sorted(set(values))
    if len(distinct) <= QUANTILES + 1:
        return distinct[:-1]
    picks = {distinct[0]}
    ordered = sorted(values)
    for q in range(1, QUANTILES + 1):
        picks.add(ordered[q * len(ordered) // (QUANTILES + 1)])
    return sorted(v for v in picks if v < distinct[-1])


def grow(states, names, features, depth, min_leaf):
    sums = pattern_sums(states, names)
    macro_list, value = greedy_list(sums, names)
    node = {"list": macro_list, "value": value, "n": len(states)}
    if depth == 0 or len(states) < 2 * min_leaf:
        return node
    best = None
    for f in features:
        ordered = sorted(states, key=lambda s: s.features[f])
        cuts = set(thresholds([s.features[f] for s in ordered]))
        left = {}
        right = {k: list(v) for k, v in sums.items()}
        for k, s in enumerate(ordered):
            key = tuple(m in s.gain for m in names)
            lrow = left.setdefault(key, [0.0] * len(names))
            rrow = right[key]
            for j, m in enumerate(names):
                if key[j]:
                    lrow[j] += s.gain[m]
                    rrow[j] -= s.gain[m]
            t = s.features[f]
            if t not in cuts or (k + 1 < len(ordered) and ordered[k + 1].features[f] == t):
                continue
            if k + 1 < min_leaf or len(ordered) - k - 1 < min_leaf:
                continue
            v = greedy_list(left, names)[1] + greedy_list(right, names)[1]
            if best is None or v > best[0] + 1e-9:
                best = (v, f, t)
    if best is None or best[0] <= value + 1e-9:
        return node
    _, f, t = best
    node["feature"], node["threshold"] = f, t
    node["le"] = grow([s for s in states if s.features[f] <= t], names, features, depth - 1, min_leaf)
    node["gt"] = grow([s for s in states if s.features[f] > t], names, features, depth - 1, min_leaf)
    return node


def prune(node, depth, prune_pp):
    """Cut below `depth`; collapse splits that gain under prune_pp per state or do not change the decision."""
    leaf = {"list": node["list"], "value": node["value"], "n": node["n"]}
    if "feature" not in node or depth == 0:
        return leaf
    le, gt = prune(node["le"], depth - 1, prune_pp), prune(node["gt"], depth - 1, prune_pp)
    if "feature" not in le and "feature" not in gt:
        if le["list"] == gt["list"]:
            return {"list": le["list"], "value": le["value"] + gt["value"], "n": node["n"]}
        if le["value"] + gt["value"] - node["value"] < prune_pp * node["n"]:
            return leaf
    return {**leaf, "feature": node["feature"], "threshold": node["threshold"], "le": le, "gt": gt}


def route(node, features):
    while "feature" in node:
        node = node["le"] if features[node["feature"]] <= node["threshold"] else node["gt"]
    return node


def leaves(node, path=()):
    if "feature" not in node:
        return [(path, node)]
    f, t = node["feature"], node["threshold"]
    return leaves(node["le"], path + ((f, "<=", t),)) + leaves(node["gt"], path + ((f, ">", t),))


def cross_validate(states, names, features, min_leaf, horses, reps, seed):
    """Out-of-fold gains per configuration, simplest first: checklist only (depth None), then each depth with
    pruning from strongest to none. Each fold's horse order is learned from the other folds only, and both its
    training states and its held-out states are valued under that order. Selects the simplest configuration whose
    mean is within one paired cluster-robust SE of the best (the one-SE rule), so noise-level improvements do not
    buy extra rules. Leaves every state's gains under the last fold's order; the caller re-applies its own."""
    full, oof = {}, {}
    for k in range(FOLDS):
        train = [s for s in states if fold(s) != k]
        order = learn_horse_order(train, horses, reps, seed + k)[0]
        for s in states:
            s.apply_order(order)
        full[k] = grow(train, names, features, MAX_DEPTH, min_leaf)
        oof.update({id(s): dict(s.gain) for s in states if fold(s) == k})
    results = [{"depth": None, "prune_pp": None, "rows": [(s.g, 0.0) for s in states]}]
    for depth in range(MAX_DEPTH + 1):
        for pp in reversed(PRUNE_PP):
            trees = {k: prune(t, depth, pp) for k, t in full.items()}
            rows = [(s.g, list_gain(oof[id(s)], route(trees[fold(s)], s.features)["list"])) for s in states]
            results.append({"depth": depth, "prune_pp": pp, "rows": rows})
    for r in results:
        r.update(cluster_test(r["rows"]))
    best = max(results, key=lambda r: r["mean"])
    selected = None
    for r in results:
        diff = cluster_test([(c, b - v) for (c, b), (_, v) in zip(best["rows"], r["rows"])])
        r["se_vs_best"] = diff["se"]
        if selected is None and diff["mean"] <= (diff["se"] or 0.0):
            selected = r
    return selected, results


# ---------------------------------------------------------------- tables


def macro_table(states, group):
    """Per group x macro: mean gain_A with cluster-robust p, applicability, per-state-best share."""
    totals, gains, best = {}, {}, {}
    for s in states:
        key = group(s)
        if key is None:
            continue
        totals[key] = totals.get(key, 0) + 1
        top = max((s.gain[m], s.wealth[m]) for m in s.gain)
        winners = [m for m in s.gain if (s.gain[m], s.wealth[m]) == top]
        for m in s.gain:
            gains.setdefault((key, m), []).append((s.g, s.gain[m]))
            if m in winners:
                best[(key, m)] = best.get((key, m), 0.0) + 1 / len(winners)
    rows = []
    for (key, m), obs in sorted(gains.items()):
        t = cluster_test(obs)
        rows.append({"group": key, "macro": m, "mean_gain_pp": t["mean"], "se_pp": t["se"], "p": t["p"],
                     "applicable": len(obs) / totals[key], "best_share": best.get((key, m), 0.0) / totals[key],
                     "n": len(obs)})
    for r, q in zip(rows, bh([r["p"] for r in rows])):
        r["q"] = q
    return rows


def cash_band(s):
    cash = s.features[CASH]
    lo = max([0] + [b for b in CASH_BANDS if b <= cash])
    hi = next((b for b in CASH_BANDS if b > cash), None)
    return f"{lo}-{hi - 1}" if hi else f">={lo}"


def feature_table(states, name, group):
    missing = [s for s in states if name not in s.features]
    if missing:
        raise SystemExit(f"feature {name!r} is missing (e.g. g={missing[0].g}); Features.of names have changed")
    return macro_table(states, group)


def second_action_table(states):
    """A macro plan 'F and R:<row>' against 'F' alone, matched by move multiset, per macro."""
    obs = {}
    for s in states:
        for m, i in s.macros.items():
            plan = moves(s.succ[i][2])
            repays = [x for x in plan if x.startswith("R:")]
            if len(plan) == 2 and len(repays) == 1:
                alone = tuple(x for x in plan if x != repays[0])
                if alone in s.by_moves:
                    obs.setdefault(m, []).append((s.g, pair_gain(s.vec(i), s.vec(s.by_moves[alone]))))
    rows = [{"macro": m, **cluster_test(o)} for m, o in sorted(obs.items())]
    for r, q in zip(rows, bh([r["p"] for r in rows])):
        r["q"] = q
    return rows


# ---------------------------------------------------------------- held-out evaluation


def c_gain(s, i):
    """C-block gain of successor i over the checklist successor (the solver always plays checklist's on C), or
    None when C did not play i."""
    vec = s.online["c"]["vec"]
    assert str(s.checklist) in vec, f"state g={s.g} race={s.race}: C lacks the checklist successor"
    return pair_gain(Vec(vec[str(i)]), Vec(vec[str(s.checklist)])) if str(i) in vec else None


def heldout(test, tree, reps, seed):
    rows = [(s, list_macro(s.gain, route(tree, s.features)["list"])) for s in test]
    out = {
        "states": len(rows),
        "mean_gain_pp_by_game": mean_ci([(s.g, s.gain.get(m, 0.0)) for s, m in rows], reps, seed),
        "mean_gain_pp_by_perm": mean_ci([(s.perm, s.gain.get(m, 0.0)) for s, m in rows], reps, seed + 1),
    }
    # v: the fitted list's A-gain; c: the online best's C-gain. Their difference mixes two independent blocks, so
    # only its mean is meaningful. The regret distribution uses the states where C also played the fitted
    # successor, so both terms come from the same C trials (exactly 0 when the fitted plan is the online best).
    online = [(s, s.gain.get(m, 0.0), c_gain(s, s.online["best"]), c_gain(s, s.macros[m])) for s, m in rows
              if s.online]
    same = sorted(c - f for _, _, c, f in online if f is not None)
    out["online"] = {
        "states": len(online),
        "online_best_c_gain_pp": mean_ci([(s.g, c) for s, _, c, _ in online], reps, seed + 2),
        "fitted_gain_pp": mean_ci([(s.g, v) for s, v, _, _ in online], reps, seed + 3),
        "retention": cluster_bootstrap([(s.g, (v, c)) for s, v, c, _ in online], ratio, reps, seed + 4),
        "regret_pp": {
            "mean": mean_ci([(s.g, c - v) for s, v, c, _ in online], reps, seed + 5),
            "same_block_states": len(same),
            "same_block_note": "quantiles over states whose fitted successor C also played (best, policy, "
                               "checklist or pass), regret = C(best) - C(fitted); a selected subset",
            "same_block_p50": same[len(same) // 2] if same else None,
            "same_block_p90": same[int(0.9 * (len(same) - 1))] if same else None,
            "same_block_share_le_1pp": sum(r <= 1 for r in same) / len(same) if same else None,
        },
    }
    return out


def describe_leaves(tree, train, test, reps, seed):
    out = []
    for k, (path, leaf) in enumerate(leaves(tree)):
        mine = lambda s: route(tree, s.features) is leaf
        tr = [s for s in train if mine(s)]
        te = [(s.g, list_gain(s.gain, leaf["list"])) for s in test if mine(s)]
        out.append({
            "path": [list(p) for p in path], "list": leaf["list"] + ["checklist"],
            "train_states": len(tr),
            "train_gain_pp": sum(list_gain(s.gain, leaf["list"]) for s in tr) / max(1, len(tr)),
            "test_gain_pp": mean_ci(te, reps, seed + k),
        })
    return out


# ---------------------------------------------------------------- fit


def strip(node):
    """The tree as stored and emitted: decisions only."""
    if "feature" not in node:
        return {"list": node["list"]}
    return {"feature": node["feature"], "threshold": node["threshold"], "le": strip(node["le"]),
            "gt": strip(node["gt"])}


def fit(states, horses, reps=2000, seed=1, min_leaf=400):
    usable = [s for s in states if not s.decided and not s.explored]
    train = [s for s in usable if not is_test(s)]
    test = [s for s in usable if is_test(s)]
    non_explored = [s for s in states if not s.explored]
    races = sorted({s.race for s in non_explored})
    decided = {str(r): sum(s.decided for s in non_explored if s.race == r) / sum(s.race == r for s in non_explored)
               for r in races}

    for s in usable:
        s.set_gains()
    names = candidates(train)
    features = sorted(train[0].features) if train else []
    best, results = cross_validate(train, names, features, min_leaf, horses, reps, seed + 300)
    order, by_age, pair_table = learn_horse_order(train, horses, reps, seed)
    for s in usable:
        s.apply_order(order)

    if best["depth"] is None:
        tree = {"list": [], "value": 0.0, "n": len(train)}
    else:
        tree = prune(grow(train, names, features, MAX_DEPTH, min_leaf), best["depth"], best["prune_pp"])

    held = heldout(test, tree, reps, seed + 200)
    tables = {
        "race_x_macro": macro_table(train, lambda s: s.race),
        "cash_band_x_macro": feature_table(train, CASH, cash_band),
        "rank_x_macro": feature_table(train, RANK, lambda s: s.features[RANK]),
        "owns_3yo_x_macro": feature_table(train, OWN_3YO, lambda s: s.features[OWN_3YO] > 0),
        "owns_4yo_x_macro": feature_table(train, OWN_4YO, lambda s: s.features[OWN_4YO] > 0),
        "second_action": second_action_table(train),
    }
    return {
        "counts": {"states": len(states), "explored": sum(s.explored for s in states),
                   "decided": sum(s.decided for s in states), "train": len(train), "test": len(test),
                   "frontier_vectors": sum(v.frontiers > 0 for s in usable for v, _, _ in s.succ.values()),
                   "frontier_trials": sum(v.frontiers for s in usable for v, _, _ in s.succ.values())},
        "decided_share_by_race": decided,
        "horse_order": {"order": order, "names": [horses[h][0] for h in order], "inventory": order == sorted(order),
                        "by_age": by_age, "pairs": pair_table},
        "macros": names,
        "features": features,
        "cv": {
            "folds": FOLDS, "min_leaf": min_leaf,
            "configs": [{k: r[k] for k in ("depth", "prune_pp", "mean", "se", "se_vs_best", "n")} for r in results],
            "selected": {"depth": best["depth"], "prune_pp": best["prune_pp"]},
            "selected_oof_gain_pp": mean_ci(best["rows"], reps, seed + 7),
        },
        "rules": strip(tree),
        "leaves": describe_leaves(tree, train, test, reps, seed + 100),
        "heldout": held,
        "gate_heldout_gain_positive": all(
            (held[k]["lo"] or 0) > 0 for k in ("mean_gain_pp_by_game", "mean_gain_pp_by_perm")),
        "tables": tables,
    }


# ---------------------------------------------------------------- codegen


def roc_list(names):
    return "[" + ", ".join(f'"{n}"' for n in names) + "]"


def roc_tree(node, indent):
    pad = "\t" * indent
    if "feature" not in node:
        return [pad + roc_list(node["list"] + ["checklist"])]
    return (
        [f'{pad}if feature(features, "{node["feature"]}") <= {node["threshold"]} {{']
        + roc_tree(node["le"], indent + 1)
        + [pad + "} else {"]
        + roc_tree(node["gt"], indent + 1)
        + [pad + "}"]
    )


def leaf_example(path, used):
    """A value for every feature the rules use that lands in this leaf: its upper bound, else just above its lower
    bound, else 0 when the path does not test it."""
    lo, hi = {}, {}
    for f, op, t in path:
        if op == "<=":
            hi[f] = min(hi.get(f, t), t)
        else:
            lo[f] = max(lo.get(f, t), t)
    value = lambda f: hi[f] if f in hi else lo[f] + 1 if f in lo else 0
    return [(f, value(f)) for f in used]


def emit(rules, horse_order):
    used = sorted({p[0] for path, _ in leaves(rules) for p in path})
    out = ["import Features", "import Market", ""] if used else ["import Market", ""]
    out += [
        "SolverRules := {}.{",
        "\t# Generated by benchmarks/management_solver_fit.py emit from a fit; re-run it instead of editing.",
        "\t## The macro names to try, in order, at the start of the seat's turn.",
        "\tchoose : Market.World, U8, U64 -> Try(List(Str), Str)",
    ]
    if used:
        out += ["\tchoose = |world, seat, order_pos| Ok(decide(Features.of(world, seat, order_pos)?))"]
    else:
        out += ["\tchoose = |_, _, _| Ok(decide([]))"]
    out += [
        "",
        "\t## A decision list of Macros names: the first applicable is played; checklist always applies.",
        "\tdecide : List((Str, I64)) -> List(Str)",
    ]
    if used:
        body = roc_tree(rules, 1)
        out += ["\tdecide = |features| " + body[0].lstrip("\t")] + body[1:]
        out += [
            "",
            "\tfeature : List((Str, I64)), Str -> I64",
            "\tfeature = |features, name| match features.find_first(|(key, _)| key == name) {",
            "\t\tOk((_, value)) => value",
            '\t\tErr(_) => crash "SolverRules uses a feature that Features.of does not provide"',
            "\t}",
        ]
    else:
        out += ["\tdecide = |_| " + roc_list(rules["list"] + ["checklist"])]
    out += ["", "\t# Preferred horse ids (HorseData.all index); horse macros buy the first eligible one.",
            "\thorse_order : List(U64)", "\thorse_order = [" + ", ".join(map(str, horse_order)) + "]", ""]
    for path, leaf in leaves(rules):
        example = ", ".join(f'("{f}", {v})' for f, v in leaf_example(path, used))
        out.append(f"\texpect decide([{example}]) == {roc_list(leaf['list'] + ['checklist'])}")
    out.append("}")
    return "\n".join(out) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    f = sub.add_parser("fit")
    f.add_argument("shards", nargs="+", help="solve-management .jsonl[.gz] files or raw directories")
    f.add_argument("--run", action="append", default=[], help="run prefix to read from directories, e.g. r1")
    f.add_argument("--out", type=Path, default=DEFAULT_FIT)
    f.add_argument("--reps", type=int, default=2000, help="bootstrap replicates")
    f.add_argument("--seed", type=int, default=1)
    f.add_argument("--min-leaf", type=int, default=400)
    e = sub.add_parser("emit")
    e.add_argument("--fit", type=Path, default=DEFAULT_FIT)
    e.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    if args.command == "fit":
        states, errors, files = load(args.shards, args.run)
        summary = {"files": files, "error_lines": errors,
                   **fit(states, horse_table(), args.reps, args.seed, args.min_leaf)}
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(summary, indent=1) + "\n")
        h = summary["heldout"]["mean_gain_pp_by_game"]
        print(f"{len(states)} states, {errors} error lines; held-out gain {h['estimate']} pp [{h['lo']}, {h['hi']}]"
              f" by game; gate {'passed' if summary['gate_heldout_gain_positive'] else 'FAILED'}")
    else:
        fitted = json.loads(args.fit.read_text())
        args.out.write_text(emit(fitted["rules"], fitted["horse_order"]["order"]))


if __name__ == "__main__":
    main()
