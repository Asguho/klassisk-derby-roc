import Cancelled
import engine.Chance
import ExactActionTable
import engine.FinanceSearch
import engine.FinalSearch
import engine.HorseData
import engine.Race
import engine.RaceFinance

FinanceActionTable := {}.{
	horse = |id| HorseData.all.get(id.to_u64()).map_ok(|h| h.name) ?? "unknown horse"
	label : RaceFinance.State, RaceFinance.Action -> Str
	label = |s, choice| match choice {
		HorseOrder(swap) => {
			order = Race.pair_options(s.race)
			option = order.get(
				if swap {
					1
				} else {
					0
				},
			) ?? return Str.inspect(choice)
			"Move ${Race.current(option).horse.name} first"
		}
		Jockey(True) => "Use the star jockey to ignore the fall"
		Jockey(False) => "Accept the fall"
		Trade(a) | SellForDebt(a) => Cancelled.action_text(s.world, a)
		RedChoice(Pass) => "Pass"
		RedChoice(AcquireHorse(h, p)) => "Buy ${horse(h)} for ${p.to_str()} kr"
		RedChoice(SellHorse(h, _, p)) => "Sell ${horse(h)} for ${p.to_str()} kr"
		RedChoice(PlaceTip(c)) => "Place the tip on ${Str.inspect(c)}"
		RedChoice(OneTradeOrLoan) => "Take the additional transaction"
		RedChoice(OneLoan) => "Take the additional loan opportunity"
		RedChoice(OneOrdinarySale) => "Take the additional sale opportunity"
	}
	run : RaceFinance.State, U64, U64, FinanceSearch.Payoff, Bool, Str -> Try(Str, Str)
	run = |s, depth, budget, payoff, raw, scope| {
		nothing = |event| Ok(ExactActionTable.no_decision(scope, event, 10))
		if s.pending == Idle and s.race.phase == Turn {
			runners = Race.active(s.race)
			if !runners.is_empty() and runners.all(|r| r.waiting != Free) {
				return nothing("forced-wait-cycle")
			}
		}
		event = RaceFinance.advance(s)
		if event.pending == SettledTips or (event.pending == Idle and (event.race.phase == Won or event.race.phase == Abandoned)) {
			return nothing("terminal")
		}
		if !RaceFinance.outcomes(event).is_empty() {
			return nothing("card-draw")
		}
		options = RaceFinance.choices(event) ?? return Err("Invalid decision menu")
		first = options.first() ?? return nothing("no-legal-transition")
		seat = RaceFinance.actor(event) ?? return Err("Missing acting seat")
		if !Chance.active(event.world.context, seat) {
			return Err("Decision belongs to an eliminated seat")
		}
		actor = seat.to_u64()
		phase = match first {
			HorseOrder(_) => "horse-order"
			Jockey(_) => "galop-jockey"
			RedChoice(_) => "chance-card"
			Trade(_) => "chance-transaction"
			SellForDebt(_) => "forced-sale"
		}
		reference = options.find_first_index(|a| a == HorseOrder(False) or a == Jockey(False) or a == RedChoice(Pass)) ?? 0
		values = evaluate(event, options, options.map(|a| label(event, a)), actor, depth, budget, payoff, raw)?
		ExactActionTable.json({ scope, phase, model: "public-sequential-backward-induction", race: 10, seat: actor, reference, den: FinanceSearch.grid, money_den: FinanceSearch.grid, work: values.work }, values.rows)
	}
	Values : { rows : List(ExactActionTable.Row), work : U64 }
	evaluate : RaceFinance.State, List(RaceFinance.Action), List(Str), U64, U64, U64, FinanceSearch.Payoff, Bool -> Try(Values, Str)
	evaluate = |event, options, labels, actor, depth, budget, payoff, raw| {
		if options.len() != labels.len() {
			return Err("Legal action/label count mismatch")
		}
		var $remaining = if budget > 0 {
			budget - 1
		} else {
			0
		}
		var $rows = []
		for action in options {
			id = $rows.len()
			child = RaceFinance.apply_choice(event, action) ?? return Err("Unable to apply listed legal choice")
			n = if depth == 0 {
				0
			} else {
				$remaining // (options.len() - id)
			}
			new_depth = if depth > 0 {
				depth - 1
			} else {
				0
			}
			a = if raw {
				FinanceSearch.finish_search(child, new_depth, n, payoff)
			} else {
				FinanceSearch.ordered_search(child, new_depth, n, payoff, MemoFinancial)
			}
			$remaining = $remaining - a.stats.visited
			v = a.v
			$rows = $rows.append({ id, label: labels.get(id) ?? return Err("Missing legal action label"), raw: Str.inspect(action), lo: FinalSearch.component(v.lo, actor), hi: FinalSearch.component(v.hi, actor), money_known: v.known, money_lo: FinalSearch.component(v.wlo, actor), money_hi: FinalSearch.component(v.whi, actor) })
		}
		Ok({ rows: $rows, work: budget - $remaining })
	}
}
