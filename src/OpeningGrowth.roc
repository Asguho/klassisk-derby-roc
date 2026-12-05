import engine.Betting
import engine.HorseData
import engine.Ledger
import engine.Market
import engine.Programme
import engine.Race
import engine.RaceFinance
import engine.Setup

OpeningGrowth := {}.{
	# Count the cross-product without constructing billions of equivalent-size
	# records in memory. A local tuple of cash, insurance and color amounts is
	# also audited separately from the physical marker list.
	seats_at : I64, Bool -> { physical : U64, accounts : U64, cash_levels : U64 }
	seats_at = |cash, insured| {
		bets = Betting.legal(3, cash)
		key = |b| {
			c0 = Betting.delta(b, 0, 1) + b.total
			c1 = Betting.delta(b, 1, 1) + b.total
			c2 = Betting.delta(b, 2, 1) + b.total
			(cash - b.total, insured, c0, c1, c2)
		}
		{ physical: bets.len(), accounts: Set.from_list(bets.map(key)).len(), cash_levels: Set.from_list(bets.map(|b| cash - b.total)).len() }
	}
	first_red : Setup.Deal -> U64
	first_red = |deal| {
		ids = [0.U64, 1, 2].map(|i| deal.horses.get((i + deal.first) % 3) ?? crash "opening order")
		runners = ids.map(|i| Race.runner(HorseData.all.get(i) ?? crash "opening horse"))
		race = Race.start(runners) ?? crash "opening lineup"
		event = Race.advance(race)
		if event.phase != Red or event.round != 0 {
			return 0
		}
		event.cursor + 1
	}
	debt_after : U8, I64 -> Try(List(I64), Str)
	debt_after = |n, cash| {
		start = RaceFinance.example({})
		context = start.world.context
		players = context.players.map(|p| { ..p, cash })
		state = { ..start, world: { ..start.world, context: { ..context, players } } }
		event = RaceFinance.advance(state)
		if event.race.phase != Red {
			return Err("opening draw")
		}
		out = RaceFinance.apply_card(event, n).map_err(|e| Str.inspect(e))?
		Ok(out.world.context.players.map(|p| p.debt))
	}
	all_borrow_cards = |cash| {
		var $cards = []
		for id in (1.U8).to(30) {
			debts = debt_after(id, cash) ?? crash "invalid first card"
			if debts.all(|d| d > 2000) {
				$cards = $cards.append(id)
			}
		}
		$cards
	}
	counts = || {
		deals = Setup.opening()
		first = deals.map(first_red)
		w = Market.opening(deals.first() ?? crash "missing deal", 0) ?? crash "opening"
		player = w.context.players.first() ?? crash "missing seat"
		left = player.cash - Programme.fee(1)
		premium = (Ledger.premium(0, Bank) ?? crash "insurance").map(|t| t.amount).sum()
		a = seats_at(left, False)
		b = seats_at(left - premium, True)
		per = a.physical + b.physical
		liquid = a.cash_levels + b.cash_levels
		{ deals: deals.len(), uninsured: a, insured: b, per_seat: per, first_slot: [1, 2, 3].map(|i| first.count_if(|x| x == i)), uninsured_states: deals.len() * a.physical.pow(3), opening_states: deals.len() * per.pow(3), cash_insurance_states: deals.len() * liquid.pow(3) }
	}
	report = || {
		r = counts()
		"{\"scope\":\"race-one-before-first-move\",\"deals\":${r.deals.to_str()},\"uninsured_actions\":${r.uninsured.physical.to_str()},\"insured_actions\":${r.insured.physical.to_str()},\"states_uninsured\":${r.uninsured_states.to_str()},\"states\":${r.opening_states.to_str()},\"cash_and_insurance_projection\":${r.cash_insurance_states.to_str()},\"first_red_slot_counts\":${Str.inspect(r.first_slot)},\"immediate_all_borrow_at_cash_1800\":${Str.inspect(all_borrow_cards(1800))},\"immediate_all_borrow_at_cash_0\":${Str.inspect(all_borrow_cards(0))}}"
	}
}
expect {
	r = OpeningGrowth.counts()
	r.first_slot == [108, 54, 18] and r.uninsured.physical == 256 and r.insured.physical == 112 and
		r.uninsured.accounts == r.uninsured.physical and r.insured.accounts == r.insured.physical and r.opening_states == 8970485760 and r.cash_insurance_states == 3951360
}
expect [0, 100, 800, 1800].all(|cash| OpeningGrowth.debt_after(1, cash) == Ok([4000, 4000, 4000]))
expect OpeningGrowth.debt_after(28, 1000) == Ok([4000, 4000, 4000]) and OpeningGrowth.debt_after(28, 900) == Ok([8000, 8000, 8000])

expect [0, 100, 800, 1800].all(|cash| [1.U8, 9, 19].all(|card| OpeningGrowth.debt_after(card, cash) == Ok([4000, 4000, 4000])))

expect Betting.legal(3, 1800).count_if(|b| 1800 - b.total >= 1000) == 64 and Betting.legal(3, 1300).count_if(|b| 1300 - b.total >= 1000) == 16
