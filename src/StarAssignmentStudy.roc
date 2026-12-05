app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import engine.Deck
import engine.Galop
import engine.HorseData
import engine.Matchups
import engine.Programme
import engine.Race
import TrackDP
import TrackFactor
import pf.OsStr
import pf.Stdout
import pf.Stderr

cases = [
	(3.I64, ["Tristan", "Rigoletto", "Caruso"]),
	(6, ["Rusch", "Comet", "Vitesse"]),
	(6, ["Vitesse", "Comet", "Rusch"]),
	(8, ["Rose Room", "Sweet Sue", "Whispering"]),
	(8, ["Whispering", "Sweet Sue", "Rose Room"]),
	(10, ["Caruso", "Rusch", "Rose Room"]),
]

lineup = |names| Race.start(names.map(|h| Race.runner(HorseData.find(h) ?? crash "study horse"))) ?? crash "study lineup"

# Use exactly the same unseen physical permutation in every arm of a trial.
shuffle = |seed| {
	var $cards = Galop.cards
	var $left = $cards.len()
	var $seed = seed
	while $left > 1 {
		(next, slot) = Matchups.index($seed, $left)
		$seed = next
		$left = $left - 1
		$cards = $cards.swap(slot, $left) ?? crash "permutation index"
	}
	$cards
}

assign = |s, slot| { ..s, runners: s.runners.map_with_index(|r, i| { ..r, star: i == slot }) }

# Red effects are marginalized conditional on continued race solvency. All
# running, card application, finish and placing decisions use the common engine.
finish = |initial, ignore_fall| {
	var $s = initial
	var $steps = 0.U64
	while $steps < 10000 {
		$steps = $steps + 1
		match $s.phase {
			Won | Abandoned => return Ok($s)
			Turn => {
				$s = Race.step($s)
			}
			Blue(_) => {
				c = $s.galop.bottom.first() ?? return Err("Empty queue")
				$s = Race.apply_galop($s, c) ?? return Err("Galop failed")
			}
			Red => {
				$s = Race.end_chance($s) ?? return Err("Red failed")
			}
			DecideFall(_) => {
				$s = Race.decide_fall($s, ignore_fall) ?? return Err("Fall decision failed")
			}
		}
	}
	Err("Race unfinished at 10,000 steps")
}

placing = |s, name| {
	if s.phase == Abandoned {
		return 0.I64
	}
	match Race.placing(s).find_first_index(|r| r.horse.name == name) {
		Ok(i) => i.to_i64_wrap() + 1
		Err(_) => 0
	}
}

zero = { base_wins: 0.I64, immune_wins: 0.I64, star_wins: 0.I64, won_only_with: 0.I64, won_only_without: 0.I64, base_prizes: 0.I64, star_prizes: 0.I64 }

flag = |b| if b {
	1.I64
} else {
	0
}

observe = |old, race, no, immune, starred| {
	{
		base_wins: old.base_wins + flag(no == 1),
		immune_wins: old.immune_wins + flag(immune == 1),
		star_wins: old.star_wins + flag(starred == 1),
		won_only_with: old.won_only_with + flag(starred == 1 and no != 1),
		won_only_without: old.won_only_without + flag(no == 1 and starred != 1),
		base_prizes: old.base_prizes + Programme.prize(race, no),
		star_prizes: old.star_prizes + Programme.prize(race, starred),
	}
}

study = |index, n, seed| {
	if n <= 0 or n > 1000000 {
		return Err("Study count must be 1 to 1000000")
	}
	(race, names) = cases.get(index) ?? return Err("Bad lineup index")
	start = lineup(names)
	var $rows = [zero, zero, zero]
	for i in (0.U64).until(n) {
		blue : Deck
		blue = { unknown: [], bottom: shuffle(Matchups.race_seed(seed, i)), held: [] }
		initial = { ..start, galop: blue }
		baseline = finish(initial, False)?
		for (j, name) in names.iter().with_index() {
			with_star = assign(initial, j)
			immune = finish(with_star, False)?
			star = finish(with_star, True)?
			old = $rows.get(j) ?? crash "missing slot"
			row = observe(old, race, placing(baseline, name), placing(immune, name), placing(star, name))
			$rows = $rows.set(j, row) ?? crash "row"
		}
	}
	Ok(Json.to_str({ race, lineup: names, trials: n, seed: seed.to_str(), rows: $rows }))
}

# The graph retains the target's fixed star flag in every interned runner. Its
# normal projection takes Ignore on a fall. A residual is kept as a bound.
exact = |idx, who| {
	(_, names) = cases.get(idx) ?? return Err("Bad index")
	if who >= 3 {
		return Err("Bad slot")
	}
	s = TrackDP.project(assign(lineup(names), who))
	r = TrackFactor.solve(s, 20, 25000000)
	Ok(Json.to_str({ lineup: names, seat: who, units: r.units.to_str(), wins: r.won.map(|u| u.to_str()), unresolved: r.open.to_str(), budget: r.budget, arcs: r.arcs.to_str() }))
}

main! = |args| {
	result = || match args.map(OsStr.display) {
		["exact", case_, slot] => exact(U64.from_str(case_) ?? return Err("Bad case"), U64.from_str(slot) ?? return Err("Bad target"))
		[case_, n, seed] => study(U64.from_str(case_) ?? return Err("Bad case"), U64.from_str(n) ?? return Err("Bad count"), U64.from_str(seed) ?? return Err("Bad seed"))
		_ => Err("Provide CASE COUNT SEED or exact CASE SLOT")
	}
	match result() {
		Ok(value) => Stdout.line!(value)
		Err(reason) => {
			Stderr.line!(reason)?
			Err(StudyError)
		}
	}
}

expect shuffle(3).sort() == Galop.cards and shuffle(3) == shuffle(3)
expect {
	start = lineup(["Tristan", "Rigoletto", "Caruso"])
	all = assign(start, 2)
	rounds : List(U64)
	rounds = (0.U64).until(12).collect()
	rounds.all(|round| Race.normal_move({ ..all, round, cursor: 2 }) == Race.normal_move({ ..start, round, cursor: 2 })) and all.runners.map(|r| r.star) == [False, False, True]
}
