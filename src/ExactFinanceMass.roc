import engine.FinanceSearch
import engine.Chance
import engine.Race
import engine.RaceFinance
import Weight

# Fully exhaustive check for a bounded-size financial race suffix. Each
# action at a decision has the same incoming permutation mass. Cash shifts
# so unsigned limb arithmetic can sum and compare arbitrary signed wealth.
ExactFinanceMass := {}.{
	bias : U64
	bias = 9_223_372_036_854_775_808
	Tally : { wins : Weight, shifted_wealth : Weight }
	Stats : { remaining : U64, visited : U64, blue : U64, red : U64, decisions : U64, terminals : U64 }
	Failure : { reason : Str, stats : Stats }
	Answer : { tally : List(Tally), stats : Stats, actor : I64, action : Str }
	Completed : { answer : Answer, permutations : Weight }
	zero : Tally
	zero = { wins: Weight.zero, shifted_wealth: Weight.zero }
	better : Tally, Tally -> Bool
	better = |a, b| match Weight.order(a.wins, b.wins) {
		Greater => True
		Less => False
		Equal => Weight.order(a.shifted_wealth, b.shifted_wealth) == Greater
	}

	visit : RaceFinance.State, U64, Stats, Weight, FinanceSearch.Payoff -> Try(Answer, Failure)
	visit = |source, depth, old, mass, payoff| {
		if old.remaining == 0 {
			return Err({ reason: "node budget", stats: old })
		}
		stats = { ..old, remaining: old.remaining - 1, visited: old.visited + 1 }
		fail = |reason| Err({ reason, stats })
		if source.pending == Idle and source.race.phase == Turn {
			active = Race.active(source.race)
			if !active.is_empty() and active.all(|r| r.waiting != Free) {
				return fail("all active runners waiting")
			}
		}
		if FinanceSearch.eligible(source) == 0 {
			return fail("no eligible player")
		}
		s = RaceFinance.advance(source)
		if s.pending == Idle and (s.race.phase == Won or s.race.phase == Abandoned) {
			v = FinanceSearch.checked_score(payoff, s).map_err(|why| { reason: why, stats })?
			u = v.utility_sixths
			w = v.wealth_sixths
			tally = [(u.p0, w.p0), (u.p1, w.p1), (u.p2, w.p2)].map(
				|(wins, wealth)| {
					{ wins: Weight.times(mass, wins.to_u32_wrap()), shifted_wealth: Weight.times64(mass, wealth.to_u64_wrap().bitwise_xor(bias)) }
				},
			)
			return Ok({ tally, actor: -1, action: "none", stats: { ..stats, terminals: stats.terminals + 1 } })
		}
		if s.pending == SettledTips {
			return fail("raw finish already settled")
		}
		if depth == 0 {
			return fail("event depth")
		}
		branches = RaceFinance.outcomes(s)
		if !branches.is_empty() {
			d = (branches.first() ?? crash "branch").total
			if d == 0 or d > 30 or branches.any(|b| b.weight == 0 or b.total != d) or branches.map(|b| b.weight).sum() != d {
				return fail("invalid draw weights")
			}
			unit = Weight.div_exact(mass, d.to_u32_wrap()) ?? return fail("nonintegral permutation mass")
			var $tally = List.repeat(zero, 3)
			var $stats = if s.race.phase == Red {
				{ ..stats, red: stats.red + 1 }
			} else {
				{ ..stats, blue: stats.blue + 1 }
			}
			for b in branches {
				child = RaceFinance.apply_card(s, b.card).map_err(|err| { reason: Str.inspect(err), stats: $stats })?
				value = visit(child, depth - 1, $stats, Weight.times(unit, b.weight.to_u32_wrap()), payoff)?
				$tally = $tally.map_with_index(
					|acc, i| {
						t = value.tally.get(i) ?? crash "seat"
						{ wins: Weight.plus(acc.wins, t.wins), shifted_wealth: Weight.plus(acc.shifted_wealth, t.shifted_wealth) }
					},
				)
				$stats = value.stats
			}
			return Ok({ tally: $tally, actor: -1, action: "none", stats: $stats })
		}
		actions = RaceFinance.choices(s).map_err(|err| { reason: Str.inspect(err), stats })?
		if actions.is_empty() {
			return fail("no legal transition")
		}
		actor = RaceFinance.actor(s).map_err(|err| { reason: Str.inspect(err), stats })?
		if !Chance.active(s.world.context, actor) {
			return fail("ineligible acting seat")
		}
		var $stats = { ..stats, decisions: stats.decisions + 1 }
		var $best = []
		var $action = "none"
		for act in actions {
			child = RaceFinance.apply_choice(s, act).map_err(|err| { reason: Str.inspect(err), stats: $stats })?
			value = visit(child, depth - 1, $stats, mass, payoff)?
			$stats = value.stats
			v = value.tally.get(actor.to_u64()) ?? crash "seat"
			if $best.get(actor.to_u64()).map_ok(|prev| better(v, prev)) ?? True {
				$best = value.tally
				$action = Str.inspect(act)
			}
		}
		Ok({ tally: $best, actor: actor.to_i64(), action: $action, stats: $stats })
	}
	search : RaceFinance.State, U64, U64, FinanceSearch.Payoff -> Try(Completed, Failure)
	search = |s, depth, budget, payoff| {
		stats = { remaining: budget, visited: 0, blue: 0, red: 0, decisions: 0, terminals: 0 }
		r = s.deck.unknown.len()
		b = s.race.galop.unknown.len()
		if b > 20 or r > 30 {
			return Err({ reason: "oversize deck", stats })
		}
		permutations = Weight.factorial_times(Weight.factorial_times(Weight.one, b.to_u32_wrap()), r.to_u32_wrap())
		answer = visit(s, depth, stats, permutations, payoff)?
		Ok({ permutations, answer })
	}
	wealth_string : Weight, Weight -> Str
	wealth_string = |w, offset| match Weight.minus(w, offset) {
		Ok(n) => Weight.decimal(n)
		Err(_) => "-${Weight.decimal(Weight.minus(offset, w) ?? crash "sign")}"
	}
	report : RaceFinance.State, U64, U64, FinanceSearch.Payoff -> Str
	report = |s, depth, budget, payoff| {
		match search(s, depth, budget, payoff) {
			Err(f) => Json.to_str({ status: "unresolved", reason: f.reason, visited: f.stats.visited })
			Ok(done) => {
				a = done.answer
				perms = done.permutations
				offset = Weight.times64(perms, bias)
				actor = if a.actor < 0 {
					"null"
				} else {
					a.actor.to_str()
				}
				wins = a.tally.map(|t| Weight.decimal(t.wins))
				wealth = a.tally.map(|t| wealth_string(t.shifted_wealth, offset))
				"{\"status\":\"exact-conditional\",\"denominator\":\"${Weight.decimal(Weight.times(perms, 6))}\",\"win_numerators\":${Json.to_str(wins)},\"expected_wealth_kr_numerators\":${Json.to_str(wealth)},\"root_actor\":${actor},\"root_action\":${Json.to_str(a.action)},\"visited\":${a.stats.visited.to_str()},\"terminals\":${a.stats.terminals.to_str()},\"blue\":${a.stats.blue.to_str()},\"red\":${a.stats.red.to_str()},\"decisions\":${a.stats.decisions.to_str()}}"
			}
		}
	}
}

