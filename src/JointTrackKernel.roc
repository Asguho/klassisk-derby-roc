import engine.Deck
import DuelStudy
import engine.Galop
import engine.Matchups
import engine.Race
import TrackDP
import TrackFactor

JointTrackKernel := {}.{
	# Even nonzero edges index live race states. Odd edges index exact terminal
	# descriptions including absolute finishing round; edge zero means held.
	Graph : { ids : Dict(List(U64), U64), states : List(Race.State), rows : Dict(U64, List(U64)), finals : Dict(Str, U64), labels : List(Str) }
	empty : Graph
	empty = { ids: Dict.empty(), states: [], rows: Dict.empty(), finals: Dict.empty(), labels: [] }
	intern : Graph, Race.State -> (Graph, U64)
	intern = |g, s| {
		if s.phase == Won or s.phase == Abandoned {
			label = Matchups.terminal(s)
			when_known = g.finals.get(label)
			match when_known {
				Ok(id) => return (g, id)
				Err(_) => {}
			}
			id = g.labels.len() * 2 + 1
			return ({ ..g, finals: g.finals.insert(label, id), labels: g.labels.append(label) }, id)
		}
		# TrackDP's winner-only key forgets absolute round and elimination cause;
		# the detailed key restores both before interning any mechanical state.
		k = TrackDP.detail_key(TrackDP.mechanical_key(s), s)
		match g.ids.get(k) {
			Ok(id) => (g, id)
			Err(_) => {
				id = 2 * (g.states.len() + 1)
				held : Deck
				held = { unknown: [], bottom: [], held: s.galop.held }
				stored = { ..s, galop: held }
				({ ..g, ids: g.ids.insert(k, id), states: g.states.append(stored) }, id)
			}
		}
	}
	row : Graph, U64 -> (Graph, List(U64))
	row = |g, id| {
		match g.rows.get(id) {
			Ok(r) => return (g, r)
			Err(_) => {}
		}
		s = g.states.get(id // 2 - 1) ?? crash "Missing race state"
		var $available = Galop.cards
		for h in s.galop.held {
			i = $available.find_first_index(|c| c == h) ?? crash "Invalid physical inventory"
			$available = $available.drop_at(i)
		}
		full = { ..s, galop: { ..s.galop, unknown: $available } }
		var $g = g
		var $r = []
		for c in TrackFactor.kinds {
			match Race.apply_galop(full, c) {
				Err(Unavailable) => {
					$r = $r.append(0)
				}
				Err(_) => crash "Invalid mechanical transition"
				Ok(next) => {
					(after, child) = intern($g, TrackDP.project(next))
					$g = after
					$r = $r.append(child)
				}
			}
		}
		({ ..$g, rows: $g.rows.insert(id, $r) }, $r)
	}
	solve = |s, horizon, cap| {
		scale = TrackFactor.inventory_scale
		d = TrackDP.canonical_deck(s.galop)
		(g, root) = intern(empty, TrackDP.project({ ..s, galop: d }))
		units = TrackDP.factorial(d.unknown.len())
		var $g = g
		var $front = Dict.single(root * scale + TrackDP.inventory_word(d.unknown), units)
		var $paid = Dict.empty()
		var $n = d.unknown.len()
		var $steps = 0.U64
		var $arcs = 0.U64
		var $peak = 1.U64
		var $capped = False
		var $options = Dict.empty()
		if root % 2 == 1 {
			$paid = Dict.single(root, units)
			$front = Dict.empty()
		}
		while $steps < horizon and $n > 0 and !$front.is_empty() and !$capped {
			var $next = Dict.empty()
			for (packed, mass) in $front.to_list() {
				(g1, edges) = row($g, packed // scale)
				$g = g1
				word = packed % scale
				opts = match $options.get(word) {
					Ok(x) => x
					Err(_) => {
						o = TrackFactor.options(word)
						$options = $options.insert(word, o)
						o
					}
				}
				if mass % $n != 0 {
					crash "Indivisible posterior mass"
				}
				u = mass // $n
				for o in opts {
					edge = edges.get(o.slot) ?? crash "Invalid card slot"
					weight = o.count * u
					if edge % 2 == 1 {
						$paid = $paid.insert(edge, ($paid.get(edge) ?? 0) + weight)
					} else if edge == 0 {
						crash "Posterior includes a held card"
					} else {
						key = edge * scale + o.after
						$next = $next.insert(key, ($next.get(key) ?? 0) + weight)
					}
				}
				$arcs = $arcs + opts.len()
				if $next.len() > cap {
					$capped = True
					break
				}
			}
			$peak = $peak.max($next.len())
			$front = $next
			$n = $n - 1
			$steps = $steps + 1
		}
		var $complete = 0.U64
		var $cells = []
		for (id, mass) in $paid.to_list() {
			outcome = $g.labels.get(id // 2) ?? crash "Invalid payout"
			$complete = $complete + mass
			$cells = $cells.append("{\"outcome\":${outcome},\"mass\":\"${mass.to_str()}\"}")
		}
		{ units, open: units - $complete, arcs: $arcs, rows: $g.rows.len(), peak: $peak, capped: $capped, cells: Str.join_with($cells, ",") }
	}
	run = |a, b, h, cap, prefix| {
		if h > 20 or cap == 0 {
			return Err("Require positive cap, maximum horizon 20")
		}
		state = DuelStudy.grid(a, b)?
		at = DuelStudy.posterior(state, prefix)?
		r = solve(at.state, h, cap)
		status = if r.open == 0 {
			"exact-conditional"
		} else {
			"bounded-conditional"
		}
		Ok("{\"scope\":\"solvent-two-runner-joint-track\",\"status\":${Json.to_str(status)},\"order\":${Json.to_str([a, b])},\"prefix\":${Json.to_str(prefix)},\"multiplicity\":${at.multiplicity.to_str()},\"units\":\"${r.units.to_str()}\",\"unresolved\":\"${r.open.to_str()}\",\"arcs\":${r.arcs.to_str()},\"mechanical_rows\":${r.rows.to_str()},\"peak\":${r.peak.to_str()},\"capped\":${Json.to_str(r.capped)},\"joint\":[${r.cells}]}")
	}
}
