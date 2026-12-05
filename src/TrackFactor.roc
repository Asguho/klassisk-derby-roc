import engine.Deck
import engine.Galop
import engine.HorseData
import engine.Matchups
import engine.Race
import TrackDP

TrackFactor := {}.{
	# Mechanical IDs 0,1,2 are winners, 3 is abandonment, 4 is an unavailable card.
	first_id : U64
	first_id = 5
	inventory_scale : U64
	inventory_scale = 2097152
	kinds : List(U8)
	kinds = [1, 6, 7, 8, 9, 10, 11, 12, 15, 16, 17, 18, 19, 20]
	Graph : { ids : Dict(List(U64), U64), states : List(Race.State), rows : Dict(U64, List(U64)) }
	empty : Graph
	empty = { ids: Dict.empty(), states: [], rows: Dict.empty() }

	intern : Graph, Race.State -> (Graph, U64)
	intern = |graph, s| {
		if s.phase == Won {
			return (graph, s.cursor)
		}
		if s.phase == Abandoned {
			return (graph, 3)
		}
		k = TrackDP.mechanical_key(s)
		match graph.ids.get(k) {
			Ok(id) => (graph, id)
			Err(_) => {
				id = graph.states.len() + first_id
				held_only : Deck
				held_only = { unknown: [], bottom: [], held: s.galop.held }
				compact = { ..s, round: s.round % 12, galop: held_only }
				({ ..graph, ids: graph.ids.insert(k, id), states: graph.states.append(compact) }, id)
			}
		}
	}

	# Expand each mechanical state with the real Race transitions. The synthetic
	# drawable multiset admits all card kinds that are not fully held. Reachable
	# posterior counts independently decide which of the resulting edges exist.
	get_row : Graph, U64 -> (Graph, List(U64))
	get_row = |graph, id| {
		match graph.rows.get(id) {
			Ok(row) => return (graph, row)
			Err(_) => {}
		}
		current = graph.states.get(id - first_id) ?? crash "Invalid mechanical ID"
		var $available = Galop.cards
		for h in current.galop.held {
			at = $available.find_first_index(|c| c == h) ?? crash "Invalid held inventory"
			$available = $available.drop_at(at)
		}
		d : Deck
		d = { unknown: $available, bottom: [], held: current.galop.held }
		full = { ..current, galop: d }
		var $graph = graph
		var $row = []
		for c in kinds {
			match Race.apply_galop(full, c) {
				Err(Unavailable) => {
					$row = $row.append(4)
				}
				Err(_) => crash "Invalid graph successor"
				Ok(next) => {
					(g, child) = intern($graph, TrackDP.project(next))
					$graph = g
					$row = $row.append(child)
				}
			}
		}
		updated = { ..$graph, rows: $graph.rows.insert(id, $row) }
		(updated, $row)
	}

	Option : { slot : U64, count : U64, after : U64 }
	options : U64 -> List(Option)
	options = |word| {
		var $choices = []
		for (i, c) in kinds.iter().with_index() {
			weight = if c == 1 {
				1.U64
			} else if c == 12 {
				8
			} else {
				(1.U64).shl_wrap(c)
			}
			count = if c == 1 {
				word % 8
			} else if c == 12 {
				(word // 8) % 4
			} else {
				(word // weight) % 2
			}
			if count > 0 {
				$choices = $choices.append({ slot: i, count, after: word - weight })
			}
		}
		$choices
	}

	Result : { won : List(U64), units : U64, open : U64, levels : List(U64), arcs : U64, rows : U64, mechanical : U64, budget : Bool }
	solve : Race.State, U64, U64 -> Result
	solve = |initial, depth, cap| {
		d = TrackDP.canonical_deck(initial.galop)
		s = TrackDP.project({ ..initial, galop: d })
		(g, root) = intern(empty, s)
		units = TrackDP.factorial(d.unknown.len())
		var $graph = g
		var $front = Dict.single(root * inventory_scale + TrackDP.inventory_word(d.unknown), units)
		var $won = [0.U64, 0, 0, 0]
		var $levels = []
		var $available = Dict.empty()
		var $remaining = d.unknown.len()
		var $h = 0.U64
		var $arcs = 0.U64
		var $budget = False
		if root < first_id {
			$won = $won.set(root, units) ?? crash "Invalid terminal"
			$front = Dict.empty()
		}
		while $h < depth and $remaining > 0 and !$front.is_empty() and !$budget {
			var $next = Dict.empty()
			for (packed, mass) in $front.to_list() {
				id = packed // inventory_scale
				word = packed % inventory_scale
				(updated, row) = get_row($graph, id)
				$graph = updated
				opts = match $available.get(word) {
					Ok(known) => known
					Err(_) => {
						fresh = options(word)
						$available = $available.insert(word, fresh)
						fresh
					}
				}
				if mass % $remaining != 0 {
					crash "Indivisible permutation mass"
				}
				unit = mass // $remaining
				for o in opts {
					child = row.get(o.slot) ?? crash "Invalid card slot"
					value = unit * o.count
					if child < 4 {
						$won = $won.set(child, ($won.get(child) ?? 0) + value) ?? crash "Invalid winner"
					} else if child == 4 {
						crash "Illegal mechanical edge"
					}
					else {
						k = child * inventory_scale + o.after
						$next = $next.insert(k, ($next.get(k) ?? 0) + value)
					}
				}
				$arcs = $arcs + opts.len()
				if $next.len() > cap {
					$budget = True
					break
				}
			}
			$levels = $levels.append($next.len())
			$front = $next
			$remaining = $remaining - 1
			$h = $h + 1
		}
		{ won: $won, units, open: units - $won.sum(), levels: $levels, arcs: $arcs, rows: $graph.rows.len(), mechanical: $graph.states.len(), budget: $budget }
	}

	# A field or a distinct adverse pre-finish card is necessary to survive a
	# draw in an age-two race. This is an upper bound on NONTERMINAL draws.
	can_reach_tail : Race.State, U64, U64 -> Bool
	can_reach_tail = |s, word, n| {
		var $ordinary = 0.U64
		for (i, r) in s.runners.iter().with_index() {
			if r.status == Running and !r.steady {
				var $first = 33.U64
				if i == s.cursor and s.phase == Blue(Field) {
					$first = r.pos
				} else if r.waiting != Free {
					$first = r.pos + 1
				} else {
					# Other runners' draws cannot change the next movement of an
					# unblocked horse. Find its first possible future blue square.
					var $index = s.round + (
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
					while $p < 32 {
						$p = $p + HorseData.movement(r.horse, $index)
						if [2.U64, 6, 12, 17, 22, 27].contains($p) {
							$first = $p
							break
						}
						$index = $index + 1
					}
				}
				$ordinary = $ordinary + [2.U64, 6, 12, 17, 22, 27].count_if(|p| p >= $first)
			}
		}
		# No other card can stop an otherwise finishing age-two movement.
		adverse = ((word // 8) % 4) + [8.U8, 11, 15, 18, 19, 20].count_if(|i| (word // (1.U64).shl_wrap(i)) % 2 == 1)
		$ordinary + adverse >= n
	}

	TailMemo : { graph : Graph, masks : Dict(U64, U64), tests : U64 }
	surviving : TailMemo, U64, U64, U64 -> (TailMemo, U64)
	surviving = |memo, id, word, remaining| {
		if id < first_id {
			return (memo, 0)
		}
		if remaining == 0 {
			return (memo, 1)
		}
		k = id * inventory_scale + word
		match memo.masks.get(k) {
			Ok(mask) => return (memo, mask)
			Err(_) => {}
		}
		s = memo.graph.states.get(id - first_id) ?? crash "Invalid state"
		var $memo = { ..memo, tests: memo.tests + 1 }
		var $mask = 0.U64
		if can_reach_tail(s, word, remaining) {
			(g, row) = get_row($memo.graph, id)
			$memo = { ..$memo, graph: g }
			for o in options(word) {
				child = row.get(o.slot) ?? crash "Missing edge"
				(after, viable) = surviving($memo, child, o.after, remaining - 1)
				$memo = after
				if viable > 0 {
					$mask = $mask + (1.U64).shl_wrap(o.slot.to_u8_wrap())
				}
			}
		}
		({ ..$memo, masks: $memo.masks.insert(k, $mask) }, $mask)
	}

	TailResult : { wins : List(U64), cycle : U64, nodes : U64, leaves : U64 }
	complete_queue : Race.State -> U64
	complete_queue = |initial| {
		var $s = initial
		var $seen = Set.empty()
		while True {
			if $s.phase == Won {
				return $s.cursor
			}
			if $s.phase == Abandoned {
				return 3
			}
			k = TrackDP.key($s, Queue, 1)
			if $seen.contains(k) {
				return 4
			}
			$seen = $seen.insert(k)
			card = $s.galop.bottom.first() ?? crash "All Galop cards held"
			$s = TrackDP.project(Race.apply_galop($s, card) ?? crash "Unavailable known card")
		}
	}

	queue_paths : TailMemo, Race.State, U64, U64, U64, TailResult -> TailResult
	queue_paths = |memo, s, id, word, weight, so_far| {
		var $result = { ..so_far, nodes: so_far.nodes + 1 }
		if word == 0 {
			outcome = complete_queue(s)
			$result = { ..$result, leaves: $result.leaves + 1 }
			if outcome == 4 {
				return { ..$result, cycle: $result.cycle + weight }
			}
			paid = $result.wins.set(outcome, ($result.wins.get(outcome) ?? 0) + weight) ?? crash "Invalid outcome"
			return { ..$result, wins: paid }
		}
		mask = memo.masks.get(id * inventory_scale + word) ?? 0
		if mask == 0 {
			return $result
		}
		row = memo.graph.rows.get(id) ?? crash "Missing row"
		for o in options(word) {
			if (mask // (1.U64).shl_wrap(o.slot.to_u8_wrap())) % 2 == 1 {
				card = kinds.get(o.slot) ?? crash "Missing kind"
				after = TrackDP.project(Race.apply_galop(s, card) ?? crash "Invalid tail edge")
				child = row.get(o.slot) ?? crash "Invalid state"
				$result = queue_paths(memo, after, child, o.after, weight * o.count, $result)
			}
		}
		$result
	}

	compute_tail : Race.State -> (TailResult, U64)
	compute_tail = |s| {
		(g, root) = intern(empty, s)
		word = TrackDP.inventory_word(s.galop.unknown)
		m : TailMemo
		m = { graph: g, masks: Dict.empty(), tests: 0 }
		(memo, _) = surviving(m, root, word, s.galop.unknown.len())
		start : TailResult
		start = { wins: [0, 0, 0, 0], cycle: 0, nodes: 0, leaves: 0 }
		(queue_paths(memo, s, root, word, 1, start), memo.tests)
	}

	tail : Race.State -> Str
	tail = |s| {
		(r, tests) = compute_tail(s)
		w = Str.join_with(r.wins.map(|p| "\"${p.to_str()}\""), ",")
		"{\"scope\":\"correction for races surviving the fresh Galop deck, solvent age-two track winners\",\"tail_wins_and_abandoned\":[${w}],\"cycle\":\"${r.cycle.to_str()}\",\"eligible_permutations\":\"${(r.wins.sum() + r.cycle).to_str()}\",\"viability_tests\":${tests.to_str()},\"prefix_nodes\":${r.nodes.to_str()},\"tails\":${r.leaves.to_str()}}"
	}

	# Three ordered names, an optional canonical prefix, and a hard memory guard.
	run : Str -> Try(Str, Str)
	run = |input| {
		lines = input.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		(header, names, prefix) = match lines {
			[h, a, b, c] => (h, [a, b, c], "")
			[h, a, b, c, p] => (h, [a, b, c], p)
			_ => return Err("Expected HORIZON MAX_LAYER, three names and an optional Galop prefix")
		}
		(depth, cap) = match Matchups.words(header) {
			["tail"] => (20.U64, 1.U64)
			["complete", w] => (20.U64, U64.from_str(w) ?? return Err("Invalid cap"))
			[h, w] => (U64.from_str(h) ?? return Err("Invalid horizon"), U64.from_str(w) ?? return Err("Invalid cap"))
			_ => return Err("Expected HORIZON MAX_LAYER")
		}
		if cap == 0 or depth > 20 {
			return Err("Cap must be positive, horizon at most 20")
		}
		var $rs = []
		for name in names {
			$rs = $rs.append(Race.runner(HorseData.find(name) ?? return Err("Unknown horse")))
		}
		var $s = TrackDP.project(Race.start($rs) ?? return Err("Invalid lineup"))
		if header == "tail" or header.starts_with("complete ") {
			if !prefix.is_empty() or !$rs.all(|r| r.horse.lane == Two) {
				return Err("Tail requires a fresh age-two triple")
			}
			if header == "tail" {
				return Ok(tail($s))
			}
		}
		var $mult = 1.U64
		for text in Matchups.words(prefix) {
			c = U8.from_str(text) ?? return Err("Invalid Galop ID")
			o = Deck.outcomes($s.galop).find_first(|e| e.card == c) ?? return Err("Unavailable Galop ID")
			$s = TrackDP.project(Race.apply_galop($s, c) ?? return Err("No draw at this point"))
			$mult = $mult * o.weight
		}
		prefix_result = solve($s, depth, cap)
		r = if header.starts_with("complete ") and !prefix_result.budget and prefix_result.open > 0 {
			(t, _) = compute_tail($s)
			if t.wins.sum() + t.cycle != prefix_result.open {
				crash "Independent tail mass disagrees with prefix"
			}
			paid = prefix_result.won.map_with_index(|v, i| v + (t.wins.get(i) ?? 0))
			{ ..prefix_result, won: paid, open: t.cycle }
		} else {
			prefix_result
		}
		vals = Str.join_with(r.won.map(|p| "\"${p.to_str()}\""), ",")
		limited = if r.budget {
			"true"
		} else {
			"false"
		}
		status = if r.open == 0 {
			"exact"
		} else {
			"bounded"
		}
		Ok("{\"status\":\"${status}\",\"scope\":\"solvent track winners, fixed three-runner order, no stars\",\"units\":\"${r.units.to_str()}\",\"won_and_abandoned\":[${vals}],\"open\":\"${r.open.to_str()}\",\"prefix_open\":\"${prefix_result.open.to_str()}\",\"multiplicity\":${$mult.to_str()},\"capped\":${limited},\"level_sizes\":${Str.inspect(r.levels)},\"arcs\":${r.arcs.to_str()},\"cached_rows\":${r.rows.to_str()},\"mechanical_states\":${r.mechanical.to_str()}}")
	}
	expect options(1 + 8 + 64) == [{ slot: 0, count: 1, after: 72 }, { slot: 1, count: 1, after: 9 }, { slot: 7, count: 1, after: 65 }]
	expect {
		cfg = Matchups.parse("0 1 base 10 1\nFigaro|31|2|0\nCaruso|31|1|0\nTristan|30|2|0\n2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19\n-") ?? crash "Fixture"
		r = solve(cfg.initial, 2, 100)
		r.won == [1, 1, 0, 0] and r.open == 0
	}
}
