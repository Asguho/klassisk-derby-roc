import Cancelled
import CancelledFile
import engine.Chance
import engine.Deck
import engine.Economy
import engine.Game
import engine.GameInput
import engine.Market
import ManagementSamples
import ManagementTable
import engine.Matchups
import engine.RaceFinance
import SuffixFile

ManagementAdvice := {}.{
	Position : ManagementSamples.Position
	Evaluation : ManagementSamples.Evaluation
	parse : Str -> Try(Position, Str)
	parse = |src| {
		lines = src.replace_each("\r\n", "\n").trim().split_on("\n").map(Str.trim).keep_if(|line| !line.is_empty() and !line.starts_with("#"))
		header = SuffixFile.words(lines.first() ?? return Err("missing advice header"))
		(race, starter, seed, trials, cap, odds) = match header {
			["advice", r, st, sd, n, k, od] => (
				U8.from_str(r) ?? return Err("bad race"),
				U8.from_str(st) ?? return Err("bad starting seat"),
				U64.from_str(sd) ?? return Err("bad planning seed"),
				U64.from_str(n) ?? return Err("bad sample count"),
				U64.from_str(k) ?? return Err("bad plan limit"),
				od,
			)
			_ => return Err("Expected advice RACE CURRENT_STARTER SEED SAMPLES_PER_PLAN MAX_PLANS strict|MULTIPLIER")
		}
		if race < 2 or race > 10 or starter > 2 or trials < 1 or trials > 1000000 {
			return Err("Regular management requires race 2..10, starter 0..2 and sample count 1..1000000")
		}
		var $raw = ["management 1 grouped scheduled exclude-jockeys"]
		var $game = ["game ${seed.to_str()} 0 ${odds}"]
		var $illness = "auto"
		var $ill_seen = False
		for line in lines.drop_first(1) {
			match SuffixFile.words(line) {
				["policies", _, _, _] => {
					$game = $game.append(line)
				}
				["invoice-order", _] | ["cancel-income", _] => {
					$game = $game.append(line)
				}
				["illness-card", v] => {
					if $ill_seen or !["held", "clear", "auto"].contains(v) {
						return Err("Use one illness-card held|clear|auto row")
					}
					$illness = v
					$ill_seen = True
				}
				_ => {
					$raw = $raw.append(line)
				}
			}
		}
		game = GameInput.parse(Str.join_with($game, "\n"))?
		data = CancelledFile.parse_holdings(Str.join_with($raw, "\n"), race)?
		clockwise = Game.rotation(starter.to_u64()).keep_if(|seat| Chance.active(data.world.context, seat))
		if clockwise.first() != Ok(starter) or data.order.is_empty() or data.order.len() > clockwise.len() or data.order != clockwise.drop_first(clockwise.len() - data.order.len()) {
			return Err("order must be the nonempty suffix of this race's clockwise management order, starting with the acting seat")
		}
		if data.used.len() > 2 or !data.used.all(|v| data.used.count_if(|a| a == v) == 1) {
			return Err("invalid prior management action types")
		}
		if data.world.wins.map(|a| a.wins).sum() >= race.to_u64() {
			return Err("More previous winners than completed races")
		}
		w = { ..data.world, last_settled: race - 1 }
		sick = w.context.horses.keep_if(|a| a.sick)
		if (sick.any(|h| h.owner == Bank) and !w.context.players.any(|p| p.eliminated)) or sick.any(|h| sick.any(|b| b.owner != h.owner)) {
			return Err("All lingering sickness must belong to one stable")
		}
		if $illness == "clear" and !sick.is_empty() {
			return Err("Illness card cannot be clear with sick horses")
		}
		hold = $illness == "held" or !sick.is_empty()
		deck = if hold {
			Deck.draw(Chance.fresh_deck({}), 7) ?? return Err("missing illness card")
		} else {
			Chance.fresh_deck({})
		}
		held = if hold {
			[Illness(7, sick.map(|h| h.id))]
		} else {
			[]
		}
		# Initial horse assignments have no effect on a suffix. Setup.starter
		# consults only the opening seat, reconstructed from the current starter.
		first = (starter.to_u64() + 3 - (race.to_u64() - 1) % 3) % 3
		frame : Game.Frame
		frame = { world: w, deal: { first, horses: [] }, next_seat: starter.to_u64(), seed, deck, held, record: False, used: [], log: [], frontier: "" }
		Ok({ frame, config: { ..game, pot: w.context.pot }, order: data.order, used: data.used, trials, cap })
	}

	# Always retain the pass option. A positive cap selects a reproducible
	# subset via a seed-domain-separated permutation of legal successors.
	select : List(Economy.Plan), U64, U64 -> List(Economy.Plan)
	select = |all, cap, seed| {
		if cap == 0 or cap >= all.len() {
			return all
		}
		pass = all.first() ?? crash "no legal plans"
		ranked = all.drop_first(1).map_with_index(|plan, i| { plan, order: Matchups.race_seed(seed.bitwise_xor(7640891576956012809), i) })
		ranked.sort_by(|a| a.order).take_first(cap - 1).map(|a| a.plan).prepend(pass)
	}

	evaluate : Position, U8, Economy.Plan -> Try(Evaluation, Str)
	evaluate = |position, seat, plan| ManagementSamples.roll(position, seat, plan, Marginal).map_ok(|p| p.evaluation)

	radius : U64, U64 -> F64
	radius = |k, n| ManagementSamples.radius(k, n)

	table : Str -> Try(Str, Str)
	table = |source| ManagementTable.run(parse(source)?)

	before : Evaluation, Evaluation -> [Before, Same, After]
	before = |a, b| {
		if a.sum > b.sum {
			Before
		} else if a.sum < b.sum {
			After
		}
		else if a.frontier < b.frontier {
			Before
		} else if a.frontier > b.frontier {
			After
		}
		else if a.wealth > b.wealth {
			Before
		} else if a.wealth < b.wealth {
			After
		}
		else if a.actions.len() < b.actions.len() {
			Before
		} else if a.actions.len() > b.actions.len() {
			After
		}
		else {
			Same
		}
	}

	quoted : Str -> Str
	quoted = |v| Str.inspect(v)
	move_json : Economy.Action -> Str
	move_json = |a| match a {
		Buy(slot) => "{\"type\":\"buy\",\"slot\":${slot.to_str()}}"
		Sell(slot) => "{\"type\":\"sell\",\"slot\":${slot.to_str()}}"
		Borrow => "{\"type\":\"borrow\"}"
		RepayTo(d) => "{\"type\":\"repay\",\"remaining_debt\":${d.to_str()}}"
	}

	row : Market.World, Evaluation, U64, F64 -> Str
	row = |w, e, trials, m| {
		score = e.sum.to_f64() / (6.F64 * trials.to_f64())
		high = score + e.frontier.to_f64() / trials.to_f64()
		moves = e.actions.map(|a| quoted(Cancelled.action_text(w, a)))
		action = |i| moves.get(i) ?? "null"
		money = if e.frontier == 0 {
			(e.wealth.to_f64() / (6.F64 * trials.to_f64())).to_str()
		} else {
			"null"
		}
		probability = if e.frontier == 0 {
			score.to_str()
		} else {
			"null"
		}
		unknown = e.reasons.to_list().map(|(msg, n)| "{\"reason\":${quoted(msg)},\"count\":${n.to_str()}}")
		"{\"first_action\":${action(0)},\"second_action\":${action(1)},\"actions\":[${Str.join_with(moves, ",")}],\"moves\":[${Str.join_with(e.actions.map(move_json), ",")}],\"after_plan\":{\"cash\":${e.after.cash.to_str()},\"debt\":${e.after.debt.to_str()},\"toto_shares\":${e.after.shares.to_str()}},\"utility_sixths_sum\":${e.sum.to_str()},\"frontiers\":${e.frontier.to_str()},\"estimated_win_probability\":${probability},\"simultaneous_95_interval\":[${(score - m).max(0).to_str()},${(high + m).min(1).to_str()}],\"wealth_sixths_sum_resolved\":${quoted(e.wealth.to_str())},\"estimated_final_wealth_kr\":${money},\"frontier_reasons\":[${Str.join_with(unknown, ",")}]}"
	}

	run : Str -> Try(Str, Str)
	run = |source| {
		p = parse(source)?
		seat = p.order.first() ?? return Err("no acting player")
		phase = Market.phase(p.frame.world, seat, p.used) ?? return Err("invalid market")
		raw = Economy.plans(phase).len()
		legal = Economy.unique(phase, True)
		candidates = select(legal, p.cap, p.config.seed)
		var $evaluations = []
		for plan in candidates {
			$evaluations = $evaluations.append(evaluate(p, seat, plan)?)
		}
		ranked = $evaluations.sort_with(before)
		best = ranked.first() ?? return Err("no candidates")
		m = radius(ranked.len(), p.trials)
		rows = ranked.map(|e| row(p.frame.world, e, p.trials, m))
		label = if ranked.all(|e| e.frontier == p.trials) {
			"unresolved"
		} else {
			"approximate-fixed-policy-rollout"
		}
		recommended = if label == "unresolved" {
			"null"
		} else {
			rows.first() ?? "null"
		}
		gap = match ranked.get(1) {
			Ok(t) if best.frontier == 0 and t.frontier == 0 => ((best.sum - t.sum).to_f64() / (6.F64 * p.trials.to_f64())).to_str()
			_ => "null"
		}
		Ok("{\"status\":${quoted(label)},\"objective\":\"full-game winner utility vs fixed continuation policies\",\"race\":${p.frame.world.context.race.to_str()},\"seat\":${seat.to_str()},\"seed\":${p.config.seed.to_str()},\"trials_per_plan\":${p.trials.to_str()},\"legal_sequences\":${raw.to_str()},\"distinct_representatives\":${legal.len().to_str()},\"evaluated_plans\":${ranked.len().to_str()},\"omitted_representatives\":${(legal.len() - ranked.len()).to_str()},\"recommended\":${recommended},\"estimated_win_gap_vs_runner_up\":${gap},\"candidates\":[${Str.join_with(rows, ",")}]}")
	}
}

