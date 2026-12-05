import Board
import Chance
import FinalSearch
import Race
import RaceFinance
import Scoring

FinanceSearch := {}.{
	# Six times lcm(1,...,30) permits exact terminal ties and many short subtrees.
	grid : I128
	grid = 13_974_537_376_800
	Vec : FinalSearch.Vec
	Bounds : { lo : Vec, hi : Vec, wlo : Vec, whi : Vec, known : Bool }
	Payoff : RaceFinance.State -> Try(Scoring.Score, Str)
	eligible : RaceFinance.State -> U8
	eligible = |s| Scoring.mask(s.world.context.players.map(|p| !p.eliminated))
	checked_score : Payoff, RaceFinance.State -> Try(Scoring.Score, Str)
	checked_score = |payoff, s| {
		score = payoff(s)?
		if score.eligible_mask.bitwise_and(eligible(s)) == score.eligible_mask and Scoring.utility_for(score.wealth_sixths, score.eligible_mask) == Ok(score.utility_sixths) {
			Ok(score)
		} else {
			Err("terminal utility disagrees with final wealth")
		}
	}
	Entry : { state : RaceFinance.State, v : Bounds, action : Str }
	Order : [DepthFirst, SplitDecisions, FinishFirst, MemoFinancial, MemoFull]
	Stats : { order : Order, raw_finish : Bool, cache : Dict(U64, Entry), hits : U64, projected : U64, remaining : U64, visited : U64, blue : U64, red : U64, choices : U64, excluded : U64, depth_cuts : U64, budget_cuts : U64, rule_cuts : U64, forced_cycles : U64, settled : U64 }
	Answer : { v : Bounds, stats : Stats, action : Str }
	zeros : Vec
	zeros = FinalSearch.same(0)
	vacuous : Bounds
	vacuous = { lo: zeros, hi: FinalSearch.same(grid), wlo: zeros, whi: zeros, known: False }
	blank : Bounds
	blank = { lo: zeros, hi: zeros, wlo: zeros, whi: zeros, known: True }
	result = |v, s| { v, stats: s, action: "none" }
	blocked = |s| result(vacuous, { ..s, rule_cuts: s.rule_cuts + 1 })
	mult : Vec, I128 -> Vec
	mult = |v, n| { p0: v.p0 * n, p1: v.p1 * n, p2: v.p2 * n }
	floor_div : I128, I128 -> I128
	floor_div = |n, d| if n < 0 {
		-((0 - n + d - 1) // d)
	} else {
		n // d
	}
	outward : Vec, I128, Bool -> Vec
	outward = |v, d, up| {
		f = |x| if up {
			-floor_div(-x, d)
		} else {
			floor_div(x, d)
		}
		{ p0: f(v.p0), p1: f(v.p1), p2: f(v.p2) }
	}
	weighted_add : Bounds, Bounds, I128 -> Bounds
	weighted_add = |acc, b, w| {
		a = |x, y| FinalSearch.add(x, mult(y, w))
		{ lo: a(acc.lo, b.lo), hi: a(acc.hi, b.hi), wlo: a(acc.wlo, b.wlo), whi: a(acc.whi, b.whi), known: acc.known and b.known }
	}
	average : Bounds, I128 -> Bounds
	average = |acc, d| { lo: outward(acc.lo, d, False), hi: outward(acc.hi, d, True), wlo: outward(acc.wlo, d, False), whi: outward(acc.whi, d, True), known: acc.known }

	# Eliminate y only if x precedes it under the acting seat's explicit
	# lexicographic preference for all values inside both enclosures.
	defeats : Bounds, Bounds, U64, Bool -> Bool
	defeats = |x, y, i, earlier| {
		lower = FinalSearch.component(x.lo, i)
		upper = FinalSearch.component(y.hi, i)
		if lower > upper {
			return True
		}
		if lower < upper or !x.known or !y.known {
			return False
		}
		wealth = FinalSearch.component(x.wlo, i)
		rival = FinalSearch.component(y.whi, i)
		wealth > rival or (earlier and wealth == rival)
	}
	Candidate : { v : Bounds, label : Str }
	select : List(Candidate), U64, Stats -> Answer
	select = |xs, i, s| {
		indexed = xs.map_with_index(|x, j| { x, j })
		live = indexed.keep_if(|a| !indexed.any(|b| b.j != a.j and defeats(b.x.v, a.x.v, i, b.j < a.j))).map(|a| a.x)
		stats = { ..s, excluded: s.excluded + xs.len() - live.len() }
		first = live.first() ?? return blocked(stats)
		if live.len() == 1 {
			return { v: first.v, stats, action: first.label }
		}
		union = live.drop_first(1).fold(
			first.v,
			|u, alt| {
				x = alt.v
				{ lo: FinalSearch.low(u.lo, x.lo), hi: FinalSearch.high(u.hi, x.hi), wlo: FinalSearch.low(u.wlo, x.wlo), whi: FinalSearch.high(u.whi, x.whi), known: u.known and x.known }
			},
		)
		best_lo = xs.fold(0.I128, |l, x| l.max(FinalSearch.component(x.v.lo, i)))
		lo = match i {
			0 => { ..union.lo, p0: best_lo }
			1 => { ..union.lo, p1: best_lo }
			_ => { ..union.lo, p2: best_lo }
		}
		{ v: { ..union, lo }, stats, action: "unresolved" }
	}

	# Only winning outstanding tips depend on board odds. A losing tip already
	# paid its stake when it was placed.
	close_tips : RaceFinance.State -> Try(RaceFinance.State, Str)
	close_tips = |s| {
		if s.race.phase == Abandoned {
			return RaceFinance.finish_tips(s, Cancelled).map_err(|_| "tip settlement")
		}
		winner = Race.current(s.race).horse.color
		required = s.held.any(
			|c| match c {
				Tip(_, seat, color) => color == winner and Chance.active(s.world.context, seat)
				_ => False
			},
		)
		odds = if required {
			Race.finish_odds(Race.placing(s.race)).map_ok(U64.to_i64_wrap) ?? return Err("unmarked odds")
		} else {
			1.I64
		}
		RaceFinance.finish_tips(s, Winner(winner, odds)).map_err(|_| "tip settlement")
	}

	# Callback contract for MemoFinancial: the post-tip payoff is financial
	# settlement, invariant to remaining decks and expired movement effects.
	# No other order makes this terminal payoff assumption.
	memo_key : RaceFinance.State, Bool -> RaceFinance.State
	memo_key = |s, project| {
		if !project {
			return s
		}
		if s.pending == SettledTips {
			empty = { unknown: [], bottom: [], held: [] }
			runners = s.race.runners.map(
				|r| {
					..r,
					last_move: 0,
					steady: False,
					skip: False,
					skip_card: 0,
					waiting: if r.waiting == Fallen {
						Fallen
					} else {
						Free
					},
				},
			)
			return { ..s, deck: empty, race: { ..s.race, runners, galop: empty, round: 0, pending_move: 0 } }
		}
		future = Race.active(s.race).fold(0.U64, |n, r| n + Board.chances(r.horse.lane).count_if(|field| field > r.pos))
		pending_red = if s.race.phase == Red and s.pending == Idle {
			1.U64
		} else {
			0
		}
		# Each red field can trigger only on a first arrival at that coordinate.
		# Every card/handoff advances or preserves position; red ends the turn.
		if future + pending_red <= s.deck.unknown.len() {
			{ ..s, deck: { ..s.deck, bottom: [] } }
		} else {
			s
		}
	}
	memo_slot : RaceFinance.State -> U64
	memo_slot = |s| {
		mix = |a, b| a.times_wrap(1_099_511_628_211).bitwise_xor(b)
		base = mix(mix(s.race.round, s.race.cursor), s.world.context.pot.to_u64_wrap())
		people = s.world.context.players.fold(base, |a, p| mix(mix(a, p.cash.to_u64_wrap()), p.debt.to_u64_wrap()))
		horses = s.race.runners.fold(
			people,
			|a, r| mix(
				mix(a, r.pos),
				match r.status {
					Running => 0
					Lame => 1
					Disqualified => 2
					Withdrawn => 3
				},
			),
		)
		# This hash selects only a slot. Equality against the stored full key is
		# mandatory on every hit. Collision eviction cannot change a bound.
		red = s.deck.unknown.fold(horses, |a, c| mix(a, c.to_u64()))
		blue = s.race.galop.unknown.fold(red, |a, c| mix(a, c.to_u64()))
		prefix = s.race.galop.bottom.take_first(4).fold(blue, |a, c| mix(a, c.to_u64()))
		mixed = mix(
			prefix,
			if s.pending == SettledTips {
				1
			} else {
				0
			},
		)
		mixed.bitwise_xor(mixed.shr_zf_wrap(32)) % 8192
	}
	visit : RaceFinance.State, U64, Stats, Payoff -> Answer
	visit = |source, depth, old, payoff| {
		alive = eligible(source)
		if alive == 0 {
			return blocked(old)
		}
		answer = memo_visit(source, depth, old, payoff)
		if alive == 7 {
			return answer
		}
		# On any defined continuation an already departed stable cannot win.
		# Never credit a lone survivor with decided wealth or an early win.
		h = answer.v.hi
		hi = {
			p0: if alive.bitwise_and(1) != 0 {
				h.p0
			} else {
				0
			},
			p1: if alive.bitwise_and(2) != 0 {
				h.p1
			} else {
				0
			},
			p2: if alive.bitwise_and(4) != 0 {
				h.p2
			} else {
				0
			},
		}
		{ ..answer, v: { ..answer.v, hi } }
	}
	memo_visit : RaceFinance.State, U64, Stats, Payoff -> Answer
	memo_visit = |source, depth, old, payoff| {
		if old.remaining == 0 or !(old.order == MemoFinancial or old.order == MemoFull) {
			return expand(source, depth, old, payoff)
		}
		key = memo_key(source, old.order == MemoFinancial)
		slot = memo_slot(key)
		stats = {
			..old,
			projected: old.projected + (
				if source.deck.bottom.len() != key.deck.bottom.len() {
					1
				} else {
					0
				}
			),
		}
		match stats.cache.get(slot) {
			Ok(entry) if entry.state == key => return { v: entry.v, stats: { ..stats, remaining: stats.remaining - 1, visited: stats.visited + 1, hits: stats.hits + 1 }, action: entry.action }
			_ => {}
		}
		child = expand(source, depth, stats, payoff)
		v = child.v
		if v.known and v.lo == v.hi and v.wlo == v.whi {
			table = child.stats.cache.insert(slot, { state: key, v, action: child.action })
			{ ..child, stats: { ..child.stats, cache: table } }
		} else {
			child
		}
	}
	expand : RaceFinance.State, U64, Stats, Payoff -> Answer
	expand = |source, depth, old, payoff| {
		if old.remaining == 0 {
			return result(vacuous, { ..old, budget_cuts: old.budget_cuts + 1 })
		}
		stats = { ..old, remaining: old.remaining - 1, visited: old.visited + 1 }
		# Waiting releases only on a landing or elimination. With every active
		# runner waiting, the shared movement cursor cycles indefinitely.
		if source.pending == Idle and source.race.phase == Turn {
			active = Race.active(source.race)
			if !active.is_empty() and active.all(|r| r.waiting != Free) {
				return result(vacuous, { ..stats, forced_cycles: stats.forced_cycles + 1 })
			}
		}
		s = RaceFinance.advance(source)
		raw_terminal = s.pending == Idle and (s.race.phase == Won or s.race.phase == Abandoned)
		if (stats.raw_finish and raw_terminal) or (!stats.raw_finish and s.pending == SettledTips) {
			v = checked_score(payoff, s) ?? return blocked(stats)
			u = FinalSearch.times(v.utility_sixths, grid // 6)
			w = FinalSearch.times(v.wealth_sixths, grid // 6)
			return result({ lo: u, hi: u, wlo: w, whi: w, known: True }, { ..stats, settled: stats.settled + 1 })
		}
		if stats.raw_finish and s.pending == SettledTips {
			return blocked(stats)
		}
		if raw_terminal {
			done = close_tips(s) ?? return blocked(stats)
			return visit(done, depth, stats, payoff)
		}
		if depth == 0 {
			return result(vacuous, { ..stats, depth_cuts: stats.depth_cuts + 1 })
		}
		branches = RaceFinance.outcomes(s)
		if !branches.is_empty() {
			first = branches.first() ?? return blocked(stats)
			d = first.total
			if d == 0 or d > 30 or branches.any(|b| b.total != d) or branches.map(|b| b.weight).sum() != d {
				return blocked(stats)
			}
			var $stats = if s.race.phase == Red {
				{ ..stats, red: stats.red + 1 }
			} else {
				{ ..stats, blue: stats.blue + 1 }
			}
			var $total = blank
			ordered = if [FinishFirst, MemoFinancial, MemoFull].contains(stats.order) {
				# Put likely quick, high-mass finishes and a simple red receipt
				# first. Every branch is still enclosed when the budget expires.
				rank = |card| if s.race.phase == Red {
					if card == 16 {
						0.U64
					} else if card == 3 {
						1
					} else {
						2 + card.to_u64()
					}
				} else {
					match card {
						1 => 0
						7 => 1
						6 => 2
						17 => 3
						_ => 4 + card.to_u64()
					}
				}
				branches.sort_with(
					|a, b| if rank(a.card) < rank(b.card) {
						Before
					} else if rank(a.card) > rank(b.card) {
						After
					} else {
						Same
					},
				)
			} else {
				branches
			}
			for b in ordered {
				child = match RaceFinance.apply_card(s, b.card) {
					Ok(next) => visit(next, depth - 1, $stats, payoff)
					Err(_) => blocked($stats)
				}
				$total = weighted_add($total, child.v, b.weight.to_i128())
				$stats = child.stats
			}
			return result(average($total, d.to_i128()), $stats)
		}
		actions = RaceFinance.choices(s) ?? return blocked(stats)
		if actions.is_empty() {
			return blocked(stats)
		}
		actor = RaceFinance.actor(s) ?? return blocked(stats)
		if !Chance.active(s.world.context, actor) {
			return blocked(stats)
		}
		var $stats = { ..stats, choices: stats.choices + 1 }
		var $xs = []
		var $unvisited = actions.len()
		for act in actions {
			# Keep budget for each remaining strategic alternative. Unused
			# allowance flows forward to later alternatives.
			allowance = if stats.order == DepthFirst {
				$stats.remaining
			} else {
				$stats.remaining // $unvisited
			}
			reserve = $stats.remaining - allowance
			limited = { ..$stats, remaining: allowance }
			child = match RaceFinance.apply_choice(s, act) {
				Ok(next) => visit(next, depth - 1, limited, payoff)
				Err(_) => blocked(limited)
			}
			$xs = $xs.append({ v: child.v, label: Str.inspect(act) })
			$stats = { ..child.stats, remaining: child.stats.remaining + reserve }
			$unvisited = $unvisited - 1
		}
		select($xs, actor.to_u64(), $stats)
	}
	search : RaceFinance.State, U64, U64, Payoff -> Answer
	search = |s, depth, budget, payoff| ordered_search(s, depth, budget, payoff, DepthFirst)
	ordered_search : RaceFinance.State, U64, U64, Payoff, Order -> Answer
	ordered_search = |s, depth, budget, payoff, order| start(s, depth, budget, payoff, order, False)
	# The caller settles all finish transfers together, including outstanding
	# tips. Closed-tip input has lost information required by this contract.
	finish_search : RaceFinance.State, U64, U64, Payoff -> Answer
	finish_search = |s, depth, budget, payoff| start(s, depth, budget, payoff, MemoFull, True)
	start : RaceFinance.State, U64, U64, Payoff, Order, Bool -> Answer
	start = |s, depth, budget, payoff, order, raw_finish| visit(s, depth, { order, raw_finish, cache: Dict.empty(), hits: 0, projected: 0, remaining: budget, visited: 0, blue: 0, red: 0, choices: 0, excluded: 0, depth_cuts: 0, budget_cuts: 0, rule_cuts: 0, forced_cycles: 0, settled: 0 }, payoff)
	report : RaceFinance.State, U64, U64, Payoff -> Str
	report = |s, depth, budget, payoff| {
		json(search(s, depth, budget, payoff))
	}
	json : Answer -> Str
	json = |answer| {
		b = answer.v
		t = answer.stats
		status = if b.lo == b.hi and b.known and b.wlo == b.whi {
			"exact-conditional"
		} else {
			"bounded-conditional"
		}
		wealth = |v| if b.known {
			FinalSearch.json_vec(v)
		} else {
			"null"
		}
		"{\"scope\":\"financial-race-continuation\",\"status\":\"${status}\",\"denominator\":\"${grid.to_str()}\",\"win_lower_numerators\":${FinalSearch.json_vec(b.lo)},\"win_upper_numerators\":${FinalSearch.json_vec(b.hi)},\"expected_wealth_lower_kr_numerators\":${wealth(b.wlo)},\"expected_wealth_upper_kr_numerators\":${wealth(b.whi)},\"root_action\":\"${answer.action}\",\"visited\":${t.visited.to_str()},\"memo_hits\":${t.hits.to_str()},\"memo_entries\":${t.cache.len().to_str()},\"projected_queue_keys\":${t.projected.to_str()},\"blue_draws\":${t.blue.to_str()},\"red_draws\":${t.red.to_str()},\"decisions\":${t.choices.to_str()},\"excluded_actions\":${t.excluded.to_str()},\"budget_frontiers\":${t.budget_cuts.to_str()},\"depth_frontiers\":${t.depth_cuts.to_str()},\"rule_frontiers\":${t.rule_cuts.to_str()},\"forced_cycle_frontiers\":${t.forced_cycles.to_str()},\"terminal_evaluations\":${t.settled.to_str()}}"
	}
}

# Arithmetic at negative endpoints and alpha cuts for three independent seats.
expect FinanceSearch.floor_div(-10, 3) == -4 and FinanceSearch.floor_div(10, 3) == 3
expect {
	a = { ..FinanceSearch.blank, lo: { p0: 7, p1: 0, p2: 0 }, hi: { p0: 7, p1: 9, p2: 9 } }
	b = { ..FinanceSearch.blank, lo: { p0: 6, p1: 0, p2: 0 }, hi: { p0: 6, p1: 20, p2: 20 } }
	FinanceSearch.defeats(a, b, 0, False) and !FinanceSearch.defeats(a, b, 1, True)
}

expect {
	s = RaceFinance.example({})
	# For this controlled payoff only cash counts; a winning tip returns 20x,
	# a losing one is avoided. FinancialRaceEnd supplies the CLI's full payoff.
	runners = s.race.runners.map_with_index(
		|r, i| {
			..r,
			pos: if i == 0 {
				28
			} else {
				31
			},
		},
	)
	blue = { ..s.race.galop, unknown: [], bottom: s.race.galop.unknown }
	reds : List(U8)
	reds = [16, 20, 21]
	queue = s.deck.unknown.keep_if(|x| !reds.contains(x))
	pos = { ..s, deck: { ..s.deck, unknown: reds, bottom: queue }, race: { ..s.race, runners, galop: blue } }
	payoff = |end| {
		ps = end.world.context.players
		x = ps.get(0) ?? return Err("bad fixture")
		y = ps.get(1) ?? return Err("bad fixture")
		z = ps.get(2) ?? return Err("bad fixture")
		Scoring.terminal({ p0: x.cash, p1: y.cash, p2: z.cash }, 0, { p0: 0, p1: 0, p2: 0 }).map_err(|_| "bad cash")
	}
	a = FinanceSearch.search(pos, 12, 1000, payoff)
	all_methods = [SplitDecisions, FinishFirst, MemoFull, MemoFinancial].all(|method| FinanceSearch.ordered_search(pos, 12, 1000, payoff, method).v == a.v)
	lower = FinanceSearch.search(pos, 12, 3, payoff)
	g = FinanceSearch.grid
	# grid is divisible by 9; no rounding error for this scenario.
	a.v.lo == { p0: g * 7 // 9, p1: g // 9, p2: g // 9 } and a.v.hi == a.v.lo and
		a.v.wlo == { p0: g * 10000, p1: g * 2000, p2: g * 2000 } and a.v.whi == a.v.wlo and
			a.stats.choices == 2 and a.stats.excluded == 2 and a.stats.rule_cuts == 0 and
				lower.v.lo.p0 <= a.v.lo.p0 and lower.v.hi.p0 >= a.v.hi.p0 and lower.stats.budget_cuts > 0 and all_methods
}

expect {
	s = RaceFinance.example({})
	known = { ..s.deck, unknown: [], bottom: s.deck.unknown }
	start = { ..s, deck: known }
	no_future = { ..start, race: { ..s.race, runners: s.race.runners.map(|r| { ..r, pos: 31 }) } }
	# The pending red card itself must be counted. Moving off the same field
	# afterwards leaves the bottom unreachable only when the pending draw clears.
	waiting_red = { ..no_future, race: { ..no_future.race, phase: Red } }
	FinanceSearch.memo_key(start, True).deck.bottom == known.bottom and
		FinanceSearch.memo_key(no_future, True).deck.bottom == [] and
			FinanceSearch.memo_key(waiting_red, True).deck.bottom == known.bottom
}

# The two payoff contracts disagree observably at a held winning tip; closure
# must happen exactly once at the boundary chosen by the caller.
expect {
	s = RaceFinance.example({})
	won = { ..s, race: { ..s.race, phase: Won, runners: s.race.runners.map(|r| { ..r, pos: 31 }) }, deck: { ..s.deck, held: [20] }, held: [Tip(20, 0, Race.current(s.race).horse.color)] }
	raw = |end| {
		if end.pending != Idle or end.held.len() != 1 {
			return Err("wrong raw boundary")
		}
		Scoring.terminal({ p0: 4, p1: 3, p2: 0 }, 0, { p0: 0, p1: 0, p2: 0 }).map_err(|_| "score")
	}
	closed = |end| {
		if end.pending != SettledTips or !end.held.is_empty() {
			return Err("wrong closed boundary")
		}
		Scoring.terminal({ p0: 3, p1: 4, p2: 0 }, 0, { p0: 0, p1: 0, p2: 0 }).map_err(|_| "score")
	}
	a = FinanceSearch.finish_search(won, 0, 1, raw)
	b = FinanceSearch.search(won, 0, 2, closed)
	done = { ..won, pending: SettledTips }
	already_closed = FinanceSearch.finish_search(done, 0, 1, closed)
	a.v.lo.p0 == FinanceSearch.grid and b.v.lo.p1 == FinanceSearch.grid and already_closed.stats.rule_cuts == 1 and !already_closed.v.known
}

expect {
	s = RaceFinance.example({})
	done = { ..s, pending: SettledTips }
	invalid = |_| Ok({ wealth_sixths: { p0: 3, p1: 2, p2: 1 }, utility_sixths: { p0: -1, p1: 7, p2: 0 }, eligible_mask: 7, unclaimed_sixths: 0 })
	answer = FinanceSearch.search(done, 0, 1, invalid)
	answer.v == FinanceSearch.vacuous and answer.stats.rule_cuts == 1
}

# A 29-way split followed by a second 29-way split needs rounding. Check
# exact rational inequalities by cross multiplication, with negative wealth.
expect {
	g = FinanceSearch.grid
	n = -9_223_372_036_854_775_808.I128 * (g // 6)
	v = { ..FinanceSearch.blank, lo: FinalSearch.same(g), hi: FinalSearch.same(g), wlo: FinalSearch.same(n), whi: FinalSearch.same(n) }
	first = FinanceSearch.average(FinanceSearch.weighted_add(FinanceSearch.blank, v, 1), 29)
	second = FinanceSearch.average(FinanceSearch.weighted_add(FinanceSearch.blank, first, 1), 29)
	wide = FinanceSearch.average(FinanceSearch.weighted_add(FinanceSearch.blank, v, 30), 30)
	wide == v and second.lo.p0 * 841 <= g and second.hi.p0 * 841 >= g and second.wlo.p0 * 841 <= n and second.whi.p0 * 841 >= n and second.hi.p0 - second.lo.p0 == 1
}

# Exhaust all eight realizations of three alternatives for each acting seat.
# Each vector conserves six win units. Identical actor probabilities hide
# radically different continuation payoffs for the other seats.
expect {
	audit = |_| {
		stats = FinanceSearch.search(RaceFinance.example({}), 0, 0, |_| Err("unused")).stats
		point = |p0, p1, p2, a, b, c| {
			u : FinanceSearch.Vec
			u = { p0, p1, p2 }
			w : FinanceSearch.Vec
			w = { p0: a, p1: b, p2: c }
			{ lo: u, hi: u, wlo: w, whi: w, known: True }
		}
		a = [point(3, 0, 3, 9, -40, 10), point(4, 2, 0, 15, -33, 20)]
		b = [point(2, 4, 0, -5, 30, 40), point(3, 3, 0, 9, 35, 90)]
		c = [point(2, 0, 4, 0, -2, 7), point(3, 0, 3, 10, -3, 9)]
		cases = [a, b, c]
		labels = ["a", "b", "c"]
		for known in [False, True] {
			candidates = cases.map_with_index(
				|pair, idx| {
					left = pair.first() ?? crash "left"
					right = pair.last() ?? crash "right"
					v = { lo: FinalSearch.low(left.lo, right.lo), hi: FinalSearch.high(left.hi, right.hi), wlo: FinalSearch.low(left.wlo, right.wlo), whi: FinalSearch.high(left.whi, right.whi), known: idx != 0 or known }
					{ v, label: labels.get(idx) ?? crash "label" }
				},
			)
			for actor in (0.U64).until(3) {
				result = FinanceSearch.select(candidates, actor, stats)
				for x in a {
					for y in b {
						for z in c {
							alts = [x, y, z]
							var $best = x
							var $id = "a"
							for (idx, v) in alts.iter().with_index() {
								score = FinalSearch.component(v.lo, actor)
								prev = FinalSearch.component($best.lo, actor)
								if score > prev or (score == prev and FinalSearch.component(v.wlo, actor) > FinalSearch.component($best.wlo, actor)) {
									$best = v
									$id = labels.get(idx) ?? crash "label"
								}
							}
							if result.action != "unresolved" and result.action != $id {
								return False
							}
							for i in (0.U64).until(3) {
								own = FinalSearch.component($best.lo, i)
								ev = FinalSearch.component($best.wlo, i)
								if own < FinalSearch.component(result.v.lo, i) or own > FinalSearch.component(result.v.hi, i) {
									return False
								}
								if result.v.known and (ev < FinalSearch.component(result.v.wlo, i) or ev > FinalSearch.component(result.v.whi, i)) {
									return False
								}
							}
						}
					}
				}
			}
		}
		True
	}
	audit({})
}

# Raw finish callbacks may have to drop further seats while paying bills.
# They cannot revive an owner who already left. Probability intervals at
# work cutoffs preserve that fact even when final wealth is undetermined.
expect {
	examine = |_| {
		initial = RaceFinance.example({})
		w = initial.world
		c = w.context
		p = c.players.get(0) ?? return False
		players = c.players.set(0, { ..p, eliminated: True }) ?? return False
		s = { ..initial, world: { ..w, context: { ..c, players } } }
		won = { ..s, race: { ..s.race, phase: Won } }
		big = { p0: 90000.I64, p1: -7, p2: -7 }
		base = Scoring.terminal(big, 0, { p0: 0, p1: 0, p2: 0 }) ?? return False
		exited = FinanceSearch.finish_search(won, 0, 1, |_| Scoring.survivors(base, 6).map_err(|_| "bad survivors"))
		forged = FinanceSearch.finish_search(won, 0, 1, |_| Ok(base))
		cut = FinanceSearch.finish_search(s, 0, 0, |_| Ok(base))
		partial = { ..s, world: { ..s.world, context: { ..s.world.context, players: players.map_with_index(|v, i| { ..v, eliminated: i != 1 }) } } }
		single = FinanceSearch.finish_search(partial, 0, 0, |_| Ok(base))
		none = { ..s, world: { ..s.world, context: { ..s.world.context, players: players.map(|v| { ..v, eliminated: True }) } } }
		end = FinanceSearch.finish_search(none, 0, 5, |_| Ok(base))
		g = FinanceSearch.grid
		exited.v.known and exited.v.lo == { p0: 0, p1: g // 2, p2: g // 2 } and forged.stats.rule_cuts == 1 and
			cut.v.hi == { p0: 0, p1: g, p2: g } and cut.v.lo == FinanceSearch.zeros and single.v.lo == FinanceSearch.zeros and
				single.v.hi == { p0: 0, p1: g, p2: 0 } and !single.v.known and end.v == FinanceSearch.vacuous and end.stats.rule_cuts == 1
	}
	examine({})
}
