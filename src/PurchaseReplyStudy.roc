app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.OsStr
import pf.Path
import pf.Stdout
import engine.Chance
import engine.Economy
import engine.Game
import engine.GameInput
import engine.HorseData
import LiveTable
import engine.Market
import engine.Matchups
import engine.Scoring
import engine.TournamentSettlement

Arm : [Pass, Horse(Str), Stable, Trainer, Star, Share]

arms : List(Arm)
arms = [Pass, Horse("Rusch"), Horse("Rapid"), Horse("Vitesse"), Stable, Trainer, Star, Share]

name = |a| match a {
	Pass => "pass"
	Horse(s) => s
	Stable => "stable"
	Trainer => "trainer"
	Star => "star"
	Share => "share"
}

get_arm = |n| arms.find_first(|a| name(a) == n).map_err(|_| "Unknown acquisition")

apply_buy : Market.World, U8, Arm -> Try([Available(Market.World, I64), Unavailable], Str)
apply_buy = |w, seat, a| {
	if a == Pass {
		return Ok(Available(w, 0))
	}
	kind = match a {
		Horse(_) => Horse
		Stable => Company(Stable)
		Trainer => Company(Trainer)
		Star => Jockey
		Share => Share
		Pass => return Err("unreachable pass")
	}
	id = match a {
		Horse(s) => HorseData.all.find_first_index(|h| h.name == s).map_ok(|i| HorseId(i.to_u8_wrap())) ?? return Err("Unknown horse")
		_ => None
	}
	slot = w.lots.find_first_index(|lot| lot.asset.kind == kind and lot.horse == id and Market.effective_owner(w, lot) == Ok(Bank)) ?? return Ok(Unavailable)
	ph = Market.phase(w, seat, []) ?? return Err("Invalid market")
	legal = Economy.legal(ph)
	if legal.contains(Buy(slot)) {
		first = Market.act(w, seat, [], Buy(slot)) ?? return Err("Failed legal buy")
		return Ok(Available(first.world, 0))
	}
	if !legal.contains(Borrow) {
		return Ok(Unavailable)
	}
	credit = Market.act(w, seat, [], Borrow) ?? return Err("Failed legal credit")
	next = Market.phase(credit.world, seat, credit.used) ?? return Err("Invalid financed market")
	if !Economy.legal(next).contains(Buy(slot)) {
		return Ok(Unavailable)
	}
	bought = Market.act(credit.world, seat, credit.used, Buy(slot)) ?? return Err("Failed financed buy")
	Ok(Available(bought.world, next.debt - ph.debt))
}

purchases = |w, p| {
	var $list = []
	for a in arms {
		match apply_buy(w, p, a)? {
			Available(next, d) => {
				$list = $list.append((a, next, d))
			}
			Unavailable => {}
		}
	}
	Ok($list)
}

Score : { u : Scoring.Seats, w : Scoring.Seats }

zero : Scoring.Seats
zero = { p0: 0, p1: 0, p2: 0 }

add = |x, y| { p0: x.p0 + y.p0, p1: x.p1 + y.p1, p2: x.p2 + y.p2 }

# Every unidentified game contributes [0,1] to each seat. Training compares the
# lower utility endpoint; raw all-zero vectors explicitly flag missing outcomes.
eval = |f, cfg, world, start, n, keep| {
	var $u = zero
	var $w = zero
	var $rows = []
	for i in start.until(start + n) {
		seed = Matchups.mix(i)
		result = Game.resume_management({ ..f, world, seed, used: [], record: False, log: [] }, { ..cfg, seed, overrides: [] }, [])?
		match result {
			Frontier(v) => {
				if v.reason != "No surviving stable for final valuation" {
					return Err(v.reason)
				}
				if keep {
					$rows = $rows.append({ key: i, u: zero, w: zero })
				}
			}
			Terminal(t) => {
				$u = add($u, t.utility_sixths)
				$w = add($w, t.wealth_sixths)
				if keep {
					$rows = $rows.append({ key: i, u: t.utility_sixths, w: t.wealth_sixths })
				}
			}
		}
	}
	Ok({ score: { u: $u, w: $w }, rows: $rows })
}

better : Score, Score, U8 -> Bool
better = |a, b, seat| {
	ua = TournamentSettlement.value_at(a.u, seat)
	ub = TournamentSettlement.value_at(b.u, seat)
	ua > ub or (ua == ub and TournamentSettlement.value_at(a.w, seat) > TournamentSettlement.value_at(b.w, seat))
}

