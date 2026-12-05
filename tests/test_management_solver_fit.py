"""Synthetic checks for benchmarks/management_solver_fit.py (run: python3 -m unittest tests/test_management_solver_fit.py)."""

import gzip
import json
import random
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "benchmarks"))
import management_solver_fit as fit  # noqa: E402

HORSES = fit.horse_table()
ROC = ROOT / "scripts" / "roc"
ROC_BIN = ROOT / ".toolchain" / "roc-bin" / "roc"
DERBY = ROOT / ".build" / "derby"
MACRO_FIXTURE = ROOT / "tests" / "management-macros.jsonl"


def vector(uniforms, p):
    return "".join("6" if u < p else "0" for u in uniforms)


def state_line(g, race, features, succ, macros, online=None, deal=None, horse_buys=(), seat=None):
    """One solve-management JSON line; succ is [(code, a)], ids are list positions, macros name -> id. Features the
    derived macros read default to an empty, debt-free stable."""
    deal = g % 180 if deal is None else deal
    features = {"cash": 0, "debt": 0, "agency": 0, "sound_3yo": 0, "sound_4yo": 0, **features}
    return json.dumps({
        "g": g, "game_seed": g, "deal": deal, "perm": deal // 3, "race": race,
        "seat": g % 3 if seat is None else seat, "order_pos": 0,
        "pseed": g, "explored": False, "decided": False, "features": features,
        "succ": [{"id": i, "code": c, "a": a, "w": "0", "w2": "0"} for i, (c, a) in enumerate(succ)],
        "pass": 0, "policy": macros["checklist"], "macros": macros, "horse_buys": list(horse_buys),
        "online": online,
    })


def horse_buy(horse, succ, cash_after=8000, wins=0):
    return {"horse": horse, "age": HORSES[horse][1], "wins": wins, "cash_after": cash_after, "succ": succ}


def planted_lines(n=3000, trials=64, seed=7):
    """h3 gains 5 pp when race <= 6 and no 3yo is owned, and loses 2 pp elsewhere; repay is checklist's twin.
    Codes list the repay first, as the solver's canonical codes often do."""
    rng = random.Random(seed)
    lines = []
    for k in range(n):
        g = 1_000_000_000 + k // 9
        race, own3 = rng.randint(2, 10), rng.randint(0, 1)
        effect = 0.05 if race <= 6 and own3 == 0 else -0.02
        u = [rng.random() for _ in range(trials)]
        base = 0.33
        succ = [("", vector(u, base - 0.01)), ("R:3", vector(u, base)), ("R:4|B:H:Orkan:3:0", vector(u, base + effect)),
                ("R:2", vector(u, base))]
        features = {"race": race, "sound_3yo": own3, "sound_4yo": 0, "rank": 0, "cash": rng.randrange(0, 20000),
                    "noise": rng.randrange(100)}
        online = None
        if k % 4 == 0:
            best = 2 if effect > 0 else 1
            online = {"best": best, "c": {"n": trials, "vec": {"1": succ[1][1], str(best): succ[best][1]}}}
        lines.append(state_line(g, race, features, succ, {"pass": 0, "checklist": 1, "h3": 2, "repay": 3}, online,
                                deal=rng.randrange(180), horse_buys=[horse_buy(5, 2)], seat=k % 9))
    return lines


