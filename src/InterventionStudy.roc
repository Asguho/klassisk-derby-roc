import engine.Board
import engine.Deck
import engine.HorseData
import engine.Matchups
import engine.Race

InterventionStudy := {}.{
	Summary : { wins : U64, gained : U64, lost : U64, skips : U64, missed : U64, blue : U64, red : U64, lamed : U64, fallen_last : U64, censored : U64 }
	zero : Summary
	zero = { wins: 0, gained: 0, lost: 0, skips: 0, missed: 0, blue: 0, red: 0, lamed: 0, fallen_last: 0, censored: 0 }
	flag : Bool -> U64
	flag = |b| if b {
		1
	} else {
		0
	}

	# Fixed programs. Lane Five is an explicit counterfactual course-length
	# intervention on the same three movement cards. No price or ownership changes.
	state : Board.Lane, Bool -> Race.State
	state = |lane, late| {
		pos = if late {
			Board.goal(lane) - 5
		} else {
			6
		}
		names = ["Figaro", "Caruso", "Tristan"]
		runners = names.map_with_index(
			|name, i| {
				h = HorseData.find(name) ?? crash "Invalid study fixture"
				{ ..Race.runner(h), pos: pos - i, last_move: 1 }
			},
		)
		base = Race.start(runners.map(|r| { ..r, pos: 0, last_move: 0 })) ?? crash "Invalid fixture"
		relocated = runners.map(|r| { ..r, horse: { ..r.horse, lane } })
		{ ..base, runners: relocated, phase: Blue(Field), galop: Deck.shuffled(Matchups.physical(20)) }
	}

	sample = |s, card, seed| {
		initial = Race.apply_galop(s, card) ?? crash "Invalid card intervention"
		Matchups.one(initial, Deck.shuffled(Matchups.physical(30)), seed, False)
	}

	# Condition the alternate card to be last among the nineteen remaining
	# unknown cards. Both arms share the same eighteen-card unknown prefix.
	late_alternative = |s, card, alternate, seed| {
		drawn = Race.apply_galop(s, card) ?? crash "Invalid card intervention"
		d = drawn.galop
		galop : Deck
		galop = { ..d, unknown: d.unknown.keep_if(|n| n != alternate), bottom: d.bottom.prepend(alternate) }
		Matchups.one({ ..drawn, galop }, Deck.shuffled(Matchups.physical(30)), seed, False)
	}

	won = |s| s.end.phase == Won and Race.current(s.end).horse.name == "Figaro"

	record : Summary, Matchups.Sample, Bool -> Summary
	record = |acc, res, control_wins| {
		target = res.end.runners.first() ?? crash "Missing runner"
		wins = won(res)
		{ wins: acc.wins + flag(wins), gained: acc.gained + flag(wins and !control_wins), lost: acc.lost + flag(!wins and control_wins), skips: acc.skips + res.initial_skips, missed: acc.missed + res.initial_missed, blue: acc.blue + res.blue, red: acc.red + res.red, lamed: acc.lamed + flag(target.status == Lame), fallen_last: acc.fallen_last + flag(target.waiting == Fallen), censored: acc.censored + flag(res.censored) }
	}

	run : U64 -> Try(Str, Str)
	run = |n| {
		if n == 0 or n % 12 != 0 or n > 1000000 {
			return Err("COUNT must be a positive multiple of 12 up to 1,000,000 per condition")
		}
		cards : List(U8)
		cards = [8, 1, 12, 15, 19]
		var $rows = []
		for lane in [Two, Five] {
			for late in [False, True] {
				base = state(lane, late)
				var $stats = List.repeat(zero, cards.len())
				var $i = 0.U64
				while $i < n {
					s = { ..base, round: $i % 12 }
					seed = Matchups.race_seed(20231123, $i)
					neutral = sample(s, 8, seed)
					for (j, card) in cards.iter().with_index() {
						res = if card == 8 {
							neutral
						} else {
							sample(s, card, seed)
						}
						acc = $stats.get(j) ?? crash "Missing treatment"
						$stats = $stats.set(j, record(acc, res, won(neutral))) ?? crash "Missing treatment"
					}
					$i = $i + 1
				}
				for (j, acc) in $stats.iter().with_index() {
					card = cards.get(j) ?? crash "Missing treatment"
					side = if late {
						"late"
					} else {
						"early"
					}
					age = if lane == Two {
						"2"
					} else {
						"5"
					}
					row = "{\"course_age\":${age},\"phase\":\"${side}\",\"card\":${card.to_str()},\"n\":${n.to_str()},\"wins\":${acc.wins.to_str()},\"gained\":${acc.gained.to_str()},\"lost\":${acc.lost.to_str()},\"blocked_turns\":${acc.skips.to_str()},\"missed_fields\":${acc.missed.to_str()},\"later_blue\":${acc.blue.to_str()},\"later_red\":${acc.red.to_str()},\"lame\":${acc.lamed.to_str()},\"still_fallen\":${acc.fallen_last.to_str()},\"censored\":${acc.censored.to_str()}}"
					$rows = $rows.append(row)
				}
			}
		}
		var $rechallenge = zero
		base = state(Two, True)
		for i in (0.U64).until(n) {
			s = { ..base, round: i % 12 }
			seed = Matchups.race_seed(20231123, i)
			a = late_alternative(s, 8, 19, seed)
			b = late_alternative(s, 19, 8, seed)
			$rechallenge = record($rechallenge, b, won(a))
		}
		pair = $rechallenge
		Ok("{\"model\":\"conditional-card-interventions\",\"seed\":20231123,\"matched_future_19_vs_8\":{\"n\":${n.to_str()},\"gained\":${pair.gained.to_str()},\"lost\":${pair.lost.to_str()},\"blocked_turns\":${pair.skips.to_str()},\"censored\":${pair.censored.to_str()}},\"rows\":[${Str.join_with($rows, ",")}]}")
	}
	expect state(Two, True).phase == Blue(Field)
	expect {
		a = sample(state(Two, True), 12, 1)
		b = sample(state(Five, True), 12, 1)
		a.end.phase == b.end.phase and a.end.round == b.end.round and a.end.cursor == b.end.cursor and a.initial_missed == b.initial_missed
	}
	expect run(0).is_err() and run(5).is_err()
}
