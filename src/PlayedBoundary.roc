import engine.Board
import engine.Chance
import engine.FinancialRaceEnd
import engine.FinancialReplay
import engine.Game
import engine.TournamentSettlement
import engine.GameInput
import engine.HorseData
import engine.Matchups
import engine.Market
import PlayedBoundaryKey
import engine.Programme
import engine.Race
import engine.RaceFinance
import engine.Scoring
import TwoRaceStudy

PlayedBoundary := {}.{
	# 6 race-nine prefix permutations; fixed point lower mass per final
	# world. Every division rounds down, with any lost mass left unresolved.
	units : I128
	units = 1000000000000000000000000000000
	Vec : { p0 : I128, p1 : I128, p2 : I128 }
	zero : Vec
	zero = { p0: 0, p1: 0, p2: 0 }
	add : Vec, Vec -> Vec
	add = |a, b| { p0: a.p0 + b.p0, p1: a.p1 + b.p1, p2: a.p2 + b.p2 }
	multiply : Vec, I128 -> Vec
	multiply = |a, n| { p0: a.p0 * n, p1: a.p1 * n, p2: a.p2 * n }

	fixture : I64 -> Try(TwoRaceStudy.Example, Str)
	fixture = |pot| {
		e = TwoRaceStudy.fixture(pot)?
		w = Market.opening({ horses: [2, 3, 0], first: 1 }, pot) ?? return Err("opening")
		old = HorseData.find("Aldebaran") ?? return Err("catalog")
		id = HorseData.all.find_first_index(|h| h.name == old.name) ?? return Err("prior winner")
		mark = HorseData.value(old, 1) ?? return Err("prior price")
		horses = w.context.horses.map(
			|h| if h.id.to_u64() == id {
				{ ..h, owner: Player(2), value: mark.to_i64_wrap(), buy_price: mark.to_i64_wrap() }
			} else {
				h
			},
		)
		players = w.context.players.map_with_index(
			|p, i| {
				..p,
				cash: 10000,
				shares: if i == 1 {
					0
				} else {
					1
				},
			},
		)
		records = w.wins.map(
			|h| if h.id.to_u64() == id {
				{ ..h, wins: 1 }
			} else {
				h
			},
		)
		c = { ..w.context, race: 9, horses, players }
		world = Market.from_context(c, records, [Bank, Bank], [Bank, Bank, Bank, Bank, Bank]) ?? return Err("market")
		yellow = HorseData.find("Rigoletto") ?? return Err("catalog")
		rs = e.state.race.runners.map_with_index(
			|r, i| if i == 1 {
				{ ..r, horse: yellow }
			} else {
				r
			},
		)
		race = { ..e.state.race, runners: rs }
		state = RaceFinance.start(race, world, Chance.fresh_deck({}), [], Game.race_rules) ?? return Err("race nine")
		bets = [{ seat: 2, color: White, amount: 500 }, { seat: 1, color: Yellow, amount: 100 }]
		Ok({ state, terms: { bets, toto_colors: [Black, White, Yellow, Red] } })
	}

	start_final : Market.World -> Try(RaceFinance.State, Str)
	start_final = |w| {
		cfg = GameInput.parse("game 0 0 strict\npolicies cash cash cash")?
		f : Game.Frame
		f = { world: w, deck: Chance.fresh_deck({}), held: [], seed: 0, deal: { horses: [2, 3, 0], first: 1 }, next_seat: 1, log: [], frontier: "", record: False, used: [] }
		order = [1.U8, 2, 0]
		var $f = f
		for p in order {
			$f = Game.managed($f, cfg, p, Cash)?
		}
		spec = Programme.race_spec(10) ?? return Err("missing programme")
		var $entries = []
		for p in order {
			chosen = Game.choose_entries($f, cfg, p, spec)?
			$f = chosen.f
			$entries = $entries.append(chosen.ids)
		}
		if $entries.join_map(|ids| ids).len() != 2 {
			return Err("expected two actual entries")
		}
		started = Game.active_start($f, cfg, order, $entries, spec)?
		if !started.bets.is_empty() or started.state.race.runners.any(|r| r.pos != 0) {
			return Err("unexpected setup")
		}
		Ok(started.state)
	}

	settled_score : RaceFinance.State -> Try(Scoring.Score, Str)
	settled_score = |s| {
		# All eligible colors are white or yellow. No personal bets
		# or tips were purchased; outside printed bands are immaterial.
		if !s.held.all(
			|h| match h {
				Illness(_, _) => True
				_ => False
			},
		) {
			return Err("terminal rule frontier")
		}
		quote = TournamentSettlement.quote(s.race, Strict) ?? return Err("terminal rule frontier")
		t : FinancialRaceEnd.Terms
		t = { bets: [], tips: [], toto_colors: [Blue, Black, White, Yellow, Red], odds: quote.odds, jockey_rule: ServiceDeductedFromPrize, abandoned: InterestAndCoupons }
		pending = FinancialRaceEnd.prepare(s.world, s.race, t) ?? return Err("terminal rule frontier")
		var $end = FinancialRaceEnd.resume(pending) ?? return Err("terminal rule frontier")
		for _ in (0.U64).until(45) {
			match $end {
				Complete(w) => return FinancialRaceEnd.score(w).map_err(|_| "unavailable final score")
				NeedSale(seat, _, bill) => {
					slots = Market.forced_sales(bill.world, seat) ?? return Err("terminal rule frontier")
					slot = slots.first() ?? return Err("terminal rule frontier")
					$end = FinancialRaceEnd.sell($end, slot) ?? return Err("terminal rule frontier")
				}
			}
		}
		Err("terminal rule frontier")
	}

	Point : [Draw(RaceFinance.State), Paid(Scoring.Seats), Unresolved]
	next : RaceFinance.State -> Point
	next = |source| {
		var $s = source
		for _ in (0.U64).until(200) {
			if $s.pending == Idle and $s.race.phase == Turn {
				$s = RaceFinance.step($s)
			}
			else if $s.pending == Idle and ($s.race.phase == Won or $s.race.phase == Abandoned) {
				return Paid((settled_score($s) ?? return Unresolved).utility_sixths)
			} else if $s.pending == Idle and ($s.race.phase == Red or $s.race.phase == Blue(Field) or $s.race.phase == Blue(Stretch)) {
				return Draw($s)
			}
			else {
				options = RaceFinance.choices($s) ?? return Unresolved
				who = RaceFinance.actor($s) ?? return Unresolved
				a = FinancialReplay.choose(PreserveCash, $s, who, options) ?? return Unresolved
				$s = RaceFinance.apply_choice($s, a) ?? return Unresolved
			}
		}
		Unresolved
	}

	Cell : { state : RaceFinance.State, mass : I128, serial : U64 }
	Table : Dict(List(U64), List(Cell))
	Insert : { table : Table, hit : Bool }
	insert : Table, Cell -> Insert
	insert = |table, cell| {
		k = PlayedBoundaryKey.index(cell.state)
		old = table.get(k).ok_or([])
		match old.find_first_index(|c| c.state == cell.state) {
			Ok(i) => {
				bucket = old.update(i, |c| { ..c, mass: c.mass + cell.mass }) ?? crash "bucket"
				{ table: table.insert(k, bucket), hit: True }
			}
			Err(_) => { table: table.insert(k, old.append(cell)), hit: False }
		}
	}

	Summary : { low : Vec, paid : I128, expanded : U64, arcs : U64, merges : U64, dropped : U64, peak : U64, red : U64, blue : U64, frontiers : U64, terminal : U64 }
	initial : Summary
	initial = { low: zero, paid: 0, expanded: 0, arcs: 0, merges: 0, dropped: 0, peak: 1, red: 0, blue: 0, frontiers: 0, terminal: 0 }
	award : Summary, Scoring.Seats, I128 -> Summary
	award = |r, u, m| { ..r, low: add(r.low, { p0: m * u.p0.to_i128(), p1: m * u.p1.to_i128(), p2: m * u.p2.to_i128() }), paid: r.paid + m, terminal: r.terminal + 1 }

	solve : RaceFinance.State, U64, U64, Bool -> Try(Summary, Str)
	solve = |root, horizon, width, pool| solve_profile(root, horizon, width, pool, HighestMass)
	Priority : [HighestMass, NearFinish]

	keep_cells : List(Cell), U64, Priority -> List(Cell)
	keep_cells = |cells, width, policy| {
		weighted = cells.map(
			|c| {
				factor = if policy == HighestMass {
					1.I128
				}
				else if c.state.race.phase == Blue(Stretch) {
					96
				}
				else {
					n = c.state.race.runners.fold(
						0.U64,
						|high, r| if r.status == Running {
							high.max(16 * r.pos // Board.goal(r.horse.lane))
						} else {
							high
						},
					)
					4 + (n * n // 8).to_i128()
				}
				{ cell: c, score: c.mass * factor }
			},
		)
		weighted.sort_with(
			|a, b| if a.score > b.score {
				Before
			} else if a.score < b.score {
				After
			} else {
				a.cell.serial.order_relative_to(b.cell.serial)
			},
		).take_first(width).map(|entry| entry.cell)
	}
	solve_profile : RaceFinance.State, U64, U64, Bool, Priority -> Try(Summary, Str)
	solve_profile = |root, horizon, width, pool, priority| {
		if horizon > 19 or width == 0 or width > 100000 {
			return Err("supported draw horizon 0..19 and positive width up to 100000")
		}
		if root.race.galop.unknown.len() != 20 or root.deck.unknown.len() != 30 {
			return Err("complete new decks required")
		}
		# Only bank-owned companies, PreserveCash and race ten justify the
		# red-card reduction. Explicitly guard these premises at the root.
		if root.world.context.race != 10 or !Chance.company_list(root.world.context.companies).all(|a| a == Bank) {
			return Err("wrong economic profile")
		}
		r = PlayedBoundaryKey.normalize(root, pool)
		first = next(r)
		s = match first {
			Draw(x) => x
			Paid(u) => return Ok(award(initial, u, units))
			Unresolved => return Ok({ ..initial, frontiers: 1 })
		}
		var $front = [{ state: s, mass: units, serial: 0.U64 }]
		var $stats = initial
		var $serial = 0.U64
		for _ in (0.U64).until(horizon) {
			var $table = Dict.empty()
			for cell in $front {
				$stats = { ..$stats, expanded: $stats.expanded + 1 }
				if cell.state.race.phase == Red {
					$stats = { ..$stats, red: $stats.red + 1 }
				} else {
					$stats = { ..$stats, blue: $stats.blue + 1 }
				}
				for c in RaceFinance.outcomes(cell.state) {
					$stats = { ..$stats, arcs: $stats.arcs + 1 }
					mass = cell.mass * c.weight.to_i128() // c.total.to_i128()
					if mass > 0 {
						match RaceFinance.apply_card(cell.state, c.card) {
							Err(_) => {
								$stats = { ..$stats, frontiers: $stats.frontiers + 1 }
							}
							Ok(child) => match next(child) {
								Paid(u) => {
									$stats = award($stats, u, mass)
								}
								Unresolved => {
									$stats = { ..$stats, frontiers: $stats.frontiers + 1 }
								}
								Draw(event) => {
									$serial = $serial + 1
									entry = { mass, state: PlayedBoundaryKey.normalize(event, pool), serial: $serial }
									out = insert($table, entry)
									$table = out.table
									if out.hit {
										$stats = { ..$stats, merges: $stats.merges + 1 }
									}
								}
							}
						}
					}
				}
			}
			cells = $table.values().join_map(|xs| xs)
			$front = keep_cells(cells, width, priority)
			$stats = { ..$stats, dropped: $stats.dropped + cells.len() - $front.len(), peak: $stats.peak.max(cells.len()) }
			if $front.is_empty() {
				break
			}
		}
		Ok($stats)
	}

	summary_json : Summary -> Str
	summary_json = |s| {
		unknown = units - s.paid
		hi = add(s.low, { p0: unknown * 6, p1: unknown * 6, p2: unknown * 6 })
		"{\"paid_mass\":${s.paid.to_str()},\"lower\":${vector(s.low)},\"upper\":${vector(hi)},\"red_states\":${s.red.to_str()},\"blue_states\":${s.blue.to_str()},\"expanded\":${s.expanded.to_str()},\"arcs\":${s.arcs.to_str()},\"merged\":${s.merges.to_str()},\"peak_layer\":${s.peak.to_str()},\"dropped_states\":${s.dropped.to_str()},\"terminals\":${s.terminal.to_str()},\"rule_or_step_frontiers\":${s.frontiers.to_str()}}"
	}
	vector = |v| "[${v.p0.to_str()},${v.p1.to_str()},${v.p2.to_str()}]"
	report : I64, U64, U64, Bool -> Try(Str, Str)
	report = |pot, depth, width, pool| report_profile(pot, depth, width, pool, HighestMass)

	report_profile : I64, U64, U64, Bool, Priority -> Try(Str, Str)
	report_profile = |pot, depth, width, pool, priority| {
		e = fixture(pot)?
		boundary = TwoRaceStudy.expand(e.state, e.terms, 6, TwoRaceStudy.empty, 8)?
		var $rows = []
		var $paid = 0.I128
		var $lower = zero
		for b in boundary.branches {
			root = start_final(b.world)?
			v = solve_profile(root, depth, width, pool, priority)?
			mass = b.mass.to_i128()
			$paid = $paid + mass * v.paid
			$lower = add($lower, multiply(v.low, mass))
			names = Str.join_with(root.race.runners.map(|r| Str.inspect(r.horse.name)), ",")
			$rows = $rows.append("{\"race_nine_mass_out_of_six\":${b.mass.to_str()},\"final_entries\":[${names}],\"starting_pot\":${root.world.context.pot.to_str()},\"final\":${summary_json(v)}}")
		}
		total = units * 6
		unknown = total - $paid
		hi = add($lower, { p0: unknown * 6, p1: unknown * 6, p2: unknown * 6 })
		Ok("{\"status\":\"certified_conditional_fixed_policies\",\"scope\":\"partial_race_nine_and_played_final\",\"mass_denominator_each_final\":${units.to_str()},\"utility_denominator_each_final\":${(units * 6).to_str()},\"joint_mass_denominator\":${total.to_str()},\"joint_utility_denominator\":${(total * 6).to_str()},\"joint_settled_mass\":${$paid.to_str()},\"win_lower_numerators\":${vector($lower)},\"win_upper_numerators\":${vector(hi)},\"boundaries\":[${Str.join_with($rows, ",")}]}")
	}
	# Independent replay kernel retains each physical card identity and both
	# returned queues. Sample the first race's two boundary masses exactly.
	sample : I64, U64, U64 -> Try(Str, Str)
	sample = |pot, seed, count| {
		if count == 0 or count > 1000000 {
			return Err("sample size 1..1000000")
		}
		e = fixture(pot)?
		b = TwoRaceStudy.expand(e.state, e.terms, 6, TwoRaceStudy.empty, 8)?
		if b.branches.map(|k| k.mass) != [4, 2] {
			return Err("unexpected race nine kernel")
		}
		first = start_final((b.branches.first() ?? return Err("first boundary")).world)?
		second = start_final((b.branches.get(1) ?? return Err("second boundary")).world)?
		var $tally = FinancialReplay.zero
		var $wealth = zero
		var $first_count = 0.U64
		for i in (0.U64).until(count) {
			(rng, cell) = Matchups.index(Matchups.mix(seed.plus_wrap(i)), 6)
			root = if cell < 4 {
				first
			} else {
				second
			}
			if cell < 4 {
				$first_count = $first_count + 1
			}
			final = FinancialReplay.run_unlogged(root, rng, 10000, [PreserveCash, PreserveCash, PreserveCash])?
			match final.status {
				RaceWon | AllOut => match settled_score(final.state) {
					Ok(score) => {
						$tally = FinancialReplay.observe($tally, Utility(score.utility_sixths))?
						v = score.wealth_sixths
						$wealth = add($wealth, { p0: v.p0.to_i128(), p1: v.p1.to_i128(), p2: v.p2.to_i128() })
					}
					Err(_) => {
						$tally = FinancialReplay.observe($tally, Unresolved)?
					}
				}
				_ => {
					$tally = FinancialReplay.observe($tally, Unresolved)?
				}
			}
		}
		bands = FinancialReplay.intervals95($tally)?
		intervals = Str.join_with(bands.map(|r| "[${r.lo.to_str()},${r.hi.to_str()}]"), ",")
		v = $tally.sums
		Ok("{\"status\":\"sampled_fixed_policy\",\"seed\":${seed.to_str()},\"samples\":${count.to_str()},\"first_boundary_samples\":${$first_count.to_str()},\"rule_or_step_frontiers\":${$tally.frontier.to_str()},\"utility_sixths_sum\":[${v.p0.to_str()},${v.p1.to_str()},${v.p2.to_str()}],\"wealth_sixths_sum_resolved\":${vector($wealth)},\"simultaneous_95pct_intervals\":[${intervals}]}")
	}

	# Tiny verification oracle: one branch per physical card, no grouping,
	# state merging, queue erasure or width limit. Fixed-point lower masses.
	physical_check : RaceFinance.State, U64, I128 -> Summary
	physical_check = |s, depth, mass| match next(s) {
		Paid(u) => award(initial, u, mass)
		Unresolved => { ..initial, frontiers: 1 }
		Draw(at) => {
			if depth == 0 {
				return initial
			}
			deck = if at.race.phase == Red {
				at.deck
			} else {
				at.race.galop
			}
			cards = if deck.unknown.is_empty() {
				deck.bottom.take_first(1)
			} else {
				deck.unknown
			}
			var $out = initial
			for card in cards {
				child = RaceFinance.apply_card(at, card) ?? crash "physical draw unavailable"
				v = physical_check(child, depth - 1, mass // cards.len().to_i128())
				$out = { ..$out, low: add($out.low, v.low), paid: $out.paid + v.paid, terminal: $out.terminal + v.terminal }
			}
			$out
		}
	}

}

check_roots = || {
	e = PlayedBoundary.fixture(10000) ?? return False
	b = TwoRaceStudy.expand(e.state, e.terms, 6, TwoRaceStudy.empty, 8) ?? return False
	physical = TwoRaceStudy.permutations(e) ?? return False
	if b.branches != physical.branches or b.branches.map(|q| q.mass) != [4, 2] or b.branches.map(|q| q.world.context.pot) != [210000, 110000] {
		return False
	}
	var $names = []
	for v in b.branches {
		root = PlayedBoundary.start_final(v.world) ?? return False
		if !root.world.context.players.all(|p| p.debt == 0) or root.race.runners.len() != 2 or root.deck.unknown.len() != 30 or root.race.galop.unknown.len() != 20 {
			return False
		}
		$names = $names.append(root.race.runners.map(|r| r.horse.name))
	}
	$names == [["Aldebaran", "Figaro"], ["Rigoletto", "Aldebaran"]]
}
expect check_roots()

check_neutral = || {
	e = PlayedBoundary.fixture(10000) ?? return False
	b = TwoRaceStudy.expand(e.state, e.terms, 6, TwoRaceStudy.empty, 8) ?? return False
	w = (b.branches.first() ?? return False).world
	r = PlayedBoundary.start_final(w) ?? return False
	red = { ..r, race: { ..r.race, phase: Red } }
	target = RaceFinance.apply_card(red, 4) ?? return False
	expected = match PlayedBoundary.next(target) {
		Draw(x) => PlayedBoundaryKey.normalize(x, True)
		_ => return False
	}
	for n in Chance.cards {
		if PlayedBoundaryKey.red(n) == 4 {
			state = RaceFinance.apply_card(red, n) ?? return False
			got = match PlayedBoundary.next(state) {
				Draw(x) => PlayedBoundaryKey.normalize(x, True)
				_ => return False
			}
			if got != expected {
				return False
			}
		}
	}
	True
}
expect check_neutral()

check_tiny = || {
	e = PlayedBoundary.fixture(10000) ?? return False
	b = TwoRaceStudy.expand(e.state, e.terms, 6, TwoRaceStudy.empty, 8) ?? return False
	w = (b.branches.first() ?? return False).world
	root = PlayedBoundary.start_final(w) ?? return False
	rs = root.race.runners.map_with_index(
		|r, i| {
			..r,
			pos: Board.goal(r.horse.lane) - (
				if i == 0 {
					1
				} else {
					2
				}
			),
		},
	)
	s = { ..root, race: { ..root.race, runners: rs } }
	# On this full-physical-deck reduced suffix, both modes enumerate every
	# state at depth two. Their utility bounds may differ by the number of
	# integer mass-grid floors, at most 30*30*6 units per seat.
	a = PlayedBoundary.solve(s, 2, 4096, False) ?? return False
	c = PlayedBoundary.solve(s, 2, 4096, True) ?? return False
	oracle = PlayedBoundary.physical_check(s, 2, PlayedBoundary.units)
	if a.paid <= 0 or a.dropped != 0 or c.dropped != 0 {
		return False
	}
	diff = |x, y| x >= y - 5400 and x <= y + 5400
	diff(a.low.p0, oracle.low.p0) and diff(a.low.p1, oracle.low.p1) and diff(a.low.p2, oracle.low.p2) and
		diff(a.low.p0, c.low.p0) and diff(a.low.p1, c.low.p1) and diff(a.low.p2, c.low.p2)
}
expect check_tiny()