# Six equiprobable red permutations × six blue permutations. Red 20 gives
# seat zero the option to stake, red 16 supplies an alternative history. The
# audit payoff distinguishes the tip history and every winner, including a
# negative payoff for a losing stake.
expect {
	run = |_| {
		s = RaceFinance.example({})
		rs = s.race.runners.map(|r| { ..r, pos: 31 })
		blue = { unknown: [1, 1, 18], bottom: [], held: [] }
		red = { unknown: [16, 20, 20], bottom: [], held: [] }
		start = { ..s, deck: red, race: { ..s.race, phase: Red, runners: rs, galop: blue } }
		payoff = |end| {
			p = end.world.context.players.first() ?? return Err("no seat")
			p0 = if end.held.is_empty() {
				if p.cash > 2000 {
					-1
				} else {
					0
				}
			} else if end.race.cursor == 1 {
				7
			} else {
				-11
			}
			wealth_sixths = { p0: p0 * 6, p1: 18, p2: 6 }
			Ok({ wealth_sixths, utility_sixths: Scoring.utility(wealth_sixths), eligible_mask: 7, unclaimed_sixths: 0 })
		}
		json = ExactFinanceMass.report(start, 8, 100, payoff)
		if !json.contains("\"win_numerators\":[\"96\",\"120\",\"0\"]") or !json.contains("\"expected_wealth_kr_numerators\":[\"72\",\"648\",\"216\"]") or !json.contains("\"denominator\":\"216\"") {
			return False
		}
		grid = FinanceSearch.finish_search(start, 8, 100, payoff).v
		g = FinanceSearch.grid
		if grid.lo != grid.hi or grid.lo.p0 != 4 * g // 9 or grid.wlo.p0 != g // 3 {
			return False
		}
		offer = RaceFinance.apply_card(start, 20) ?? return False
		info = ExactFinanceMass.report(offer, 8, 100, payoff)
		if !info.contains("\"root_actor\":0") or !info.contains("PlaceTip(Blue)") {
			return False
		}
		# Seat 0 always loses to seat 1. An increase from -4 to -3 sixths
		# must buy the tip on the secondary objective. With no difference
		# either way the earlier legal pass must survive.
		secondary = |end| {
			w = {
				p0: if end.held.is_empty() {
					-4.I64
				} else {
					-3
				},
				p1: 1,
				p2: 0,
			}
			Ok({ wealth_sixths: w, utility_sixths: Scoring.utility(w), eligible_mask: 7, unclaimed_sixths: 0 })
		}
		tied = |_| {
			w = { p0: -4.I64, p1: 1, p2: 0 }
			Ok({ wealth_sixths: w, utility_sixths: Scoring.utility(w), eligible_mask: 7, unclaimed_sixths: 0 })
		}
		if !ExactFinanceMass.report(offer, 8, 100, secondary).contains("PlaceTip(Blue)") or !ExactFinanceMass.report(offer, 8, 100, tied).contains("RedChoice(Pass)") {
			return False
		}
		depth_cut = ExactFinanceMass.report(start, 0, 100, payoff)
		node_cut = ExactFinanceMass.report(start, 8, 2, payoff)
		depth_cut.contains("event depth") and node_cut.contains("node budget") and !depth_cut.contains("win_numerators") and !node_cut.contains("win_numerators")
	}
	run({})
}

