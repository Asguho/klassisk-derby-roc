import engine.Race
import engine.Deck
import engine.Matchups

TrackDP := {}.{
	Mode : [PhysicalTree, GroupedTree, Queue, Prefix]
	Key : List(U64)
	Cell : { race : Race.State, mass : U64, serial : U64 }
	Counters : { expanded : U64, arcs : U64, merges : U64, dropped : U64, peak : U64 }
	Wins : { p0 : U64, p1 : U64, p2 : U64, abandoned : U64 }
	Answer : { wins : Wins, upper : Wins, unknown : U64, units : U64, counts : Counters, levels : U64, joint : Dict(Str, U64) }
	zero : Wins
	zero = { p0: 0, p1: 0, p2: 0, abandoned: 0 }

	factorial : U64 -> U64
	factorial = |n| {
		if n > 20 {
			crash "Physical Galop deck exceeds 20 cards"
		}
		var $f = 1.U64
		for x in (1.U64).until(n + 1) {
			$f = $f * x
		}
		$f
	}

	kind : U8 -> U8
	kind = |c| match c {
		2 | 3 | 4 | 5 => 1
		13 | 14 => 12
		_ => c
	}

	# Unseen counts in base 2 except the +2 (three bits) and skip (two bits).
	# Bits 0..2 are card 1; 3..4 card 12; singleton identities use bits 6..20.
	inventory_word : List(U8) -> U64
	inventory_word = |unseen| unseen.fold(
		0,
		|acc, c| {
			code = match c {
				1 => 1
				12 => 8
				_ => (1.U64).shl_wrap(c)
			}
			acc + code
		},
	)

	# Use a different radix for each bounded field. From a consistent race state,
	# stale last-move values on nonactors have no observer before the next landing.
	runner_word : Race.State, Race.Runner, U64 -> U64
	runner_word = |s, r, i| {
		if r.status != Running {
			return 0
		}
		previously = if s.phase == Blue(Field) and i == s.cursor {
			r.last_move
		} else {
			0
		}
		wait = match r.waiting {
			Free => 0
			Fallen => 1
			Following(n) => 2 + n
			Specific(name) => (
				if s.runners.len() <= 3 {
					5
				} else {
					8
				}
			) + (s.runners.find_first_index(|other| other.horse.name == name) ?? crash "Missing waiter")
		}
		skip = if r.skip {
			1 + r.skip_card.to_u64()
		} else {
			0
		}
		steady = if r.steady {
			1
		} else {
			0
		}
		wait_radix = if s.runners.len() <= 3 {
			9.U64
		} else {
			16
		}
		1 + ((((r.pos * 64 + previously) * wait_radix + wait) * 16 + skip) * 2 + steady)
	}

	mechanical_key : Race.State -> Key
	mechanical_key = |s| {
		words = s.runners.map_with_index(|r, i| runner_word(s, r, i))
		context = if s.phase == Blue(Stretch) {
			1
		} else {
			0
		}
		slot_radix = s.runners.len().max(3)
		phase_word = (((s.round % 12) * slot_radix + s.cursor) * 2 + context) * 64 + s.pending_move
		words.append(phase_word)
	}

	key : Race.State, Mode, U64 -> Key
	key = |s, mode, remaining| {
		base = mechanical_key(s).append(inventory_word(s.galop.unknown))
		if mode == Prefix and remaining <= s.galop.unknown.len() {
			return base
		}
		# Known queue order matters once the unknown prefix can be exhausted.
		base.concat(s.galop.bottom.map(U8.to_u64))
	}

	project : Race.State -> Race.State
	project = |initial| {
		var $s = initial
		while True {
			$s = Race.advance($s)
			match $s.phase {
				Red => {
					$s = Race.end_chance($s) ?? crash "Invalid projection"
				}
				DecideFall(_) => {
					$s = Race.decide_fall($s, True) ?? crash "Invalid jockey policy"
				}
				_ => return $s
			}
		}
	}

	award : Wins, Cell -> Wins
	award = |w, cell| {
		if cell.race.phase == Abandoned {
			return { ..w, abandoned: w.abandoned + cell.mass }
		}
		match cell.race.cursor {
			0 => { ..w, p0: w.p0 + cell.mass }
			1 => { ..w, p1: w.p1 + cell.mass }
			_ => { ..w, p2: w.p2 + cell.mass }
		}
	}

	possible : Wins, Cell -> Wins
	possible = |w, cell| {
		rs = cell.race.runners
		can_win = |i| match rs.get(i) {
			Ok(r) if r.status == Running => cell.mass
			_ => 0
		}
		{ p0: w.p0 + can_win(0), p1: w.p1 + can_win(1), p2: w.p2 + can_win(2), abandoned: w.abandoned + cell.mass }
	}

	canonical_deck : Deck -> Deck
	canonical_deck = |d| { unknown: d.unknown.map(kind).sort(), bottom: d.bottom.map(kind), held: d.held.map(kind).sort() }

	solve : Race.State, U64, U64, Mode -> Answer
	solve = |initial, depth, width, mode| solve_detail(initial, depth, width, mode, False)

	# Detailed kernels observe round and elimination cause at settlement.
	detail_key : Key, Race.State -> Key
	detail_key = |base, s| {
		causes = s.runners.fold(
			0.U64,
			|v, r| 4 * v + match r.status {
				Running => 0
				Lame => 1
				Disqualified => 2
				Withdrawn => 3
			},
		)
		base.append(s.round).append(causes)
	}

	record_joint : Dict(Str, U64), Cell -> Dict(Str, U64)
	record_joint = |table, cell| {
		k = Matchups.terminal(cell.race)
		table.insert(k, (table.get(k) ?? 0) + cell.mass)
	}

	solve_detail : Race.State, U64, U64, Mode, Bool -> Answer
	solve_detail = |initial, depth, width, mode, detailed| {
		if initial.runners.len() > 3 {
			crash "Projected winner vector supports two or three entrants"
		}
		d = initial.galop
		galop = if mode == PhysicalTree {
			d
		} else {
			canonical_deck(d)
		}
		units = factorial(d.unknown.len())
		root = project({ ..initial, galop })
		var $wins = zero
		var $joint = Dict.empty()
		var $unseen = zero
		var $front = [{ race: root, mass: units, serial: 0 }]
		var $stats = { expanded: 0, arcs: 0, merges: 0, dropped: 0, peak: 1 }
		var $h = 0.U64
		if root.phase == Won or root.phase == Abandoned {
			root_cell = { race: root, mass: units, serial: 0 }
			$wins = award($wins, root_cell)
			if detailed {
				$joint = record_joint($joint, root_cell)
			}
			$front = []
		}
		while $h < depth and !$front.is_empty() {
			# Every retained representative has the same future projected laws
			# through the remaining draw horizon under its exact key.
			var $layer = Dict.empty()
			var $arcs = 0.U64
			var $merged = 0.U64
			for cell in $front {
				for o in Deck.outcomes(cell.race.galop) {
					if cell.mass % o.total != 0 {
						crash "Deck permutation mass is indivisible"
					}
					mass = (cell.mass // o.total) * o.weight
					after = Race.apply_galop(cell.race, o.card) ?? crash "Invalid reachable draw"
					event = project(after)
					item = { race: event, mass, serial: $arcs }
					$arcs = $arcs + 1
					if event.phase == Won or event.phase == Abandoned {
						$wins = award($wins, item)
						if detailed {
							$joint = record_joint($joint, item)
						}
					} else {
						k = if mode == PhysicalTree or mode == GroupedTree {
							[item.serial]
						}
						else {
							base = key(event, mode, depth - $h - 1)
							if detailed {
								detail_key(base, event)
							} else {
								base
							}
						}
						match $layer.get(k) {
							Ok(prior) => {
								$layer = $layer.insert(k, { ..prior, mass: prior.mass + mass })
								$merged = $merged + 1
							}
							Err(_) => {
								$layer = $layer.insert(k, item)
							}
						}
					}
				}
			}
			cells = $layer.values()
			# An explicit width limit discards a known number of permutation units.
			# Rank first by mass, then by deterministic encounter index.
			next = if cells.len() > width {
				ranked = cells.sort_with(
					|a, b| {
						if a.mass > b.mass {
							Before
						} else if a.mass < b.mass {
							After
						}
						else if a.serial < b.serial {
							Before
						} else if a.serial > b.serial {
							After
						} else {
							Same
						}
					},
				)
				$unseen = ranked.drop_first(width).fold($unseen, possible)
				ranked.take_first(width)
			} else {
				cells
			}
			$stats = {
				expanded: $stats.expanded + $front.len(),
				arcs: $stats.arcs + $arcs,
				merges: $stats.merges + $merged,
				dropped: $stats.dropped + cells.len() - next.len(),
				peak: $stats.peak.max(cells.len()),
			}
			$front = next
			$h = $h + 1
		}
		known = $wins.p0 + $wins.p1 + $wins.p2 + $wins.abandoned
		unclosed = $front.fold($unseen, possible)
		upper = { p0: $wins.p0 + unclosed.p0, p1: $wins.p1 + unclosed.p1, p2: $wins.p2 + unclosed.p2, abandoned: $wins.abandoned + unclosed.abandoned }
		{ wins: $wins, upper, unknown: units - known, units, counts: $stats, levels: $h, joint: $joint }
	}

	run : Str -> Try(Str, Str)
	run = |input| match input.trim().split_on("\n") {
		[header, .. as rest] => {
			fields = Matchups.words(header)
			condition = match fields {
				[_, _, _, id] => U8.from_str(id) ?? return Err("Invalid physical first draw")
				[_, _, _] => 0
				_ => return Err("Expected HORIZON WIDTH METHOD [FIRST_GALOP]")
			}
			if fields.len() == 4 and (condition == 0 or condition > 20) {
				return Err("First Galop must be in 1..20")
			}
			(depth, width, mode) = match fields.take_first(3) {
				[d, w, m] => {
					n = U64.from_str(d) ?? return Err("Invalid draw horizon")
					b = U64.from_str(w) ?? return Err("Invalid retained width")
					if b == 0 or n > 1000 {
						return Err("Positive width and horizon at most 1000 required")
					}
					method = match m {
						"physical" => PhysicalTree
						"grouped" => GroupedTree
						"queue" => Queue
						"prefix" => Prefix
						_ => return Err("Expected physical, grouped, queue or prefix")
					}
					(n, b, method)
				}
				_ => return Err("Expected HORIZON WIDTH METHOD before a Matchups file")
			}
			cfg = Matchups.parse(Str.join_with(rest, "\n"))?
			(initial, branch_weight, branch_total) = if condition == 0 {
				(cfg.initial, 1, 1)
			} else {
				event = project(cfg.initial)
				galop = if mode == PhysicalTree {
					event.galop
				} else {
					canonical_deck(event.galop)
				}
				first = { ..event, galop }
				branch = Deck.outcomes(galop).find_first(|o| o.card == condition) ?? return Err("Unavailable first Galop or uncanonical copy")
				child = Race.apply_galop(first, condition) ?? return Err("No first Galop")
				(child, branch.weight, branch.total)
			}
			r = solve(initial, depth, width, mode)
			status = if r.unknown == 0 {
				"exact-conditional"
			} else {
				"bounded-conditional"
			}
			c = r.counts
			Ok("{\"status\":\"${status}\",\"scope\":\"solvent-three-runner-winner-only\",\"first_galop\":${condition.to_str()},\"branch_weight\":${branch_weight.to_str()},\"branch_total\":${branch_total.to_str()},\"units\":\"${r.units.to_str()}\",\"won\":[\"${r.wins.p0.to_str()}\",\"${r.wins.p1.to_str()}\",\"${r.wins.p2.to_str()}\"],\"winner_upper\":[\"${r.upper.p0.to_str()}\",\"${r.upper.p1.to_str()}\",\"${r.upper.p2.to_str()}\"],\"abandoned\":\"${r.wins.abandoned.to_str()}\",\"unresolved\":\"${r.unknown.to_str()}\",\"levels\":${r.levels.to_str()},\"expanded\":${c.expanded.to_str()},\"arcs\":${c.arcs.to_str()},\"merges\":${c.merges.to_str()},\"dropped_cells\":${c.dropped.to_str()},\"peak_layer\":${c.peak.to_str()}}")
		}
		_ => Err("Expected a track bounds file")
	}

	expect factorial(20) == 2432902008176640000
	expect inventory_word([1, 1, 1, 1, 1, 12, 12, 12]) == 29
	# Three-player stables may send two horses each. A six-runner mechanical
	# key must distinguish late cursors and named versus counted wait states.
	expect {
		cfg = Matchups.parse("0 1 base\nFigaro\nCaruso\nTristan") ?? crash "Fixture"
		rs = cfg.initial.runners.concat(cfg.initial.runners)
		s = { ..cfg.initial, runners: rs, phase: Blue(Stretch) }
		a = mechanical_key({ ..s, round: 0, cursor: 3 })
		b = mechanical_key({ ..s, round: 1, cursor: 0 })
		r = rs.first() ?? crash "Fixture"
		wait = runner_word(s, { ..r, waiting: Following(3) }, 0)
		specific = runner_word(s, { ..r, waiting: Specific("Figaro") }, 0)
		a != b and wait != specific
	}
	expect {
		cfg = Matchups.parse("0 1 base 10 1\nFigaro|31|2|0\nCaruso|31|1|0\nTristan|30|2|0\n2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19\n-") ?? crash "Invalid test"
		[PhysicalTree, GroupedTree, Queue, Prefix].all(
			|mode| {
				r = solve(cfg.initial, 3, 100, mode)
				r.units == 2 and r.unknown == 0 and r.wins == { p0: 1, p1: 1, p2: 0, abandoned: 0 }
			},
		)
	}
}
