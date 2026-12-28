"""Local, single-table adapter for the existing decision and review UI."""

import json
import secrets
from http.server import BaseHTTPRequestHandler, HTTPServer
from socketserver import TCPServer
from urllib.parse import parse_qs, urlsplit

from . import forecast, planning
from .calibrate import defaults
from .catalog import installed
from .confidence import certify, robust
from .config import Schedule
from .display import COMPANIES, HORSES, label
from .engine import ROOT, STATUS, reference
from .exact import solve
from .models import ESTIMATORS
from .position import answer_ids, resume, transcript
from .search import BOTS, DEFAULT_BOT, Lineup, Search, choose, confirm, network, rank

FRONTIER = {
    "entry_credit": "A stable cannot pay its entry fees with its remaining credit. The rules do not specify how to settle this registration.",
    "missing_price": "The printed table has no price for this many victories.",
    "no_survivors": "No stable survived to collect the final payout.",
    "limit": "The race reached the engine's step limit.",
}


class Table:
    def __init__(self, bot=DEFAULT_BOT, samples=128):
        if not 1 <= samples <= 2**31 - 1 or bot not in BOTS:
            raise ValueError("Invalid bot or sample count")
        self.forecast = (forecast.MODELS / "payout.npy").is_file()
        self.groups = installed()
        self.bots = [name for group in self.groups.values() for name in group]
        self.styles = [s for s in ("sprint", "checklist", "gallop") if s in self.bots]
        if bot not in self.bots:
            self.bots.append(bot)
            self.groups["Custom selection"] = [bot]
        self.set_bot(bot)
        self.samples = samples
        self.version = 0
        self.current = {
            "status": "none",
            "bot": bot,
            "bots": self.bots,
            "bot_groups": self.groups,
            "version": 0,
        }
        self.stack = []

    def set_bot(self, bot):
        if bot not in self.bots:
            raise ValueError("Unknown opponent")
        if bot == "bi" or getattr(BOTS[bot], "replies", 0):
            reference()
        policy = BOTS[bot]
        if isinstance(policy, Search):
            network(policy.generation)
            forecast.RaceModels.for_policies(policy)
        if isinstance(policy, Schedule):
            Lineup([policy, None, None])
        # Full search inside thousands of full-game checks can take hours.
        # Use the actual rivals whenever they play without nested search.
        audit_bot = "sprint" if getattr(policy, "uses_search", False) else bot
        lineup = Lineup(["sprint", audit_bot, audit_bot])
        self.rollout = bot if bot in ("bi", "checklist") else "sprint"
        self.estimator, self.calibration = defaults(self.rollout)
        self.audit_bot = audit_bot
        self.audit_lineup = lineup
        self.bot = bot

    def new(self, seed, pot=0, answers=(), *, bot=None):
        # Validate before replacing an active table.
        answers = list(answers)
        game = resume(seed, answers, pot)
        if bot is not None:
            self.set_bot(bot)
        self.stack = []
        self.game = game
        self.seed = seed
        self.pot = pot
        self.answers = answers
        self.log = []
        self.reviews = []
        self.results = []
        self.advance()

    def save(self, decision=None):
        """Export a Roc-compatible transcript at a decision or at the current state."""
        if self.current["status"] == "none":
            raise ValueError("No current game")
        if decision is not None and not 0 <= decision < len(self.stack):
            raise ValueError("No such decision")
        n = self.stack[decision][3] if decision is not None else len(self.answers)
        header = f"training 1 98\ngame {self.seed} {self.pot} strict\npolicies checklist checklist checklist\n"
        return header + "".join(f"answer {a}\n" for a in self.answers[:n])

    def move(self, a):
        s = self.game.state.tolist()
        self.log.append(
            {"seat": s[1], "phase": self.game.phase, "race": s[2], "label": label(s, a)}
        )
        self.answers.extend(answer_ids(self.game, a))
        self.game.apply(a)
        end = self.game.state.tolist()
        r, h, round_no, odds = end[158:162]
        if r > s[158]:
            status = "played" if h < 20 else "cancelled" if h == 254 else "abandoned"
            self.results.append(
                {
                    "race": r,
                    "winner": HORSES[h] if h < 20 else None,
                    # Keep the owner at the finish. A later sale should not
                    # change which row the race history highlights.
                    "winner_seat": next(
                        (s[k + 1] for k in range(95, 95 + 8 * s[7], 8) if s[k] == h),
                        None,
                    ),
                    "odds": odds,
                    "status": status,
                    "round": round_no if h != 254 else None,
                    "toto": end[3],
                }
            )

    def advance(self):
        self.version += 1
        g = self.game
        while g.state[0] < 9:
            if g.state[1] != 0:
                self.move(choose(g, self.bot))
            else:
                legal = g.legal()
                if len(legal) > 1:
                    break
                self.move(legal[0])
        s = g.state.tolist()
        info = {
            "version": self.version,
            "race": s[2],
            "toto": s[3],
            "bot": self.bot,
            "bots": self.bots,
            "bot_groups": self.groups,
            "can_save": True,
            "reviews": self.reviews,
            "log": self.log,
            "state": g.public(),
            "race_results": self.results,
            "companies": {
                c: "bank" if p == 3 else f"seat {p}"
                for c, p in zip(COMPANIES, s[49:55])
            },
        }
        if g.phase == "done":
            self.current = dict(
                info,
                status="over",
                wealth=[x / 6 for x in s[8:11]],
                utility_sixths=s[11:14],
            )
        elif g.phase == "frontier":
            self.current = dict(info, status="frontier", reason=FRONTIER[STATUS[s[4]]])
        else:
            actions = g.legal().tolist()
            if self.forecast and g.phase == "bet":
                info["race_forecast"] = forecast.estimate(g)
            tree = {}
            if s[2] == 10 and s[93] >= 8:
                # BI follows Checklist for every remaining on-track action.
                continuation = {
                    "sprint": "best-vs-sprint",
                    "checklist": "best-vs-checklist",
                    "bi": "best-vs-checklist",
                }.get(self.bot, "maxn")
                tree = solve(g, 150000, continuation=continuation)
            solved = tree.get("complete", False)
            rows = (
                tree["ranking"]
                if solved
                else rank(
                    g,
                    self.samples,
                    checklist=self.rollout == "checklist",
                    bi=self.rollout == "bi",
                    generation=ESTIMATORS[self.estimator],
                    calibration=self.calibration["parameters"]
                    if self.calibration
                    else (),
                )
            )
            by_action = {row["action"]: row for row in rows}
            advice = {
                "values": [by_action[a]["win"] for a in actions],
                "errors": [by_action[a].get("se") for a in actions],
                "missing": [by_action[a].get("unresolved", 0) for a in actions],
                "fractions": [by_action[a]["win_exact"] for a in actions]
                if solved
                else None,
                "best": actions.index(rows[0]["action"]),
                "checklist": actions.index(g.choose("checklist")),
                "samples": 0 if solved else self.samples,
                "method": "exact" if solved else "native",
                "exact_policy": tree.get("policy"),
                "compare_samples": 0 if solved else 2048,
                "plan_draws": 96 if not solved and s[0] <= 3 else 0,
                "check_budget": 0
                if solved
                else 8192
                if self.audit_bot == "bi"
                else 32768,
                "rollout_rival": None if solved else self.rollout,
                "estimator": None if solved or g.state[2] == 10 else self.estimator,
                "calibrated": bool(
                    self.calibration and not solved and g.state[2] != 10
                ),
                "audit_rival": None if solved else self.audit_bot,
                "styles": self.styles,
                "scenario_budget": 0 if solved else 16384 * len(self.styles),
                "unresolved": sum(row.get("unresolved", 0) for row in rows),
            }
            if tree.get("provable_best") is not None and tree["reason"] in (
                "node budget",
                "depth limit",
            ):
                # The sampled ranking uses a different continuation. Keep
                # its estimates and the proof visibly separate.
                winner, *others = tree["bounds"]
                runner_up = max(others, key=lambda x: x["upper"])
                advice["proof"] = {
                    "id": actions.index(winner["action"]),
                    "lower": winner["lower"],
                    "other_upper": runner_up["upper"],
                    "nodes": tree["nodes"],
                }
            self.current = dict(
                info,
                status="decision",
                phase=g.phase,
                labels=[label(s, a) for a in actions],
                actions=actions,
                advice=advice,
            )

    def plan(self):
        """Explore all pre-race choices without committing to later decisions."""
        data = self.current
        if data["status"] != "decision" or not data["advice"]["plan_draws"]:
            raise ValueError("Planning is available before insurance")
        if "plans" in data:
            return
        n = max(self.samples, 512)
        rows = rank(
            self.game,
            n,
            seed=0x5E14003D + len(self.log) * 1000003,
            checklist=self.rollout == "checklist",
            bi=self.rollout == "bi",
            generation=ESTIMATORS[self.estimator],
            calibration=self.calibration["parameters"] if self.calibration else (),
            plan=data["advice"]["plan_draws"],
        )
        data["plans"] = {
            "samples": n,
            "check_samples": 2048,
            "count": sum(r["alternatives"] for r in rows),
            "all_lines_bound": planning.final_bound(
                self.game,
                rows,
                data["advice"]["plan_draws"],
                n,
                rows[0]["action"],
            )
            if self.game.state[2] == 10
            else None,
            "shortlist": [
                {
                    **r,
                    "id": data["actions"].index(r["action"]),
                    "line": planning.explain(self.game, r, self.rollout),
                }
                for r in rows[:6]
            ],
        }

    def check_plans(self):
        plans = self.current.get("plans")
        if not plans:
            raise ValueError("Plan the pre-race choices first")
        if "confirmation" in plans:
            return
        plans["confirmation"] = planning.confirm(
            self.game,
            plans["shortlist"],
            self.rollout,
            plans["check_samples"],
            seed=0x75A1403D + len(self.log) * 1000003,
        )

    def compare(self):
        """Check a frozen shortlist without consuming a draw or making a move."""
        data = self.current
        if data["status"] != "decision" or not data["advice"]["compare_samples"]:
            raise ValueError("There is no sampled decision to check")
        if "comparison" in data:
            return
        values = data["advice"]["values"]
        best = sorted(range(len(values)), key=lambda i: -values[i])[:4]
        rows = confirm(
            self.game,
            [data["actions"][i] for i in best],
            data["advice"]["compare_samples"],
            seed=0x26AE5039 + len(self.log) * 1000003,
            lineup=self.audit_lineup,
        )
        data["comparison"] = [dict(result, id=i) for i, result in zip(best, rows)]

    def check_all(self, *, scenarios=False):
        """Freeze the current menu and bound regret with independent draws."""
        data = self.current
        if data["status"] != "decision" or not data["advice"]["check_budget"]:
            raise ValueError("There is no sampled decision to check")
        key = "robust" if scenarios else "certificate"
        if key in data:
            return
        values = data["advice"]["values"]
        order = sorted(range(len(values)), key=lambda i: -values[i])
        screen = [{"action": data["actions"][i]} for i in order]
        if scenarios:
            result = robust(
                self.game,
                screen,
                [["sprint", rival, rival] for rival in self.styles],
                data["advice"]["scenario_budget"],
                tolerance=0.01,
                seed=0xB21F1C1600 + len(self.log) * 1000003,
            )
            result["estimates"] = result["ranking"][0]["estimates"]
            for row in result["by_scenario"]:
                row["id"] = data["actions"].index(row["sample_leader"])
        else:
            result = certify(
                self.game,
                screen,
                data["advice"]["check_budget"],
                tolerance=0.01,
                seed=0x5D1A8B6402 + len(self.log) * 1000003,
                lineup=self.audit_lineup,
            )
        result.pop("ranking")
        result["id"] = data["actions"].index(result["action"])
        data[key] = result

    def act(self, i):
        data = self.current
        if data["status"] != "decision" or not 0 <= i < len(data["actions"]):
            raise ValueError("No such action")
        advice = data["advice"]

        def item(j):
            return {"id": j, "value": advice["values"][j], "label": data["labels"][j]}

        top = sorted(range(len(data["actions"])), key=lambda j: -advice["values"][j])[
            :5
        ]
        # Audit a fixed choice and the displayed recommendation using unseen
        # draws. The original estimates remain available in the review.
        test = [data["actions"][advice["best"]], data["actions"][i]]
        audit = None
        if test[0] != test[1] and advice["method"] != "exact":
            baseline, chosen = confirm(
                self.game,
                test,
                self.samples * 2,
                seed=0x5C893A33 + len(self.log) * 1000003,
                lineup=self.audit_lineup,
            )
            audit = dict(
                chosen,
                samples=self.samples * 2,
                rival=self.audit_bot,
                baseline=baseline["win"],
                missing=chosen["unresolved"] + baseline["unresolved"],
            )
        self.stack.append(
            (
                self.game.copy(),
                len(self.log),
                len(self.results),
                len(self.answers),
                data,
            )
        )
        self.reviews.append(
            {
                "race": data["race"],
                "phase": data["phase"],
                "chosen": item(i),
                "audit": audit,
                "best": item(advice["best"]),
                "checklist": item(advice["checklist"]),
                "top": list(map(item, top)),
                "count": len(data["actions"]),
                "samples": advice["samples"],
                "method": advice["method"],
                "exact_policy": advice["exact_policy"],
            }
        )
        self.move(data["actions"][i])
        self.advance()

    def undo(self):
        if not self.stack:
            raise ValueError("No decision to undo")
        self.game, n, r, saved, self.current = self.stack.pop()
        del self.answers[saved:]
        del self.log[n:]
        del self.results[r:]
        self.reviews.pop()
        self.version += 1
        self.current["version"] = self.version