reached = |text| {
	q = LiveTable.parse(text)?
	start = LiveTable.reach(q)?
	f = match start {
		Decision(s, m) if s.spec.number == 2 and m.phase == "manage1" and m.seat == 0 and s.order == [0, 1, 2] => s.f
		_ => return Err("Expected the reached first management turn of race two")
	}
	Ok((f, q.cfg))
}

study = |text, x| {
	(f, cfg) = reached(text)?
	(wx, loan0) = match apply_buy(f.world, 0, x)? {
		Available(w, d) => (w, d)
		Unavailable => return Err("Illegal focal purchase")
	}
	var $second = []
	var $final_world = wx
	var $best_y_score = { u: zero, w: zero }
	var $best_y = Pass
	var $best_z = Pass
	for (y, wy, loan1) in purchases(wx, 1)? {
		var $third = []
		var $best_z_score = { u: zero, w: zero }
		var $world = wy
		var $z = Pass
		for (z, wz, loan2) in purchases(wy, 2)? {
			v = eval(f, cfg, wz, 1940010000.U64, 96.U64, False)?.score
			if $third.is_empty() or better(v, $best_z_score, 2) {
				$best_z_score = v
				$z = z
				$world = wz
			}
			$third = $third.append({ arm: name(z), credit: loan2, score: v })
		}
		v = eval(f, cfg, $world, 1940020000.U64, 192.U64, False)?.score
		if $second.is_empty() or better(v, $best_y_score, 1) {
			$best_y_score = v
			$best_y = y
			$best_z = $z
			$final_world = $world
		}
		$second = $second.append({ arm: name(y), credit: loan1, chosen_reply: name($z), score: v, third: $third })
	}
	fitted = eval(f, cfg, $final_world, 1940030000.U64, 256.U64, False)?.score
	held = eval(f, cfg, $final_world, 1940040000.U64, 768.U64, True)?
	passive = eval(f, cfg, wx, 1940040000.U64, 768.U64, True)?
	Ok(Json.to_str({ arm: name(x), credit: loan0, chosen_second: name($best_y), chosen_third: name($best_z), score: fitted, second: $second, held: held.rows, pass_pass: passive.rows }))
}

audit = |text, x, y, z| {
	(f, cfg) = reached(text)?
	var $world = f.world
	for (seat, a) in [x, y, z].iter().with_index() {
		$world = match apply_buy($world, seat.to_u8_wrap(), a)? {
			Available(next, _) => next
			Unavailable => return Err("Infeasible audit strategy")
		}
	}
	result = eval(f, cfg, $world, 1940040000.U64, 768.U64, True)?
	Ok(Json.to_str(result.rows))
}

rank = |text| {
	var $win = Pass
	var $best = { u: zero, w: zero }
	var $seen = []
	for l in text.trim().split_on("\n") {
		match l.split_on(" ") {
			[nm, u, w] => {
				a = get_arm(nm)?
				if $seen.contains(a) {
					return Err("Duplicate arm")
				}
				v = { u: { ..zero, p0: I64.from_str(u) ?? return Err("Bad utility") }, w: { ..zero, p0: I64.from_str(w) ?? return Err("Bad wealth") } }
				if $seen.is_empty() or better(v, $best, 0) {
					$win = a
					$best = v
				}
				$seen = $seen.append(a)
			}
			_ => return Err("Invalid fit summary")
		}
	}
	if $seen != arms {
		return Err("Missing or unordered focal actions")
	}
	Ok(name($win))
}

main! : List(OsStr) => Try({}, _)
main! = |args| {
	last = args.last() ?? return Err(MissingInput)
	file = Path.from_os_str(last).read_utf8!()?
	r = match args.map(OsStr.display) {
		["fit", nm, _] => study(file, get_arm(nm) ?? return Err(BadArm))
		["rank", _] => rank(file)
		["audit", x, y, z, _] => audit(file, get_arm(x) ?? return Err(BadArm), get_arm(y) ?? return Err(BadArm), get_arm(z) ?? return Err(BadArm))
		_ => return Err(BadArgs)
	}
	match r {
		Ok(s) => Stdout.line!(s)
		Err(e) => {
			Stdout.line!(e)?
			Err(InvalidStudy)
		}
	}
}