test_position = "advice 10 0 3 2 0 2\npolicies cash cash cash\norder 2\nused\ntoto 12000\nseat 6500 0 1\nseat 6500 0 1\nseat 6000 0 1\ncompanies - - - - - -\nbonds - -\njockeys - - - - -"
expect {
	# At the final management decision no horse has a previous win. Neither
	# buying a maiden nor charging entry changes the certain cancellation.
	p = ManagementAdvice.parse(test_position) ?? crash "invalid fixture"
	phase = Market.phase(p.frame.world, 2, []) ?? crash "bad phase"
	plans = Economy.unique(phase, True)
	pass = plans.first() ?? crash "pass"
	buy = plans.find_first(
		|pl| match pl.actions {
			[Buy(slot)] => (phase.assets.get(slot) ?? crash "slot").kind == Share
			_ => False
		},
	) ?? crash "no share"
	a = ManagementAdvice.evaluate(p, 2, pass) ?? crash "pass result"
	b = ManagementAdvice.evaluate(p, 2, buy) ?? crash "share result"
	a.frontier == 0 and b.frontier == 0 and a.sum == 0 and b.sum == 12
}
expect ManagementAdvice.parse(test_position.replace_each("order 2", "order 1")).is_err()
expect ManagementAdvice.parse(test_position.replace_each("used", "used sell sell")).is_err()
expect ManagementAdvice.parse(test_position.replace_each("advice 10", "advice 1")).is_err()
expect ManagementAdvice.parse(test_position.concat("\nhorse 2 2 0 1\nillness-card clear")).is_err()
expect {
	p = ManagementAdvice.parse(test_position.concat("\nillness-card held")) ?? crash "empty held illness card"
	p.frame.deck.held == [7] and p.frame.held == [Illness(7, [])]
}

