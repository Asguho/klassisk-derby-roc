import engine.Deck
import EconomicBeam
import EconomicBounds
import FinancialFile
import engine.Galop
import engine.Race
import TrackDP
import TrackFactor

EconomicJointFactor := {}.{
	# Even nonzero ID = live, odd = all-active terminal order and odds,
	# zero = excluded (elimination, cycle or undrawable card).
	Graph : { ids : Dict(List(U64), U64), states : List(Race.State), rows : Dict(U64, List(U64)), orders : List(List(U64)), finals : Dict(List(U64), U64) }
	empty : Graph
	empty = { ids: Dict.empty(), states: [], rows: Dict.empty(), orders: [], finals: Dict.empty() }
	intern = |g, p, s| {
		if s.phase == Won {
			order = EconomicBeam.terminal(s, p) ?? return (g, 0)
			match g.finals.get(order) {
				Ok(id) => return (g, id)
				Err(_) => {}
			}
			id = 2 * g.orders.len() + 1
			return ({ ..g, orders: g.orders.append(order), finals: g.finals.insert(order, id) }, id)
		}
		key = TrackDP.mechanical_key(s)
		match g.ids.get(key) {
			Ok(id) => (g, id)
			Err(_) => {
				id = 2 * (1 + g.states.len())
				lean = { ..s, round: s.round % 12, galop: { unknown: [], bottom: [], held: s.galop.held } }
				({ ..g, ids: g.ids.insert(key, id), states: g.states.append(lean) }, id)
			}
		}
	}
	row : Graph, FinancialFile.Position, U64 -> (Graph, List(U64))
	row = |g, p, id| {
		match g.rows.get(id) {
			Ok(edges) => return (g, edges)
			Err(_) => {}
		}
		s = g.states.get(id // 2 - 1) ?? crash "Missing live ID"
		var $available = Galop.cards
		for h in s.galop.held {
			k = $available.find_first_index(|c| c == h) ?? crash "Invalid held inventory"
			$available = $available.drop_at(k)
		}
		restored = { ..s, galop: { ..s.galop, unknown: $available } }
		var $g = g
		var $edges = []
		for c in TrackFactor.kinds {
			edge = match Race.apply_galop(restored, c) {
				Err(Unavailable) => 0
				Err(_) => crash "Illegal blue edge"
				Ok(child) if Race.active(child).len() == 3 => match EconomicBeam.step(child, 0) {
					Err(_) => 0
					Ok(next) => {
						(after, new_id) = intern($g, p, next.s)
						$g = after
						32 * new_id + next.red
					}
				}
				Ok(_) => 0
			}
			$edges = $edges.append(edge)
		}
		({ ..$g, rows: $g.rows.insert(id, $edges) }, $edges)
	}
	run = |p, depth, cap, prefix| {
		EconomicBounds.validate(p)?
		if depth > 20 or cap == 0 {
			return Err("Require depth 0..20 and positive cap")
		}
		start = EconomicBeam.step(p.state.race, 0) ?? return Err("Initial cycle")
		var $s = start.s
		var $red0 = start.red
		var $mult = 1.U64
		var $excluded = False
		for c in prefix {
			if $s.phase == Won or $excluded {
				return Err("Prefix continues after the event ended")
			}
			o = Deck.outcomes($s.galop).find_first(|e| e.card == c) ?? return Err("Invalid prefix card")
			child = Race.apply_galop($s, c) ?? return Err("Unavailable prefix")
			$mult = $mult * o.weight
			if Race.active(child).len() != 3 {
				$excluded = True
				$s = child
			} else {
				pr = EconomicBeam.step(child, $red0) ?? return Err("Cycle")
				$red0 = pr.red
				$s = pr.s
			}
		}
		scale = TrackFactor.inventory_scale
		d = $s.galop.unknown
		units = TrackDP.factorial(d.len())
		(g, root) = if $excluded {
			(empty, 0)
		} else {
			intern(empty, p, $s)
		}
		var $g = g
		var $front = Dict.empty()
		var $groups = Dict.empty()
		var $excluded_mass = 0.U64
		if root == 0 {
			$excluded_mass = units
		} else if root % 2 == 1 {
			$groups = Dict.single(($red0, g.orders.get(root // 2) ?? crash "Missing start finish"), units)
		} else {
			$front = Dict.single((19 * root + $red0) * scale + TrackDP.inventory_word(d), units)
		}
		var $remaining = d.len()
		var $level = 0.U64
		var $peak = 0.U64
		var $arcs = 0.U64
		var $options = Dict.empty()
		var $capped = False
		while $level < depth and $remaining > 0 and !$front.is_empty() and !$capped {
			var $next = Dict.empty()
			for (k, mass) in $front.to_list() {
				state = k // scale
				word = k % scale
				(gg, edges) = row($g, p, state // 19)
				$g = gg
				opts = match $options.get(word) {
					Ok(os) => os
					Err(_) => {
						os = TrackFactor.options(word)
						$options = $options.insert(word, os)
						os
					}
				}
				if mass % $remaining != 0 {
					crash "Indivisible posterior"
				}
				u = mass // $remaining
				for o in opts {
					raw = edges.get(o.slot) ?? crash "Invalid option"
					id = raw // 32
					m = u * o.count
					r = (state % 19) + (raw % 32)
					if r > 18 {
						crash "More than eighteen red fields"
					}
					if id == 0 {
						$excluded_mass = $excluded_mass + m
					}
					else if id % 2 == 1 {
						group = (r, $g.orders.get(id // 2) ?? crash "Missing placing")
						$groups = $groups.insert(group, ($groups.get(group) ?? 0) + m)
					} else {
						child = (19 * id + r) * scale + o.after
						$next = $next.insert(child, ($next.get(child) ?? 0) + m)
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
			$remaining = $remaining - 1
			$level = $level + 1
		}
		open = units - $excluded_mass - $groups.values().sum()
		entries = $groups.to_list().map(|(k, m)| "[${k.0.to_str()},${Json.to_str(k.1)},\"${m.to_str()}\"]")
		Ok("{\"groups\":[${Str.join_with(entries, ",")}],\"units\":\"${units.to_str()}\",\"excluded\":\"${$excluded_mass.to_str()}\",\"unresolved\":\"${open.to_str()}\",\"multiplicity\":${$mult.to_str()},\"peak\":${$peak.to_str()},\"arcs\":${$arcs.to_str()},\"cached_rows\":${$g.rows.len().to_str()},\"capped\":${Json.to_str($capped)}}")
	}
}
