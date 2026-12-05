#!/usr/bin/env python3
"""What the backward-induction policy does, from fully traced games.

    python3 benchmarks/bi_report.py collect --models BUNDLE --seats bi checklist checklist --out FILE.jsonl.gz
    python3 benchmarks/bi_report.py analyse FILE.jsonl.gz [--focal bi] --out FILE.json

`collect` plays seat-rotated `bi-play ... trace` games and keeps, per game, every
management turn (holdings before and after), every entry, star-jockey, bet and
insurance choice, and every race result. `analyse` summarises one behaviour's seats.
"""
import argparse
import gzip
import json
import os
import re
import statistics
import subprocess
from collections import Counter, defaultdict
from pathlib import Path

from backward_induction import BINARY, EVALUATION_GAMES, models_line, parallel_map, run_bi

TURN = re.compile(r"^# race (\d+) seat (\d) (\S+): (.*) -> (.*)$")


def holdings(text):
    head, horses = text.split(" horses", 1)
    d = dict(re.findall(r"(\w+) (\S*)", head.replace("companies  ", "companies - ")))
    d["companies"] = d["companies"].strip("-")
    return {
        "cash": int(d["cash"]), "debt": int(d["debt"]), "shares": int(d["shares"]), "pot": int(d["pot"]),
        "companies": [c for c in d.get("companies", "").split("/") if c],
        "bonds": int(d["bonds"]), "star": int(d["star"]),
        "horses": [h for h in horses.strip().split("/") if h],
    }


def parse_shard(text, seats):
    games, cur = [], None
    header = None
    for line in text.splitlines():
        if line.startswith("game,"):
            header = line.split(",")
            continue
        if cur is None:
            cur = {"turns": [], "entries": [], "jockey": [], "bets": [], "insurance": [], "results": []}
        if line.startswith("## "):
            e = json.loads(line[3:]) if '"events"' not in line else json.loads(re.sub(r',"events":".*"}$', "}", line[3:]))
            if e.get("menu") == "entry":
                cur["_menu"] = e["options"]
            elif e.get("phase") == "entry":
                cur["entries"].append([e["race"], e["seat"], cur.pop("_menu"), e["choice"]])
            elif e.get("phase") == "jockey":
                cur["jockey"].append([e["race"], e["seat"], e["choice"], e["count"]])
            elif e.get("phase") == "insurance":
                cur["insurance"].append([e["race"], e["seat"], e["choice"], e["count"]])
            elif "bet_colors" in e:
                cur["bets"].append([cur["entries"][-1][0] if cur["entries"] else 0, e["seat"], e["stake"], e["destinations"], e["bet_colors"]])
            elif "result" in e:
                cur["results"].append([e["race"], e["result"], e.get("entries"), e.get("winner", ""), e.get("odds"), e.get("toto")])
            elif "bankrupt_seat" in e:
                cur.setdefault("bankrupt", []).append([e["race"], e["bankrupt_seat"]])
        elif line.startswith("# race"):
            m = TURN.match(line)
            race, seat, name, before, after = m.groups()
            cur["turns"].append([int(race), int(seat), name, holdings(before), holdings(after)])
        elif line and line[0].isdigit():
            row = dict(zip(header, line.split(",")))
            focal = int(row["focal"])
            cur.update({
                "g": int(row["game"]), "focal": focal,
                "names": [seats[(s + 3 - focal) % 3] for s in range(3)],
                "utility": [int(row[f"u{s}"]) for s in range(3)],
                "wealth": [int(row[f"w{s}"]) for s in range(3)],
                "frontier": int(row["frontier"]), "toto": int(row["toto"]),
                "shares": [int(row[f"s{s}"]) for s in range(3)],
            })
            games.append(cur)
            cur = None
    return games


def collect(args):
    end = args.first + args.count
    blocks = [(g, min(args.chunk, end - g)) for g in range(args.first, end, args.chunk)]

    def shard(block):
        g, n = block
        text = run_bi(args.binary, "\n".join([f"bi-play {g} {n}", "seats " + " ".join(args.seats), "rotate", "trace", models_line(args.models)]))
        return parse_shard(text, args.seats)

    with gzip.open(args.out, "wt") as fh:
        fh.write(json.dumps({"seats": args.seats, "first": args.first, "count": args.count}) + "\n")
        for games in parallel_map(shard, blocks, args.jobs):
            for g in games:
                fh.write(json.dumps(g) + "\n")


# ---------------------------------------------------------------- analyse

def load(path):
    with gzip.open(path, "rt") as fh:
        meta = json.loads(fh.readline())
        return meta, [json.loads(l) for l in fh]


def horse_table(binary):
    rows = json.loads(subprocess.run([str(binary), "horses"], capture_output=True, text=True, check=True).stdout)
    return {h["name"]: h for h in rows}, {h["id"]: h for h in rows}