class LocalServer(HTTPServer):
    def server_bind(self):
        # The table always binds a numeric loopback address. Reverse DNS
        # on an offline machine can block startup for up to a minute.
        TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address


def serve(port, bot, samples, saved=None):
    table = Table(bot, samples)
    if saved is not None:
        table.new(*transcript(saved))

    class Handler(BaseHTTPRequestHandler):
        def reply(self, code, body, kind="application/json"):
            if kind == "application/json":
                body = json.dumps(body).encode()
            self.send_response(code)
            self.send_header("Content-Type", kind + "; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            url = urlsplit(self.path)
            path = url.path
            if path == "/api/save":
                params = parse_qs(url.query)
                try:
                    if int(params["v"][0]) != table.version:
                        return self.reply(
                            409, {"error": "The game has changed. Reload the page."}
                        )
                    decision = (
                        int(params["decision"][0]) if "decision" in params else None
                    )
                    return self.reply(200, table.save(decision).encode(), "text/plain")
                except (KeyError, ValueError) as err:
                    return self.reply(400, {"error": str(err)})
            if path == "/api/game":
                return self.reply(200, table.current)
            kinds = {
                "/": "text/html",
                "/index.html": "text/html",
                "/style.css": "text/css",
                "/app.js": "text/javascript",
            }
            if path not in kinds:
                return self.reply(404, {"error": "Unknown resource"})
            name = path[1:] or "index.html"
            return self.reply(200, (ROOT / "web" / name).read_bytes(), kinds[path])

        def do_POST(self):
            origin = self.headers.get("Origin")
            if origin and origin not in (
                f"http://{h}:{self.server.server_port}"
                for h in ("localhost", "127.0.0.1")
            ):
                return self.reply(403, {"error": "Use the local game page."})
            url = urlsplit(self.path)
            params = parse_qs(url.query)
            try:
                if url.path == "/api/new":
                    if "v" in params and int(params["v"][0]) != table.version:
                        return self.reply(409, {"error": "Game changed. Refreshing."})
                    table.new(
                        int(params.get("seed", [secrets.randbits(64)])[0]),
                        bot=params.get("bot", [None])[0],
                    )
                elif int(params["v"][0]) != table.version:
                    return self.reply(409, {"error": "Game changed. Refreshing."})
                elif url.path == "/api/act":
                    table.act(int(params["id"][0]))
                elif url.path == "/api/compare":
                    table.compare()
                elif url.path == "/api/plan":
                    table.plan()
                elif url.path == "/api/check-plans":
                    table.check_plans()
                elif url.path == "/api/check-all":
                    table.check_all()
                elif url.path == "/api/scenarios":
                    table.check_all(scenarios=True)
                elif url.path == "/api/undo":
                    table.undo()
                else:
                    return self.reply(404, {"error": "Unknown action"})
            except (ValueError, KeyError) as err:
                return self.reply(400, {"error": str(err)})
            self.reply(200, table.current)

    with LocalServer(("127.0.0.1", port), Handler) as server:
        print(
            f"Playing against {bot} at http://127.0.0.1:{server.server_port}",
            flush=True,
        )
        server.serve_forever()