class PlantedRule(unittest.TestCase):
    def test_tree_recovers_planted_rule(self):
        summary = fit.fit([fit.parse_line(line) for line in planted_lines()], HORSES, reps=200, min_leaf=150)
        rules = summary["rules"]
        choose = lambda race, own3: fit.route(rules, {"race": race, "sound_3yo": own3, "cash": 0, "noise": 0})["list"]
        for race in range(2, 7):
            self.assertEqual(choose(race, 0)[:1], ["h3"], race)
        for race, own3 in [(7, 0), (10, 0), (3, 1), (8, 1)]:
            self.assertNotIn("h3", choose(race, own3), (race, own3))
        held = summary["heldout"]
        self.assertTrue(summary["gate_heldout_gain_positive"])
        self.assertGreater(held["online"]["retention"]["estimate"], 0.9)
        self.assertGreater(summary["cv"]["selected"]["depth"], 1)

    def test_command_line_fit_then_emit(self):
        with tempfile.TemporaryDirectory() as tmp:
            shard = Path(tmp) / "r1-1000000000-334.jsonl.gz"
            with gzip.open(shard, "wt") as h:
                h.write("\n".join(planted_lines() + ['{"g":1,"race":2,"seat":0,"error":"No surviving stable"}']))
            script = [sys.executable, str(Path(fit.__file__))]
            with gzip.open(Path(tmp) / "cal-truth-0123abcd-2000000000-1-races2-2.jsonl.gz", "wt") as h:
                h.write(planted_lines(n=9)[0])
            out = subprocess.check_output(script + ["fit", tmp, "--run", "r1", "--out", f"{tmp}/fit.json",
                                                    "--reps", "100", "--min-leaf", "150"], text=True)
            self.assertIn("3000 states, 1 error lines", out)
            subprocess.check_call(script + ["emit", "--fit", f"{tmp}/fit.json", "--out", f"{tmp}/SolverRules.roc"])
            roc = (Path(tmp) / "SolverRules.roc").read_text()
            self.assertIn('["h3", "checklist"]', roc)
            self.assertEqual(roc.count("\texpect decide("), 3)


class PureNoise(unittest.TestCase):
    def test_cv_gain_ci_covers_zero(self):
        rng = random.Random(11)
        states = []
        for k in range(3000):
            g = 1_000_000_000 + k // 9
            features = {"race": rng.randint(2, 10), "cash": rng.randrange(20000), "x": rng.randrange(50), "rank": 0,
                        "sound_3yo": 0, "sound_4yo": 0}
            succ = [("", vector([rng.random() for _ in range(32)], 0.4)) for _ in range(5)]
            succ = [(code, a) for code, (_, a) in zip(["", "R:3", "B:S", "L", "B:C:Stable"], succ)]
            macros = {"pass": 0, "checklist": 1, "m1": 2, "m2": 3, "m3": 4}
            states.append(fit.parse_line(state_line(g, features["race"], features, succ, macros)))
        summary = fit.fit(states, HORSES, reps=300, min_leaf=150)
        oof = summary["cv"]["selected_oof_gain_pp"]
        self.assertLessEqual(oof["lo"], 0)
        self.assertGreaterEqual(oof["hi"], 0)
        for config in summary["cv"]["configs"][1:]:
            self.assertLessEqual(abs(config["mean"]), 1.96 * config["se"], config)


class ClusterBootstrap(unittest.TestCase):
    def test_coverage_near_95_percent(self):
        rng = random.Random(3)
        true_mean, covered, replicates = 1.0, 0, 200
        for rep in range(replicates):
            rows = []
            for c in range(40):
                effect = rng.gauss(0, 1)
                rows += [(c, true_mean + effect + rng.gauss(0, 2)) for _ in range(rng.randint(5, 30))]
            ci = fit.mean_ci(rows, 400, rep)
            covered += ci["lo"] <= true_mean <= ci["hi"]
        self.assertGreaterEqual(covered / replicates, 0.90)
        self.assertLessEqual(covered / replicates, 0.99)


class HorseOrder(unittest.TestCase):
    def test_preferred_horse_learned_and_macro_remapped(self):
        # Codes list the repay first, as the solver's canonical codes often do; Vitesse (7) is the best 3yo.
        rng = random.Random(5)
        states = []
        for k in range(600):
            g = 1_000_000_000 + k
            u = [rng.random() for _ in range(64)]
            succ = [("", vector(u, 0.3)), ("R:3", vector(u, 0.3)), ("R:4|B:H:Orkan:3:0", vector(u, 0.3)),
                    ("B:H:Rapid:3:0|R:4", vector(u, 0.3)), ("R:4|B:H:Vitesse:3:0", vector(u, 0.36)),
                    ("B:H:Orkan:3:0", vector(u, 0.3))]
            vitesse_cash = 900 if k == 1 else 8000
            buys = [horse_buy(5, 2), horse_buy(6, 3), horse_buy(7, 4, cash_after=vitesse_cash)]
            states.append(fit.parse_line(state_line(g, 3, {"race": 3, "cash": 9000}, succ,
                                                    {"pass": 0, "checklist": 1, "h3": 2}, horse_buys=buys)))
        order, by_age, _ = fit.learn_horse_order(states, HORSES, 200, 1)
        self.assertEqual(by_age["3"]["order"], [7, 5, 6, 8, 9])
        self.assertEqual(order[:5] + order[8:], list(range(5)) + list(range(8, 20)))
        states[0].apply_order(order)
        self.assertEqual(states[0].macros["h3"], 4)
        self.assertGreater(states[0].gain["h3"], 0)
        # Vitesse would leave less than h3's 1,000 reserve: the next preferred horse is played.
        states[1].apply_order(order)
        self.assertEqual(states[1].macros["h3"], 2)
        states[0].apply_order(list(range(20)))
        self.assertEqual(states[0].macros, states[0].base_macros)


