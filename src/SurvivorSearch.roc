import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Market
import engine.Programme
import engine.TournamentSettlement

SurvivorSearch := {}.{
	# Search deterministic cancellations, leaving all playable race siblings
	# open. If no race or budget frontier exists, all exits are forced.
	State : [Victory, ForcedAllOut, Open]
	Answer : { state : State, nodes : U64, possible_race : Bool, cutoff : Bool, path : List(Str) }
	initial : Answer
	initial = { state: ForcedAllOut, nodes: 1, possible_race: False, cutoff: False, path: [] }
	cut : Answer
	cut = { state: Open, nodes: 0, possible_race: False, cutoff: True, path: [] }
	merge : Answer, Answer -> Answer
	merge = |a, b| {
		result = if b.state == Victory { Victory } else if a.state == Open or b.state == Open { Open } else { ForcedAllOut }
		{ state: result, nodes: a.nodes + b.nodes, possible_race: a.possible_race or b.possible_race, cutoff: a.cutoff or b.cutoff, path: b.path }
	}

	search : Game.Frame, U8, U64 -> Try(Answer, Str)
	search = |f, seat, budget| {
		if !f.frontier.is_empty() or Game.turn_order(f) != [seat] or f.world.last_settled == 0 or f.world.last_settled != f.world.context.race {
			return Err("Expected a settled sole-survivor boundary")
		}
		node(f, seat, budget)
	}

	node : Game.Frame, U8, U64 -> Try(Answer, Str)
	node = |f, seat, budget| {
		if budget == 0 { return Ok(cut) }
		if !Chance.active(f.world.context, seat) { return Ok(initial) }
		if f.world.last_settled == 10 {
			score = FinancialRaceEnd.score(f.world).map_err(|e| Str.inspect(e))?
			if TournamentSettlement.value_at(score.utility_sixths, seat) != 6 { return Err("Invalid sole-survivor terminal score") }
			return Ok({ ..initial, state: Victory })
		}
		world = FinancialRaceEnd.next_race(f.world).map_err(|e| Str.inspect(e))?
		spec = Programme.race_spec(world.context.race.to_i64()).map_err(|e| Str.inspect(e))?
		phase = Market.phase(world, seat, []).map_err(|e| Str.inspect(e))?
		var $acc = initial
		for plan in Economy.unique(phase, False) {
			if $acc.nodes >= budget {
				return Ok(merge($acc, cut))
			}
			w = Market.install(world, seat, phase, plan.result).map_err(|e| Str.inspect(e))?
			before = { ..f, world: w }
			entries = Game.entry_options(before, seat, spec)?
			if entries.any(|e| e.len() >= 2) {
				$acc = { ..$acc, state: Open, possible_race: True }
			}
			cleared = Game.clear_cancelled(before)?
			end = FinancialRaceEnd.cancel(cleared.world, InterestAndCoupons).map_err(|e| Str.inspect(e))?
			s = settle(cleared, end, seat, budget - $acc.nodes)?
			$acc = merge($acc, s)
			if s.state == Victory {
				return Ok({ ..$acc, path: ["race ${spec.number.to_str()} ${Str.inspect(plan.actions)}, enter none"].concat(s.path) })
			}
		}
		Ok($acc)
	}

	settle : Game.Frame, FinancialRaceEnd.Progress, U8, U64 -> Try(Answer, Str)
	settle = |f, end, seat, budget| {
		if budget == 0 { return Ok(cut) }
		match end {
			Complete(w) => node({ ..f, world: w }, seat, budget)
			NeedSale(p, _, pending) => {
				if p != seat { return Err("Forced sale targets exited player") }
				slots = Market.forced_sales(pending.world, seat).map_err(|e| Str.inspect(e))?
				if slots.is_empty() { return Err("Missing forced sale") }
				var $acc = initial
				for slot in slots {
					if $acc.nodes >= budget { return Ok(merge($acc, cut)) }
					e = FinancialRaceEnd.sell(end, slot).map_err(|err| Str.inspect(err))?
					s = settle(f, e, seat, budget - $acc.nodes)?
					$acc = merge($acc, s)
					if s.state == Victory {
						return Ok({ ..$acc, path: ["forced sale ${slot.to_str()}"].concat(s.path) })
					}
				}
				Ok($acc)
			}
		}
	}

	expect {
		check = |_| {
			cfg = GameInput.parse("game 1 0 0\npolicies horses horses horses") ?? return False
			f = Game.initial_frame(cfg, False) ?? return False
			c = f.world.context
			players = c.players.map(|p| { ..p, cash: 0, debt: 100000 })
			w = { ..f.world, context: { ..c, race: 9, players, horses: c.horses.map(|h| { ..h, owner: Bank }) }, last_settled: 9 }
			a = Market.eliminate(w, 1) ?? return False
			b = Market.eliminate(a, 2) ?? return False
			base = { ..f, world: b }
			limit = search(base, 0, 1) ?? return False
			fail = search(base, 0, 100) ?? return False
			rich = b.context.players.update(0, |p| { ..p, cash: 11000 }) ?? return False
			win = search({ ..f, world: { ..b, context: { ..b.context, players: rich } } }, 0, 100) ?? return False
			limit.state == Open and limit.cutoff and fail.state == ForcedAllOut and !fail.possible_race and
				!fail.cutoff and win.state == Victory and win.path.len() == 1
		}
		check({})
	}
}
