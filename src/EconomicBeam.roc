import engine.Board
import engine.Deck
import EconomicBounds
import FinancialFile
import engine.Race
import TrackDP

EconomicBeam := {}.{
	Cell : { state : Race.State, red : U64, mass : U64, serial : U64 }
	step : Race.State, U64 -> Try({ s : Race.State, red : U64 }, [Stopped])
	step = |start, red| {
		var $s = start
		var $red = red
		while True {
			if $s.phase == Turn and Race.active($s).all(|r| r.waiting != Free) {
				return Err(Stopped)
			}
			$s = Race.advance($s)
			if $s.phase != Red {
				return Ok({ s: $s, red: $red })
			}
			$red = $red + 1
			$s = Race.end_chance($s) ?? return Err(Stopped)
		}
	}
	terminal : Race.State, FinancialFile.Position -> Try(List(U64), [Stopped])
	terminal = |s, p| {
		rs = Race.placing(s)
		match rs {
			[winner, second, _] => {
				if EconomicBounds.odds_needed(p, winner.horse.color) and Board.odds(second.horse.lane, second.pos).is_err() {
					return Err(Stopped)
				}
				order = rs.map(|r| s.runners.find_first_index(|other| other.horse.name == r.horse.name) ?? crash "runner")
				odds = Board.odds(second.horse.lane, second.pos).ok_or(0).to_u64()
				Ok(order.append(odds))
			}
			_ => Err(Stopped)
		}
	}
	solve : FinancialFile.Position, U64, U64, Bool, U64 -> Try(Str, Str)
	solve = |p, depth, width, merge, rows| {
		EconomicBounds.validate(p)?
		if depth > 20 or width == 0 {
			return Err("Expected draw depth at most 20 and positive beam width")
		}
		root = step(p.state.race, 0) ?? return Err("Initial cycle")
		if root.s.phase == Won {
			return Err("Already finished")
		}
		var $front = [{ state: root.s, red: root.red, mass: TrackDP.factorial(20), serial: 0.U64 }]
		var $groups = Dict.empty()
		var $expanded = 0.U64
		var $edges = 0.U64
		var $merged = 0.U64
		for level in (0.U64).until(depth) {
			var $layer = Dict.empty()
			for row in $front {
				$expanded = $expanded + 1
				for branch in Deck.outcomes(row.state.galop) {
					$edges = $edges + 1
					child = Race.apply_galop(row.state, branch.card) ?? return Err("Invalid blue branch")
					if Race.active(child).len() == 3 {
						if row.mass % branch.total != 0 {
							return Err("Nonintegral blue mass")
						}
						mass = (row.mass // branch.total) * branch.weight
						match step(child, row.red) {
							Err(_) => {}
							Ok(next) => {
								if next.s.phase == Won {
									match terminal(next.s, p) {
										Err(_) => {}
										Ok(order) => {
											k = (next.red, order)
											$groups = $groups.insert(k, $groups.get(k).ok_or(0) + mass)
										}
									}
								} else {
									key = if merge {
										TrackDP.key(next.s, Prefix, depth - level - 1).append(next.red)
									} else {
										[$edges]
									}
									item = match $layer.get(key) {
										Ok(prev) => {
											$merged = $merged + 1
											{ ..prev, mass: prev.mass + mass }
										}
										Err(_) => { state: next.s, red: next.red, mass, serial: $edges }
									}
									$layer = $layer.insert(key, item)
								}
							}
						}
					}
				}
			}
			cells = $layer.values()
			$front = if cells.len() > width {
				cells.sort_with(
					|a, b| if a.mass > b.mass {
						Before
					} else if a.mass < b.mass {
						After
					} else if a.serial < b.serial {
						Before
					} else if a.serial > b.serial {
						After
					} else {
						Same
					},
				).take_first(width)
			} else {
				cells
			}
			if $front.is_empty() {
				break
			}
		}
		detail = "\"width\":${width.to_str()},\"depth\":${depth.to_str()},\"arcs\":${$edges.to_str()},\"expanded\":${$expanded.to_str()},\"merged\":${$merged.to_str()}"
		EconomicBounds.evaluate_groups(p, $groups, detail, rows)
	}
}