class RealOutput(unittest.TestCase):
    """The fitter on genuine solve-management output (canonical codes, real feature names)."""

    @unittest.skipUnless(DERBY.exists(), "needs .build/derby")
    def test_fit_on_solver_output(self):
        spec = ("schedule 4 8 4 2 4 4 0 reseed\nanalysis 1\nselfplay 1000000000 4 all\ngame 0 0 strict\n"
                "policies checklist checklist checklist\ncancel-income scheduled\n"
                "invoice-order absolute\n")
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "in.txt").write_text(spec)
            text = subprocess.check_output([DERBY, "solve-management", Path(tmp) / "in.txt"], text=True)
        states = [fit.parse_line(line) for line in text.splitlines() if line.strip()]
        horse_macros = [(s, m) for s in states for m in fit.HORSE_MACROS if m in s.macros]
        self.assertTrue(any(s.succ[s.macros[m]][2].startswith("R:") for s, m in horse_macros))
        # Remapping with the solver's own horse order must reproduce its macros exactly.
        rules = (ROOT / "engine/SolverRules.roc").read_text()
        own = [int(x) for x in re.search(r"horse_order = \[([0-9, ]+)\]", rules).group(1).split(",")]
        for s in states:
            s.apply_order(own)
            self.assertEqual(s.macros, s.base_macros)
        backwards = list(range(19, -1, -1))
        for s, m in horse_macros:
            s.apply_order(backwards)
            self.assertEqual(s.succ[s.macros[m]][2].count("B:H:"), 1)
        summary = fit.fit(states, HORSES, reps=50, min_leaf=5)
        self.assertIn("race_x_macro", summary["tables"])
        self.assertIsInstance(summary["tables"]["owns_3yo_x_macro"], list)

    def test_table_features_are_written_by_features_of(self):
        written = set(re.findall(r'\("(\w+)", ', (ROOT / "engine/Features.roc").read_text()))
        for name in (fit.CASH, fit.RANK, fit.OWN_3YO, fit.OWN_4YO):
            self.assertIn(name, written)


class DerivedMacros(unittest.TestCase):
    """The Python mapping of the derived macros against Macros.roc. The fixture holds self-play states of
    `.build/derby-next solve-management` ('schedule 1 0 0 0 0 0 0 reseed', 'selfplay G N all', games from 1,500,000,000
    under checklist x3, shares/cash/horses and horses x3), keeping only the fields the mapping reads."""

    def states(self):
        return [json.loads(line) for line in MACRO_FIXTURE.read_text().splitlines()]

    def test_derived_macros_equal_the_solver(self):
        cases = set()
        for j in self.states():
            solver = {m: j["macros"][m] for m in fit.DERIVED_MACROS if m in j["macros"]}
            self.assertEqual(fit.derived_macros(j), solver, (j["g"], j["race"], j["seat"]))
            codes = {s["id"]: s["code"] for s in j["succ"]}
            for m, i in solver.items():
                moves = codes[i].split("|")
                cases.add(f"{m} buys {next(x for x in moves if x.startswith('B:C:'))[4:]}")
                if any(x.startswith("R:") for x in moves):
                    cases.add(f"{m} repays")
            if "borrow_h" in j["macros"] and {"L|B:C:Trainer", "L|B:C:Stable"} & set(codes.values()):
                cases.add("borrow_h instead of borrow_company")
            if not solver:
                cases.add("neither")
        self.assertLessEqual({"company buys Trainer", "company buys Stable", "company repays",
                              "borrow_company buys Trainer", "borrow_company buys Stable",
                              "borrow_h instead of borrow_company", "neither"}, cases)

    def test_horse_prices_equal_the_solver(self):
        for j in self.states():
            for b in j["horse_buys"]:
                _, _, purchase = HORSES[b["horse"]]
                self.assertEqual(j["features"]["cash"] - fit.horse_value(purchase, b["wins"]), b["cash_after"])

    def test_a_differing_solver_macro_is_refused(self):
        j = next(j for j in self.states() if "company" in j["macros"])
        line = dict(j, perm=0, explored=False, decided=False, online=None,
                    succ=[dict(s, a="0") for s in j["succ"]], macros=dict(j["macros"], company=0))
        with self.assertRaises(ValueError):
            fit.parse_line(json.dumps(line))
        self.assertEqual(fit.parse_line(json.dumps(dict(line, macros=j["macros"]))).base_macros, j["macros"])


