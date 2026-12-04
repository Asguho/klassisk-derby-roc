import Board
import Deck
import Galop
import HorseData
import Matchups
import Programme
import Race
import Setup

# Sampled outcome table for one race lineup, the lookup entry for fast game
# simulation. Policies inside the race are fixed: a stable with two adjacent
# running horses moves the one with more track progress first, and a star
# jockey always ignores a fall. Chance cards never move horses, so only the
# number drawn by each runner is recorded; their effects belong to the caller.
RaceTable := {}.{
	Entry : { horse : HorseData.Horse, owner : U8, star : Bool, wins : U64 }
	Config : { seed : U64, count : U64, race : I64, entries : List(Entry) }
	Table : { outcomes : Dict(U64, U64), chance : List(U64), censored : U64 }

	max_chance : U64
	max_chance = 32

	# Outcome word, slots are input positions:
	# bits 0..17  finishing order, 3 bits per place holding slot + 1
	# bits 18..23 runner-up field + 1, zero when there is no runner-up
	# bits 24..29 lame slots
	# bit  30     abandoned
	encode : List(Str), Race.State -> U64
	encode = |names, s| {
		slot = |r| names.find_first_index(|n| n == r.horse.name) ?? crash "Unknown runner"
		lame = s.runners.keep_if(|r| r.status == Lame).fold(0.U64, |acc, r| acc.bitwise_or((1.U64).shl_wrap(slot(r).to_u8_wrap())))
		if s.phase == Abandoned {
			return lame.shl_wrap(24).bitwise_or((1.U64).shl_wrap(30))
		}
		placed = Race.placing(s)
		order = placed.map_with_index(|r, i| (slot(r) + 1).shl_wrap((3 * i).to_u8_wrap())).fold(0.U64, |acc, x| acc.bitwise_or(x))
		second = match placed {
			[_, r, ..] => r.pos + 1
			_ => 0
		}
		order.bitwise_or(second.shl_wrap(18)).bitwise_or(lame.shl_wrap(24))
	}

	# Movement order changes when a pair swaps, so `slots` maps each current
	# race position back to its input slot.
	Sample : { end : Race.State, chance : List(U64), censored : Bool }
	one : Race.State, List(U8), U64 -> Sample
	one = |initial, owners, seed| {
		var $s = initial
		var $slots = owners.map_with_index(|_, i| i)
		var $chance = owners.map(|_| 0.U64)
		var $rng = Matchups.mix(seed)
		var $n = 0.U64
		while $s.phase != Won and $s.phase != Abandoned and $n < 10000 {
			match $s.phase {
				Turn => {
					i = $s.cursor
					a = $s.runners.get(i) ?? crash "Invalid cursor"
					match $s.runners.get(i + 1) {
						Ok(b) if a.status == Running and b.status == Running and owners.get($slots.get(i) ?? 0) == owners.get($slots.get(i + 1) ?? 0) => {
							if Race.edge_in($s, b) > Race.edge_in($s, a) {
								$s = { ..$s, runners: $s.runners.swap(i, i + 1) ?? crash "Invalid pair" }
								$slots = $slots.swap(i, i + 1) ?? crash "Invalid pair"
							}
						}
						_ => {}
					}
					$s = Race.step($s)
				}
				Blue(_) => {
					(next_rng, card) = Matchups.pick($s.galop, $rng)
					$rng = next_rng
					$s = Race.apply_galop($s, card) ?? crash "Invalid sampled galop"
				}
				Red => {
					at = $slots.get($s.cursor) ?? crash "Invalid cursor"
					$chance = $chance.update(at, |c| c + 1) ?? crash "Invalid slot"
					$s = Race.end_chance($s) ?? crash "Invalid red phase"
				}
				DecideFall(_) => {
					$s = Race.decide_fall($s, True) ?? crash "Invalid jockey choice"
				}
				_ => {}
			}
			$n = $n + 1
		}
		{ end: $s, chance: $chance, censored: $s.phase != Won and $s.phase != Abandoned }
	}

	initial_state : Config -> Try(Race.State, Str)
	initial_state = |cfg| {
		spec = Programme.race_spec(cfg.race) ?? return Err("Race must be 1-10")
		var $runners = []
		for e in cfg.entries {
			pos = Programme.start_field(spec, e.wins.to_i64_wrap()).to_u64_try() ?? 0
			skip = !Programme.can_move(spec, Setup.age(e.horse.lane), 1)
			$runners = $runners.append({ ..Race.runner(e.horse), pos, skip, star: e.star })
		}
		Race.start($runners).map_err(|_| "Invalid lineup")
	}

	sample : Config -> Try(Table, Str)
	sample = |cfg| {
		initial = initial_state(cfg)?
		names = cfg.entries.map(|e| e.horse.name)
		owners = cfg.entries.map(|e| e.owner)
		var $outcomes = Dict.empty()
		var $chance = List.repeat(0.U64, names.len() * max_chance)
		var $censored = 0.U64
		var $i = 0.U64
		while $i < cfg.count {
			r = one(initial, owners, Matchups.race_seed(cfg.seed, $i))
			if r.censored {
				$censored = $censored + 1
			} else {
				k = encode(names, r.end)
				$outcomes = $outcomes.insert(k, ($outcomes.get(k) ?? 0) + 1)
			}
			for (slot, c) in r.chance.iter().with_index() {
				at = slot * max_chance + c.min(max_chance - 1)
				$chance = $chance.update(at, |x| x + 1) ?? crash "Invalid slot"
			}
			$i = $i + 1
		}
		Ok({ outcomes: $outcomes, chance: $chance, censored: $censored })
	}

	# Header `SEED COUNT RACE`, then 2-6 lines `name|owner|star|wins` in
	# movement order. A stable owns at most two adjacent runners and one star.
	parse : Str -> Try(Config, Str)
	parse = |input| {
		lines = input.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		(header, rows) = match lines {
			[h, .. as rest] => (h, rest)
			_ => return Err("Expected SEED COUNT RACE and runner lines")
		}
		(seed, count, race) = match Matchups.words(header) {
			[a, b, c] => (U64.from_str(a) ?? return Err("Invalid seed"), U64.from_str(b) ?? return Err("Invalid count"), I64.from_str(c) ?? return Err("Invalid race"))
			_ => return Err("Expected SEED COUNT RACE")
		}
		var $entries = []
		for row in rows {
			e = match row.split_on("|").map(Str.trim) {
				[name, o, st, w] => {
					horse = HorseData.find(name) ?? return Err("Unknown horse ${name}")
					owner = U8.from_str(o) ?? return Err("Invalid owner")
					if owner > 2 or (st != "0" and st != "1") {
						return Err("Owner is 0-2 and star is 0 or 1")
					}
					{ horse, owner, star: st == "1", wins: U64.from_str(w) ?? return Err("Invalid wins") }
				}
				_ => return Err("Runner line is name|owner|star|wins")
			}
			$entries = $entries.append(e)
		}
		owners = $entries.map(|e| e.owner)
		for (p, i) in owners.map_with_index(|p, i| (p, i)) {
			if owners.count_if(|q| q == p) > 2 or owners.drop_first(i + 2).contains(p) {
				return Err("A stable has at most two adjacent runners")
			}
			if $entries.count_if(|e| e.owner == p and e.star) > 1 {
				return Err("A stable has at most one star jockey")
			}
		}
		if count == 0 or $entries.len() < 2 or $entries.len() > 6 {
			return Err("Need a positive count and 2-6 runners")
		}
		Ok({ seed, count, race, entries: $entries })
	}

	run : Str -> Try(Str, Str)
	run = |input| {
		cfg = parse(input)?
		t = sample(cfg)?
		names = cfg.entries.map(|e| "\"${e.horse.name}\"")
		rows = t.outcomes.to_list().map(|(k, n)| "[${k.to_str()},${n.to_str()}]")
		Ok("{\"race\":${cfg.race.to_str()},\"runners\":[${Str.join_with(names, ",")}],\"samples\":${cfg.count.to_str()},\"censored\":${t.censored.to_str()},\"outcomes\":[${Str.join_with(rows, ",")}],\"chance_histogram\":${Str.inspect(t.chance)}}")
	}

	expect {
		cfg = parse("1 2000 1\nFigaro|0|0|0\nCaruso|1|0|0\nTristan|2|0|0") ?? crash "Fixture"
		t = sample(cfg) ?? crash "Sample"
		t.outcomes.values().sum() + t.censored == 2000 and t.chance.sum() == 3 * 2000
	}
	expect parse("1 1 1\nFigaro|0|0|0\nCaruso|1|0|0\nTristan|0|0|0").is_err()
	expect parse("1 1 1\nFigaro|0|1|0\nCaruso|0|1|0").is_err()
}