def quant(xs):
    xs = sorted(xs)
    if not xs:
        return None
    return {"p10": xs[int(0.1 * len(xs))], "median": xs[len(xs) // 2], "p90": xs[min(len(xs) - 1, int(0.9 * len(xs)))], "mean": round(sum(xs) / len(xs), 1)}


def share(c, n):
    return {k: round(v / n, 3) for k, v in sorted(c.items(), key=lambda kv: -kv[1])} if n else {}


def analyse(args):
    meta, games = load(args.file)
    by_name, by_id = horse_table(args.binary)
    focal_name = args.focal
    age = lambda name: by_name[name]["age"]
    label = lambda name: f"{name} ({age(name)}yo, id {by_name[name]['id']})"

    out = {"seats": meta["seats"], "focal": focal_name, "games": len(games)}
    seats_of = lambda g: [s for s in range(3) if g["names"][s] == focal_name]
    n_seat_games = sum(len(seats_of(g)) for g in games)
    out["seat_games"] = n_seat_games

    # --- results
    done = [g for g in games if not g["frontier"]]
    out["win_share"] = round(sum(g["utility"][s] / 6 for g in games for s in seats_of(g)) / n_seat_games, 4)
    out["final_wealth"] = quant([g["wealth"][s] for g in done for s in seats_of(g)])
    out["final_toto_pot"] = quant([g["toto"] for g in done])
    out["final_shares"] = dict(Counter(g["shares"][s] for g in games for s in seats_of(g)))

    # --- management turns
    plans, parts, turns = defaultdict(Counter), defaultdict(Counter), Counter()
    bought, sold = Counter(), Counter()
    bought_race = defaultdict(Counter)
    bought_by_race_age = defaultdict(Counter)
    company_buy = defaultdict(Counter)
    shares_bought = Counter()
    debt_by_race, cash_by_race, horses_by_race, shares_by_race = defaultdict(list), defaultdict(list), defaultdict(list), defaultdict(list)
    for g in games:
        mine = set(seats_of(g))
        for race, seat, name, b, a in g["turns"]:
            if seat not in mine:
                continue
            turns[race] += 1
            debt_by_race[race].append(a["debt"])
            cash_by_race[race].append(a["cash"])
            horses_by_race[race].append(len(a["horses"]))
            shares_by_race[race].append(a["shares"])
            p = []
            for c in sorted(set(a["companies"]) - set(b["companies"])):
                p.append(f"buy {c}")
                company_buy[c][race] += 1
            for c in sorted(set(b["companies"]) - set(a["companies"])):
                p.append(f"sell {c}")
            for h in sorted(set(a["horses"]) - set(b["horses"])):
                p.append(f"buy {age(h)}yo horse")
                bought[h] += 1
                bought_race[h][race] += 1
                bought_by_race_age[race][age(h)] += 1
            for h in sorted(set(b["horses"]) - set(a["horses"])):
                p.append(f"sell {age(h)}yo horse")
                sold[(h, race)] += 1
            ds = a["shares"] - b["shares"]
            if ds > 0:
                p.append("buy share" if ds == 1 else f"buy {ds} shares")
                shares_bought[race] += ds
            elif ds < 0:
                p.append("sell share")
            for key, word in (("bonds", "bond"), ("star", "star jockey")):
                d = a[key] - b[key]
                if d > 0:
                    p.append(f"buy {word}")
                elif d < 0:
                    p.append(f"sell {word}")
            dd = a["debt"] - b["debt"]
            if dd > 0:
                p.append("borrow")
            elif dd < 0:
                p.append("repay")
            p = p or ["pass"]
            plans[race][" + ".join(p)] += 1
            for x in set(p):
                parts[race][x] += 1
    out["management"] = {
        str(r): {
            "turns": turns[r],
            "parts": share(parts[r], turns[r]),
            "top_plans": dict(list(share(plans[r], turns[r]).items())[:10]),
            "after_turn": {"debt": quant(debt_by_race[r]), "cash": quant(cash_by_race[r]), "horses": quant(horses_by_race[r]), "shares": quant(shares_by_race[r])},
            "shares_bought_per_turn": round(shares_bought[r] / turns[r], 3),
        } for r in sorted(turns)
    }
    out["horses_bought"] = {label(h): {"per_seat_game": round(c / n_seat_games, 3), "by_race": dict(sorted(bought_race[h].items()))} for h, c in bought.most_common()}
    out["horse_buys_by_race_and_age"] = {str(r): dict(sorted(bought_by_race_age[r].items())) for r in sorted(bought_by_race_age)}
    sold_sum = defaultdict(Counter)
    for (h, r), c in sold.items():
        sold_sum[f"{age(h)}yo"][r] += c
    out["horses_sold_by_age_and_race"] = {k: dict(sorted(v.items())) for k, v in sorted(sold_sum.items())}
    out["companies_bought"] = {c: {"per_seat_game": round(sum(v.values()) / n_seat_games, 3), "by_race": dict(sorted(v.items()))} for c, v in company_buy.items()}

    # Holdings at the last management turn of the game (race 10).
    end_companies, end_horses, end_star = Counter(), Counter(), 0
    end_seen = 0
    for g in games:
        for s in seats_of(g):
            last = [t for t in g["turns"] if t[1] == s and t[0] == 10]
            if not last:
                continue
            a = last[-1][4]
            end_seen += 1
            for c in a["companies"]:
                end_companies[c] += 1
            for h in a["horses"]:
                end_horses[label(h)] += 1
            end_star += a["star"] > 0
    out["race10_holdings"] = {"seats": end_seen, "companies": share(end_companies, end_seen), "horses": dict(list(share(end_horses, end_seen).items())[:20]), "owns_star_jockey": round(end_star / max(1, end_seen), 3)}

    # --- entries
    ent = defaultdict(Counter)
    idle = defaultdict(Counter)
    for g in games:
        mine = set(seats_of(g))
        owned = {}
        for race, seat, name, b, a in g["turns"]:
            owned[(race, seat)] = {by_name[h]["id"] for h in a["horses"]}
        for race, seat, options, choice in g["entries"]:
            if seat not in mine:
                continue
            eligible = sorted({h for o in options for h in o})
            if (race, seat) in owned:
                idle[race][len(owned[(race, seat)] - set(eligible))] += 1
            chosen = options[choice]
            biggest = max(len(o) for o in options)
            if not eligible:
                kind = "no eligible horse"
            elif len(chosen) == biggest:
                kind = f"entered max ({biggest} of {len(eligible)} eligible)"
            elif not chosen:
                kind = f"withdrew all ({len(eligible)} eligible)"
            else:
                kind = f"entered {len(chosen)} of max {biggest} ({len(eligible)} eligible)"
            ent[race][kind] += 1
    out["entries"] = {str(r): share(ent[r], sum(ent[r].values())) for r in sorted(ent)}
    out["owned_but_ineligible_horses"] = {str(r): share(idle[r], sum(idle[r].values())) for r in sorted(idle)}

    # --- star jockey use, insurance, bets
    star_use, star_n, ins_av, ins_yes, ins_n = Counter(), Counter(), Counter(), Counter(), Counter()
    run_yes, run_n = Counter(), Counter()
    stakes = defaultdict(list)
    for g in games:
        mine = set(seats_of(g))
        for race, seat, choice, count in g["jockey"]:
            if seat in mine and count > 1:
                star_n[race] += 1
                star_use[race] += choice > 0
        runs = {(race, seat) for race, seat, options, choice in g["entries"] if options[choice]}
        for race, seat, choice, count in g["insurance"]:
            if seat in mine and (race, seat) in runs:
                run_n[race] += 1
                run_yes[race] += choice == 1
            if seat in mine:
                ins_n[race] += 1
                ins_av[race] += count > 1
                ins_yes[race] += choice == 1
        for race, seat, stake, dest, colors in g["bets"]:
            if seat in mine:
                stakes[race].append(stake)
    out["star_jockey_rides"] = {str(r): {"seats_with_star_and_runner": star_n[r], "used": star_use[r]} for r in sorted(star_n)}
    out["insurance"] = {str(r): {"could_insure": round(ins_av[r] / ins_n[r], 3), "insured": round(ins_yes[r] / ins_n[r], 3), "insured_with_runner": round(run_yes[r] / max(1, run_n[r]), 3)} for r in sorted(ins_n)}
    out["bets"] = {str(r): quant(stakes[r]) for r in sorted(stakes)}

    # --- race wins by the focal seats' horses
    wins, races_run = Counter(), Counter()
    for g in games:
        mine = set(seats_of(g))
        owner_at = {}
        for race, seat, options, choice in g["entries"]:
            for h in options[choice]:
                owner_at[(race, h)] = seat
        for race, result, entries, winner, odds, toto in g["results"]:
            races_run[race] += 1
            if winner and by_name.get(winner) and owner_at.get((race, by_name[winner]["id"])) in mine:
                wins[race] += 1
    out["races_won_per_seat"] = {str(r): round(wins[r] / (races_run[r] * n_seat_games / len(games)), 3) for r in sorted(races_run)}
    Path(args.out).write_text(json.dumps(out, indent=1) + "\n")
    print(json.dumps({k: out[k] for k in ("seats", "focal", "games", "win_share")}))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--binary", type=Path, default=BINARY)
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("collect")
    c.add_argument("--models", type=Path)
    c.add_argument("--seats", nargs=3, required=True)
    c.add_argument("--first", type=int, default=EVALUATION_GAMES[0] + 700_000)
    c.add_argument("--count", type=int, default=3000)
    c.add_argument("--chunk", type=int, default=50)
    c.add_argument("--out", required=True)
    a = sub.add_parser("analyse")
    a.add_argument("file")
    a.add_argument("--focal", default="bi")
    a.add_argument("--out", required=True)
    args = ap.parse_args()
    {"collect": collect, "analyse": analyse}[args.cmd](args)


if __name__ == "__main__":
    main()