class Load(unittest.TestCase):
    def write(self, folder, name, lines):
        with gzip.open(Path(folder) / name, "wt") as h:
            h.write("\n".join(lines))

    def test_directories_need_runs_and_states_are_checked(self):
        lines = planted_lines(n=18)
        with tempfile.TemporaryDirectory() as tmp:
            self.write(tmp, "r1-1000000000-2.jsonl.gz", lines)
            self.write(tmp, "cal-online-0123abcd-2000000000-1-races2-2.jsonl.gz",
                       [line.replace('"g": 1000000000', '"g": 2000000000') for line in lines[:9]])
            with self.assertRaises(SystemExit):
                fit.load([tmp])
            states, errors, files = fit.load([tmp], ["r1"])
            self.assertEqual((len(states), errors, len(files)), (18, 0, 1))
            with self.assertRaises(SystemExit):
                fit.load([tmp], ["cal-online"])
            self.write(tmp, "r2-1000000000-1.jsonl.gz", lines[:1])
            with self.assertRaises(SystemExit):
                fit.load([tmp], ["r1", "r2"])


class Gains(unittest.TestCase):
    def test_frontier_trials_score_zero(self):
        self.assertEqual(fit.pair_gain(fit.Vec("66"), fit.Vec("x6")), 50)
        self.assertEqual(fit.pair_gain(fit.Vec("x6"), fit.Vec("06")), 0)

    def test_second_action_matched_by_moves(self):
        succ = [("", "00"), ("R:2|B:C:Stable", "66"), ("B:C:Stable", "60")]
        s = fit.parse_line(state_line(1_000_000_000, 4, {"race": 4}, succ, {"pass": 0, "checklist": 0,
                                                                              "fee_company": 1}))
        s.set_gains()
        (row,) = fit.second_action_table([s])
        self.assertEqual((row["macro"], row["mean"]), ("fee_company", 50))

    def test_same_block_regret_is_zero_when_the_fit_plays_the_online_best(self):
        # The fitted list plays h3, which is also the online best and no better than checklist: the regret is 0,
        # although the A and C estimates are independent and noisy.
        rng = random.Random(9)
        states = []
        for k in range(300):
            draw = lambda n: vector([rng.random() for _ in range(n)], 0.33)
            succ = [("", draw(128)), ("R:3", draw(128)), ("B:H:Orkan:3:0", draw(128))]
            online = {"best": 2, "c": {"n": 512, "vec": {"2": draw(512), "1": draw(512), "0": draw(512)}}}
            s = fit.parse_line(state_line(1_000_000_000 + k, 3, {"race": 3}, succ,
                                          {"pass": 0, "checklist": 1, "h3": 2}, online))
            s.set_gains()
            states.append(s)
        regret = fit.heldout(states, {"list": ["h3"]}, 100, 1)["online"]["regret_pp"]
        self.assertEqual(regret["same_block_states"], 300)
        self.assertEqual((regret["same_block_p90"], regret["same_block_share_le_1pp"]), (0, 1))