expect {
	s = RaceFinance.example({})
	won = { ..s, race: { ..s.race, phase: Won } }
	w = { p0: -9_223_372_036_854_775_808.I64, p1: 0, p2: 9_223_372_036_854_775_807.I64 }
	valid = |_| Ok({ wealth_sixths: w, utility_sixths: Scoring.utility(w), eligible_mask: 7, unclaimed_sixths: 0 })
	all = ExactFinanceMass.report(won, 0, 1, valid)
	failure = ExactFinanceMass.report(won, 0, 1, |_| Err("unruled finish"))
	# Use exact independently generated decimal products.
	all.contains("-5952157555931335157494809233286391441376616481553485765017600000000000") and all.contains("5952157555931335156849475017974715046783470410256540395110400000000000") and failure.contains("unruled finish") and !failure.contains("win_numerators")
}

import engine.Scoring

# Settling a closed race can eliminate additional seats after the raw finish
# callback starts. Both former debtors retain their unpaid cash for audit.
# The solvent seat pays exactly one interest bill and wins at settlement.
expect {
	run = |_| {
		initial = RaceFinance.example({})
		c = initial.world.context
		players = c.players.map_with_index(
			|p, i| match i {
				0 => { ..p, cash: 1700, debt: 100000 }
				1 => { ..p, cash: 128600, debt: 80000 }
				_ => { ..p, cash: 9000, debt: 100000 }
			},
		)
		ctx = { ..c, race: 10, players, horses: c.horses.map(|h| { ..h, owner: Bank, in_race: False }) }
		deck = { unknown: [], bottom: [], held: [] }
		race = { ..initial.race, phase: Abandoned, galop: deck, runners: initial.race.runners.map(|r| { ..r, status: Lame }) }
		s = { ..initial, world: { ..initial.world, last_settled: 9, context: ctx }, race, deck }
		cfg = GameInput.parse("game 1 0 strict\npolicies cash cash cash") ?? return False
		payoff = |leaf| TournamentSettlement.payoff(leaf, [], [], cfg)
		score = payoff(s) ?? return False
		g = FinanceSearch.finish_search(s, 0, 1, payoff).v
		e = ExactFinanceMass.report(s, 0, 1, payoff)
		score.eligible_mask == 2 and score.utility_sixths == { p0: 0, p1: 6, p2: 0 } and score.wealth_sixths == { p0: -589800, p1: 237600, p2: -546000 } and g.known and g.hi == g.lo and g.lo.p1 == FinanceSearch.grid and
			e.contains("\"win_numerators\":[\"0\",\"6\",\"0\"]") and e.contains("\"expected_wealth_kr_numerators\":[\"-589800\",\"237600\",\"-546000\"]")
	}
	run({})
}
import engine.GameInput
import engine.TournamentSettlement
