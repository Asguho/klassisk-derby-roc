import DuelStudy
import engine.HorseData
import JointTrackKernel
import engine.Matchups
import engine.Race
import TrackDP
import TrackFactor

JointGridStudy := {}.{
	Tail : { outcomes : Dict(Str, U64), cycle : U64, leaves : U64 }
	# Only histories proved to reach a recycled draw enter this walk.
	# It replays those histories with the actual queue and absolute round.
	queue_leaf = |initial| {
		var $s = initial
		var $seen = Set.empty()
		while True {
			if $s.phase == Won or $s.phase == Abandoned {
				return Ok(Matchups.terminal($s))
			}
			k = TrackDP.key($s, Queue, 1)
			if $seen.contains(k) {
				return Err(Cycle)
			}
			$seen = $seen.insert(k)
			card = $s.galop.bottom.first() ?? crash "No returned card available"
			$s = TrackDP.project(Race.apply_galop($s, card) ?? crash "Known queue draw unavailable")
		}
	}
	collect : TrackFactor.TailMemo, Race.State, U64, U64, U64, Tail -> Tail
	collect = |memo, s, id, word, weight, totals| {
		if word == 0 {
			t = { ..totals, leaves: totals.leaves + 1 }
			return match queue_leaf(s) {
				Ok(e) => { ..t, outcomes: t.outcomes.insert(e, (t.outcomes.get(e) ?? 0) + weight) }
				Err(Cycle) => { ..t, cycle: t.cycle + weight }
			}
		}
		mask = memo.masks.get(id * TrackFactor.inventory_scale + word) ?? 0
		if mask == 0 {
			return totals
		}
		row = memo.graph.rows.get(id) ?? crash "Missing tail row"
		var $t = totals
		for o in TrackFactor.options(word) {
			if mask.bitwise_and((1.U64).shl_wrap(o.slot.to_u8_wrap())) != 0 {
				card = TrackFactor.kinds.get(o.slot) ?? crash "Unknown edge"
				child = row.get(o.slot) ?? crash "Missing edge"
				after = TrackDP.project(Race.apply_galop(s, card) ?? crash "Tail draw unavailable")
				$t = collect(memo, after, child, o.after, weight * o.count, $t)
			}
		}
		$t
	}
	tail = |s| {
		word = TrackDP.inventory_word(s.galop.unknown)
		(g, root) = TrackFactor.intern(TrackFactor.empty, s)
		start : TrackFactor.TailMemo
		start = { graph: g, masks: Dict.empty(), tests: 0 }
		(memo, _) = TrackFactor.surviving(start, root, word, s.galop.unknown.len())
		collect(memo, s, root, word, 1, { outcomes: Dict.empty(), cycle: 0, leaves: 0 })
	}
	run = |names, horizon, cap, prefix| {
		if horizon > 20 or cap == 0 {
			return Err("Require positive cap and horizon at most 20")
		}
		var $field = []
		for name in names {
			$field = $field.append(Race.runner(HorseData.find(name) ?? return Err("Unknown horse")))
		}
		base = Race.start($field) ?? return Err("Invalid lineup")
		at = DuelStudy.posterior(base, prefix)?
		result = JointTrackKernel.solve(at.state, horizon, cap)
		# Output the two disjoint parts. The controller adds counts for labels
		# that are reached both before and after the fresh deck runs out.
		var $tail = { outcomes: Dict.empty(), cycle: 0.U64, leaves: 0.U64 }
		if !result.capped and result.open != 0 and horizon >= at.state.galop.unknown.len() and $field.all(|r| r.horse.lane == Two) {
			$tail = tail(at.state)
			if $tail.outcomes.values().sum() + $tail.cycle != result.open {
				crash "Returned-queue mass does not reconcile"
			}
		}
		remaining = result.open - $tail.outcomes.values().sum()
		status = if remaining == 0 {
			"exact-conditional"
		} else {
			"bounded-conditional"
		}
		tails = $tail.outcomes.to_list().map(|(e, m)| "{\"outcome\":${e},\"mass\":\"${m.to_str()}\"}")
		Ok("{\"scope\":\"solvent-three-runner-joint-track\",\"order\":${Json.to_str(names)},\"prefix\":${Json.to_str(prefix)},\"multiplicity\":${at.multiplicity.to_str()},\"units\":\"${result.units.to_str()}\",\"unresolved\":\"${remaining.to_str()}\",\"status\":${Json.to_str(status)},\"arcs\":${result.arcs.to_str()},\"peak\":${result.peak.to_str()},\"mechanical_rows\":${result.rows.to_str()},\"capped\":${Json.to_str(result.capped)},\"joint\":[${result.cells}],\"tail\":[${Str.join_with(tails, ",")}],\"queue_leaves\":${$tail.leaves.to_str()},\"cycle\":\"${$tail.cycle.to_str()}\"}")
	}
}