GOLDEN = """import Features
import Market

SolverRules := {}.{
\t# Generated by benchmarks/management_solver_fit.py emit from a fit; re-run it instead of editing.
\t## The macro names to try, in order, at the start of the seat's turn.
\tchoose : Market.World, U8, U64 -> Try(List(Str), Str)
\tchoose = |world, seat, order_pos| Ok(decide(Features.of(world, seat, order_pos)?))

\t## A decision list of Macros names: the first applicable is played; checklist always applies.
\tdecide : List((Str, I64)) -> List(Str)
\tdecide = |features| if feature(features, "race") <= 6 {
\t\tif feature(features, "sound_3yo") <= 0 {
\t\t\t["h3", "repay", "checklist"]
\t\t} else {
\t\t\t["checklist"]
\t\t}
\t} else {
\t\t["share_control", "pass", "checklist"]
\t}

\tfeature : List((Str, I64)), Str -> I64
\tfeature = |features, name| match features.find_first(|(key, _)| key == name) {
\t\tOk((_, value)) => value
\t\tErr(_) => crash "SolverRules uses a feature that Features.of does not provide"
\t}

\t# Preferred horse ids (HorseData.all index); horse macros buy the first eligible one.
\thorse_order : List(U64)
\thorse_order = [0, 1, 2, 3, 4, 7, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19]

\texpect decide([("race", 6), ("sound_3yo", 0)]) == ["h3", "repay", "checklist"]
\texpect decide([("race", 6), ("sound_3yo", 1)]) == ["checklist"]
\texpect decide([("race", 7), ("sound_3yo", 0)]) == ["share_control", "pass", "checklist"]
}
"""

TRIVIAL = """import Market

SolverRules := {}.{
\t# Generated by benchmarks/management_solver_fit.py emit from a fit; re-run it instead of editing.
\t## The macro names to try, in order, at the start of the seat's turn.
\tchoose : Market.World, U8, U64 -> Try(List(Str), Str)
\tchoose = |_, _, _| Ok(decide([]))

\t## A decision list of Macros names: the first applicable is played; checklist always applies.
\tdecide : List((Str, I64)) -> List(Str)
\tdecide = |_| ["checklist"]

\t# Preferred horse ids (HorseData.all index); horse macros buy the first eligible one.
\thorse_order : List(U64)
\thorse_order = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19]

\texpect decide([]) == ["checklist"]
}
"""

GOLDEN_RULES = {"feature": "race", "threshold": 6,
                "le": {"feature": "sound_3yo", "threshold": 0, "le": {"list": ["h3", "repay"]}, "gt": {"list": []}},
                "gt": {"list": ["share_control", "pass"]}}
GOLDEN_ORDER = [0, 1, 2, 3, 4, 7, 5, 6] + list(range(8, 20))


class Emit(unittest.TestCase):
    def test_golden_tree(self):
        self.assertEqual(fit.emit(GOLDEN_RULES, GOLDEN_ORDER), GOLDEN)

    def test_golden_trivial(self):
        self.assertEqual(fit.emit({"list": []}, list(range(20))), TRIVIAL)

    def test_untrained_emit_is_the_trivial_rules(self):
        self.assertEqual(fit.emit({"list": []}, list(range(20))), TRIVIAL)

    @unittest.skipUnless(ROC.exists(), "needs the Roc toolchain")
    def test_emitted_rules_compile_and_pass_their_expects(self):
        negative = {"feature": "gap", "threshold": -1500, "le": {"list": ["repay"]},
                    "gt": {"feature": "gap", "threshold": 2000, "le": {"list": []}, "gt": {"list": ["bond"]}}}
        for rules, order in [(GOLDEN_RULES, GOLDEN_ORDER), (negative, list(range(20))), ({"list": []}, list(range(20)))]:
            with tempfile.TemporaryDirectory() as tmp:
                src = Path(tmp) / "engine"
                shutil.copytree(ROOT / "engine", src)
                (src / "SolverRules.roc").write_text(fit.emit(rules, order))
                # Engine modules use no platform, so the bare compiler checks them.
                for command in (["test", src / "SolverRules.roc"], ["check", src / "SolverPolicy.roc"]):
                    done = subprocess.run([ROC_BIN, *command], cwd=ROOT, capture_output=True, text=True)
                    self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                    self.assertNotIn("warning", (done.stdout + done.stderr).lower().replace("0 warnings", ""))


if __name__ == "__main__":
    unittest.main()
