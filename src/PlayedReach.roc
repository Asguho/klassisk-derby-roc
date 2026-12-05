import FinanceActionTable
import ExactFinanceMass
import engine.FinanceSearch
import engine.FinancialRaceEnd
import engine.FinancialReplay
import engine.Game
import engine.GameInput
import engine.Programme
import engine.Race
import engine.RaceFinance
import engine.TournamentSettlement

# Reconstruct an actual public history, discard the PRNG, and give the game
# at the observed state to the three rational players. Unknown order is never
# fixed to the sampled future of the prefix seed.
PlayedReach := {}.{
	Config : { game : GameInput.Config, steps : U64, depth : U64, nodes : U64, verify : Bool }
	Mark : { s : RaceFinance.State, bets : List(FinancialRaceEnd.Bet), history : List(Str), trace : List(FinancialReplay.Trace), steps : U64 }

	parse : Str -> Try(Config, Str)
	parse = |text| {
		lines = text.trim().split_on("\n").map(Str.trim).keep_if(|s| !s.is_empty() and !s.starts_with("#"))
		head = lines.first() ?? return Err("Missing checkpoint header")
		match head.split_on(" ").keep_if(|s| !s.is_empty()) {
			["checkpoint", offset, limit, budget, .. as flags] => {
				if !(flags.is_empty() or flags == ["verify"]) {
					return Err("Optional final checkpoint flag is verify")
				}
				steps = U64.from_str(offset) ?? return Err("Invalid replay offset")
				depth = U64.from_str(limit) ?? return Err("Invalid event depth")
				nodes = U64.from_str(budget) ?? return Err("Invalid node budget")
				if steps > 10000 or depth > 100 or nodes == 0 or nodes > 10000000 {
					return Err("Use a replay offset up to 10000, depth up to 100, and 1..10000000 nodes")
				}
				game = GameInput.parse(Str.join_with(lines.drop_first(1), "\n"))?
				if game.overrides.any(|o| o.race == 10 and (o.phase.starts_with("card-") or o.phase.starts_with("order-") or o.phase.starts_with("sale-"))) {
					return Err("Within race ten the prefix uses the stated policies. Earlier races accept all public overrides")
				}
				Ok({ game, steps, depth, nodes, verify: !flags.is_empty() })
			}
			_ => Err("First line must be checkpoint REPLAY_STEPS SEARCH_DEPTH NODE_BUDGET")
		}
	}

	reach : Config, Bool -> Try(Mark, Str)
	reach = |cfg, record| {
		g = cfg.game
		f = Game.final_open(g, record)?
		spec = Programme.race_spec(10) ?? return Err("Missing programme")
		order = Game.turn_order(f)
		entered = Game.register(f, g, spec, order, order)?
		if entered.entries.join_map(|x| x).len() < 2 {
			return Err("This history cancels race ten")
		}
		active = Game.active_start(entered.f, g, order, entered.entries, spec)?
		if active.f.used.len() != g.overrides.len() {
			return Err("Unused action override in replay")
		}
		prefix = Game.play_financial(active.state, active.f.seed, cfg.steps, g, active.bets, record, [], [])?
		if prefix.steps != cfg.steps {
			return Err("Final race prefix ended at step ${prefix.steps.to_str()}")
		}
		match prefix.status {
			Budget | AllOut | RaceWon => {}
			_ => return Err("Final race prefix reached ${Str.inspect(prefix.status)}")
		}
		Ok({ s: prefix.state, bets: active.bets, history: active.f.log, trace: prefix.trace, steps: prefix.steps })
	}

	action_table : Str -> Try(Str, Str)
	action_table = |text| {
		cfg = parse(text)?
		mark = reach(cfg, False)?
		row = Game.row_for(10)?
		FinanceActionTable.run(mark.s, cfg.depth, cfg.nodes, |state| TournamentSettlement.payoff(state, mark.bets, row, cfg.game), True, "replay-reached-final-race")
	}
	run : Str -> Try(Str, Str)
	run = |text| {
		cfg = parse(text)?
		mark = reach(cfg, True)?
		row = Game.row_for(10)?
		score = |state| TournamentSettlement.payoff(state, mark.bets, row, cfg.game)
		answer = FinanceSearch.finish_search(mark.s, cfg.depth, cfg.nodes, score)
		s = mark.s
		var $actions = []
		if answer.action != "none" {
			event = RaceFinance.advance(s)
			options = RaceFinance.choices(event) ?? return Err("Invalid decision menu")
			for act in options {
				child = RaceFinance.apply_choice(event, act) ?? return Err("Unable to apply legal action")
				extra = FinanceSearch.finish_search(child, cfg.depth - 1, (cfg.nodes - 1) // options.len(), score)
				$actions = $actions.append("{\"action\":\"${Str.inspect(act)}\",\"solution\":${FinanceSearch.json(extra)}}")
			}
		}
		exact = if cfg.verify {
			ExactFinanceMass.report(s, cfg.depth, cfg.nodes, score)
		} else {
			"null"
		}
		c = s.world.context
		position = s.race.runners.map(|r| { horse: r.horse.name, field: r.pos, status: Str.inspect(r.status), star: r.star })
		people = c.players.map(|p| { eliminated: p.eliminated, cash: p.cash, debt: p.debt, shares: p.shares, insured: p.insured })
		state = Json.to_str({
			phase: Str.inspect(s.race.phase),
			pending: Str.inspect(s.pending),
			round: s.race.round + 1,
			positions: position,
			seats: people,
			toto: c.pot,
			cursor: s.race.cursor,
			personal_bets: mark.bets.map(|b| { seat: b.seat, color: Str.inspect(b.color), amount: b.amount }),
			blue_unknown: s.race.galop.unknown,
			blue_bottom: s.race.galop.bottom,
			blue_held: s.race.galop.held,
			red_unknown: s.deck.unknown,
			red_bottom: s.deck.bottom,
			red_held: s.deck.held,
		})
		Ok("{\"invoice_order\":\"${GameInput.invoice_name(cfg.game.invoice_order)}\",\"scope\":\"reachable-played-final-race\",\"seed\":${cfg.game.seed.to_str()},\"replay_steps\":${cfg.steps.to_str()},\"opening_through_entry\":[${Str.join_with(mark.history, ",")}],\"observed_final_events\":${Json.to_str(Str.inspect(mark.trace))},\"checkpoint\":${state},\"alternatives\":[${Str.join_with($actions, ",")}],\"solution\":${FinanceSearch.json(answer)},\"exact_check\":${exact}}")
	}
}
