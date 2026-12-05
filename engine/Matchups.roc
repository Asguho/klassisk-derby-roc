import HorseData
import Board
import Deck
import Race

Matchups := {}.{
	empty_gaps : Dict(U64, U64)
	empty_gaps = Dict.empty()
	Config : { seed : U64, count : U64, initial : Race.State, chance : Deck, profile : Str }
	Sample : { end : Race.State, forced : U64, moves : U64, blue : U64, red : U64, gaps : Dict(U64, U64), initial_skips : U64, initial_missed : U64, trace : List(Str), censored : Bool }

	mix : U64 -> U64
	mix = |x| {
		a = x.bitwise_xor(x.shr_zf_wrap(30)).times_wrap(13787848793156543929)
		b = a.bitwise_xor(a.shr_zf_wrap(27)).times_wrap(10723151780598845931)
		b.bitwise_xor(b.shr_zf_wrap(31))
	}

	stride : U64
	stride = 11400714819323198485

	# Rejection leaves a number of accepted 64-bit words divisible by bound.
	index : U64, U64 -> (U64, U64)
	index = |seed, bound| {
		next_seed = seed.plus_wrap(stride)
		x = mix(next_seed)
		if x < U64.minus_wrap(0, bound) % bound {
			index(next_seed, bound)
		} else {
			(next_seed, x % bound)
		}
	}

	physical : U8 -> List(U8)
	physical = |n| {
		var $deck = []
		var $i = 1.U8
		while $i <= n {
			$deck = $deck.append($i)
			$i = $i + 1
		}
		$deck
	}

	pick : Deck, U64 -> (U64, U8)
	pick = |deck, seed| {
		if deck.unknown.is_empty() {
			(seed, deck.bottom.first() ?? crash "Empty drawable deck")
		} else {
			(next_seed, i) = index(seed, deck.unknown.len())
			(next_seed, deck.unknown.get(i) ?? crash "Invalid random index")
		}
	}

	words = |line| line.split_on(" ").keep_if(|x| !x.is_empty())

	continued_deck : U8, Str -> Try(Deck, Str)
	continued_deck = |size, line| {
		var $bottom = []
		for token in words(line) {
			n = U8.from_str(token) ?? return Err("Invalid observed card number")
			if n == 0 or n > size or $bottom.contains(n) {
				return Err("Invalid or repeated physical card")
			}
			$bottom = $bottom.append(n)
		}
		queue = $bottom
		Ok({ unknown: physical(size).keep_if(|n| !queue.contains(n)), bottom: queue, held: [] })
	}

	read_runner : Str -> Try(Race.Runner, Str)
	read_runner = |line| {
		(name, pos, last, star) = match line.split_on("|").map(Str.trim) {
			[hname] => (hname, 0, 0, False)
			[hname, p, m, j] => {
				field = U64.from_str(p) ?? return Err("Invalid field")
				prior = U64.from_str(m) ?? return Err("Invalid previous movement")
				if j != "0" and j != "1" {
					return Err("Expected star-jockey bit")
				}
				(hname, field, prior, j == "1")
			}
			_ => return Err("Runner line is name or name|field|previous movement|star")
		}
		h = HorseData.find(name) ?? return Err("Unknown horse")
		if pos >= Board.goal(h.lane) or last > pos {
			return Err("Invalid runner field or last move")
		}
		Ok({ ..Race.runner(h), pos, last_move: last, star })
	}

	rules_for : Str -> Try(Race.Rules, Str)
	rules_for = |profile| match profile {
		"base" => Ok(Race.rules)
		"next-placement" => Ok({ ..Race.rules, level_placement: NextScheduled })
		"simulator-bends" => Ok({ ..Race.rules, geometry: SimulatorBends })
		"printed-stretch" => Ok({ ..Race.rules, stretch_test: Printed })
		"effective-stretch" => Ok({ ..Race.rules, stretch_test: Effective })
		"no-chain" => Ok({ ..Race.rules, bonus_encounters: False })
		"extra-finish-draw" => Ok({ ..Race.rules, bonus_finish: DrawAtLine })
		"named-follower" => Ok({ ..Race.rules, catch_up: NamedFollowing })
		"programme-repeat" => Ok({ ..Race.rules, repeat_move: RoundProgram })
		"extra-stretch-skip" => Ok({ ..Race.rules, stretch_skip: ThisAndNext })
		"release-skip-early" => Ok({ ..Race.rules, hold_skip: False })
		_ => Err("Unknown race sensitivity profile")
	}

	parse : Str -> Try(Config, Str)
	parse = |input| {
		lines = input.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		match lines {
			[header, a, b, c, .. as extra] => {
				tokens = words(header)
				(seed_text, count_text, profile, round, cursor) = match tokens {
					[seed, count] => (seed, count, "base", 0, 0)
					[seed, count, name] => (seed, count, name, 0, 0)
					[seed, count, name, r, s] => {
						rn = U64.from_str(r) ?? return Err("Invalid round")
						slot = U64.from_str(s) ?? return Err("Invalid slot")
						if rn == 0 or rn > 1000000 or slot < 1 or slot > 3 {
							return Err("Invalid round or slot")
						}
						(seed, count, name, rn - 1, slot - 1)
					}
					_ => return Err("Expected SEED COUNT [PROFILE [ROUND SLOT]] on the first line.")
				}
				seed = U64.from_str(seed_text) ?? return Err("Invalid unsigned seed")
				count = U64.from_str(count_text) ?? return Err("Invalid sample count")
				if count == 0 {
					return Err("Sample count must be positive")
				}
				rules = rules_for(profile)?
				var $runners = []
				for line in [a, b, c] {
					$runners = $runners.append(read_runner(line)?)
				}
				state = Race.start($runners) ?? return Err("Each runner must be distinct")
				(galop, chance) = match extra {
					[] => (Deck.shuffled(physical(20)), Deck.shuffled(physical(30)))
					[g, r] => (
						continued_deck(
							20,
							if g == "-" {
								""
							} else {
								g
							},
						)?,
						continued_deck(
							30,
							if r == "-" {
								""
							} else {
								r
							},
						)?,
					)
					_ => return Err("Add either zero or two observed bottom-queue lines (galop, chance)")
				}
				Ok({ seed, count, profile, chance, initial: { ..state, rules, galop, round, cursor } })
			}
			_ => Err("Expected a header and three ordered horse names, one per line.")
		}
	}

	positions : Race.State -> Str
	positions = |s| "[${Str.join_with(s.runners.map(|r| r.pos.to_str()), ",")}]"

	event : Race.State, Race.State, Str, U8 -> Str
	event = |s, after, kind, card| {
		"{\"round\":${(s.round + 1).to_str()},\"slot\":${s.cursor.to_str()},\"event\":\"${kind}\",\"physical_card\":${card.to_str()},\"fields_before\":${positions(s)},\"fields_after\":${positions(after)}}"
	}

	one : Race.State, Deck, U64, Bool -> Sample
	one = |initial, chance, seed, record| {
		var $blue_seed = mix(seed)
		var $red_seed = mix(seed.plus_wrap(1))
		var $chance = chance
		var $s = initial
		var $n = 0.U64
		var $forced = 0.U64
		var $moves = 0.U64
		var $blue = 0.U64
		var $red = 0.U64
		var $trace = []
		var $since_draw = 0.U64
		var $gaps = empty_gaps
		initial_runner = initial.runners.first() ?? crash "Missing monitored slot"
		var $observe_hold = initial_runner.skip or initial_runner.waiting != Free
		var $initial_skips = 0.U64
		var $initial_missed = 0.U64
		while $s.phase != Won and $s.phase != Abandoned and $n < 10000 {
			old = $s
			var $kind = "turn"
			var $card = 0.U8
			match old.phase {
				Turn => {
					if $observe_hold and old.cursor == 0 {
						$initial_skips = $initial_skips + 1
						$initial_missed = $initial_missed + Race.normal_move(old)
					}
					$forced = $forced + 1
					$s = Race.step(old)
					after_runner = $s.runners.get(old.cursor) ?? crash "Missing runner"
					if after_runner.pos > Race.current(old).pos {
						$moves = $moves + 1
						$since_draw = $since_draw + 1
					}
				}
				Blue(context) => {
					(rng, card) = pick(old.galop, $blue_seed)
					$blue_seed = rng
					$blue = $blue + 1
					$card = card
					$kind = if context == Stretch {
						"finish-galop"
					} else {
						"field-galop"
					}
					$s = Race.apply_galop(old, card) ?? crash "Invalid sampled galop"
				}
				Red => {
					(rng, card) = pick($chance, $red_seed)
					$red_seed = rng
					$red = $red + 1
					$card = card
					$kind = "chance"
					drawn = Deck.draw($chance, card) ?? crash "Invalid sampled chance"
					$chance = if card == 7 {
						drawn
					} else {
						Deck.release(drawn, card) ?? crash "Invalid release"
					}
					$s = Race.end_chance(old) ?? crash "Invalid red phase"
				}
				DecideFall(_) => {
					$kind = "ignore-fall"
					$s = Race.decide_fall(old, True) ?? crash "Invalid jockey choice"
				}
				_ => {}
			}
			if $observe_hold {
				monitored = $s.runners.first() ?? crash "Missing monitored slot"
				$observe_hold = monitored.skip or monitored.waiting != Free
			}
			if $card > 0 {
				$gaps = $gaps.insert($since_draw, ($gaps.get($since_draw) ?? 0) + 1)
				$since_draw = 0
			}
			if record {
				$trace = $trace.append(event(old, $s, $kind, $card))
			}
			$n = $n + 1
		}
		{ end: $s, forced: $forced, moves: $moves, blue: $blue, red: $red, gaps: $gaps, initial_skips: $initial_skips, initial_missed: $initial_missed, trace: $trace, censored: $s.phase != Won and $s.phase != Abandoned }
	}

	names_json = |rs| "[${Str.join_with(rs.map(|r| "\"${r.horse.name}\""), ",")}]"

	outcome : Sample -> Str
	outcome = |sample| if sample.censored {
		"{\"status\":\"event-budget\"}"
	} else {
		terminal(sample.end)
	}

	terminal : Race.State -> Str
	terminal = |s| {
		lamed = names_json(s.runners.keep_if(|r| r.status == Lame))
		dq = names_json(s.runners.keep_if(|r| r.status == Disqualified))
		if s.phase == Abandoned {
			return "{\"status\":\"abandoned\",\"round\":${(s.round + 1).to_str()},\"lame\":${lamed},\"disqualified\":${dq}}"
		}
		placed = Race.placing(s)
		names = names_json(placed)
		winner = Race.current(s)
		color = match winner.horse.color {
			White => "White"
			Blue => "Blue"
			Yellow => "Yellow"
			Red => "Red"
			Black => "Black"
		}
		(name, pos, odds) = match placed {
			[_, second, ..] => {
				p = Board.odds(second.horse.lane, second.pos)
				(
					"\"${second.horse.name}\"",
					second.pos.to_str(),
					match p {
						Ok(x) => x.to_str()
						Err(_) => "null"
					},
				)
			}
			[_] => ("null", "null", "0")
			_ => ("null", "null", "null")
		}
		"{\"status\":\"won\",\"winner\":\"${winner.horse.name}\",\"color\":\"${color}\",\"round\":${(s.round + 1).to_str()},\"runner_up\":${name},\"runner_up_field\":${pos},\"gross_odds\":${odds},\"placed\":${names},\"lame\":${lamed},\"disqualified\":${dq}}"
	}

	race_seed : U64, U64 -> U64
	race_seed = |seed, trial| mix(seed.plus_wrap(stride.times_wrap(trial)))

	label : Config -> Str
	label = |config| {
		horses = Str.join_with(config.initial.runners.map(|r| "\"${r.horse.name}\""), ",")
		"\"model\":\"solvent-track-only-pass-tips\",\"profile\":\"${config.profile}\",\"seed\":${config.seed.to_str()},\"ordered_horses\":[${horses}]"
	}

	replay : Str -> Try(Str, Str)
	replay = |input| {
		cfg = parse(input)?
		if cfg.count != 1 {
			return Err("For replay, COUNT must be 1.")
		}
		sample = one(cfg.initial, cfg.chance, race_seed(cfg.seed, 0), True)
		Ok("{${label(cfg)},\"outcome\":${outcome(sample)},\"events\":[${Str.join_with(sample.trace, ",")}]}")
	}

	run : Str -> Try(Str, Str)
	run = |input| {
		cfg = parse(input)?
		var $i = 0.U64
		var $freq = Dict.empty()
		var $forced = 0.U64
		var $moves = 0.U64
		var $blue = 0.U64
		var $red = 0.U64
		var $all_gaps = empty_gaps
		while $i < cfg.count {
			s = one(cfg.initial, cfg.chance, race_seed(cfg.seed, $i), False)
			row = outcome(s)
			n : U64
			n = $freq.get(row) ?? 0
			$freq = $freq.insert(row, n + 1)
			$forced = $forced + s.forced
			$moves = $moves + s.moves
			$blue = $blue + s.blue
			$red = $red + s.red
			for (g, k) in s.gaps.to_list() {
				$all_gaps = $all_gaps.insert(g, ($all_gaps.get(g) ?? 0) + k)
			}
			$i = $i + 1
		}
		hist = Str.join_with($all_gaps.to_list().map(|(g, k)| "[${g.to_str()},${k.to_str()}]"), ",")
		rows = $freq.to_list().map(|(k, n)| "{\"count\":${n.to_str()},\"outcome\":${k}}")
		Ok("{\"status\":\"sampled\",${label(cfg)},\"samples\":${cfg.count.to_str()},\"turn_dispatches\":${$forced.to_str()},\"immediate_ordinary_moves\":${$moves.to_str()},\"galop_draws\":${$blue.to_str()},\"chance_draws\":${$red.to_str()},\"ordinary_moves_before_each_draw\":[${hist}],\"joint\":[${Str.join_with(rows, ",")}]}")
	}
	expect mix(stride) == 16294208416658607535
	expect index(0, 20).1 == 15
	expect physical(20).len() == 20
	expect match continued_deck(5, "1 4 2") {
		Ok(d) => d.unknown == [3, 5] and d.bottom == [1, 4, 2] and d.held.is_empty()
		Err(_) => False
	}
	expect continued_deck(5, "1 1").is_err() and continued_deck(20, "21").is_err()

	expect {
		cfg = parse("2023 1\nFigaro\nCaruso\nTristan") ?? crash "Fixture"
		a = one(cfg.initial, cfg.chance, race_seed(2023, 0), True)
		b = one(cfg.initial, cfg.chance, race_seed(2023, 0), False)
		a.end.phase == Won and Race.current(a.end).horse.name == "Figaro" and a.end.round == 9
			and a.end == b.end and a.trace.len() == a.forced + a.blue + a.red and a.gaps.values().sum() == a.blue + a.red
	}
	expect parse("1 5\nFigaro\nFigaro\nTristan").is_err()
	expect replay("2023 2\nFigaro\nCaruso\nTristan").is_err()

}
