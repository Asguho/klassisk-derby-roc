import Chance
import Economy
import FinancialRaceEnd
import Market
import Programme
import Toto
import TournamentSettlement

# The management state as named integers, the input of SolverRules.decide.
Features := {}.{
	wins : Market.World, U8 -> I64
	wins = |world, id| world.wins.find_first(|v| v.id == id).map_ok(|v| v.wins.to_i64_wrap()).ok_or(0)

	# Whether the horse, with its current wins, may enter this race or a later one.
	has_remaining_race : Market.World, Chance.Horse -> Bool
	has_remaining_race = |world, h| {
		race = world.context.race.to_i64()
		Programme.schedule.any(|spec| spec.number >= race and Programme.eligible(spec, h.age.to_i64(), wins(world, h.id), False))
	}

	# This race's fee for every sound horse the seat can enter, at most two.
	entry_cost : Market.World, U8 -> Try(I64, Str)
	entry_cost = |world, seat| {
		spec = Programme.race_spec(world.context.race.to_i64()) ?? return Err("Invalid race")
		eligible = world.context.horses.count_if(|h| h.owner == Player(seat) and Programme.eligible(spec, h.age.to_i64(), wins(world, h.id), h.sick))
		Ok(spec.fee * eligible.min(2).to_i64_wrap())
	}

	of : Market.World, U8, U64 -> Try(List((Str, I64)), Str)
	of = |world, seat, order_pos| {
		c = world.context
		race = c.race.to_i64()
		me = c.players.get(seat.to_u64()) ?? return Err("Missing seat")
		row = Economy.debts.find_first_index(|d| d == me.debt) ?? return Err("Invalid debt")
		next_rate_bp = match (Economy.debts.get(row + 1), Economy.rents.get(row + 1), Economy.rents.get(row)) {
			(Ok(next_debt), Ok(next_rent), Ok(rent)) => (next_rent - rent) * 10000 // (next_debt - me.debt)
			_ => 0
		}
		fees = entry_cost(world, seat)?
		rivals = Chance.seats.keep_if(|p| p != seat and Chance.active(c, p))
		rival = |field| rivals.map(|p| c.players.get(p.to_u64()).map_ok(field).ok_or(0))
		max_rival_shares = rival(|p| p.shares).max() ?? 0
		stakes = Programme.schedule.keep_if(|spec| spec.number >= race).map(|spec| Toto.stake(spec.number).ok_or(0)).sum()
		flag = |b| if b { 1.I64 } else { 0 }
		owns = |k| flag(Market.owner_of_company(c.companies, k) == Player(seat))
		bond_face = world.lots.keep_if(|l| l.asset.kind == Bond and l.owner == Player(seat)).map(|l| l.asset.sale_price).sum()
		count = |owner, keep| c.horses.count_if(|h| h.owner == owner and !h.sick and keep(h)).to_i64_wrap()
		winner = |h| wins(world, h.id) >= 1
		maiden = |h| wins(world, h.id) == 0 and Programme.schedule.any(|spec| spec.number >= race and spec.wins == Maiden and Programme.eligible(spec, h.age.to_i64(), 0, False))
		mark = FinancialRaceEnd.marked(world, ExcludeJockeys).map_err(|e| Str.inspect(e))?
		wealth = |p| TournamentSettlement.value_at(mark.wealth_sixths, p)
		best_rival = rivals.map(wealth).max() ?? wealth(seat)
		Ok(
			[
				("race", race),
				("seat", seat.to_i64()),
				("order_pos", order_pos.to_i64_wrap()),
				("cash", me.cash),
				("debt", me.debt),
				("debt_row", row.to_i64_wrap()),
				("next_rate_bp", next_rate_bp),
				("entry_cost", fees),
				("cash_after_fee", me.cash - fees),
				("shares", me.shares),
				("max_rival_shares", max_rival_shares),
				("share_lead", me.shares - max_rival_shares),
				("pot", c.pot),
				("remaining_stakes", stakes),
				("stable", owns(Stable)),
				("insurer", owns(Insurer)),
				("trainer", owns(Trainer)),
				("bank", owns(PrivateBank)),
				("agency", owns(HorseAgency)),
				("jockeysvc", owns(JockeyService)),
				("bond_face", bond_face),
				("sound_3yo", count(Player(seat), |h| h.age == 3)),
				("sound_4yo", count(Player(seat), |h| h.age == 4)),
				("race10_eligible", count(Player(seat), winner)),
				("maiden_eligible", count(Player(seat), maiden)),
				("max_rival_race10_eligible", rivals.map(|p| count(Player(p), winner)).max() ?? 0),
				("rival_horses", c.horses.count_if(|h| rivals.any(|p| h.owner == Player(p))).to_i64_wrap()),
				("rival_debt", rival(|p| p.debt).sum()),
				("bank_3yo", count(Bank, |h| h.age == 3)),
				("bank_4yo", count(Bank, |h| h.age == 4)),
				("bank_winners", count(Bank, winner)),
				("gap", (wealth(seat) - best_rival) // 6),
				("rank", rivals.count_if(|p| wealth(p) > wealth(seat)).to_i64_wrap()),
			],
		)
	}
}

expect {
	opening = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? crash "opening"
	c = opening.context
	players = c.players.map_with_index(|p, i| if i == 0 { { ..p, cash: 9000, debt: 4000 } } else { p })
	world = { ..opening, context: { ..c, race: 2, players } }
	match Features.of(world, 0, 1) {
		Ok(f) => {
			value = |name| {
				(_, v) = f.find_first(|(n, _)| n == name) ?? return -1
				v
			}
			f.len() == 33 and value("order_pos") == 1 and value("debt_row") == 2 and value("next_rate_bp") == 1500 and
				value("entry_cost") == 200 and value("cash_after_fee") == 8800 and value("remaining_stakes") == 37000 and
					value("maiden_eligible") == 1 and value("bank_3yo") == 5 and value("rival_horses") == 2 and value("gap") == 5000 and value("rank") == 0
		}
		Err(_) => False
	}
}
