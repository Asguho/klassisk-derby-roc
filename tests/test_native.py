"""Run after scripts/native with python -m unittest discover -s tests -p test_native.py."""

import argparse
import contextlib
import hashlib
import io
import json
import math
import select
import shutil
import subprocess
import sys
import tempfile
import unittest
from fractions import Fraction
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import ProxyHandler, Request, build_opener

import numpy as np

from derby_ml import (
    allocation,
    attribute,
    backward,
    benchmark,
    calibrate,
    confidence,
    controls,
    convert,
    distill,
    endings,
    engine,
    forecast,
    manifest,
    mentor,
    movement,
    opening,
    opening_returns,
    planning,
    registration,
    search,
    siblings,
    study,
    value,
    wager_tree,
)
from derby_ml.config import Mixing
from derby_ml.display import label
from derby_ml.exact import solve
from derby_ml.league import compare_lineups, paired_test
from derby_ml.optim import split
from derby_ml.position import answer_ids, load, resume, transcript
from derby_ml.server import Table


class EngineTest(unittest.TestCase):
    def test_exact_public_position(self):
        g = load(engine.ROOT / "data/decision-live-exact.game")
        before = g.public()
        self.assertEqual(before["galop"]["returns"], [1, 10, 12, 12])
        self.assertEqual(before["chance"]["returns"], [4, 5, 23, 29])
        self.assertEqual(before["race_state"]["round"], 13)
        self.assertNotIn("seed", before)
        self.assertFalse(solve(g, 10)["complete"])
        table = solve(g, 10000)
        self.assertTrue(table["complete"])
        self.assertEqual(
            [(v["action"], v["win_exact"]) for v in table["ranking"]],
            [(1, "14111/14560"), (0, "4291/18720")],
        )
        fixed = solve(g, 10000, continuation="sprint")
        self.assertEqual(fixed["ranking"], table["ranking"])
        self.assertLess(fixed["nodes"], table["nodes"])
        self.assertEqual(solve(g, table["nodes"]), table)
        incomplete = solve(g, table["nodes"] - 1)
        self.assertEqual(incomplete["reason"], "node budget")
        self.assertNotIn("ranking", incomplete)
        alternate = g.forks([9999])[0]
        for policy in ("best-vs-sprint", "best-vs-checklist"):
            result = solve(g, 10000, continuation=policy)
            self.assertEqual(result["ranking"], table["ranking"])
            self.assertEqual(result, solve(alternate, 10000, continuation=policy))
        with self.assertRaises(ValueError):
            solve(g, 2**64)
        with self.assertRaises(ValueError):
            solve(g, 10000, continuation="unknown")
        self.assertEqual(g.public(), before)

    def test_exact_cutoff_retains_proof_without_inventing_a_ranking(self):
        g = load(engine.ROOT / "data/decision-live-exact.game")
        for policy in ("maxn", "sprint", "best-vs-sprint", "best-vs-checklist"):
            result = solve(g, 10000, continuation=policy)
            truth = {r["action"]: Fraction(r["win_exact"]) for r in result["ranking"]}
            previous = {a: (0, 1) for a in truth}
            for cap in (1, 200, 1250, 2400, result["nodes"] - 1):
                cut = solve(g, cap, continuation=policy)
                self.assertEqual(cut["nodes"], cap)
                self.assertFalse(cut["complete"])
                self.assertNotIn("ranking", cut)
                self.assertEqual({r["action"] for r in cut["bounds"]}, set(truth))
                for row in cut["bounds"]:
                    a = row["action"]
                    low, high = (
                        Fraction(row["lower_exact"]),
                        Fraction(row["upper_exact"]),
                    )
                    self.assertTrue(
                        previous[a][0] <= low <= truth[a] <= high <= previous[a][1]
                    )
                    previous[a] = (low, high)
                if cap == 1:
                    self.assertIsNone(cut["provable_best"])
                if cut["provable_best"] is not None:
                    self.assertEqual(cut["provable_best"], 1)
            self.assertEqual(cut["provable_best"], 1)
        proof = solve(g, 3500)
        self.assertEqual(proof["provable_best"], 1)
        self.assertEqual(proof["bounds"][0]["lower_exact"], "78553/131040")
        self.assertEqual(proof["bounds"][1]["upper_exact"], "4291/18720")

    def test_future_decisions_reverse_the_exact_preference(self):
        g = load(engine.ROOT / "data/decision-continuation.game")
        for policy, expected in (
            ("sprint", [(0, "2413/2880"), (1, "4289/5760")]),
            ("best-vs-sprint", [(1, "995/1152"), (0, "2413/2880")]),
        ):
            table = solve(g, 5000, continuation=policy)
            self.assertEqual(
                [(r["action"], r["win_exact"]) for r in table["ranking"]],
                expected,
            )

    def test_ending_regret_bounds_cover_true_losses_and_exclude_same_move(self):
        g = load(engine.ROOT / "data/decision-bounded.game")
        mode = "best-vs-sprint"
        solved = solve(g, 250000, continuation=mode)
        exact = endings.losses(solved)
        best, other = solved["ranking"]
        gap = Fraction(best["win_exact"]) - Fraction(other["win_exact"])
        self.assertEqual(exact, {best["action"]: (0, 0), other["action"]: (gap, gap)})
        partial = endings.losses(solve(g, 150000, continuation=mode))
        self.assertEqual(partial[best["action"]], (0, 0))
        self.assertGreater(partial[other["action"]][0], 0)
        self.assertLessEqual(partial[other["action"]][0], gap)
        self.assertGreaterEqual(partial[other["action"]][1], gap)

    def test_ending_study_collects_at_most_one_decision_per_rotated_deal(self):
        def study_ends(workers):
            return endings.run(
                ["sprint"] * 3, ["checklist", "sprint"], 8000, 30, workers, 8, 3200
            )

        report = study_ends(1)
        self.assertEqual(report, study_ends(3))
        self.assertEqual(report["continuation"], "best-vs-sprint")
        total = report["overall"]
        self.assertGreater(total["positions"], 0)
        self.assertLessEqual(total["positions"], report["games"])
        self.assertEqual(
            sum(group["positions"] for group in report["by_phase"].values()),
            total["positions"],
        )
        self.assertLessEqual(total["nodes"], total["positions"] * 3200)
        for row in total["policies"].values():
            self.assertLessEqual(
                row["proved_optimal"] + row["proved_inferior"], total["positions"]
            )
        with self.assertRaises(ValueError):
            endings.run(["sprint", "checklist", "sprint"], ["sprint"], 0, 3, 1, 8, 1)

    def test_endgame_proof_keeps_the_sampled_estimates_separate(self):
        g = load(engine.ROOT / "data/decision-bounded.game")
        table = Table("sprint", 8)
        table.new(1)
        table.game = g
        table.advance()
        advice = table.current["advice"]
        self.assertEqual(advice["method"], "native")
        self.assertEqual(advice["exact_policy"], "best-vs-sprint")
        proof = advice["proof"]
        self.assertEqual(proof["nodes"], 150000)
        self.assertGreater(proof["lower"], proof["other_upper"])
        full = solve(g, 250000, continuation="best-vs-sprint")
        winner = full["ranking"][0]
        self.assertEqual(winner["win_exact"], "12671/27720")
        self.assertEqual(table.current["actions"][proof["id"]], winner["action"])
        self.assertLessEqual(proof["lower"], winner["win"])

    def test_endgame_bot_uses_proofs_and_falls_back_when_uncertain(self):
        g = load(engine.ROOT / "data/decision-bounded.game")
        for nodes, expected in ((1000, 0), (150000, 1), (250000, 1)):
            policy = search.Search(checklist=True, endgame_nodes=nodes)
            self.assertEqual(search.choose(g, policy), expected)
            lineup = search.Lineup([policy, "checklist", "checklist"])
            forks = g.forks([321, 546])
            reference = g.forks([321, 546])
            lineup.advance(forks, turns=1)
            for i in range(len(forks)):
                self.assertEqual(
                    forks[i].public(), reference[i].apply(expected).public()
                )
            complete = g.forks([321, 546])
            fast = lineup.advance(complete, turns=None)
            np.testing.assert_array_equal(fast, lineup.advance(forks))
        with self.assertRaises(ValueError):
            search.Search(endgame_nodes=-1).pack()

    def test_nested_choice(self):
        path = engine.ROOT / "data/decision-live-audit.game"
        g = load(path)
        self.assertEqual(g.phase, "card")
        self.assertEqual(g.state[5], 10)
        self.assertEqual(answer_ids(g, 0), [0])
        self.assertEqual(answer_ids(g, 1), [1, 0])
        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "mid.game"
            copy.write_text(path.read_text() + "\nanswer 1\n")
            partial = load(copy)
            self.assertTrue(partial.public()["trade_accepted"])
            self.assertNotIn(0, partial.legal())
            self.assertEqual(answer_ids(partial, 1), [0])
            self.assertEqual(partial.apply(1).public(), g.apply(1).public())

    def test_trainer_roundtrip(self):
        for seed in range(10):
            g = engine.Game(seed)
            answers = []
            while g.state[0] < 9:
                a = search.choose(g, "sprint")
                answers += answer_ids(g, a)
                g.apply(a)
            self.assertEqual(g.public(), resume(seed, answers).public())
            with self.assertRaises(ValueError):
                resume(seed, answers + [1])

    def test_public_batch_includes_decks(self):
        games = engine.Games(engine.mixed(np.arange(16)))
        for _ in range(10):
            games.advance(16, search.SPRINT, 2)
            dense = games.observe(2, with_cards=True)
            np.testing.assert_array_equal(dense[:, :216], games.observe())
            for i, g in enumerate(games):
                np.testing.assert_array_equal(dense[i, 216:], g.cards)
                public = g.public()
                for deck, at in [("galop", 216), ("chance", 282)]:
                    n = dense[i, at]
                    self.assertEqual(
                        public[deck]["unknown"], dense[i, at + 1 : at + 1 + n].tolist()
                    )
                    self.assertFalse(dense[i, at + 1 + n : at + 33].any())

    def test_external_policy(self):
        games = engine.Games(np.arange(64))
        window = games[2:60]
        start = games.observe(2)
        choices = np.zeros(len(window), np.int32)
        choices[-1] = 65534
        with self.assertRaises(ValueError):
            window.step(choices, 3)
        np.testing.assert_array_equal(start, games.observe())
        rng = np.random.default_rng(23)
        for _ in range(13):
            offsets, flat = window.legal(4)
            for i, g in enumerate(window):
                actions = flat[offsets[i] : offsets[i + 1]]
                np.testing.assert_array_equal(actions, g.legal())
                choices[i] = rng.choice(actions) if i else -1
            expected = window[1].copy().apply(choices[1])
            window.step(choices, 3)
            np.testing.assert_array_equal(expected.state, window[1].state)
        np.testing.assert_array_equal(start[:3], games[:3].observe())
        np.testing.assert_array_equal(start[60:], games[60:].observe())
        with self.assertRaises(IndexError):
            _ = games[::2]
        games.advance(10000)
        offsets, flat = games.legal()
        self.assertEqual(len(flat), 0)
        self.assertFalse(offsets.any())
        end = games.observe()
        games.step(np.full(len(games), -1))
        np.testing.assert_array_equal(end, games.observe())

    def test_position(self):
        path = engine.ROOT / "data/bi-advice.txt"
        g = load(path)
        self.assertEqual(g.phase, "manage")
        self.assertEqual(list(g.state[1:4]), [0, 9, 60000])
        self.assertEqual(len(g.legal()), 138)
        self.assertEqual(g.state[29:32].tolist(), [0, 1, 2])
        self.assertEqual(g.state[55:58].tolist(), [0, 1, 1])
        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "pos.txt"
            for before, after in [
                ("order 0", "order 2"),
                ("12000 4000 1", "12000 4500 1"),
                ("0 0 1 0", "20 0 1 0"),
                ("order 0", "order 2 0 1 2 0"),
            ]:
                copy.write_text(path.read_text().replace(before, after))
                with self.assertRaises(ValueError):
                    load(copy)

    def test_paired_estimates(self):
        g = load(engine.ROOT / "data/bi-advice.txt")
        before = g.state
        ranked = search.rank(g, 48, depth=10, seed=90)
        actions = [row["action"] for row in ranked[:4]]
        first = search.confirm(g, actions, 48, depth=10, seed=90, workers=1)
        self.assertEqual(
            first, search.confirm(g, actions, 48, depth=10, seed=90, workers=4)
        )
        for row, test in zip(ranked, first):
            self.assertAlmostEqual(row["win"], test["win"])
            self.assertAlmostEqual(test["difference"], test["win"] - first[0]["win"])
            self.assertEqual(
                sum(test[k] for k in ("better", "worse", "equal", "unresolved_pairs")),
                48,
            )
            lo, hi = test["simultaneous_ci95"]
            self.assertLessEqual(lo, test["difference"])
            self.assertGreaterEqual(hi, test["difference"])
        self.assertEqual(first[0]["paired_se"], 0)
        self.assertEqual(first[0]["simultaneous_ci95"], [0, 0])
        # A finite collection of identical draws does not prove a tie.
        close = search.confirm(g, actions[:2], samples=2)
        self.assertEqual(close[1]["simultaneous_ci95"], [-1, 1])
        np.testing.assert_array_equal(g.state, before)

    def test_independent_controls_cancel_forecast_bias_and_preserve_missing_ranges(
        self,
    ):
        # Enumerate all 2^4 independent streams. With an exact proxy, the
        # corrected result is the mean of four independent full games.
        draws = np.indices((2, 2, 2, 2)).reshape(4, -1).astype(float)
        outcomes = np.stack((draws[0], 1 - draws[0]))
        others = draws[1:].mean(0)
        extra = np.stack((others, 1 - others))
        exact = controls.summarize(outcomes, outcomes, extra, 3)
        self.assertAlmostEqual(exact[0]["win"], 0.5)
        self.assertAlmostEqual(exact[0]["variance_ratio"], 0.25)
        self.assertAlmostEqual(exact[1]["paired_variance_ratio"], 0.25)
        # A systematically wrong proxy can increase variance, but does
        # not change the estimand. Clipping observations would fail here.
        bad = controls.summarize(outcomes, 0.2 * (1 - outcomes), 0.2 * (1 - extra), 3)
        self.assertGreater(bad[0]["variance_ratio"], 1)
        self.assertAlmostEqual(bad[0]["win"], 0.5)
        self.assertAlmostEqual(bad[1]["difference"], 0)
        outcomes[0, :2] = -1
        missing = controls.summarize(outcomes, extra, extra, 3)
        self.assertEqual(missing[0]["upper"] - missing[0]["win"], 2 / 16)
        self.assertIsNone(missing[0]["se"])
        self.assertIsNone(missing[1]["paired_se"])
        self.assertIsNone(missing[1]["difference"])
        self.assertEqual(missing[0]["simultaneous_ci95"], [0, 0])
        self.assertEqual(missing[1]["simultaneous_ci95"], [-1, 1])
        with self.assertRaises(ValueError):
            controls.summarize(outcomes, extra * 2, extra, 3)
        with self.assertRaises(ValueError):
            controls.Control(0)

    def test_control_uses_disjoint_short_streams_and_the_selected_forecast(self):
        game = load(engine.ROOT / "data/bi-advice.txt")
        actions = game.legal()[:3]
        n, seed = 43, 2**64 - 17
        control = controls.Control(2, "checklist", generation=3)
        players = search.Lineup(["sprint", "prior", "sprint"])
        options = {"seed": seed, "workers": 1, "lineup": players}
        raw = search.confirm(game, actions, n, **options)
        audit = search.confirm(game, actions, n, control=control, **options)
        self.assertEqual(
            audit,
            search.confirm(
                game, actions, n, seed=seed, workers=3, lineup=players, control=control
            ),
        )
        proxy = search.audit_draws(
            game,
            actions,
            3 * n,
            depth=1,
            seed=seed,
            workers=2,
            checklist=True,
            generation=3,
        ).astype(float)
        proxy[proxy < 0] = 0.5
        delta = (proxy[:, n:] - np.tile(proxy[:, :n], 2)).mean(1) * (2 / 3)
        for observed, expected, correction in zip(audit, raw, delta, strict=True):
            adjusted = observed.pop("control_variate")
            self.assertEqual(observed, expected)
            self.assertAlmostEqual(adjusted["win"], observed["win"] + correction)
        with self.assertRaises(ValueError):
            search.confirm(game, actions, n, depth=1, control=control)

    def test_full_policy_audit(self):
        for seed in range(3):
            g = engine.Game(seed)
            before = g.public()
            actions = g.legal()[:2]
            default = search.confirm(g, actions, samples=10, workers=2)
            sprint = search.Lineup(["sprint"] * 3)
            actual = search.confirm(g, actions, samples=10, workers=3, lineup=sprint)
            self.assertEqual(default, actual)
            self.assertEqual(before, g.public())
            with self.assertRaises(ValueError):
                search.confirm(g, actions, 10, lineup=sprint, depth=1)
            with self.assertRaises(ValueError):
                search.confirm(g, actions, 10, lineup=search.Lineup([None] * 3))
        g = load(engine.ROOT / "data/decision-live-exact.game")
        lineup = search.Lineup(["champion", "prior", "search"])
        a = search.confirm(g, [1, 0], 64, lineup=lineup, workers=4)
        self.assertEqual(a, search.confirm(g, [1, 0], 64, lineup=lineup, workers=1))
        self.assertGreater(a[0]["win"], a[1]["win"])

    def test_confidence_limits_invert_the_paired_evidence(self):
        counts = np.zeros((3, 13), dtype=np.int64)
        counts[0, [0, 6, 12]] = [20, 85, 5]
        counts[1, 6] = 10000
        counts[2, 12] = 320
        bound = confidence.upper_bounds(counts, 5, 0.05)
        # A known draw every time should quickly rule out a large gain.
        self.assertTrue(0 < bound[1] < 0.003)
        self.assertEqual(bound[2], 1)
        for i in [0, 1]:
            support = np.repeat(np.arange(-6, 7) / 6, counts[i])

            def evidence(m, support=support):
                return np.mean(
                    [
                        np.prod(1 + stake * (m - support))
                        for stake in 0.5 ** np.arange(1, 13)
                    ]
                )

            self.assertGreaterEqual(evidence(bound[i]), 20 / 0.05)
            self.assertLess(evidence(bound[i] - 1e-8), 20 / 0.05)
        # An unresolved leader can have value 0, an unresolved rival 1.
        unknown = np.array([[-1, -1, 6, 0], [6, -1, -1, 0]])
        hist = confidence.margins(unknown, 0)
        self.assertEqual(hist[0, 12], 2)
        self.assertEqual(hist[0, 6], 2)

    def test_robust_choice_can_be_a_compromise(self):
        class FourChoices:
            @staticmethod
            def legal():
                return range(4)

        cases = [["sprint"] * 3, ["sprint", "checklist", "checklist"]]
        initial = [{"action": a} for a in range(4)]
        results = {3: np.array([1.0, 0.0, 0.5, 0.0]), 0: np.array([0.0, 1.0, 0.5, 0.0])}

        def exact(_, actions, samples, *, lineup, **kw):
            scores = results[int(lineup._roles[1])][actions]
            return np.repeat(scores[:, None], samples, axis=1)

        with patch.object(confidence, "audit_draws", exact):
            report = confidence.robust(FourChoices(), initial, cases, 12000)
        # Both specialists have regret 1. This move sacrifices half a
        # point in either scenario. Its minimax optimality gap is zero.
        self.assertEqual(report["action"], 2)
        self.assertEqual(report["ranking"][0]["estimated_max_regret"], 0.5)
        self.assertGreaterEqual(report["regret_upper"], 0.5)
        self.assertEqual(report["minimax_gap_upper"], 0)
        self.assertTrue(report["within_tolerance"])
        self.assertEqual([r["sample_leader"] for r in report["by_scenario"]], [0, 1])
        self.assertEqual(
            [r["action"] for r in report["ranking"] if r["eliminated"]], [3]
        )
        self.assertEqual(len(report["ranking"]), 4)
        self.assertLessEqual(report["spent"], 12000)
        self.assertEqual(
            report["spent"],
            sum(2 * r["samples_per_scenario"] for r in report["ranking"]),
        )

    def test_robust_regret_handles_missing_outcomes_and_rotated_policies(self):
        g = load(engine.ROOT / "data/decision-live-exact.game")
        initial = search.rank(g, 8)
        cases = [["sprint"] * 3, ["sprint", "checklist", "gambit"]]
        report = confidence.robust(g, initial, cases, 2000, workers=3)
        self.assertEqual(report, confidence.robust(g, initial, cases, 2000, workers=1))
        self.assertEqual(report["action"], solve(g, 10000)["ranking"][0]["action"])
        self.assertTrue(report["within_tolerance"])

        def unknown(_, actions, samples, **kw):
            return np.full((len(actions), samples), -1)

        with patch.object(confidence, "audit_draws", unknown):
            report = confidence.robust(g, initial, cases, 777)
        self.assertEqual(report["regret_upper"], 1)
        self.assertEqual(report["minimax_gap_upper"], 1)
        self.assertFalse(report["within_tolerance"])
        self.assertEqual(report["contenders"], 2)
        self.assertEqual(report["unresolved"], 776)
        for invalid in [cases[:1], cases[:1] * 2, [cases[0], [None] * 3]]:
            with self.assertRaises(ValueError):
                confidence.robust(g, initial, invalid, 1000)
        with self.assertRaises(ValueError):
            confidence.robust(g, initial, cases, 3)

    def test_certificate_covers_the_whole_menu(self):
        g = load(engine.ROOT / "data/decision-live-exact.game")
        before = g.public()
        screening = search.rank(g, samples=6)[::-1]
        small = confidence.certify(g, screening, 2)
        self.assertFalse(small["within_tolerance"])
        self.assertEqual(small["contenders"], 2)
        result = confidence.certify(g, screening, 2000, workers=3)
        self.assertEqual(
            result,
            confidence.certify(
                g, screening, 2000, workers=1, lineup=search.Lineup(["sprint"] * 3)
            ),
        )
        self.assertTrue(result["within_tolerance"])
        self.assertEqual(result["action"], 1)
        self.assertEqual(result["regret_upper"], 0)
        self.assertLess(result["spent"], 2000)
        alternative = result["ranking"][1]
        self.assertTrue(alternative["eliminated"])
        self.assertGreaterEqual(
            alternative["difference_upper"], 4291 / 18720 - 14111 / 14560
        )
        self.assertEqual(g.public(), before)
        with self.assertRaises(ValueError):
            confidence.certify(g, screening[:1], 2000)
        with self.assertRaises(ValueError):
            confidence.certify(g, screening, 1)

    def test_staged_audits_use_each_game_once(self):
        g = load(engine.ROOT / "data/bi-advice.txt")
        initial = search.rank(g, samples=4)
        cap = 15000
        result = confidence.certify(g, initial, cap, workers=3)
        self.assertGreater(len(result["rounds"]), 1)
        self.assertEqual({row["action"] for row in result["ranking"]}, set(g.legal()))
        self.assertEqual(sum(r["samples"] for r in result["ranking"]), result["spent"])
        self.assertLessEqual(result["spent"], cap)
        best = result["ranking"][0]
        raw = search.audit_draws(
            g, [best["action"]], best["samples"], seed=confidence.SEED
        )
        self.assertAlmostEqual(
            best["win"], np.maximum(0, raw.astype(float)).mean(), places=6
        )

    def test_successive_halving(self):
        g = load(engine.ROOT / "data/bi-advice.txt")
        initial = search.rank(g, samples=6)
        before = g.public()
        a = search.playoff(g, initial, 1700, top=3, workers=1)
        b = search.playoff(g, initial, 1700, top=3, workers=4)
        self.assertEqual(a, b)
        self.assertEqual(a["rounds"][0]["actions"], len(g.legal()))
        self.assertEqual(a["rounds"][-1]["actions"], 3)
        self.assertEqual(len(a["ranking"]), 3)
        self.assertLessEqual(a["spent"], 1700)
        self.assertGreater(a["spent"], 1697)
        self.assertEqual(
            a["spent"], sum(r["actions"] * r["new_samples_each"] for r in a["rounds"])
        )
        selected = [r["action"] for r in a["ranking"]]
        repeat = search.confirm(g, selected, a["samples_per_finalist"], seed=0x70D3832A)
        for row, direct in zip(a["ranking"], repeat):
            self.assertAlmostEqual(row["win"], direct["win"])
        self.assertEqual(g.public(), before)
        with self.assertRaises(ValueError):
            search.playoff(g, initial, 100)
        with self.assertRaises(ValueError):
            search.playoff(g, initial[:-1], 10000)
        g = load(engine.ROOT / "data/decision-live-exact.game")
        bracket = search.playoff(g, search.rank(g), 80, top=1)
        self.assertEqual(bracket["ranking"][0]["action"], 1)
        self.assertEqual(bracket["spent"], 80)

    def test_candidate_lookahead(self):
        bot = search.Search(
            sims=(2,) * 9,
            neural=0.25,
            refine=4,
            width=4,
            screen=2,
            plan=3,
            generation=2,
        )
        g = engine.Game(711)
        while g.state[0] < 9:
            a = search.choose(g, bot)
            self.assertIn(a, g.legal())
            g.apply(a)
        self.assertEqual(g.phase, "done")

    def test_halving_uses_legal_reproducible_moves(self):
        cfg = search.Search(
            sims=(4,) * 9, forecast=True, width=20, refine=12, finalists=9, halving=True
        )
        ids = np.arange(12)
        line = search.Lineup([cfg, "sprint", "relay"])
        results = line.match(ids, 1)
        np.testing.assert_array_equal(results, line.match(ids, 3))
        g = engine.Game(engine.mixed(ids)[0])
        while g.state[0] < 9:
            g.apply(search.choose(g, [cfg, "sprint", "relay"][g.state[1]]))
        np.testing.assert_array_equal(g.state[8:11], results[0, 3:6])

    def test_bad_arguments(self):
        for s in [
            search.Search(sims=(2,) * 8),
            search.Search(width=0),
            search.Search(plan=-1),
            search.Search(plan_from=11),
            search.Search(preselect=3),
            search.Search(preselect=2049, neural=0.4),
            search.Search(planner=True, neural=0.4),
            search.Search(proxy=2),
            search.Search(proxy=True, full_checklist=True),
            search.Search(joint=11),
            search.Search(halving=True, finalists=65, refine=32),
            search.Search(full_checklist=True, replies=1),
            search.Search(mentor=True),
            search.Search(calibration=((1, 2),)),
            search.Search(calibration=((0.0, 1.0),) * 9),
            search.Search(neural=float("nan")),
            search.Search(prior=np.inf),
        ]:
            with self.assertRaises(ValueError):
                s.pack()
        for seed in [-1, 1.3, 1 << 64]:
            with self.assertRaises(ValueError):
                engine.Game(seed)
        with self.assertRaises(ValueError):
            engine.play([7], params=np.zeros((1, 10, 31)))
        with self.assertRaises(ValueError):
            value.dataset(3, [np.zeros(1)], np.random.default_rng(0), 100, 1, 20)

    def test_slab(self):
        seeds = engine.mixed(np.arange(345))
        expected = engine.play(seeds, workers=1)
        games = engine.Games(seeds, workers=4)
        first = games.advance(19, workers=3)
        self.assertTrue((first[:, 0] < 9).all())
        copy = games[7].copy()
        while copy.state[0] < 9:
            copy.apply(copy.choose("checklist"))
        end = games.advance(10000, workers=4)
        self.assertTrue((first[:, 0] < 9).all())
        np.testing.assert_array_equal(end[:, 4:7], expected[:, :3])
        np.testing.assert_array_equal(copy.state, games[7].state)
        np.testing.assert_array_equal(end, games.advance(1))

    def test_fused_fixed_moves_preserve_pause_points_and_settlement(self):
        ids = np.arange(600) + 381992
        seeds = engine.mixed(ids)
        for policy in [None, search.SPRINT]:
            a, b = engine.Games(seeds), engine.Games(seeds)
            for games in [a, b]:
                games.advance(50, policy, workers=2)
            np.testing.assert_array_equal(
                a.advance(None, policy, workers=2), b.advance(10001, policy, workers=3)
            )
            np.testing.assert_array_equal(
                a.observe(with_cards=True), b.observe(with_cards=True)
            )
        for names in [
            ["gambit", "checklist", "sprint"],
            ["rally", "checklist", "sprint-v3"],
            ["rally", "rally", "rally"],
            ["pace", "sprint-v2", "prior"],
            ["sprint", "tempo", "checklist"],
            [None, "sprint", "checklist"],
        ]:
            lineup = search.Lineup(names)
            a, b = engine.Games(seeds), engine.Games(seeds)
            for games in [a, b]:
                lineup.advance(games, 19, rotation=ids % 3, workers=3)
            np.testing.assert_array_equal(
                lineup.advance(a, None, rotation=ids % 3, workers=3),
                lineup.advance(b, 10001, rotation=ids % 3, workers=3),
            )
            np.testing.assert_array_equal(
                a.observe(with_cards=True), b.observe(with_cards=True)
            )

    def test_atomic_rejection(self):
        g = engine.Game(0)
        before = g.state
        for bad in [257, -1, 65536, 999]:
            with self.assertRaises(ValueError):
                g.apply(bad)
            np.testing.assert_array_equal(before, g.state)

    def test_all_phases(self):
        phases = set()
        cfg = search.Search((1,) * 9, width=3, neural=0.45, refine=2, hedge=10)
        for seed in range(25):
            g = engine.Game(seed)
            while g.state[0] < 9:
                phases.add(g.phase)
                action = search.choose(g, cfg)
                self.assertIn(action, g.legal())
                self.assertTrue(label(g.state.tolist(), action))
                g.apply(action)
                self.assertTrue((g.state[14:29:5] >= 0).all())
            self.assertEqual(g.phase, "done")
            self.assertEqual(g.state[11:14].sum(), 6)
        self.assertTrue(
            {"manage", "entry", "bet", "card", "order", "insurance", "jockey"} <= phases
        )

    def test_no_seed_leakage(self):
        # Different seeds yielding the same deal have identical public decisions.
        g = engine.Game(0)
        other = next(
            engine.Game(i)
            for i in range(1, 5000)
            if np.array_equal(engine.Game(i).state, g.state)
        )
        for _ in range(9):
            self.assertEqual(search.rank(g, 8), search.rank(other, 8))
            a = search.choose(g)
            self.assertEqual(a, search.choose(other))
            g.apply(a)
            other.apply(a)

    def test_grouped_bets(self):
        g = engine.Game(42)
        checked = 0
        while g.state[0] < 9:
            if g.phase == "bet" and g.state[1] == 0:
                for estimator in (
                    None,
                    "sprint-projected",
                    "sprint-projected-checklist",
                ):
                    opts = {
                        "generation": calibrate.ESTIMATORS.get(estimator),
                        "checklist": estimator == "sprint-projected-checklist",
                    }
                    x = search.rank(g, 12, **opts)
                    y = search.rank(g, 12, group_bets=False, **opts)
                    # The sums of squares have a different addition order.
                    # Rankings and win shares must still agree exactly.
                    for grouped, individual in zip(x, y, strict=True):
                        self.assertAlmostEqual(
                            grouped.pop("se"), individual.pop("se"), places=12
                        )
                        self.assertEqual(grouped, individual)
                checked += 1
            g.apply(search.choose(g, "sprint"))
        self.assertGreaterEqual(checked, 5)

    def test_opening_tables_use_registration_and_betting_order(self):
        table = forecast.opening_model()
        for i, rival in enumerate(opening.BOOK_RIVALS):
            cfg = search.Search(opening=rival)
            games = opening.positions(rival)
            self.assertEqual(len(games), 180)
            for key, game in games.items():
                bet = game.choose(cfg)
                self.assertIn(bet, game.legal())
                self.assertEqual(bet, table[(i, *key)])
        response = forecast.opening_model("response")[0]
        self.assertTrue((response != table[0]).any())
        for key, game in opening.positions("sprint", table).items():
            self.assertEqual(game.choose("rally-v4"), response[key])
            self.assertEqual(game.choose("rally-v3"), table[(0, *key)])
        # Exercise all three physical seats and different starting seats.
        seats = set()
        for seed in range(24):
            g = engine.Game(seed)
            first = int(g.state[1])
            field = tuple(
                np.flatnonzero(g.state[29:34] == (first + i) % 3)[0] for i in range(3)
            )
            while g.phase != "bet":
                g.apply(g.choose("sprint"))
            for slot in range(3):
                seats.add((slot, int(g.state[1])))
                self.assertEqual(g.choose("gambit"), table[(0, *field, slot)])
                g.apply(g.choose("sprint"))
        self.assertEqual(len(seats), 9)

    def test_bot_list_consistent_with_available_models_and_browser(self):
        from derby_ml import catalog

        with tempfile.TemporaryDirectory() as directory:
            with patch.object(catalog, "BUNDLE", Path(directory) / "missing"):
                rows = list(catalog.catalog(include_missing=True))
                self.assertEqual(len(rows), len(search.BOTS))
                self.assertEqual({row["name"] for row in rows}, set(search.BOTS))
                available = {row["name"] for row in catalog.catalog()}
                self.assertEqual(set(Table("sprint", 1).bots), available)
                self.assertIn("rally-v3", available)
                self.assertIn("rally-v4", available)
                self.assertIn("wave", available)
                self.assertNotIn("bi", available)
                self.assertNotIn("surge", available)
                self.assertNotIn("dash-v2", available)
                self.assertEqual(
                    next(row["missing"] for row in rows if row["name"] == "bi"),
                    ["pass-4 BI bundle"],
                )
            with patch.object(catalog, "MODELS", Path(directory)):
                missing = {row["name"]: row["missing"] for row in catalog.catalog(True)}
                self.assertIn("movement.npy", missing["rally-v3"])
                self.assertIn("opening.npy", missing["rally-v3"])
                self.assertIn("response.npy", missing["rally-v4"])
                self.assertNotIn("response.npy", missing["rally-v3"])
                self.assertNotIn("movement.npy", missing["rally"])
                self.assertIn("replies.npy", missing["flash"])

    def test_opening_reply_uses_the_supplied_public_tickets(self):
        book = forecast.opening_model()
        cases = opening.positions("sprint", book)
        by_slot = {}
        for (a, b, c, slot), game in cases.items():
            by_slot.setdefault(slot, game)
            self.assertEqual(game.state[6], slot)
            self.assertEqual(game.state[1], 0)
        self.assertEqual(len(cases), 180)
        for slot, game in by_slot.items():
            tickets = [0, 0, 0]
            copy = game.copy()
            for i in range(slot, 3):
                tickets[i] = copy.choose("sprint")
                copy.apply(tickets[i])
            expected = search.rank(
                game, 29, generation=calibrate.ESTIMATORS["sprint-relative"], seed=711
            )
            actual = opening.price_response(
                game, tickets, 29, 711, estimator="sprint-relative", policy="sprint"
            )
            self.assertEqual(actual, expected)
        first = by_slot[0]

        def price(tickets):
            return opening.price_response(
                first, tickets, 29, 711, estimator="sprint-relative", policy="sprint"
            )

        wager = int(first.legal()[-1])
        self.assertNotEqual(price([0, wager, wager]), price([0, 0, 0]))
        self.assertEqual(price([0, 0, 0]), price([wager, 0, 0]))
        for tickets in ([0, 0, 65536], [0, 0, -1], [1, 0], [1, 0.1, 0]):
            with self.assertRaises(ValueError):
                price(tickets)
        with self.assertRaises(ValueError):
            opening.positions("bi", book)

    def test_sequential_opening_optimizes_every_public_subgame(self):
        field = (3, 1, 0)
        game = opening.positions("sprint")[(*field, 0)]
        legal = wager_tree.tickets(field)
        self.assertEqual(len(set(legal)), 81)
        self.assertLessEqual(set(legal), set(game.legal()))
        joint, count = wager_tree.prices(game, 29, 714)
        self.assertTrue(1 <= count <= 29)
        np.testing.assert_allclose(joint.sum(axis=-1), 1, atol=1e-6)
        fixed = wager_tree.fixed(field, forecast.opening_model())
        tickets = wager_tree.path([fixed] * 3)
        np.testing.assert_array_equal(
            legal[list(tickets)], forecast.opening_model()[(0, *field)]
        )
        policy = wager_tree.solve(joint)
        a, b, c = wager_tree.path([policy] * 3)
        last = policy[82:].reshape(81, 81)
        np.testing.assert_array_equal(last, joint[..., 2].argmax(axis=2))
        self.assertEqual(c, last[a, b])
        for i in range(81):
            self.assertEqual(
                policy[i + 1], joint[i, np.arange(81), last[i], 1].argmax()
            )
        self.assertEqual(
            joint[a, b, c, 0],
            max(joint[i, j, last[i, j], 0] for i, j in enumerate(policy[1:82])),
        )
        response = wager_tree.solve(joint, tickets)
        best = [
            joint[(*tickets[:i], slice(None), *tickets[i + 1 :], i)].max()
            for i in range(3)
        ]
        np.testing.assert_array_equal(wager_tree.evaluate(joint, response, fixed), best)
        game.apply(int(legal[a]))
        with self.assertRaises(ValueError):
            wager_tree.prices(game, 17, 91)
        with self.assertRaises(ValueError):
            wager_tree.prices(game, 17, 91, estimator="backward")

    def test_joint_opening_projects_the_next_market_like_individual_tickets(self):
        field = (3, 1, 0)
        game = opening.positions("sprint")[(*field, 0)]
        moves = wager_tree.tickets(field)
        slots = np.array([34, 16, 2])
        options = {"estimator": "sprint-projected", "policy": "sprint"}
        joint, _ = wager_tree.prices(game, 1, 775187, **options)
        for seat in range(3):
            scores = opening.price_response(game, moves[slots], 1, 775187, **options)
            direct = {row["action"]: row["win"] for row in scores}
            actual = joint[(*slots[:seat], slice(None), *slots[seat + 1 :], seat)]
            np.testing.assert_allclose(actual, [direct[a] for a in moves], atol=1e-7)
            game.apply(int(moves[slots[seat]]))

    def test_settled_opening_masks_match_each_individual_full_game(self):
        field = (3, 1, 0)
        bot = "rally-v4"
        lineup = search.Lineup([bot] * 3)
        roots = opening.positions("sprint", forecast.opening_model("response"))
        for seat in range(3):
            game = roots[(*field, seat)]
            rows = opening_returns.collect(game, lineup, 5, 775187)
            samples = opening_returns.utilities(field, rows)
            expected = search.audit_draws(
                game,
                wager_tree.tickets(field),
                5,
                seed=775187,
                workers=1,
                lineup=lineup,
            )
            np.testing.assert_allclose(samples.T, expected, atol=1e-7)
            self.assertTrue((samples.std(axis=1) > 0).any())
            self.assertEqual(opening_returns.choose(np.ones((6, 81)), 34, 1), 34)
            with self.assertRaises(ValueError):
                opening_returns.collect(game, search.Lineup(["sprint"] * 3), 5, 1)
            with self.assertRaises(ValueError):
                opening_returns.collect(game, search.Lineup(["focus-v2"] * 3), 5, 1)
        special = np.full((2, 17), 255, np.uint8)
        special[0] = 3
        special[0, 0] = 5
        rewards = opening_returns.utilities(field, special)
        self.assertTrue((rewards[0] == 0.5).all())
        self.assertTrue((rewards[1] == -1).all())
        self.assertEqual(opening_returns.choose(rewards, 0, 0), 0)

    def test_opening_uses_published_weights_even_after_advisor_upgrades(self):
        self.assertEqual(opening.book_values("sprint"), ("second", None))
        self.assertEqual(opening.book_values("checklist")[0], "checklist")
        self.assertEqual(opening.book_values("bi")[0], "backward2")
        for rival in ("sprint", "checklist", "bi"):
            self.assertEqual(
                opening.book_values(rival, advisor=True), calibrate.defaults(rival)
            )

    def test_opening_table_fallback_and_validation(self):
        g = engine.Game(0).apply(0)
        while g.phase != "bet":
            g.apply(g.choose("sprint"))
        self.assertEqual(g.state[7], 2)
        self.assertEqual(g.choose("gambit"), g.choose("sprint-v2"))
        table = forecast.opening_model().copy()
        for invalid in [table[0], table.astype(np.int16), table + 4096]:
            with self.assertRaises(ValueError):
                forecast.checked_book(invalid)
        table[0, 0, 1, 2, 0] = 5
        with self.assertRaises(ValueError):
            forecast.checked_book(table)
        for kw in [
            {"opening": "unknown"},
            {"split_until": 1},
            {"split_until": 11, "sims": (4,) * 9},
        ]:
            with self.assertRaises(ValueError):
                search.Search(**kw).pack()

    def test_split_bets_optimize_over_fully_paid_tickets_and_pass(self):
        n = 32
        cfg = search.Search((0, 0, 0, n, 0, 0, 0, 0, 0), generation=2, split_until=1)
        for seed in range(8):
            g = engine.Game(seed)
            while g.phase != "bet":
                g.apply(g.choose("sprint"))
            actor = int(g.state[1])
            stream = int(engine.mixed(0xACD9CE57 + 100003 + actor * 10007 + 3 * 101))
            table = search.rank(g, n, seed=stream, workers=1, generation=2)
            full = {
                row["action"]: row["win"]
                for row in table
                if row["action"] == 0
                or all((row["action"] >> b) & 7 for b in range(0, 12, 3))
            }
            self.assertEqual(len(full), 82)
            self.assertEqual(full[g.choose(cfg)], max(full.values()))

    def test_registration_considers_best_following_bet(self):
        samples = 24
        cfg = search.Search((0, samples, 0, 0, 0, 0, 0, 0, 0), generation=2, joint=1)
        for seed in range(12):
            root = engine.Game(seed)
            actor = int(root.state[1])
            # Use precisely the entry search's public stream, then compute
            # the best following all-in wager directly from the full table.
            stream = int(engine.mixed(0xACD9CE57 + 100003 + actor * 10007 + 101))
            values = {}
            for entry in root.legal():
                g = root.copy().apply(entry)
                while g.phase != "bet" or g.state[1] != actor:
                    g.apply(g.choose("sprint"))
                table = search.rank(g, samples, seed=stream, generation=cfg.generation)
                # First race. The fee leaves at least 1,800 kr in cash.
                allowed = {0, *[585 * c for c in range(1, 6)]}
                values[entry] = max(r["win"] for r in table if r["action"] in allowed)
            self.assertEqual(values[root.choose(cfg)], max(values.values()))

    def test_match_reproducibility(self):
        ids = np.arange(21)
        seats = ["search", "neural", "sprint"]
        results = search.match(ids, seats, workers=1)
        np.testing.assert_array_equal(results, search.match(ids, seats, workers=4))
        for i in range(3):
            g = engine.Game(engine.mixed(i))
            while g.state[0] < 9:
                g.apply(search.choose(g, seats[(int(g.state[1]) - i) % 3]))
            np.testing.assert_array_equal(np.roll(g.state[8:11], -i), results[i, 3:6])

    def test_learned_actors_match_single_game_play(self):
        ids = np.arange(30, 42)
        seats = ["sprint-v2", "tempo", "cruise"]
        results = search.match(ids, seats, workers=4)
        for i, deal in enumerate(ids):
            g = engine.Game(engine.mixed(deal))
            while g.state[0] < 9:
                g.apply(search.choose(g, seats[(int(g.state[1]) - deal) % 3]))
            np.testing.assert_array_equal(
                np.roll(g.state[8:11], -deal), results[i, 3:6]
            )
        with self.assertRaises(ValueError):
            search.Search(actor="unknown").pack()

    def test_race_schedules_change_actor_and_value_network_together(self):
        first = search.BOTS["gambit"]
        second = search.BOTS["pace"]
        last = search.Search((4,) * 9, width=4, generation=4, features="self")
        route = search.Schedule(((1, first), (3, second), (8, last)))
        rival = search.Schedule(((1, second), (7, first)))
        self.assertIs(route.at(2), first)
        self.assertIs(route.at(3), second)
        ids = np.arange(9) + 3815
        players = search.Lineup([route, "sprint", rival])
        games = engine.Games(engine.mixed(ids))
        end = players.advance(games, workers=3, rotation=ids % 3)
        for i, seed in enumerate(engine.mixed(ids)):
            origin = int(ids[i] % 3)
            g = engine.Game(seed)
            while g.state[0] < 9:
                seat, race = map(int, g.state[1:3])
                role = (seat - origin) % 3
                p = (route, "sprint", rival)[role]
                cfg = p.at(race) if role != 1 else p
                g.apply(g.choose(cfg))
            self.assertEqual(g.public(), games[i].public())
            self.assertEqual(end[i, 0], g.state[0])
        settings, hashes = benchmark.describe(["plan"], [route])
        self.assertEqual(set(settings), {f"plan from race {i}" for i in [1, 3, 8]})
        self.assertTrue(
            {"value4", "payout", "sprint", "sprint2", "opening"} <= hashes.keys()
        )
        flat = search.Schedule(((1, first),))
        np.testing.assert_array_equal(
            search.match(ids, [flat] * 3), search.match(ids, [first] * 3)
        )
        for invalid in [
            (),
            ((2, first),),
            ((1, first), (1, second)),
            ((1, first), (11, last)),
            ((1, "bi"),),
        ]:
            with self.assertRaises(ValueError):
                search.Schedule(invalid)
        with self.assertRaises(ValueError):
            search.Lineup([route, "sprint", "sprint"], net=search.network(2))

    def test_promoted_actors_follow_roles_independently_of_value_models(self):
        ids = np.arange(60) + 444900
        upgraded = search.actor("sprint2")
        # A custom actor paired with frozen rivals must give exactly the
        # same games as the corresponding named player in each rotation.
        original = ["sprint"] * 3
        expected = search.match(ids, ["sprint-v2", "sprint", "sprint"], workers=3)
        actual = search.match(
            ids, original, workers=2, role_actors=[upgraded, None, None]
        )
        np.testing.assert_array_equal(actual, expected)
        both = search.match(
            ids,
            ["sprint-v2"] * 3,
            workers=4,
            role_actors=[None, search.SPRINT, search.SPRINT],
        )
        np.testing.assert_array_equal(both, expected)
        with self.assertRaises(ValueError):
            search.Lineup(["checklist"] * 3, role_actors=[upgraded] * 3)
        with self.assertRaises(ValueError):
            search.Lineup(original, role_actors=[upgraded[1:]] * 3)
        with self.assertRaises(ValueError):
            search.Lineup(original, role_actors=[None])

    def test_evolving_population_and_frozen_lineups_agree(self):
        # The batch chooses distinct weights in each physical seat. Compare
        # whole result rows, including wealth, shares and any rule frontier.
        ids = np.arange(93) * 3 + 82002
        seeds = engine.mixed(ids)
        params = np.stack(
            [search.SPRINT, search.actor("sprint2"), search.actor("sprint3")]
        )
        seats = ["rally-v3", "gallop", "rally"]
        players = search.Lineup(seats)
        ids_by_seat = np.random.default_rng(39).integers(3, size=(len(ids), 3))
        self.assertGreater(len(np.unique(ids_by_seat, axis=0)), 15)
        actual = players.variants(seeds, ids_by_seat, params, workers=4)
        for choice in np.unique(ids_by_seat, axis=0):
            mask = (ids_by_seat == choice).all(axis=1)
            expected = search.match(
                ids[mask], seats, workers=1, role_actors=params[choice]
            )
            np.testing.assert_array_equal(actual[mask], expected)
        np.testing.assert_array_equal(
            players.variants(seeds, [1, 0, 2], params, workers=1),
            search.match(ids, seats, workers=2, role_actors=params[[1, 0, 2]]),
        )
        for choice in ([-1, 1, 1], [1, 256, 1], [1, 3, 0], [1, 0.1, 1]):
            with self.assertRaises(ValueError):
                players.variants(seeds, choice, params)
        with self.assertRaises(ValueError):
            players.variants(seeds, [1, 0, 2], params[:, 1:])
        with self.assertRaises(ValueError):
            search.Lineup(["sprint"] * 3).variants(seeds, [1, 0, 2], params)

    def test_lineup_with_external_players(self):
        ids = np.arange(18, dtype=np.uint64)
        rotation = ids % 3
        games = engine.Games(engine.mixed(ids))
        lineup = search.Lineup([None, "neural", "sprint"])
        for _ in range(500):
            mid = lineup.advance(games, workers=3, rotation=rotation)
            live = mid[:, 0] < 9
            if not live.any():
                break
            self.assertTrue((mid[live, 1] == rotation[live]).all())
            actions = np.full(len(games), -1)
            for i in np.flatnonzero(live):
                actions[i] = games[i].choose("search")
            games.step(actions, workers=1)
        self.assertFalse(live.any())
        expected = search.match(ids, ["search", "neural", "sprint"])
        self.assertTrue((mid[:, 0] == 9).all())
        for i, k in enumerate(rotation):
            np.testing.assert_array_equal(
                np.roll(mid[i, 4:7], -int(k)), expected[i, :3]
            )
            np.testing.assert_array_equal(
                np.roll(games[i].state[8:11], -int(k)), expected[i, 3:6]
            )
        with self.assertRaises(ValueError):
            lineup.match(ids)
        with self.assertRaises(ValueError):
            lineup.advance(games, rotation=3)
        with self.assertRaises(ValueError):
            search.Lineup([4, "search", "sprint"])

    def test_seek_matches_turn_by_turn_play_and_stops_at_external_seats(self):
        ids = np.arange(30)
        races = ids % 10 + 1
        rotations = ids // 10
        seats = ["sprint", "checklist", "gambit"]
        players = search.Lineup(seats)
        for phase in ["manage", "bet", "card"]:
            games = engine.Games(ids)
            found = players.seek(
                games, phase, races, workers=3, rotation=rotations, role=2
            )
            for i, race in enumerate(races):
                g = engine.Game(i)
                matched = False
                while g.state[0] < 9 and g.state[2] <= race:
                    role = (int(g.state[1]) - rotations[i]) % 3
                    if g.phase == phase and g.state[2] == race and role == 2:
                        matched = True
                        break
                    g.apply(g.choose(seats[role]))
                self.assertEqual(found[i], matched)
                self.assertEqual(games[i].public(), g.public())
        games = engine.Games([0, 1])
        external = search.Lineup([None, "sprint", "sprint"])
        self.assertFalse(external.seek(games, "manage", 2).any())
        self.assertTrue(external.seek(games, "entry", 1).all())
        for kw in [{"role": 3}, {"rotation": -1}, {"rotation": [0, 3]}]:
            with self.assertRaises(ValueError):
                players.seek(games, "entry", 1, **kw)
        for phase, race in [("done", 1), ("entry", 11), ("manage", 0), ("entry", 1.5)]:
            with self.assertRaises(ValueError):
                players.seek(games, phase, race)

    def test_frozen_review_matches_ranking_and_paired_full_games(self):
        games = engine.Games([0, 1])
        player = search.Lineup(["sprint"] * 3)
        self.assertTrue(player.seek(games, "manage", 2).all())
        g = games[1]
        before = g.public()
        proposals = g.legal()[:7]
        prices = search.rank(g, 32, seed=23, workers=1, generation=2)
        by_action = {r["action"]: r for r in prices}
        judge = study.Judge(search.Search(generation=2))
        mean, failed = judge.price(g, proposals, 32, 23)
        np.testing.assert_array_equal(mean, [by_action[a]["win"] for a in proposals])
        np.testing.assert_array_equal(
            failed, [by_action[a]["unresolved"] for a in proposals]
        )
        full = study.Judge(["sprint"] * 3)
        values, counts = full.price(g, proposals, 24, 23)
        direct = search.audit_draws(g, proposals, 24, seed=23, lineup=player)
        np.testing.assert_array_equal(values, np.maximum(direct, 0).mean(axis=1))
        np.testing.assert_array_equal(counts, (direct < 0).sum(axis=1))
        self.assertEqual(g.public(), before)

    def test_wager_study_reproducibility(self):
        base = search.Search(generation=2)
        policies = study.wager_sweep(base, [8, 24])
        args = (["sprint"] * 3, policies, base, "bet", 23219, 30, 24)
        serial, parallel = study.collect(*args, 1), study.collect(*args, 3)
        for k in serial:
            np.testing.assert_array_equal(serial[k], parallel[k])
        report = study.summarize(serial, policies)
        self.assertEqual(report["baseline"], "single-8")
        self.assertEqual(report["by_race"][1]["positions"], 3)
        self.assertEqual(report["overall"]["policies"]["single-8"]["change"], 0)
        self.assertEqual(len(report["overall"]["policies"]), 6)
        with self.assertRaises(ValueError):
            study.wager_sweep(base, [0])

    def test_value_study_changes_only_the_estimator_and_uses_fresh_finishes(self):
        names = ["sprint-relative", "sprint-projected"]
        seats = ["sprint"] * 3
        policies = study.value_sweep(names, 8, seats)
        old, new = policies.values()
        self.assertEqual(old.width, 2048)
        self.assertEqual(old.prior, 0)
        self.assertEqual(old.sims, new.sims)
        self.assertNotEqual(old.generation, new.generation)
        self.assertEqual(new.features, "projected_self")
        args = seats, policies, seats, "manage", 11005, 12, 24
        serial, parallel = study.collect(*args, 1), study.collect(*args, 3)
        for key in serial:
            np.testing.assert_array_equal(serial[key], parallel[key])
        # A terminal tie share is an integer number of sixths. A market
        # network forecast would not fall on this grid.
        units = serial["means"] * 24 * 6
        np.testing.assert_allclose(units, np.round(units), atol=1e-5)
        for invalid in (["sprint", "bi", "sprint"], ["champion"] * 3):
            with self.assertRaises(ValueError):
                study.value_sweep(names, 8, invalid)
        with self.assertRaises(ValueError):
            study.value_sweep(names, 0, seats)
        with self.assertRaises(ValueError):
            study.value_sweep(["second", "second"], 4, seats)

    def test_study_candidate_is_isolated_and_fingerprinted_for_replay(self):
        seats = ["sprint"] * 3
        policies = study.value_sweep(
            ["sprint-relative", "sprint-relative-center"], 4, seats
        )
        old, new = policies.values()
        policies["candidate-pilot"] = old
        with (
            tempfile.TemporaryDirectory() as tmp,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            path = Path(tmp) / "pilot.npy"
            np.save(path, search.network(new.generation))
            overrides = study.candidates([path])
            args = argparse.Namespace(
                seats=seats,
                phase="manage",
                first=2194,
                games=18,
                samples=4,
                workers=2,
                races=[2, 4],
                progress=False,
                save=Path(tmp) / "moves.npz",
                out=Path(tmp) / "study.json",
            )
            report = study.run(args, policies, seats, overrides)
            self.assertEqual(report["overrides"], ["candidate-pilot"])
            with np.load(args.save, allow_pickle=False) as data:
                self.assertTrue((data["choices"][:, 0] != data["choices"][:, 1]).any())
                for key in ("choices", "means"):
                    np.testing.assert_array_equal(data[key][:, 1], data[key][:, 2])
            saved = json.loads(args.out.read_text())
            expected = {key: saved["sha256"][key] for key in saved["overrides"]}
            restored, judge = study.restore(saved)
            self.assertEqual(judge, seats)
            self.assertEqual(restored["candidate-pilot"].generation, old.generation)
            self.assertEqual(
                study.fingerprints(study.candidates([path], expected)), expected
            )
            with self.assertRaisesRegex(ValueError, "different file names"):
                study.candidates([path, path])
            np.save(path, search.network(old.generation))
            for paths in ([], [path]):
                with self.assertRaisesRegex(ValueError, "original"):
                    study.candidates(paths, expected)

    def test_market_study_tracks_response_count_and_optional_time(self):
        judge = search.Search(generation=2)
        policies = {"before": search.BOTS["sprint"], "after": search.BOTS["neural"]}
        args = (["sprint"] * 3, policies, judge, "manage", 10482, 45, 16, 2)
        plain = study.collect(*args)
        timed = study.collect(*args, timings=True)
        for key in plain:
            np.testing.assert_array_equal(plain[key], timed[key])
        report = study.summarize(timed, policies)
        groups = report["by_managers_left"]
        self.assertEqual(sum(v["positions"] for v in groups.values()), 45)
        self.assertTrue(all(v["positions"] for v in groups.values()))
        self.assertTrue((timed["cpu_ns"] >= 0).all())
        self.assertGreater(report["overall"]["policies"]["after"]["cpu_ms"]["mean"], 0)

    def test_restore_custom_study_and_scheduled_settings(self):
        baseline = search.Search(generation=2)
        changes = search.Schedule(((1, baseline), (7, search.Search(forecast=True))))
        settings, _ = benchmark.describe(
            ["sprint", "scheduled", "review"], [3, changes, baseline]
        )
        report = {
            "settings": settings,
            "overall": {"policies": {"sprint": {}, "scheduled": {}}},
            "continuation": "next_market_or_terminal",
        }
        proposals, judge = study.restore(json.loads(json.dumps(report)))
        self.assertEqual(proposals["sprint"], 3)
        np.testing.assert_array_equal(judge.pack(), baseline.pack())
        for r in range(1, 11):
            np.testing.assert_array_equal(
                changes.at(r).pack(), proposals["scheduled"].at(r).pack()
            )
        report["continuation"] = ["sprint"] * 3
        self.assertEqual(study.restore(report)[1], ["sprint"] * 3)
        report["overall"]["policies"]["missing"] = {}
        with self.assertRaises(ValueError):
            study.restore(report)

    def test_lineup_budget(self):
        seeds = engine.mixed(np.arange(32))
        a, b = engine.Games(seeds), engine.Games(seeds)
        lineup = search.Lineup(["sprint"] * 3)
        for n in [0, 7, 48, 8, 10001]:
            np.testing.assert_array_equal(
                lineup.advance(a, n, 3), b.advance(n, search.SPRINT, 2)
            )
            np.testing.assert_array_equal(a.observe(), b.observe())

    def test_role_models_follow_the_seat_rotation(self):
        ids = np.arange(24)
        seats = ["search", "search", "sprint"]
        before = search.match(ids, seats, workers=1)
        same = search.match(
            ids,
            seats,
            workers=3,
            role_nets=[np.tile(search.NET, (9, 1)), search.NET, None],
        )
        np.testing.assert_array_equal(before, same)
        heads = np.tile(search.NET, (9, 1))
        heads[::2] = search.SECOND
        after = search.match(ids, seats, workers=2, role_nets=[heads, None, None])
        for i in range(3):
            g = engine.Game(engine.mixed(i))
            while g.state[0] < 9:
                role = (int(g.state[1]) - i) % 3
                g.apply(search.choose(g, seats[role], net=heads if role == 0 else None))
            np.testing.assert_array_equal(np.roll(g.state[8:11], -i), after[i, 3:6])
        with self.assertRaises(ValueError):
            search.match(ids, seats, net=heads, role_nets=[None] * 3)
        with self.assertRaises(ValueError):
            search.match(ids, seats, net=heads[:8])

    def test_promotion_test_preserves_full_deal_hashes_across_batches(self):
        first = 10**16 + 310 * 10**8
        opponents = ["rally", "rally"]
        a = search.Lineup(["rally", *opponents])
        b = search.Lineup(["rally-v2", *opponents])
        ids = np.arange(120, dtype=np.uint64) + first
        old, new = a.match(ids, 1), b.match(ids, 1)
        result = compare_lineups(a, b, first, len(ids), 3, 2, 17)
        for k, rows in (("old", old), ("new", new)):
            self.assertEqual(
                result.pop(k + "_results_sha256"), hashlib.sha256(rows).hexdigest()
            )
        self.assertEqual(result, paired_test(old, new, 3))
        with self.assertRaises(ValueError):
            compare_lineups(a, b, first, len(ids), 3, 1, 0)

    def test_paired_promotions(self):
        old = np.zeros((90, 11), np.int32)
        new = old.copy()
        new[:40, 0] = 6
        old[40:45, 0] = 6
        good = paired_test(old, new, 1)
        self.assertTrue(good["promote"])
        self.assertEqual(good["better"], 40)
        self.assertEqual(good["worse"], 5)
        self.assertAlmostEqual(good["change"], 35 / 90)
        self.assertLess(
            paired_test(old, new, 8)["adjusted_ci95"][0], good["adjusted_ci95"][0]
        )
        self.assertFalse(paired_test(new, old, 1)["promote"])
        self.assertFalse(paired_test(new, new, 1)["promote"])
        self.assertFalse(paired_test(old[:15], new[:15], 1)["promote"])
        new[-1, 7] = 1
        self.assertFalse(paired_test(old, new, 1)["promote"])
        with self.assertRaises(ValueError):
            paired_test(old, new[:-1], 1)

    def test_tournament_batches_preserve_deals_and_statistics(self):
        names = ["pace", "sprint", "sprint-v2"]
        first = 2**64 - 99
        ids = np.arange(99, dtype=np.uint64) + np.uint64(first)
        direct = search.match(ids, names, 2)
        old = search.match(ids, ["sprint", *names[1:]], 1)
        single = benchmark.tournament(names, first, 99, 2, compare="sprint")
        chunks = benchmark.tournament(names, first, 99, 3, batch=13, compare="sprint")
        for result in (single, chunks):
            del result["batch"], result["seconds"], result["workers"]
            del result["comparison"]["baseline_seconds"]
        self.assertEqual(chunks, single)
        self.assertEqual(
            chunks["data_sha256"], hashlib.sha256(direct.astype("<i4")).hexdigest()
        )
        self.assertEqual(
            chunks["comparison"]["baseline_sha256"],
            hashlib.sha256(old.astype("<i4")).hexdigest(),
        )
        for seat in range(3):
            self.assertAlmostEqual(
                chunks["focal_by_seat"][seat]["mean"],
                direct[ids % 3 == seat, 0].mean() / 6,
            )
            self.assertAlmostEqual(
                chunks["mean_wealth"][seat], direct[:, seat + 3].mean() / 6
            )
        delta = (direct[:, 0] - old[:, 0]) / 6
        self.assertAlmostEqual(
            chunks["comparison"]["paired_se"], delta.std(ddof=1) / np.sqrt(len(ids))
        )
        with self.assertRaises(ValueError):
            benchmark.tournament(names, first, 99, 2, batch=0)

    def test_tournament_checkpoints_shard_and_merge_in_deal_order(self):
        names = ["sprint-v2", "checklist", "sprint"]
        first = 2**64 - 99
        args = names, first, 99
        options = {"batch": 13, "compare": "sprint", "timings": True}
        serial = benchmark.tournament(*args, 1, **options)
        with tempfile.TemporaryDirectory() as tmp:
            options["checkpoint"] = Path(tmp)
            jobs = []
            for part in (3, 1, 2):
                if part == 2:
                    with self.assertRaisesRegex(ValueError, "Missing tournament"):
                        benchmark.tournament(*args, 2, **options, merge_only=True)
                one = benchmark.tournament(*args, 2, **options, shard=(part, 3))
                self.assertNotIn("comparison", one)
                self.assertEqual(one["reused"], 0)
                jobs.append(one["games"])
            self.assertEqual(sum(jobs), 99)
            with patch.object(search.Lineup, "match", side_effect=AssertionError):
                saved = benchmark.tournament(*args, 1, **options, merge_only=True)
                self.assertEqual(saved, benchmark.tournament(*args, 1, **options))
            self.assertEqual(saved.pop("reused_games"), 99)
            self.assertEqual(saved["comparison"].pop("reused_games"), 99)
            for result in (serial, saved):
                for key in ("seconds", "cpu_seconds"):
                    self.assertGreaterEqual(result.pop(key), 0)
                    self.assertGreaterEqual(
                        result["comparison"].pop("baseline_" + key), 0
                    )
            self.assertEqual(serial, saved)
            # Identical installed settings with different learned parameters
            # must invalidate the affected side, preserving the control games.
            with self.assertRaisesRegex(ValueError, "Missing tournament"):
                benchmark.tournament(
                    *args, 1, **options, merge_only=True, actor_candidate=search.SPRINT
                )
            updated = benchmark.tournament(
                *args, 1, **options, actor_candidate=search.SPRINT
            )
            self.assertEqual(updated["reused_games"], 0)
            self.assertEqual(updated["comparison"]["reused_games"], 99)

    def test_tournament_checkpoint_detects_truncation_and_misplaced_blocks(self):
        args = ["sprint", "sprint", "checklist"], 810, 36, 1
        with tempfile.TemporaryDirectory() as tmp:
            options = {"batch": 12, "checkpoint": Path(tmp)}
            direct = benchmark.tournament(*args, **options)
            paths = sorted(Path(tmp).glob("*/*.npz"))
            self.assertEqual(len(paths), 3)
            paths[1].unlink()
            partial = benchmark.tournament(*args, **options)
            self.assertEqual(partial["data_sha256"], direct["data_sha256"])
            self.assertEqual(partial["reused_games"], 24)
            for content in (paths[0].read_bytes(), b"broken"):
                paths[1].write_bytes(content)
                with self.assertRaisesRegex(
                    ValueError, "Invalid tournament checkpoint"
                ):
                    benchmark.tournament(*args, **options, merge_only=True)
            for invalid in [(0, 3), (3, 2), (1, 4)]:
                with self.assertRaisesRegex(ValueError, "shard"):
                    benchmark.tournament(*args, **options, shard=invalid)
            with self.assertRaisesRegex(ValueError, "full tournament"):
                benchmark.tournament(
                    *args, **options, shard=(1, 2), out=Path(tmp) / "x.json"
                )
        with self.assertRaisesRegex(ValueError, "checkpoint directory"):
            benchmark.tournament(*args, merge_only=True)

    def test_private_books_preserve_fixed_rivals_and_the_original_models(self):
        games = np.arange(63) + 243111
        book = forecast.opening_model()
        answer = forecast.opening_model("response")
        # These two policies differ only by their published first wager.
        original = ["rally-v4"] * 3
        expected = search.match(games, ["rally-v3", *original[1:]], 1)
        actual = search.match(games, original, 2, role_books=[book, None, None])
        np.testing.assert_array_equal(actual, expected)
        other = search.match(
            games,
            ["rally-v3", "rally-v4", "rally-v3"],
            1,
            role_books=[answer, book, answer],
        )
        np.testing.assert_array_equal(
            other, search.match(games, ["rally-v4", "rally-v3", "rally-v4"], 1)
        )
        with tempfile.TemporaryDirectory() as tmp:
            result = benchmark.tournament(
                original,
                243111,
                63,
                2,
                book_candidate=book,
                compare="rally-v3",
                checkpoint=tmp,
            )
            self.assertIn("book_candidate", result["sha256"])
            self.assertEqual(
                result["data_sha256"], result["comparison"]["baseline_sha256"]
            )
            with self.assertRaisesRegex(ValueError, "Missing tournament"):
                benchmark.tournament(
                    original,
                    243111,
                    63,
                    2,
                    book_candidate=answer,
                    compare="rally-v3",
                    checkpoint=tmp,
                    merge_only=True,
                )
        for policy in ("checklist", "sprint-v3"):
            with self.assertRaisesRegex(ValueError, "opening book"):
                search.Lineup([policy] * 3, role_books=[book, None, None])
        with self.assertRaisesRegex(ValueError, "three opening"):
            search.Lineup(original, role_books=[book])
        with self.assertRaisesRegex(ValueError, "opening table"):
            search.Lineup(original, role_books=[book[0], None, None])

    def test_tournament_actor_override_is_local_to_the_focal_role(self):
        names = ["sprint-v2"] * 3
        trial = benchmark.tournament(
            names, 22, 120, 2, actor_candidate=search.SPRINT, compare="sprint"
        )
        self.assertIn("actor_candidate", trial["sha256"])
        self.assertEqual(trial["data_sha256"], trial["comparison"]["baseline_sha256"])
        self.assertEqual(trial["comparison"]["change"], 0)
        with self.assertRaises(ValueError):
            benchmark.tournament(names, 22, 120, 2, actor_candidate=np.zeros(10))

    def test_streamed_utility_handles_frontiers_and_ties(self):
        results = benchmark.Standings()
        rows = np.zeros((6, 11), np.int32)
        rows[:3, :3] = [[2, 2, 2], [3, 3, 0], [0, 0, 6]]
        rows[3:, 7] = 3
        rows[3:, 0] = 6
        rows[3:, 3] = 1200
        for i in range(len(rows)):
            results.add(np.array([i]), rows[i : i + 1])
        report = results.report()
        self.assertEqual(report["ties"], 2)
        self.assertEqual(report["sole_wins"], [0, 0, 1])
        self.assertEqual(report["outcomes"], {"ok": 3, "no_survivors": 3})
        self.assertEqual(report["mean_wealth"], [0, 0, 0])
        self.assertAlmostEqual(report["wins"][0]["mean"], 5 / 36)
        self.assertAlmostEqual(paired_test(rows, rows, 1)["challenger"], 5 / 36)

    def test_stratified_search(self):
        cfg = search.Search(
            sims=(7,) * 9,
            balanced=True,
            refine=17,
            finalists=6,
            neural=0.45,
            hedge=10,
            features="field",
        )
        ids = np.arange(6)
        seats = [cfg, "sprint", "checklist"]
        single = search.match(ids, seats, workers=1)
        np.testing.assert_array_equal(single, search.match(ids, seats, workers=3))
        self.assertTrue((single[:, 7] == 0).all())
        with self.assertRaises(ValueError):
            search.Search(features="invalid").pack()

    def test_joint_plan_matches_independent_entry_ticket_and_insurance_tree(self):
        # Enumerate the opening independently by walking live public prompts.
        # A separate rank at insurance does no grouping across tickets.
        g = engine.Game(42)
        before = g.public()
        us = g.state[1]
        seed, pilot, n = 21, 17, 81
        screen = (seed + (11400714819323198485 << 32)) % 2**64
        ranked = search.rank(g, n, seed=seed, plan=pilot, workers=2)
        self.assertEqual(
            ranked, search.rank(g.forks([3])[0], n, seed=seed, plan=pilot, workers=1)
        )
        for row in ranked:
            h = g.copy().apply(row["action"])
            while h.phase != "bet" or h.state[1] != us:
                h.apply(h.choose("sprint"))
            candidates = []
            for ticket in h.legal():
                k = h.copy().apply(ticket)
                while k.phase != "insurance" or k.state[1] != us:
                    k.apply(k.choose("sprint"))
                for estimate in search.rank(k, pilot, seed=screen, workers=1):
                    candidates.append(
                        (estimate["win"], estimate["action"], int(ticket), k)
                    )
            self.assertEqual(len(candidates), row["alternatives"])
            _, buy, bet, last = max(candidates, key=lambda x: (x[0], -x[1]))
            self.assertEqual(
                row["followup"], {"jockey": 0, "bet": bet, "insurance": buy}
            )
            selected = next(
                r for r in search.rank(last, n, seed=seed) if r["action"] == buy
            )
            for key in ("win", "se", "unresolved", "upper"):
                self.assertEqual(selected[key], row[key])
            self.assertEqual(planning.explain(g, row, "sprint")[-1]["action"], buy)
        self.assertEqual(g.public(), before)

    def test_final_race_bound_includes_every_ticket_and_insurance_choice(self):
        g = load(engine.ROOT / "data/decision-final-plans.game")
        seed, pilot, n = 491, 4, 17
        screen = (seed + (11400714819323198485 << 32)) % 2**64
        rows = search.rank(g, n, seed=seed, plan=pilot, checklist=True, workers=2)
        p = g.state[1]
        for row in rows:
            h = g.forks([0])[0].apply(row["action"])
            while h.phase != "bet" or h.state[1] != p:
                # This table has no star jockeys. Only one choice precedes betting.
                if h.state[1] == p:
                    self.assertEqual(len(h.legal()), 1)
                h.apply(h.choose("checklist"))
            values = []
            for a in h.legal():
                k = h.copy().apply(a)
                while k.phase != "insurance" or k.state[1] != p:
                    k.apply(k.choose("checklist"))
                for estimate in search.rank(
                    k, pilot, seed=screen, checklist=True, workers=1
                ):
                    values.append(estimate["upper"])
            self.assertEqual(len(values), row["alternatives"])
            self.assertAlmostEqual(max(values), row["pilot_optimistic"])
        bound = planning.final_bound(g, rows, pilot, n, rows[0]["action"])
        self.assertEqual(bound["lines"], 5000)
        self.assertGreaterEqual(
            bound["best_upper"], max(r["pilot_optimistic"] for r in rows)
        )
        self.assertLessEqual(bound["selected_lower"], rows[0]["win"])
        with self.assertRaises(ValueError):
            planning.final_bound(g, rows[:2], pilot, n, rows[0]["action"])
        with self.assertRaises(ValueError):
            planning.final_bound(engine.Game(42), rows, pilot, n, rows[0]["action"])

    def test_final_plan_bounds_cover_exact_binomial_tails(self):
        # The largest chance of missing at a given cutoff occurs when
        # the true win rate approaches that cutoff from above.
        for draws in (1, 2, 7, 32, 128):
            for error in (0.025, 0.0001):
                last = 0.0
                for wins in range(draws):
                    q = planning._upper(wins / draws, draws, error)
                    self.assertGreaterEqual(q, last)
                    self.assertGreater(q, wins / draws)
                    tail = math.fsum(
                        math.comb(draws, i) * q**i * (1 - q) ** (draws - i)
                        for i in range(wins + 1)
                    )
                    self.assertLessEqual(tail, error + 1e-13)
                    last = q
                self.assertEqual(planning._upper(1, draws, error), 1)

    def test_planning_before_a_cancellation_and_after_the_market(self):
        g = engine.Game(42).apply(0).apply(0)
        rows = search.rank(g, 33, plan=5, workers=1)
        direct = search.rank(g, 33)
        self.assertTrue(all(not r["followup"] and r["alternatives"] == 1 for r in rows))
        self.assertEqual([r["win"] for r in direct], [r["win"] for r in rows])
        g = load(engine.ROOT / "data/bi-advice.txt")
        for rival in ("checklist", "sprint"):
            opts = {"plan": 3, "checklist": rival == "checklist"}
            rows = search.rank(g, 7, workers=3, **opts)
            other = search.rank(g, 20, workers=1, **opts)
            self.assertEqual(
                {r["action"]: r["followup"] for r in rows},
                {r["action"]: r["followup"] for r in other},
            )
            for r in rows[:3]:
                explained = planning.explain(g, r, rival)
                self.assertEqual(
                    {
                        m["phase"]: m["action"]
                        for m in explained
                        if m["policy"] == "planned"
                    },
                    r["followup"],
                )
        for bad in (-1, 0.1, 2**32):
            with self.assertRaises(ValueError):
                search.rank(g, 7, plan=bad)
        with self.assertRaises(ValueError):
            search.rank(load(engine.ROOT / "data/decision-live-exact.game"), 7, plan=1)

    def test_planned_confirmation_uses_the_last_decision_of_each_line(self):
        g = engine.Game(42)
        rows = search.rank(g, 9, plan=12, workers=1)
        a = planning.confirm(g, rows, "sprint", 42, seed=121, workers=2)
        b = planning.confirm(g, rows, "sprint", 42, seed=121, workers=1)
        self.assertEqual(a, b)
        control = controls.Control(2, generation=2)
        adjusted = search.confirm(
            g,
            [r["action"] for r in rows],
            samples=42,
            seed=121,
            workers=2,
            lineup=planning.FrozenPlans(g, rows, "sprint"),
            control=control,
        )
        for row, checked, adjusted_row in zip(rows, a, adjusted, strict=True):
            last, action, steps = planning.replay(g, row, "sprint")
            self.assertEqual(last.state[1], g.state[1])
            self.assertEqual(steps[-1]["phase"], "insurance")
            self.assertEqual(row["action"], checked["action"])
            expected = search.confirm(
                last, [action], samples=42, seed=121, control=control
            )
            self.assertEqual(checked["win"], expected[0]["win"])
            self.assertEqual(
                adjusted_row["control_variate"]["win"],
                expected[0]["control_variate"]["win"],
            )
        broken = dict(rows[0], followup={"insurance": 0})
        with self.assertRaises(ValueError):
            planning.replay(g, broken, "sprint")

    def test_plan_playoff_and_regret_bounds_use_the_same_frozen_replies(self):
        g = engine.Game(42)
        rows = search.rank(g, 9, plan=12, workers=1)
        fixed = planning.FrozenPlans(g, rows, "sprint")
        selected = [r["action"] for r in rows]
        direct = planning.confirm(g, rows, "sprint", 64, seed=124, workers=2)
        result = search.playoff(g, rows, 128, seed=124, lineup=fixed, workers=1)
        limits = confidence.certify(g, rows, 128, seed=124, lineup=fixed, workers=1)
        for checked in (limits, result):
            scores = {r["action"]: r["win"] for r in checked["ranking"]}
            self.assertEqual(set(scores), set(selected))
            for expected in direct:
                self.assertAlmostEqual(
                    scores[expected["action"]], expected["win"], places=7
                )
        with self.assertRaises(ValueError):
            fixed.positions(g.copy().apply(selected[0]), selected)
        with self.assertRaises(ValueError):
            planning.FrozenPlans(g, rows[:1] * 2, "sprint")
        with self.assertRaises(ValueError):
            planning.FrozenPlans(g, rows[:1], "sprint").positions(g, selected)

    def test_player_can_plan_through_insurance(self):
        cfg = search.Search(
            sims=(5, 6, 6, 8, 8, 0, 0, 0, 0),
            plan=3,
            complete_plan=True,
            joint=1,
            refine=8,
            finalists=3,
        )
        g = engine.Game(42)
        for _ in range(10):
            a = search.choose(g, cfg)
            batch = g.forks([0])
            search.Lineup([cfg] * 3).advance(batch, turns=1)
            self.assertIn(a, g.legal())
            self.assertEqual(batch[0].public(), g.forks([0])[0].apply(a).public())
            g.apply(a)
        ids = np.arange(6)
        names = [cfg, "sprint", "checklist"]
        np.testing.assert_array_equal(
            search.match(ids, names, 1), search.match(ids, names, 3)
        )
        for bad in (
            search.Search(complete_plan=True),
            search.Search(proxy=True, reply_width=8),
            search.Search(replies=1, reply_width=8),
            search.Search(replies=1, proxy=True, reply_width=65),
        ):
            with self.assertRaises(ValueError):
                bad.pack()

    def test_market_replay_equals_individual_rollouts(self):
        g = load(engine.ROOT / "data/bi-advice.txt")
        for checklist in (True, False):
            ordinary = search.rank(
                g, 43, workers=1, checklist=checklist, group_bets=False
            )
            for workers in (1, 3):
                self.assertEqual(
                    ordinary, search.rank(g, 43, workers=workers, checklist=checklist)
                )
        choices = g.legal()[:5]
        self.assertEqual(
            search.confirm(g, choices, 96, checklist=True),
            search.confirm(
                g,
                choices,
                96,
                lineup=search.Lineup(["sprint", "checklist", "checklist"]),
            ),
        )

    def test_reuse_workers_across_steps_and_recover_after_a_rejected_move(self):
        ids = np.arange(157)
        with engine.Workers(3, ranges=2) as pool:
            batch = engine.Games(ids, workers=pool)
            serial = engine.Games(ids, workers=1)
            for _ in range(7):
                offsets, choices = batch.legal(workers=pool)
                moves = choices[offsets[:-1]]
                batch.step(moves, workers=pool)
                serial.step(moves, workers=1)
            before = batch.observe(workers=pool, with_cards=True)
            with self.assertRaises(ValueError):
                batch.step(np.full(len(ids), 61424), workers=pool)
            np.testing.assert_array_equal(
                before, serial.observe(workers=1, with_cards=True)
            )
            np.testing.assert_array_equal(
                before, batch.observe(workers=pool, with_cards=True)
            )
            lineup = search.Lineup(["sprint", "checklist", "sprint-v2"])
            np.testing.assert_array_equal(
                lineup.advance(batch, 50, pool), lineup.advance(serial, 50, 1)
            )
            # Nested requests may originate in a worker. They must not block
            # waiting for the same occupied threads.
            counts = np.zeros(13, int)

            def nested(i, j):
                def increment(a, b):
                    counts[i + a : i + b] += 1

                engine.parallel(increment, j - i, pool)

            engine.parallel(nested, len(counts), pool)
            np.testing.assert_array_equal(counts, np.ones_like(counts))
            with self.assertRaisesRegex(RuntimeError, "worker failure"):
                engine.parallel(lambda i, j: self._fail_worker(i), 5, pool)
            np.testing.assert_array_equal(
                batch.advance(None, workers=pool), serial.advance(None, workers=1)
            )
        with self.assertRaisesRegex(RuntimeError, "closed"):
            batch.advance(10, workers=pool)
        with self.assertRaises(ValueError):
            engine.Workers(2, ranges=0)

    def test_step_benchmark_reaches_the_same_outcomes_for_any_step_limit(self):
        for policy in ("checklist", "sprint", "rally-v4"):
            first = benchmark.step_speed(17, 2, policy, 1)
            more = benchmark.step_speed(17, 3, policy, 12)
            self.assertEqual(first["terminal_sha256"], more["terminal_sha256"])
            self.assertEqual(first["summaries_checked"], 34)
            self.assertEqual(more["decisions"], 12 * 17)
            self.assertEqual(more["steps"], 12)
        with self.assertRaises(ValueError):
            benchmark.step_speed(17, 3, "sprint", 0)

    @staticmethod
    def _fail_worker(i):
        if i == 0:
            raise RuntimeError("worker failure")

    def test_batch_scores_and_finished_rows(self):
        games = engine.Games(np.arange(16))
        for i in range(len(games)):
            games[i : i + 1].advance(10001 if i == 2 else 13 * i, workers=1)
        states = games.observe(with_cards=True)
        seeds = engine.mixed(np.arange(len(games)) + 314)
        for depth, generation in [(1, 2), (1, 3), (2, 4), (10, 2)]:
            batch = search.rank_batch(
                games, seeds, samples=4, depth=depth, generation=generation, workers=3
            )
            for i, seed in enumerate(seeds):
                single = (
                    search.rank(
                        games[i],
                        4,
                        depth=depth,
                        seed=seed,
                        workers=1,
                        generation=generation,
                    )
                    if states[i, 0] < 9
                    else []
                )
                self.assertEqual(batch.ranking(i), single)
                self.assertEqual(batch.best[i], single[0]["action"] if single else -1)
        np.testing.assert_array_equal(games.observe(with_cards=True), states)
        self.assertEqual(batch.best[2], -1)
        games.step(batch.best)
        np.testing.assert_array_equal(games[2].state, states[2, :216])
        one = search.rank_batch(games[:1], samples=1)
        self.assertTrue(np.isnan(one.se).all())
        self.assertIsNone(one.ranking(0)[0]["se"])
        self.assertEqual(search.rank_batch(games[:0]).offsets.tolist(), [0])
        with self.assertRaises(ValueError):
            search.rank_batch(games, seeds[:-1])
        with self.assertRaises(IndexError):
            batch.ranking(-1)

    def test_branch_and_recycle(self):
        games = engine.Games([0, 1, 2, 2**64 - 1])
        games.advance(50)
        rows = [3, 0, 1, 3]
        before = games.observe(with_cards=True)
        branches = games.fork(rows, [98, 99, 100, 98], workers=3)
        np.testing.assert_array_equal(branches.observe(with_cards=True), before[rows])
        results = branches.advance(10001)
        np.testing.assert_array_equal(results[0], results[-1])
        np.testing.assert_array_equal(games.observe(with_cards=True), before)
        for invalid in [[0, 0], [1], [-1, 3], [3, 4], [1.1, 0.1]]:
            with self.assertRaises((IndexError, ValueError)):
                games.reset([5, 6], rows=invalid)
            np.testing.assert_array_equal(games.observe(with_cards=True), before)
        games.reset([5, 6], rows=[3, 0], workers=2)
        after = games.observe(with_cards=True)
        np.testing.assert_array_equal(
            after[[3, 0]], engine.Games([5, 6]).observe(with_cards=True)
        )
        np.testing.assert_array_equal(after[1:3], before[1:3])
        # Reseeding keeps both return queues. Compare explicit branches to
        # the advisor's identical full-game draws with no private state access.
        root = load(engine.ROOT / "data/decision-live-exact.game")
        n = 64
        streams = engine.mixed(
            17 + np.arange(n, dtype=np.uint64) * np.uint64(11400714819323198485)
        )
        clones = root.forks(streams)
        self.assertEqual(clones[0].public(), root.public())
        a = root.legal()[0]
        clones.step(np.full(n, a, dtype=np.int32))
        final = search.Lineup(["sprint"] * 3).advance(clones)
        value = search.confirm(root, [a], n, seed=17)[0]["win"]
        self.assertAlmostEqual(value, final[:, 4 + root.state[1]].mean() / 6)

    def test_decision_credit_uses_incumbent_continuations(self):
        first, n, samples = 802, 12, 12
        seats = ["pace", "sprint", "checklist"]
        old = ["sprint", *seats[1:]]
        credit, actual = attribute.collect(seats, "sprint", first, n, samples, 3)
        again, played = attribute.collect(seats, "sprint", first, n, samples, 1)
        np.testing.assert_array_equal(credit, again)
        np.testing.assert_array_equal(actual, played)
        ids = np.arange(n) + first
        for i, lineup in enumerate((seats, old)):
            expected = search.match(ids, lineup, 2)
            np.testing.assert_array_equal(actual[:, i], expected[:, 0])
            np.testing.assert_array_equal(actual[:, i + 2], expected[:, 7])
        report = attribute.summarize(credit, actual, samples)
        # Pace and Sprint have identical policies except for betting.
        self.assertGreater(report["continuations"], 0)
        self.assertEqual(report["total"]["change"], report["phases"]["bet"]["change"])
        self.assertTrue((abs(credit[..., 2]) <= 6 * samples * credit[..., 1]).all())
        self.assertTrue((credit[..., 2] < 0).any())
        # Trace one whole path separately and recover its sample-by-sample
        # effect for every disagreement from the public advisor.
        g = engine.Game(engine.mixed(first))
        focal = first % 3
        branch = int(engine.mixed(first ^ 0x348B912F8AF039C1))
        effects = np.zeros((10, 9), np.int64)
        while g.state[0] < 9:
            phase, actor, race = g.state[:3]
            a = search.choose(g, seats[(actor - focal) % 3])
            if actor == focal:
                branch = (branch + 11400714819323198485) % (1 << 64)
                b = search.choose(g, "sprint")
                if a != b:
                    results = search.confirm(
                        g,
                        [b, a],
                        samples,
                        seed=int(engine.mixed(branch)),
                        workers=1,
                        lineup=search.Lineup(old),
                    )
                    delta = results[1]["win"] - results[0]["win"]
                    effects[race - 1, phase] += round(6 * samples * delta)
            g.apply(a)
        np.testing.assert_array_equal(effects, credit[0, ..., 2])
        same, actual = attribute.collect(old, "sprint", first, n, samples, 2)
        self.assertFalse(same[..., 1:].any())
        np.testing.assert_array_equal(actual[:, 0], actual[:, 1])
        with self.assertRaises(ValueError):
            attribute.collect([None, "sprint", "sprint"], "sprint", first, n, samples)

    def test_public_bi_continuations(self):
        try:
            engine.reference()
        except FileNotFoundError:
            self.skipTest("The reference BI bundle is optional")
        g = load(engine.ROOT / "data/decision-live-exact.game")
        before = g.public()
        ranked = search.rank(g, 64, seed=550, bi=True)
        self.assertEqual(ranked[0]["action"], 1)
        audited = search.confirm(
            g, [r["action"] for r in ranked], 64, bi=True, seed=550
        )
        for actual, expected in zip(audited, ranked):
            self.assertAlmostEqual(actual["win"], expected["win"])
        self.assertEqual(before, g.public())
        g = load(engine.ROOT / "data/bi-advice.txt")
        self.assertEqual(
            search.rank(g, 8, bi=True, workers=2),
            search.rank(g, 8, bi=True, workers=1, group_bets=False),
        )
        choices = g.legal()[:2]
        a = search.confirm(g, choices, 4, bi=True, workers=1)
        self.assertEqual(a, search.confirm(g, choices, 4, bi=True, workers=4))
        with self.assertRaises(ValueError):
            search.rank(g, 1, bi=True, checklist=True)

    def test_converter_repairs_an_incomplete_reference_cache(self):
        cell = (
            "bimodel 1\ncell r{}_m{}\nfeatures 196\nnames me_active,me_cash\n"
            "base 0.3\ntrees 1\ntree 3\n1 1000.25 1 2 0\n"
            "-1 0 -1 -1 0.1\n-1 0 -1 -1 0.2\nend\n"
        )
        text = "".join(cell.format(r, i) for r in range(2, 11) for i in range(4))
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "test.txt"
            src.write_text(text)
            path = convert.convert(src, cache=tmp)
            expected = path.read_bytes()
            for damaged in [expected[:32], expected[:-1] + bytes([expected[-1] ^ 1])]:
                path.write_bytes(damaged)
                self.assertEqual(convert.convert(src, cache=tmp).read_bytes(), expected)
            for invalid in [
                text[:-6],
                text.replace("base 0.3", "base nan"),
                text.replace("1 2 0", "1 3 0"),
            ]:
                src.write_text(invalid)
                with self.assertRaises(ValueError):
                    convert.convert(src, cache=tmp)

    def test_http(self):
        cmd = [
            sys.executable,
            "-m",
            "derby_ml",
            "serve",
            "--port",
            "0",
            "--samples",
            "4",
            "--bot",
            "sprint",
        ]
        with subprocess.Popen(
            cmd,
            cwd=engine.ROOT,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
        ) as server:
            try:
                self.assertTrue(
                    select.select([server.stdout], [], [], 15)[0],
                    "Local server startup timed out",
                )
                url = server.stdout.readline().strip().split()[-1]
                client = build_opener(ProxyHandler({}))
                self.assertTrue(url.startswith("http://127.0.0.1:"))

                def request(path, post=False):
                    req = Request(url + path, method="POST" if post else "GET")
                    with client.open(req, timeout=10) as res:
                        return (
                            json.load(res)
                            if res.headers.get_content_type() == "application/json"
                            else res.read()
                        )

                self.assertIn(b"app.js", request("/"))
                ready = request("/api/game")
                self.assertEqual(ready["status"], "none")
                self.assertIn("pace", ready["bots"])
                initial = request("/api/new?seed=42&bot=pace&v=0", True)
                self.assertEqual(initial["bot"], "pace")
                self.assertEqual(initial["advice"]["rollout_rival"], "sprint")
                self.assertEqual(initial["advice"]["audit_rival"], "pace")
                saved = request(f"/api/save?v={initial['version']}")
                self.assertIn(b"game 42 0 strict", saved)
                plan = f"/api/plan?v={initial['version']}"
                planned = request(plan, True)
                self.assertEqual(request(plan, True), planned)
                self.assertEqual(request(f"/api/save?v={initial['version']}"), saved)
                self.assertEqual(planned["state"], initial["state"])
                self.assertEqual(planned["advice"], initial["advice"])
                self.assertGreater(planned["plans"]["count"], len(initial["actions"]))
                self.assertEqual(
                    len(planned["plans"]["shortlist"]), min(6, len(initial["actions"]))
                )
                for item in planned["plans"]["shortlist"]:
                    self.assertLess(item["id"], len(initial["labels"]))
                    self.assertEqual(item["line"][-1]["phase"], "insurance")
                confirm_plans = f"/api/check-plans?v={initial['version']}"
                planned = request(confirm_plans, True)
                self.assertEqual(request(confirm_plans, True), planned)
                self.assertEqual(
                    [a["action"] for a in planned["plans"]["confirmation"]],
                    [r["action"] for r in planned["plans"]["shortlist"]],
                )
                self.assertEqual(planned["state"], initial["state"])
                compare = f"/api/compare?v={initial['version']}"
                check = request(compare, True)
                self.assertEqual(check["state"], initial["state"])
                self.assertEqual(
                    check["comparison"][0]["id"], initial["advice"]["best"]
                )
                self.assertEqual(check, request(compare, True))
                bound = f"/api/check-all?v={initial['version']}"
                check = request(bound, True)
                self.assertEqual(check, request(bound, True))
                self.assertEqual(check["state"], initial["state"])
                certificate = check["certificate"]
                self.assertEqual(
                    check["actions"][certificate["id"]], certificate["action"]
                )
                self.assertLessEqual(
                    certificate["spent"], check["advice"]["check_budget"]
                )
                path = f"/api/scenarios?v={initial['version']}"
                check = request(path, True)
                self.assertEqual(check, request(path, True))
                self.assertEqual(check["state"], initial["state"])
                result = check["robust"]
                self.assertEqual(result["action"], check["actions"][result["id"]])
                self.assertLessEqual(
                    result["spent"], check["advice"]["scenario_budget"]
                )
                self.assertEqual(
                    len(result["estimates"]), len(check["advice"]["styles"])
                )
                for item in result["by_scenario"]:
                    self.assertEqual(
                        item["sample_leader"], check["actions"][item["id"]]
                    )
                self.assertEqual(saved, request(f"/api/save?v={initial['version']}"))
                with self.assertRaises(HTTPError) as error:
                    request("/api/new?seed=43&bot=bogus", True)
                self.assertEqual(error.exception.code, 400)
                error.exception.close()
                self.assertEqual(check, request("/api/game"))
                a = f"/api/act?id={initial['advice']['best']}&v={initial['version']}"
                state = request(a, True)
                snapshot = request(f"/api/save?v={state['version']}&decision=0")
                self.assertEqual(saved, snapshot)
                self.assertNotEqual(initial["version"], state["version"])
                with self.assertRaises(HTTPError) as error:
                    request(a, True)
                error.exception.close()
                self.assertEqual(error.exception.code, 409)
                undone = request(f"/api/undo?v={state['version']}", True)
                self.assertEqual(initial["state"], undone["state"])
                self.assertEqual(check["comparison"], undone["comparison"])
                self.assertEqual(planned["plans"], undone["plans"])
                self.assertEqual(check["certificate"], undone["certificate"])
                self.assertFalse(undone["reviews"])
            finally:
                server.terminate()

    @unittest.skipUnless(shutil.which("node"), "Node is optional")
    def test_ui_contract(self):
        table = Table("sprint", 4)
        frames = [json.dumps(table.current)]
        table.new(42)
        frames.append(json.dumps(table.current))
        table.plan()
        frames.append(json.dumps(table.current))
        table.check_plans()
        frames.append(json.dumps(table.current))
        table.compare()
        frames.append(json.dumps(table.current))
        table.check_all()
        frames.append(json.dumps(table.current))
        table.current["advice"]["scenario_budget"] = 2048
        table.check_all(scenarios=True)
        frames.append(json.dumps(table.current))
        while table.current["status"] == "decision":
            data = table.current
            if (
                data["phase"] in ("manage", "bet")
                or data["advice"]["method"] == "exact"
            ):
                frames.append(json.dumps(data))
            move = data["advice"]["best"]
            if not table.reviews:
                move = (move + 1) % len(data["actions"])
            table.act(move)
        self.assertEqual(table.current["status"], "over")
        frames.append(json.dumps(table.current))
        for name in ("bounded", "continuation"):
            table.new(1)
            table.game = load(engine.ROOT / f"data/decision-{name}.game")
            table.advance()
            frames.append(json.dumps(table.current))
        seed, pot, trail = transcript(engine.ROOT / "data/decision-final-plans.game")
        table.new(seed, pot, trail[:-2])
        self.assertEqual(table.game.phase, "entry")
        table.plan()
        self.assertGreater(table.current["plans"]["all_lines_bound"]["lines"], 4)
        frames.append(json.dumps(table.current))
        subprocess.run(
            ["node", "tests/verify_native_ui.mjs"],
            cwd=engine.ROOT,
            input="[" + ",".join(frames) + "]",
            text=True,
            check=True,
        )

    def test_saved_game(self):
        table = Table("sprint", 4)
        with self.assertRaises(ValueError):
            table.save()
        table.new(2**64 - 1, 5000)
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "decision.game"
            count = 0
            while table.current["status"] == "decision":
                before = table.game.public()
                saved = table.save()
                path.write_text(saved)
                self.assertEqual(load(path).public(), before)
                if count % 3 == 0:
                    restored = Table("sprint", 4)
                    restored.new(*transcript(path))
                    self.assertEqual(restored.game.public(), before)
                    self.assertEqual(restored.save(), saved)
                table.act(table.current["advice"]["best"])
                self.assertEqual(table.save(count), saved)
                count += 1
            path.write_text(table.save())
            self.assertEqual(load(path).public(), table.game.public())
            self.assertGreater(count, 10)
            table.undo()
            self.assertEqual(table.save(), saved)
            with self.assertRaises(ValueError):
                table.save(-1)
            with self.assertRaises(ValueError):
                table.new(1, 0, [10000])
            self.assertEqual(table.save(), saved)

    def test_web(self):
        table = Table("sprint", 4)
        table.new(42)
        while table.current["status"] == "decision":
            data = table.current
            json.dumps(data)
            chosen = data["advice"]["best"]
            if not table.reviews:
                previous = json.dumps(data["state"])
                table.act(chosen)
                table.undo()
                self.assertEqual(json.dumps(table.current["state"]), previous)
                self.assertFalse(table.reviews)
            table.act(chosen)
        self.assertEqual(table.current["status"], "over")
        self.assertEqual(len(table.results), 10)
        for result in table.results:
            if result["winner"] is not None:
                self.assertIn(result["winner_seat"], [0, 1, 2])
        table.undo()
        self.assertEqual(table.current["status"], "decision")


class LearningTest(unittest.TestCase):
    def test_resume_requires_all_public_training_outputs(self):
        with tempfile.TemporaryDirectory() as tmp:
            weights = Path(tmp) / "model.npy"
            samples = Path(tmp) / "samples.npz"
            np.save(weights, np.ones(3168, np.float32))
            self.assertTrue(manifest.reusable(weights, []))
            self.assertFalse(manifest.reusable(weights, ["--per-race"]))
            args = ["--save", samples]
            self.assertFalse(manifest.reusable(weights, args))
            fields = {"x": 1, "targets": 1, "actual": 1, "metadata": "{}"}
            np.savez(samples, **fields)
            self.assertTrue(manifest.reusable(weights, args))
            args.append("--save-projection")
            self.assertFalse(manifest.reusable(weights, args))
            np.savez(samples, **fields, projected=1)
            self.assertTrue(manifest.reusable(weights, args))
            np.save(weights, np.array([np.nan]))
            self.assertFalse(manifest.reusable(weights, args))
            weights.write_bytes(b"partial")
            self.assertFalse(manifest.reusable(weights, []))

    def test_conditioning_uses_training_rows_and_folds_into_standard_weights(self):
        rng = np.random.default_rng(1284)
        x = rng.normal(size=(60, 3, 64)).astype("f")
        x[:, :, 11] = 0
        x[::3, 1, 11] = 1
        x[:, :, 15] = x[:, :, 3]  # singular covariance
        x[:, :, 46] = 2
        weights = rng.normal(0, 0.1, size=3168).astype("f")
        for method in ("center", "whiten"):
            normalized, fold = value.condition(x, 6, method)
            np.testing.assert_array_equal(normalized[:, :, 11], x[:, :, 11])
            changed = x.copy()
            changed[:6, :, 2] += 999
            other, another_fold = value.condition(changed, 6, method)
            np.testing.assert_array_equal(normalized[6:], other[6:])
            np.testing.assert_array_equal(fold(weights), another_fold(weights))
            initial = fold.initialize(weights)
            np.testing.assert_allclose(fold(initial), weights, atol=1e-6)
            for mode in Mixing:
                seeded = value.forward(normalized, value.unpack(initial), coupled=mode)[
                    2
                ]
                reference = value.forward(x, value.unpack(weights), coupled=mode)[2]
                np.testing.assert_allclose(seeded, reference, atol=1e-6)
                pred = value.forward(normalized, value.unpack(weights), coupled=mode)[2]
                raw = value.forward(x, value.unpack(fold(weights)), coupled=mode)[2]
                np.testing.assert_allclose(raw, pred, atol=1e-6)
                self.assertFalse(raw[::3, 1].any())
        with self.assertRaises(ValueError):
            value.condition(x, len(x), "whiten")

    def test_sibling_training_only_changes_the_alternative_paths(self):
        names = ["pace", "checklist", "checklist"]
        first = 4100
        n = 18
        args = ("pace", "checklist", first, n, 8)
        serial, meta = siblings.dataset(*args, workers=1)
        other, _ = siblings.dataset(*args, workers=3)
        self.assertEqual(meta["excluded"], 0)
        for key in serial:
            np.testing.assert_array_equal(serial[key], other[key])
        ids = first + np.arange(n)
        rows, results = calibrate.observe(ids, names, workers=2)
        physical = (serial["roles"][:, None] + np.arange(3)) % 3
        index = (np.arange(n)[:, None], physical)
        factual = serial["x"][:, 0].transpose(0, 2, 1, 3)[index].transpose(0, 2, 1, 3)
        np.testing.assert_array_equal(rows, factual)
        np.testing.assert_allclose(results[:, :3], 6 * serial["actual"][index])
        np.testing.assert_allclose(serial["targets"].sum(axis=3), 1, atol=2e-6)
        # Compare the first decision of each sibling with the actual menu.
        games = engine.Games(engine.mixed(ids))
        lineup = search.Lineup(names)
        self.assertTrue(lineup.seek(games, "bet", 1, rotation=serial["roles"]).all())
        for i in range(n):
            options = serial["actions"][i, 0]
            self.assertEqual(options[0], games[i].choose("pace"))
            self.assertEqual(len(set(options)), 4)
            self.assertTrue(set(options) <= set(games[i].legal()))
        with self.assertRaises(ValueError):
            siblings.dataset("checklist", "self", 1, 4, 8)

    def test_terminal_siblings_match_fresh_public_replays(self):
        first = 17222
        seeds = engine.mixed(first + np.arange(9, dtype=np.uint64))
        for rival in ("self", "checklist"):
            args = ("sprint", rival, first, len(seeds), 2)
            data, meta = siblings.dataset(*args, workers=1, full=True)
            other, _ = siblings.dataset(*args, workers=3, full=True)
            short, short_meta = siblings.dataset(*args, workers=1)
            self.assertEqual(meta["excluded"], 0)
            self.assertIsNone(meta["successor"])
            self.assertEqual(meta["continuation"], "settlement")
            self.assertEqual(meta["baseline"], short_meta["successor"])
            self.assertEqual(
                Mixing.from_features(study.LAYOUT[meta["baseline"]]), Mixing.RELATIVE
            )
            for key, a in data.items():
                np.testing.assert_array_equal(a, other[key])
                if key != "targets":
                    np.testing.assert_array_equal(a, short[key])
            units = data["targets"] * 12
            np.testing.assert_allclose(units, np.rint(units))
            np.testing.assert_allclose(units.sum(-1), 12)
            opponent = "sprint" if rival == "self" else rival
            for i, k in enumerate([0, 3, 8]):
                seat = int(data["roles"][i])
                bots = [opponent] * 3
                bots[seat] = "sprint"
                g = engine.Game(seeds[i])
                phase = "bet" if not k else "manage"
                while (g.phase, *g.state[1:3]) != (phase, seat, k + 1):
                    g.apply(g.choose(bots[g.state[1]]))
                choices = data["actions"][i, k]
                self.assertEqual(choices[0], g.choose("sprint"))
                stream = engine.mixed(
                    np.array([int(seeds[i]) ^ (0xD41002 + k * 100003)], np.uint64)
                )[0]
                draws = engine.mixed(
                    np.array(
                        [int(stream), (int(stream) + search.STRIDE) % (1 << 64)],
                        np.uint64,
                    )
                )
                for j, action in enumerate(choices):
                    # The scalar replay uses the public rules all the way
                    # through the last turn. Reseed before any new draw.
                    branch = g.copy().apply(action)
                    while branch.state[2] == k + 1:
                        branch.apply(branch.choose(bots[branch.state[1]]))
                    self.assertEqual(branch.phase, "manage")
                    settled = branch.forks(draws, workers=1)
                    for d in range(len(draws)):
                        h = settled[d]
                        while h.state[0] < 9:
                            h.apply(h.choose(bots[h.state[1]]))
                    score = settled[0].state[11:14] + settled[1].state[11:14]
                    np.testing.assert_allclose(units[i, j, k], score)

    def test_sibling_refit_can_start_with_the_previous_predictions(self):
        with (
            tempfile.TemporaryDirectory() as tmp,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            args = argparse.Namespace(
                seed=75,
                epochs=2,
                batch=16,
                advantage=8,
                coupled=Mixing.RELATIVE,
                games=18,
                samples=1,
                first=12004,
                workers=1,
                collector="sprint",
                rival="self",
                full=True,
                condition="center",
                warm_start=True,
                data=None,
                save=Path(tmp) / "data.npz",
                out=Path(tmp) / "a.npy",
            )
            a = siblings.train(args)
            self.assertTrue(a["warm_start"])
            self.assertEqual(a["rate"], 0.0004)
            self.assertEqual(a["mixing"], "relative")
            args.data, args.save, args.out = args.save, None, Path(tmp) / "b.npy"
            with self.assertRaisesRegex(ValueError, "continuation"):
                siblings.train(args)
            args.full = False
            self.assertEqual(a, siblings.train(args))
            args.coupled = Mixing.LOCAL
            with self.assertRaisesRegex(ValueError, "mixing mode"):
                siblings.train(args)
            args.coupled = Mixing.RELATIVE
            args.rate = float("nan")
            with self.assertRaisesRegex(ValueError, "learning rate"):
                siblings.train(args)

    def test_symmetric_sibling_data_and_reproducible_refit(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "run.npy"
            save = Path(tmp) / "public.npz"
            args = argparse.Namespace(
                seed=124,
                epochs=1,
                batch=32,
                advantage=32,
                coupled=True,
                games=12,
                samples=6,
                first=9988,
                workers=2,
                collector="sprint-v2",
                rival="self",
                data=None,
                save=save,
                out=out,
            )
            with contextlib.redirect_stdout(io.StringIO()):
                a = siblings.train(args)
                args.data, args.save, args.out = save, None, Path(tmp) / "refit.npy"
                b = siblings.train(args)
            self.assertEqual(a["model_sha256"], b["model_sha256"])
            self.assertEqual(
                out.with_suffix(".json").read_bytes(),
                args.out.with_suffix(".json").read_bytes(),
            )
            self.assertEqual(len(a["stages"]), 9)
            with np.load(save, allow_pickle=False) as archive:
                self.assertEqual(archive["x"].shape, (12, 4, 9, 3, 64))
                self.assertFalse(archive["x"][..., 47].any())
            np.testing.assert_array_equal(np.load(out), np.load(args.out))

    def test_advisor_calibration_follows_rivals_and_exact_network(self):
        self.assertEqual(
            calibrate.defaults("checklist"), ("sprint-relative-checklist-center", None)
        )
        self.assertEqual(calibrate.defaults("sprint"), ("sprint-relative-center", None))
        name, fit = calibrate.defaults("bi")
        self.assertEqual(name, "sprint-relative-bi-center")
        self.assertEqual(fit["estimator"], name)
        self.assertEqual(fit["sha256"], calibrate.fingerprint(name))
        book, frozen = opening.book_values("bi")
        self.assertEqual(book, "backward2")
        self.assertEqual(frozen["sha256"], calibrate.fingerprint(book))
        self.assertNotEqual(frozen["sha256"], fit["sha256"])
        g = engine.Game(52)
        for rival, name in (
            ("sprint", "sprint-relative-center"),
            ("checklist", "sprint-relative-checklist-center"),
        ):
            check = rival == "checklist"
            self.assertEqual(
                search.rank(g, samples=12, checklist=check),
                search.rank(
                    g,
                    samples=12,
                    checklist=check,
                    generation=calibrate.ESTIMATORS[name],
                ),
            )
        assets = calibrate.MODELS
        with (
            tempfile.TemporaryDirectory() as path,
            patch.object(calibrate, "MODELS", Path(path)),
        ):
            self.assertEqual(calibrate.defaults("checklist"), ("second", None))
            self.assertEqual(calibrate.defaults("sprint"), ("second", None))
            for filename in ("checklist.npy", "advisor-checklist.json"):
                (Path(path) / filename).write_bytes((assets / filename).read_bytes())
            name, fit = calibrate.defaults("checklist")
            self.assertEqual(name, "checklist")
            self.assertEqual(fit["seats"], ["sprint", "checklist", "checklist"])
            default = search.rank(g, samples=12, checklist=True)
            self.assertEqual(
                default,
                search.rank(
                    g,
                    samples=12,
                    checklist=True,
                    generation=6,
                    calibration=fit["parameters"],
                ),
            )
            self.assertNotEqual(
                default, search.rank(g, samples=12, checklist=True, generation=6)
            )
            for field in ("sprint_fingerprint", "fingerprint"):
                with patch.object(calibrate, field, return_value="stale"):
                    self.assertEqual(
                        calibrate.defaults("checklist"), ("checklist", None)
                    )
        table = Table("checklist", samples=8)
        table.new(42)
        self.assertFalse(table.current["advice"]["calibrated"])
        self.assertEqual(
            table.current["advice"]["estimator"], "sprint-relative-checklist-center"
        )

    def test_listwise_gradients_and_partial_menus(self):
        rng = np.random.default_rng(572)
        params = [rng.normal(scale=0.04, size=shape) for shape in distill.SHAPES]
        x = rng.normal(size=(8, 320))
        ids = rng.integers(0, 128, (8, 6, 4), dtype=np.uint8)
        ids[:, -1] = 0
        mask = rng.random((8, 6)) > 0.4
        mask[:, 0] = True
        target = mask * rng.random((8, 6))
        target /= target.sum(1, keepdims=True)

        def loss():
            y = distill.forward(x, params)[2]
            p = distill._softmax(distill.gather(y, ids, mask))
            self.assertTrue((p[~mask] == 0).all())
            return -np.mean(np.log(np.maximum(p, 1e-30)) * target, axis=0).sum()

        for w, d in zip(
            params, distill.gradients(x, ids, target, mask, params), strict=True
        ):
            ix = np.unravel_index(abs(d).argmax(), d.shape)
            w[ix] += 1e-6
            hi = loss()
            w[ix] -= 2e-6
            lo = loss()
            w[ix] += 1e-6
            self.assertAlmostEqual(d[ix], (hi - lo) / 2e-6, places=6)

    def test_listwise_native_scores_and_collection(self):
        sample = distill.collect(24, 573, 1)
        np.testing.assert_array_equal(sample, distill.collect(24, 573, 3))
        self.assertTrue((sample["gaps"][:, :, 0] == 0).all())
        self.assertTrue((sample["gaps"] <= 0).all())
        self.assertLess(sample["ids"].max(), 128)
        rng = np.random.default_rng(574)
        params = [
            rng.normal(scale=0.08, size=shape).astype("f") for shape in distill.SHAPES
        ]
        weights = value.pack(params)
        g = engine.Game(54)
        with self.assertRaises(ValueError):
            distill.plan_scores(g, weights)
        markets = 0
        while g.state[0] < 9:
            if g.phase == "manage":
                actions, scores, x, ids = distill.plan_scores(g, weights)
                np.testing.assert_array_equal(g.legal(), actions)
                terms = distill.forward(x, params)[2]
                np.testing.assert_allclose(scores, terms[ids].sum(1), atol=3e-6)
                markets += 1
            g.apply(search.choose(g, "sprint"))
        self.assertGreater(markets, 9)

    def test_distilled_replies_do_not_require_the_reference(self):
        cfg = search.Search(
            sims=(12, 0, 0, 0, 0, 0, 0, 0, 0), proxy=True, width=8, checklist=True
        )
        ids = np.arange(24, dtype=np.uint64) + 1888
        with (
            patch.object(
                forecast,
                "reply_model",
                return_value=np.tile(forecast.planner_model(), (9, 1)),
            ),
            patch.object(search, "reference", side_effect=AssertionError),
        ):
            line = search.Lineup([cfg, "checklist", "sprint"])
            results = line.match(ids, 3)
            np.testing.assert_array_equal(results, line.match(ids, 1))
            for i, seed in enumerate(engine.mixed(ids[:3])):
                g = engine.Game(seed)
                rotation = int(ids[i] % 3)
                while g.state[0] < 9:
                    role = (int(g.state[1]) - rotation) % 3
                    g.apply(search.choose(g, [cfg, "checklist", "sprint"][role]))
                np.testing.assert_array_equal(
                    np.roll(g.state[8:11], -rotation), results[i, 3:6]
                )
            fallback = search.Lineup(
                [search.replace(cfg, proxy=False), "checklist", "sprint"]
            )
            self.assertTrue((fallback.match(ids, 1) != results).any())

    def test_bi_labels_and_audit(self):
        try:
            engine.reference()
        except FileNotFoundError:
            self.skipTest("The reference BI bundle is optional")
        rows = distill.collect(24, 911, 1, "bi")
        np.testing.assert_array_equal(rows, distill.collect(24, 911, 3, "bi"))
        self.assertTrue((rows["gaps"][:, :, 0] == 0).all())
        self.assertTrue((rows["gaps"] <= 0).all())
        report = distill.audit(forecast.MODELS / "planner.npy", 3, 912, "bi")
        self.assertGreater(report["decisions"], 27)
        self.assertLessEqual(report["decisions"], 54)
        self.assertEqual(len(report["top1_by_race"]), 9)
        self.assertLessEqual(report["recall"]["1"], report["recall"]["3"])

    def test_search_distillation_follows_the_teacher_in_each_seat(self):
        teacher = "focus-v2"
        rows = distill.collect(6, 365, 1, teacher)
        np.testing.assert_array_equal(rows, distill.collect(6, 365, 3, teacher))
        self.assertEqual(len(rows), 6)
        self.assertTrue((rows["gaps"][:, :, 0] == 0).all())
        self.assertTrue((rows["gaps"][:, :, 1:] <= -1).all())
        seeds = engine.mixed(np.arange(3, dtype=np.uint64) + 365 * 10**8)
        for seat, seed in enumerate(seeds):
            g = engine.Game(seed)
            while g.state[0] < 9:
                focal = seat == g.state[1]
                move = search.choose(g, teacher if focal else "sprint-v2")
                if focal and g.phase == "manage":
                    actions, _, x, ids = distill.plan_scores(
                        g, forecast.planner_model()
                    )
                    observed = rows[seat, g.state[2] - 2]
                    np.testing.assert_array_equal(observed["x"], x)
                    np.testing.assert_array_equal(
                        observed["ids"][0], ids[np.flatnonzero(actions == move)[0]]
                    )
                g.apply(move)

    def test_per_race_market_training_and_inference(self):
        with tempfile.TemporaryDirectory() as folder:
            dest = Path(folder)
            opts = argparse.Namespace(
                base=forecast.MODELS / "planner.npy",
                per_race=True,
                hard=True,
                teacher="cruise-v2",
                batch=16,
                epochs=2,
                temperature=2,
                seed=217,
                data=dest / "games.npy",
                save=None,
                out=dest / "new.npy",
            )
            np.save(opts.data, distill.collect(48, 225, 2))
            with contextlib.redirect_stdout(io.StringIO()):
                stats = distill.train(opts)
            self.assertEqual(len(stats["stages"]), 9)
            for stage in stats["stages"]:
                self.assertGreaterEqual(
                    stage["selected"]["agreement"], stage["initial"]["agreement"]
                )
            table = distill.load_planner(opts.out)
            self.assertEqual(table.shape, (9, *distill.PLANNER))
            # Make every row distinct even if small validation sets kept
            # the same initial weights for several races.
            table[:, -128:] += np.arange(9)[:, None]
            g = engine.Game(855)
            while g.state[0] < 9:
                if g.phase == "manage":
                    np.testing.assert_array_equal(
                        distill.plan_scores(g, table)[1],
                        distill.plan_scores(g, table[g.state[2] - 2])[1],
                    )
                g.apply(search.choose(g, "sprint"))
            np.save(opts.out, table[:8])
            with self.assertRaises(ValueError):
                distill.load_planner(opts.out)

    def test_matched_in_race_labels_follow_frozen_actor(self):
        with (
            tempfile.TemporaryDirectory() as folder,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            path = Path(folder)
            opts = argparse.Namespace(
                games=30,
                seed=571,
                samples=8,
                batch=16,
                trace=0.1,
                epochs=1,
                manager=forecast.MODELS / "manager.npy",
                base=forecast.MODELS / "second.npy",
                workers=2,
                self_play=True,
                out=path / "fit.npy",
                exploration=0,
            )
            for actor in ("sprint", "rally-v3"):
                opts.collector = actor
                opts.save = path / "fused.npz"
                opts.match_policy = False
                backward.train(opts)
                opts.save = path / "real.npz"
                opts.match_policy = True
                report = backward.train(opts)
                self.assertTrue(report["match_policy"])
                with np.load(path / "fused.npz") as first, np.load(opts.save) as second:
                    for key in ("x", "actual"):
                        np.testing.assert_array_equal(first[key], second[key])
                    self.assertEqual(
                        np.array_equal(first["targets"], second["targets"]),
                        actor == "sprint",
                    )
            opts.data, opts.save = opts.save, None
            with self.assertRaises(ValueError):
                backward.train(opts)

    def test_projected_training_and_calibration_agree_on_rotated_games(self):
        with (
            tempfile.TemporaryDirectory() as folder,
            contextlib.redirect_stdout(io.StringIO()),
        ):
            path = Path(folder)
            opts = argparse.Namespace(
                games=36,
                seed=671,
                samples=4,
                batch=16,
                trace=0.1,
                epochs=2,
                manager=forecast.MODELS / "manager.npy",
                base=forecast.MODELS / "second.npy",
                workers=2,
                self_play=True,
                collector="sprint",
                exploration=0,
                save_projection=True,
                out=path / "base.npy",
                save=path / "study.npz",
            )
            base = backward.train(opts)
            opts.data, opts.save, opts.save_projection = opts.save, None, False
            opts.project, opts.coupled = True, Mixing.RELATIVE
            opts.out = path / "projected.npy"
            fit = backward.train(opts)
            self.assertEqual(fit["source_model_sha256"], base["model_sha256"])
            self.assertEqual(fit["projection"], "self")
            ids = opts.seed * 10**8 + np.arange(opts.games)
            with (
                patch.dict(calibrate.ESTIMATORS, {"project": 250}),
                patch.dict(calibrate.LAYOUT, {250: "projected_self"}),
                patch.object(calibrate, "network", return_value=np.load(opts.out)),
            ):
                views, result = calibrate.observe(
                    ids, ["sprint"] * 3, 2, estimators=["project"]
                )
                with np.load(opts.data) as data:
                    physical = (ids[:, None] + np.arange(3)) % 3
                    index = (np.arange(opts.games)[:, None], physical)
                    projected = data["projected"].transpose(0, 2, 1, 3)[index]
                    np.testing.assert_array_equal(
                        views.projections["projected_self"],
                        projected.transpose(0, 2, 1, 3),
                    )
                    np.testing.assert_allclose(result[:, :3], 6 * data["actual"][index])
                with self.assertRaises(ValueError):
                    calibrate.predict(views.boards, 250)
                result[0, 3] = 1
                report = calibrate.evaluate(views, result, ["project"])
                self.assertEqual(report["resolved"], opts.games - 1)
                probs = calibrate.predict(views, 250)
                np.testing.assert_allclose(probs.sum(2), 1, atol=1e-6)
            opts.data = None
            with self.assertRaisesRegex(ValueError, "saved collection"):
                backward.train(opts)

    def test_refit_fixed_labels_and_opponent_pooling(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            opts = argparse.Namespace(
                games=36,
                seed=671,
                samples=4,
                batch=16,
                trace=0.1,
                epochs=2,
                manager=forecast.MODELS / "manager.npy",
                base=forecast.MODELS / "second.npy",
                workers=2,
                self_play=True,
                out=path / "base.npy",
                save=path / "study.npz",
            )

            with contextlib.redirect_stdout(io.StringIO()):
                base = backward.train(opts)
                opts.data, opts.save = opts.save, None
                opts.out = path / "refit.npy"
                refit = backward.train(opts)
                self.assertEqual(refit["model_sha256"], base["model_sha256"])
                opts.out = path / "coupled.npy"
                opts.coupled = True
                coupled = backward.train(opts)
                self.assertNotEqual(coupled["model_sha256"], base["model_sha256"])
                self.assertEqual(coupled["source_model_sha256"], base["model_sha256"])
                opts.data = None
                opts.base, opts.base_coupled = opts.out, True
                opts.out = path / "next.npy"
                after = backward.train(opts)
                self.assertEqual(after["search"]["features"], "coupled_self")
                self.assertEqual(after["base_sha256"], coupled["model_sha256"])
                opts.base, opts.base_coupled = opts.out, Mixing.MEAN
                opts.coupled = Mixing.RELATIVE
                opts.out = path / "relative.npy"
                relative = backward.train(opts)
                self.assertEqual(relative["mixing"], "relative")
                opts.base, opts.base_coupled = opts.out, Mixing.RELATIVE
                opts.out = path / "relative2.npy"
                opts.condition = "whiten"
                opts.save = path / "whitened.npz"
                after = backward.train(opts)
                self.assertEqual(after["conditioning"], "whiten")
                self.assertEqual(after["search"]["features"], "relative_self")
                opts.data, opts.save = opts.save, None
                opts.out = path / "whitened-refit.npy"
                self.assertEqual(
                    backward.train(opts)["model_sha256"], after["model_sha256"]
                )

    def test_management_preselection(self):
        from dataclasses import replace

        model = search.BOTS["cruise-v2"]
        limited = replace(model, preselect=1)
        actor_only = replace(model, neural=0, mentor=False)
        for i in range(10):
            g = engine.Game(i)
            while g.state[0] < 9:
                if g.phase == "manage":
                    self.assertEqual(
                        search.choose(g, actor_only), search.choose(g, limited)
                    )
                    self.assertEqual(
                        search.choose(g, model),
                        search.choose(g, replace(model, preselect=2048)),
                    )
                g.apply(search.choose(g, "sprint"))

    def test_move_order_search_allocation(self):
        x, info = allocation.collect(42, 8, 2012, 1)
        other, _ = allocation.collect(42, 8, 2012, 3)
        np.testing.assert_array_equal(x, other)
        self.assertEqual(info["games"], 42)
        self.assertTrue(np.isfinite(x).all())
        np.testing.assert_array_less(np.abs(x[..., 4]), 1.00001)
        for n in allocation.BUDGETS[1:]:
            self.assertLessEqual(np.abs(x[..., 4 + n.bit_length()]).max(), n)
        # Changing the scoring draws in the test split cannot tune the policy.
        study = allocation.compare(x)
        other[21:, :, 4] *= -1
        repeat = allocation.compare(other)
        for before, after in zip(study["budgets"], repeat["budgets"]):
            self.assertEqual(before["allocation"], after["allocation"])
            self.assertEqual(
                before["allocated_vs_fixed"]["gain"],
                -after["allocated_vs_fixed"]["gain"],
            )
        self.assertAlmostEqual(sum(study["frequency"]), 1)

    def test_scheduled_search_matches_uniform_search_when_budgets_are_equal(self):
        fixed = search.Search(sims=(0, 0, 0, 0, 0, 16, 0, 0, 0), movement=8)
        variable = search.Search(order_schedule=((16, 8),) * 4)
        ids = np.arange(48) + 190000
        rivals = ["sprint", "pace"]
        np.testing.assert_array_equal(
            search.match(ids, [variable, *rivals], workers=3),
            search.match(ids, [fixed, *rivals], workers=2),
        )
        for bad in ((), ((0, -1),) * 4, ((0, 1),) * 3, ((1,),) * 4, ((1, 2.1),) * 4):
            with self.assertRaises(ValueError):
                search.Search(
                    order_schedule=bad or ((1, 1),) * 4, movement=int(not bad)
                ).pack()

    def test_move_order_forecasts(self):
        opts = argparse.Namespace(
            games=40,
            samples=8,
            workers=1,
            seed=19,
            policy=forecast.MODELS / "sprint.npy",
            value=forecast.MODELS / "second.npy",
            payout=forecast.MODELS / "payout.npy",
        )
        x, y, _ = movement.dataset(opts)
        used = (y >= 0).all(axis=2)
        self.assertGreater(used.sum(), 200)
        self.assertTrue(np.isfinite(x[used]).all())
        self.assertFalse(x[..., 11].any())
        labels = movement.targets(y[used])
        np.testing.assert_allclose(labels.sum(1), 1, atol=1e-6)
        np.testing.assert_allclose(
            labels[:, 0] - labels[:, 1], y[used, 0] - y[used, 1], atol=1e-6
        )
        opts.workers = 3
        x2, y2, _ = movement.dataset(opts)
        np.testing.assert_array_equal(x, x2)
        np.testing.assert_array_equal(y, y2)
        g = engine.Game(88)
        with self.assertRaises(ValueError):
            movement.estimate(g)
        seen = set()
        while g.state[0] < 9:
            action = search.choose(g, "tempo")
            if g.phase == "order":
                before = g.public()
                gap, features = movement.estimate(g)
                p = value.forward(features[None], value.unpack(forecast.order_model()))[
                    2
                ]
                self.assertAlmostEqual(gap, float(p[0, 0] - p[0, 1]), places=6)
                self.assertEqual(action, int(gap < 0))
                self.assertEqual(g.public(), before)
                seen.add(action)
            g.apply(action)
        self.assertEqual(seen, {0, 1})

    def test_fitted_correction_and_native_scores(self):
        rng = np.random.default_rng(16)
        p = rng.dirichlet([2, 3, 4], size=(3000, 9))
        p[0, :, 1] = 0
        params = ((0.8, 0.65),) * 9
        target = calibrate.adjust(p, params)
        self.assertTrue((target[0, :, 1] == 0).all())
        np.testing.assert_allclose(target.sum(2), 1)
        fit = calibrate.fit(p[:, 0], target[:, 0])
        np.testing.assert_allclose(fit, params[0], atol=0.005)
        # All three seats start race one with one horse, so this pass
        # reaches the next market with the chosen simulation seed.
        g = engine.Game(52)
        direct = search.rank(g, samples=1, calibration=())
        same = search.rank(g, samples=1, calibration=((1, 0),) * 9)
        self.assertEqual(same, direct)
        bias = 0.7
        changed = search.rank(g, samples=1, calibration=((1, bias),) * 9)
        for before, after in zip(direct, changed):
            v = before["win"]
            self.assertAlmostEqual(
                after["win"], v * np.exp(bias) / (1 - v + v * np.exp(bias)), places=6
            )
        final = load(engine.ROOT / "data/decision-live-exact.game")
        self.assertEqual(search.rank(final), search.rank(final, calibration=params))

    def test_compare_new_estimate_with_exact_deployed_profile(self):
        seats = ["sprint", "checklist", "checklist"]
        path = calibrate.MODELS / "advisor-checklist.json"
        previous = calibrate.comparison(path, seats, 1000, 60)
        with self.assertRaises(ValueError):
            calibrate.comparison(
                path, seats, previous["first"] + previous["games"] - 1, 60
            )
        with self.assertRaises(ValueError):
            calibrate.comparison(path, ["sprint"] * 3, 1000, 60)
        self.assertEqual(calibrate.comparison("second", seats, 1000, 60), "second")
        x, y = calibrate.observe(np.arange(60) + 1000, seats, 2)
        report = calibrate.evaluate(x, y, ["second"], previous, reference=previous)
        metrics = report["estimators"]
        for key in [
            "focal_mse_minus_baseline",
            "brier_minus_baseline",
            "loss_minus_baseline",
        ]:
            self.assertEqual(
                metrics["adjusted"][key], {"mean": 0.0, "ci95": [0.0, 0.0]}
            )
        self.assertAlmostEqual(
            metrics["second"]["brier_minus_baseline"]["mean"],
            metrics["second"]["brier"]["mean"] - metrics["incumbent"]["brier"]["mean"],
        )

    def test_market_forecasts_follow_roles_without_changing_results(self):
        ids = np.arange(60) + 72345
        seats = ["sprint", "pace", "stride"]
        x, y = calibrate.observe(ids, seats, 3)
        expected = search.match(ids, seats, 1)
        np.testing.assert_array_equal(y, expected[:, [0, 1, 2, 7]])
        self.assertTrue((x[:, :, 0, 47] == 1).all())
        self.assertTrue((x[:, :, 1:, 47] == 0).all())
        g = engine.Game(engine.mixed(ids)[1])
        while g.phase != "manage":
            g.apply(search.choose(g, seats[(int(g.state[1]) - 1) % 3]))
        features = np.empty((3, 64), np.float32)
        scores = np.empty(3, np.float32)
        value.predict(
            g._data.ctypes.data,
            search.SECOND.ctypes.data,
            features.ctypes.data,
            scores.ctypes.data,
        )
        np.testing.assert_array_equal(
            calibrate.features(x, 0, 2)[1], np.roll(features, -1, axis=0)
        )
        np.testing.assert_allclose(
            calibrate.predict(x, 2)[1, 0], np.roll(scores, -1), atol=2e-6
        )
        self.assertFalse(calibrate.features(x, 0, 4)[:, :, 47].any())
        report = calibrate.evaluate(x, y, ["second", "self"])
        ref = report["estimators"]["second"]
        self.assertEqual(ref["loss_minus_baseline"]["ci95"], [0, 0])
        self.assertEqual(sum(r["count"] for r in ref["focal"]["deciles"]), 9 * len(ids))
        self.assertEqual(len(ref["stages"]), 9)
        with self.assertRaises(ValueError):
            calibrate.observe(ids, [None, "sprint", "sprint"])

    def test_mentor_groups_match_their_focal_seat(self):
        try:
            engine.reference()
        except FileNotFoundError:
            self.skipTest("The reference BI bundle is optional")
        opts = argparse.Namespace(
            games=12,
            samples=4,
            seed=103,
            workers=3,
            policy=forecast.MODELS / "sprint.npy",
            value=forecast.MODELS / "backward.npy",
            payout=forecast.MODELS / "payout.npy",
            manager=forecast.MODELS / "manager.npy",
        )
        x, y, metadata = mentor.dataset(opts)
        self.assertEqual(metadata["samples"], 4)
        self.assertEqual(x.shape, (12, 9, 8, 3, 64))
        valid = (y >= 0).all(-1)
        self.assertGreater(valid.sum(), 800)
        np.testing.assert_allclose(y[valid].sum(-1), 1, atol=1e-5)
        self.assertTrue((x[..., 47][valid].sum(-1) == 1).all())
        self.assertTrue((x[..., 57][valid] * x[..., 47][valid] == 0).all())
        opts.workers = 1
        x2, y2, _ = mentor.dataset(opts)
        np.testing.assert_array_equal(x, x2)
        np.testing.assert_array_equal(y, y2)

    def test_entry_training_groups(self):
        opts = argparse.Namespace(
            games=24,
            samples=8,
            workers=1,
            seed=13,
            policy=forecast.MODELS / "sprint.npy",
            value=forecast.MODELS / "second.npy",
            payout=forecast.MODELS / "payout.npy",
        )
        x, y, actor = registration.dataset(opts)
        used = actor != 3
        self.assertTrue((y[~used] == -1).all())
        self.assertGreater(used.sum(), 100)
        self.assertTrue(np.isfinite(x[used]).all())
        self.assertTrue(((x[used, :, :, 47] == 1) | (x[used, :, :, 47] == 0)).all())
        keep = (y >= 0).all(axis=(2, 3))
        np.testing.assert_allclose(y[keep].sum(2), 1, atol=1e-6)
        opts.workers = 3
        other_x, other_y, other_actors = registration.dataset(opts)
        np.testing.assert_array_equal(other_actors, actor)
        np.testing.assert_array_equal(other_y, y)
        np.testing.assert_array_equal(other_x[used], x[used])

    def test_payout_network(self):
        x = np.empty((6, 3), np.uint8)
        y = np.empty((6, 2), np.float32)
        net = forecast.model()
        g = engine.Game(42)
        with self.assertRaises(ValueError):
            forecast.estimate(g)
        while g.state[0] < 9:
            if g.phase == "bet":
                seen = g.public()
                self.assertTrue(
                    forecast.predict(
                        g._data.ctypes.data,
                        net.ctypes.data,
                        x.ctypes.data,
                        y.ctypes.data,
                    )
                )
                prediction, _ = forecast.forward(x[None], split(net, forecast.SHAPES))
                np.testing.assert_allclose(y, prediction[0], atol=8e-6)
                self.assertAlmostEqual(float(y[:, 0].sum()), 1, places=5)
                report = forecast.estimate(g)
                self.assertEqual(len(report["runners"]), g.state[7])
                self.assertAlmostEqual(
                    float(y[:, 1].sum()),
                    sum(report["expected_gross_per_krone"].values()),
                    places=5,
                )
                self.assertEqual(g.public(), seen)
            g.apply(g.choose("pace"))
        self.assertEqual(g.phase, "done")
        ids = np.arange(24)
        bots = ["pace", "sprint", "pace"]
        rows = search.match(ids, bots, workers=3)
        for i in range(3):
            g = engine.Game(engine.mixed(i))
            while g.state[0] < 9:
                g.apply(g.choose(bots[(int(g.state[1]) - i) % 3]))
            np.testing.assert_array_equal(np.roll(g.state[8:11], -i), rows[i, 3:6])

    def test_payout_data_and_gradients(self):
        def examples(workers):
            return forecast.dataset(
                12, 24, 308, workers, forecast.MODELS / "sprint.npy"
            )

        x, y, prior = examples(1)
        for a, b in zip((x, y, prior), examples(3), strict=True):
            np.testing.assert_array_equal(a, b)
        self.assertGreater(len(x), 60)
        self.assertTrue((y[:, :, 0].sum(1) <= 1.00001).all())
        self.assertTrue((y[:, :, 1] <= 20 * y[:, :, 0] + 1e-5).all())
        self.assertTrue((y[x[:, :, 0] == forecast.TOKENS] == 0).all())
        rng = np.random.default_rng(42)
        params = [rng.normal(size=s) * 0.13 for s in forecast.SHAPES]
        y = y.astype(float)
        for a, d in zip(params, forecast.gradients(x, y, params), strict=True):
            ix = np.unravel_index(abs(d).argmax(), d.shape)
            a[ix] += 1e-6
            hi = forecast.loss(y, forecast.forward(x, params)[0])
            a[ix] -= 2e-6
            lo = forecast.loss(y, forecast.forward(x, params)[0])
            a[ix] += 1e-6
            self.assertAlmostEqual(d[ix], (hi - lo) / 2e-6, places=6)

    def test_neural_inference(self):
        g = engine.Game(310)
        x = np.empty((3, 64), np.float32)
        y = np.empty(3, np.float32)
        while g.state[0] < 9:
            if g.phase == "manage":
                value.predict(
                    g._data.ctypes.data,
                    search.NET.ctypes.data,
                    x.ctypes.data,
                    y.ctypes.data,
                )
                out = value.forward(x[None], value.unpack(search.NET))[2][0]
                np.testing.assert_allclose(y, out, atol=2e-6)
            g.apply(search.choose(g, "sprint"))

    def test_pooled_estimator(self):
        rng = np.random.default_rng(103)
        params = [rng.normal(size=s).astype("f") * 0.1 for s in value.SHAPES]
        weights = value.pack(params)
        x = rng.normal(size=(64, 3, 64)).astype("f")
        x[:, :, 11] = 0
        x[:32, 0, 11] = 1
        for mode in Mixing:
            for symmetric in (True, False):
                self.assertIs(Mixing.from_features(mode.features(symmetric)), mode)
            expected = value.forward(x, params, coupled=mode)[2]
            self.assertTrue((expected[:32, 0] == 0).all())
            if mode:
                self.assertGreater(
                    np.max(abs(expected - value.forward(x, params)[2])), 1e-4
                )
            for perm in ([1, 0, 2], [2, 0, 1]):
                rows = np.ascontiguousarray(x[:, perm])
                actual = np.empty_like(expected)
                for row, dst in zip(rows, actual):
                    value.value_scores(
                        weights.ctypes.data, row.ctypes.data, dst.ctypes.data, mode
                    )
                np.testing.assert_allclose(actual, expected[:, perm], atol=2e-6)
        with self.assertRaises(ValueError):
            value.forward(x[:, :2], params, coupled=True)

    def test_gradients(self):
        rng = np.random.default_rng(42)
        params = [rng.normal(size=s) * 0.1 for s in value.SHAPES]
        for arity, group, advantage, coupled in [
            (2, 1, 0, False),
            (3, 1, 10, False),
            (3, 8, 10, False),
            (3, 4, 300, False),
            (3, 1, 10, True),
            (3, 4, 40, True),
            (3, 1, 10, Mixing.RELATIVE),
            (3, 4, 40, Mixing.RELATIVE),
        ]:
            x = rng.normal(size=(8, arity, 64))
            x[:, :, 11] = 0
            y = rng.dirichlet(np.ones(arity), size=8)

            def objective(x=x, y=y, group=group, advantage=advantage, coupled=coupled):
                p = value.forward(x, params, coupled=coupled)[2]
                total = -(y * np.log(p)).sum()
                if group > 1:
                    total += advantage * (value.centered(p - y, group) ** 2).sum()
                return total / len(y)

            for a, d in zip(
                params, value.gradients(x, y, params, group, advantage, coupled=coupled)
            ):
                ix = np.unravel_index(abs(d).argmax(), d.shape)
                a[ix] += 1e-6
                hi = objective()
                a[ix] -= 2e-6
                lo = objective()
                a[ix] += 1e-6
                self.assertAlmostEqual(d[ix], (hi - lo) / 2e-6, places=6)
