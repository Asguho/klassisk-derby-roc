import Board
import FinanceSearch
import FinancialReplay
import Race
import RaceFinance

FinishPolicy := {}.{
	# Consider the last full programme stride of any remaining runner.
	choose : RaceFinance.State, List(RaceFinance.Action), RaceFinance.Action, FinanceSearch.Payoff -> FinancialReplay.Decision
	choose = |s, menu, default, payoff| {
		if s.world.context.race != 10 or menu.len() < 2 or !Race.active(s.race).any(|r| r.pos + 6 >= Board.goal(r.horse.lane)) {
			return FinancialReplay.baseline(default)
		}
		answer = FinanceSearch.finish_search(s, 6, 256, payoff)
		match menu.find_first(|a| Str.inspect(a) == answer.action) {
			Ok(action) => { action, certified: True, nodes: answer.stats.visited }
			Err(_) => { action: default, certified: False, nodes: answer.stats.visited }
		}
	}
}

# Deterministic photo-lane fixture with the two eligible horses both one field
# from home; the owner can exchange their order. Score has an explicit 3-seat
# ranking, and only the second listing puts the owner's preferred color first.
finish_order_check = || {
	initial = RaceFinance.example({})
	ctx = initial.world.context
	owned = ctx.horses.map(|h| if h.id == 1 { { ..h, owner: Player(0) } } else { h })
	runners = initial.race.runners.map_with_index(|r, i| if i < 2 { { ..r, pos: 31 } } else { r })
	track = { ..initial.race, runners, galop: { unknown: [], bottom: [10], held: [] } }
	s = { ..initial, race: track, world: { ..initial.world, context: { ..ctx, race: 10, horses: owned } } }
	node = RaceFinance.advance(s)
	menu = RaceFinance.choices(node) ?? return False
	best = |leaf| {
		owner_wins = Race.current(leaf.race).horse.name == "Tristan"
		wealth = if owner_wins { { p0: 10.I64, p1: 0.I64, p2: 0.I64 } } else { { p0: 0.I64, p1: 10.I64, p2: 0.I64 } }
		utility = if owner_wins { { p0: 6.I64, p1: 0.I64, p2: 0.I64 } } else { { p0: 0.I64, p1: 6.I64, p2: 0.I64 } }
		Ok({ wealth_sixths: wealth, utility_sixths: utility, eligible_mask: 7, unclaimed_sixths: 0.I64 })
	}
	choose = |st, _, moves, default| FinishPolicy.choose(st, moves, default, best)
	selected = choose(node, 0.U8, menu, HorseOrder(False))
	undecided = FinishPolicy.choose(node, menu, HorseOrder(False), |_| Err("No ruling"))
	if !selected.certified or selected.action != HorseOrder(True) or selected.nodes == 0 or undecided.action != HorseOrder(False) or undecided.certified {
		return False
	}
	src = Policies([PreserveCash, PreserveCash, PreserveCash])
	actual = FinancialReplay.play_with(s, 1, 30, src, True, [], [], choose) ?? return False
	override = FinancialReplay.play_with(s, 1, 30, src, True, [{ round: 1, seat: 0, swap: False }], [], choose) ?? return False
	replayed = FinancialReplay.replay(s, 1, 30, actual.actions) ?? return False
	actual.changed == 1 and actual.searches == 1 and actual.certified == 1 and actual.state == replayed.state and
		override.changed == 0 and override.searches == 0 and Race.current(override.state.race).horse.name == "Caruso"
}
expect finish_order_check()
