import engine.Board
import engine.HorseData
import JointGridStudy
import engine.Race
import TrackDP
import TrackFactor

JointQueues := {}.{
	# One ordinary blue draw can consume each future blue square once.
	# Exclude squares before the first possible future ordinary blue draw.
	ordinary = |s| {
		var $slots = 0.U64
		for (i, r) in s.runners.iter().with_index() {
			if r.status == Running and !r.steady {
				blues = Board.galops(r.horse.lane)
				goal = Board.goal(r.horse.lane)
				first = if i == s.cursor and s.phase == Blue(Field) {
					r.pos
				} else if r.waiting != Free {
					r.pos + 1
				} else {
					var $round = s.round + (
						if i <= s.cursor {
							1
						} else {
							0
						}
					) + (
						if r.skip {
							1
						} else {
							0
						}
					)
					var $p = r.pos
					while $p < goal {
						$p = $p + HorseData.movement(r.horse, $round)
						if blues.contains($p) {
							break
						}
						$round = $round + 1
					}
					$p
				}
				$slots = $slots + blues.count_if(|p| p >= first)
			}
		}
		$slots
	}
	# In this base Direct/Either profile, a steady horse might have a printed
	# six while actually moving four. A +1 card can then fail to finish,
	# as can the cap-four card on an otherwise finishing non-steady horse.
	possible = |s, word, remaining| {
		adverse = (word // 8) % 4 + [8.U8, 9, 11, 15, 17, 18, 19, 20].count_if(|c| (word // (1.U64).shl_wrap(c)) % 2 == 1)
		ordinary(s) + adverse >= remaining
	}
	mask : TrackFactor.TailMemo, U64, U64, U64 -> (TrackFactor.TailMemo, U64)
	mask = |memo, id, word, remaining| {
		if id < TrackFactor.first_id {
			return (memo, 0)
		}
		if remaining == 0 {
			return (memo, 1)
		}
		key = id * TrackFactor.inventory_scale + word
		match memo.masks.get(key) {
			Ok(m) => return (memo, m)
			Err(_) => {}
		}
		s = memo.graph.states.get(id - TrackFactor.first_id) ?? crash "Missing tail node"
		var $m = { ..memo, tests: memo.tests + 1 }
		var $bits = 0.U64
		if possible(s, word, remaining) {
			(g, row) = TrackFactor.get_row($m.graph, id)
			$m = { ..$m, graph: g }
			for o in TrackFactor.options(word) {
				next = row.get(o.slot) ?? crash "Missing tail edge"
				(after, child) = mask($m, next, o.after, remaining - 1)
				$m = after
				if child != 0 {
					$bits = $bits + (1.U64).shl_wrap(o.slot.to_u8_wrap())
				}
			}
		}
		({ ..$m, masks: $m.masks.insert(key, $bits) }, $bits)
	}
	run = |names| {
		var $field = []
		for name in names {
			$field = $field.append(Race.runner(HorseData.find(name) ?? return Err("Unknown horse")))
		}
		if names.len() < 2 or names.len() > 3 {
			return Err("Expected two or three horses")
		}
		s = TrackDP.project(Race.start($field) ?? return Err("Invalid race"))
		(g, root) = TrackFactor.intern(TrackFactor.empty, s)
		word = TrackDP.inventory_word(s.galop.unknown)
		m : TrackFactor.TailMemo
		m = { graph: g, masks: Dict.empty(), tests: 0 }
		(memo, _) = mask(m, root, word, s.galop.unknown.len())
		t = JointGridStudy.collect(memo, s, root, word, 1, { outcomes: Dict.empty(), cycle: 0, leaves: 0 })
		cells = t.outcomes.to_list().map(|(e, v)| "{\"outcome\":${e},\"mass\":\"${v.to_str()}\"}")
		Ok("{\"scope\":\"only shuffled orders requiring a recycled draw\",\"order\":${Json.to_str(names)},\"joint\":[${Str.join_with(cells, ",")}],\"eligible\":\"${(t.outcomes.values().sum() + t.cycle).to_str()}\",\"cycle\":\"${t.cycle.to_str()}\",\"leaves\":${t.leaves.to_str()},\"tests\":${memo.tests.to_str()}}")
	}
}
