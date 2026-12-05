import ExactActionTable
import FinanceActionTable
import engine.FinanceSearch
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Market
import engine.RaceFinance
import engine.TournamentSettlement
import engine.TrainingPlay

TrainingExact := {}.{
	Certification : [Found(Str), Uncertified]
	depth : U64
	depth = 30
	nodes : U64
	nodes = 8192
	decision : TrainingPlay.State, TrainingPlay.Menu, GameInput.Config, List(Str) -> Try(Certification, Str)
	decision = |s, menu, cfg, labels| {
		if s.spec.number != 10 {
			return Ok(Uncertified)
		}
		seat = menu.seat.to_u64()
		if menu.actions.len() != labels.len() {
			return Err("Training action labels and choices differ")
		}
		match (s.phase, s.live) {
			(Running, Live(r)) => {
				actor = RaceFinance.actor(r) ?? return Err("Missing race decision owner")
				actions = RaceFinance.choices(r) ?? return Err("Invalid race action menu")
				if actor != menu.seat or actions.map(|a| RaceAction(a)) != menu.actions {
					return Err("Training menu disagrees with the race decision")
				}
				row = Game.row_for(10)?
				result = FinanceActionTable.evaluate(r, actions, labels, seat, depth, nodes, |leaf| TournamentSettlement.payoff(leaf, s.bets, row, cfg), True)?
				promote(menu, result.rows, result.work, FinanceSearch.grid)
			}
			(Payments(progress), _) => {
				(actor, pending) = match progress {
					NeedSale(p, _, due) => (p, due)
					Complete(_) => return Ok(Uncertified)
				}
				slots = Market.forced_sales(pending.world, actor).map_err(|e| Str.inspect(e))?
				if actor != menu.seat or slots.map(|slot| ForcedSale(slot)) != menu.actions {
					return Err("Training menu disagrees with post-race sale")
				}
				var $rows = []
				var $remaining = nodes - 1
				for slot in slots {
					id = $rows.len()
					child = FinancialRaceEnd.sell(progress, slot).map_err(|e| Str.inspect(e))?
					allowance = $remaining // (slots.len() - id)
					result = TournamentSettlement.liquidate(child, allowance)
					(lo, hi, money, known) = match result {
						Ok(z) => {
							$remaining = $remaining - (allowance - z.remaining)
							win = TournamentSettlement.value_at(z.score.utility_sixths, actor).to_i128()
							wealth = TournamentSettlement.value_at(z.score.wealth_sixths, actor).to_i128()
							(win, win, wealth, True)
						}
						Err(_) => {
							# The subtree supplies no certificate; conservatively charge its full allowance.
							$remaining = $remaining - allowance
							(0, 6, 0, False)
						}
					}
					$rows = $rows.append({ id, label: labels.get(id) ?? return Err("Missing sale label"), raw: Str.inspect(ForcedSale(slot)), lo, hi, money_known: known, money_lo: money, money_hi: money })
				}
				promote(menu, $rows, nodes - $remaining, 6)
			}
			_ => Ok(Uncertified)
		}
	}
	promote : TrainingPlay.Menu, List(ExactActionTable.Row), U64, I128 -> Try(Certification, Str)
	promote = |menu, rows, work, den| {
		if ExactActionTable.winner(rows).is_err() {
			return Ok(Uncertified)
		}
		body = ExactActionTable.json({ phase: menu.phase, scope: "live-final-race-decision", model: "public-sequential-backward-induction", race: 10, seat: menu.seat.to_u64(), reference: 0, den, money_den: den, work }, rows)?
		Ok(Found(body))
	}
}

# A final invoice leaves a horse and a company as distinct legal sales.
# Both require the same posted bill to be resumed before calculating wealth.
expect {
	check = || {
		cfg = GameInput.parse("game 3 0 strict\npolicies cash cash cash") ?? return False
		s = TrainingPlay.start(cfg) ?? return False
		w = s.f.world
		c = w.context
		players = c.players.update(1, |p| { ..p, cash: 0, debt: 100000 }) ?? return False
		world = { ..w, last_settled: 9, context: { ..c, race: 10, players, companies: { ..c.companies, trainer: Player(1) } } }
		progress = FinancialRaceEnd.resume({ world, winner: None, remaining: [{ payer: Player(1), payee: Bank, amount: 2000 }] }) ?? return False
		slots = Market.forced_sales(world, 1) ?? return False
		if slots.len() != 2 {
			return False
		}
		menu = { seat: 1, phase: "sale-1", actions: slots.map(|n| ForcedSale(n)) }
		state = { ..s, f: { ..s.f, world }, phase: Payments(progress), spec: { ..s.spec, number: 10 } }
		labels = slots.map(|n| "Sell slot ${n.to_str()}")
		result = TrainingExact.decision(state, menu, cfg, labels) ?? return False
		match result {
			Found(body) => body.contains("\"status\":\"exact-conditional\"") and body.contains("\"legal_action_count\":2") and body.contains("\"phase\":\"sale-1\"")
			_ => False
		}
	}
	check()
}