# A plan cap constrains legacy advice only. The table contains every physical
# single action and ordered pair, including duplicate-price share slots.
expect {
	test = |_| {
		p = ManagementAdvice.parse(test_position.replace_each("2 0 2", "2 1 2")) ?? return False
		phase = Market.phase(p.frame.world, 2, []) ?? return False
		plans = Economy.plans(phase)
		rows = ManagementTable.entries(p, 2, plans) ?? return False
		if rows.map(|r| r.actions) != plans.map(|plan| plan.actions) {
			return False
		}
		reference = rows.first() ?? return False
		if !reference.actions.is_empty() or reference.profile.evaluation.sum != 0 or !rows.any(|r| r.id > 0 and r.origin == 0) {
			return False
		}
		shares = rows.keep_if(
			|r| match r.actions {
				[Buy(slot)] => phase.assets.get(slot).map_ok(|a| a.kind == Share).ok_or(False)
				_ => False
			},
		)
		rows.len() > p.cap and shares.len() == 7 and shares.all(|r| r.profile.paired.lo_sum == 12 and r.profile.paired.hi_sum == 12) and
			rows.all(|r| r.profile.evaluation.frontier == 0 and r.profile.paired.lo_sum == r.profile.evaluation.sum - reference.profile.evaluation.sum)
	}
	test({})
}

expect {
	test = |_| {
		p = ManagementAdvice.parse(test_position) ?? return False
		phase = Market.phase(p.frame.world, 2, []) ?? return False
		plan = ManagementTable.moves(p.frame.world, phase, [Borrow, Buy(2)]) ?? return False
		plan.label.contains("borrow 2000 kr") and plan.label.contains("Figaro") and plan.parts.len() == 2
	}
	test({})
}
expect {
	a = ManagementSamples.pair(ManagementSamples.zero, 3, -1)
	b = ManagementSamples.pair(a, -1, 6)
	c = ManagementSamples.pair(b, 6, 0)
	c.lo_sum == -3 and c.hi_sum == 9 and c.sq_sum == 36 and c.missing == 2
}
