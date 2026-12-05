import engine.Board
import engine.Deck
import engine.Race
import Weight

Suffix := {}.{
	Result : {
		units : Weight,
		remaining : U64,
		nodes : U64,
		draws : U64,
		outcomes : Dict(Str, Weight),
		frontiers : Dict(Str, Weight),
	}

	add : Dict(Str, Weight), Str, Weight -> Dict(Str, Weight)
	add = |table, key, mass| table.insert(key, Weight.plus(table.get(key) ?? Weight.zero, mass))

	cut : Result, Str, Weight -> Result
	cut = |res, why, mass| { ..res, frontiers: add(res.frontiers, why, mass) }

	# Terminal key is sufficient for a caller with fixed bets, endpoints and
	# a position-dependent payout. Cash effects before this suffix are external.
	terminal_key : Race.State -> Str
	terminal_key = |s| {
		order = Race.placing(s)
		runners = order.map(|r| "${r.horse.name}@${r.pos.to_str()}")
		lame = s.runners.keep_if(|r| r.status == Lame).map(|r| r.horse.name)
		odds = match order {
			[_, second, ..] => match Board.odds(second.horse.lane, second.pos) {
				Ok(n) => n.to_str()
				Err(_) => "unmarked"
			}
			[_] => "0"
			_ => "no-runner-up"
		}
		"${(s.round + 1).to_str()}|${Str.join_with(runners, ",")}|${odds}|${Str.join_with(lame, ",")}"
	}

	visit : Race.State, U64, Weight, Result -> Try(Result, [InvalidRaceTree])
	visit = |s, depth, mass, res| {
		if res.remaining == 0 {
			return Ok(cut(res, "node-budget", mass))
		}
		next = { ..res, nodes: res.nodes + 1, remaining: res.remaining - 1 }
		event = Race.advance(s)
		match event.phase {
			Won | Abandoned => Ok({ ..next, outcomes: add(next.outcomes, terminal_key(event), mass) })
			Red => Ok(cut(next, "chance-and-economic-state-required", mass))
			DecideFall(_) => Ok(cut(next, "jockey-decision-required", mass))
			Blue(_) => {
				if depth == 0 {
					return Ok(cut(next, "draw-depth", mass))
				}
				options = Deck.outcomes(event.galop)
				if options.is_empty() {
					return Err(InvalidRaceTree)
				}
				var $result = { ..next, draws: next.draws + 1 }
				for o in options {
					unit = Weight.div_exact(mass, o.total.to_u32_wrap()) ?? return Err(InvalidRaceTree)
					child = Race.apply_galop(event, o.card) ?? return Err(InvalidRaceTree)
					$result = visit(child, depth - 1, Weight.times(unit, o.weight.to_u32_wrap()), $result)?
				}
				Ok($result)
			}
			Turn => Err(InvalidRaceTree)
		}
	}

	solve : Race.State, U64, U64 -> Try(Result, [InvalidRaceTree])
	solve = |s, depth, budget| {
		units = Weight.factorial_times(Weight.one, s.galop.unknown.len().to_u32_wrap())
		res = { units, remaining: budget, nodes: 0, draws: 0, outcomes: Dict.empty(), frontiers: Dict.empty() }
		visit(s, depth, units, res)
	}

	total_mass : Dict(Str, Weight) -> Weight
	total_mass = |table| table.values().fold(Weight.zero, Weight.plus)
	rows : Dict(Str, Weight) -> Str
	rows = |table| {
		entries = table.to_list()
		Str.join_with(entries.map(|(key, weight)| "{\"event\":\"${key}\",\"weight\":\"${Weight.decimal(weight)}\"}"), ",")
	}
	json : Result -> Str
	json = |r| {
		unresolved = Weight.decimal(total_mass(r.frontiers))
		status = if unresolved == "0" {
			"exact-conditional"
		} else {
			"bounded-conditional"
		}
		"{\"status\":\"${status}\",\"scope\":\"race-suffix\",\"units\":\"${Weight.decimal(r.units)}\",\"unresolved\":\"${unresolved}\",\"nodes\":${r.nodes.to_str()},\"expanded_draws\":${r.draws.to_str()},\"terminal\":[${rows(r.outcomes)}],\"frontier\":[${rows(r.frontiers)}]}"
	}
}
