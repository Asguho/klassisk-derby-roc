import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.HorseData
import engine.Market
import engine.Programme
import RaceRatings
import engine.Toto
import engine.TournamentSettlement

# Features of a between-turns management state, seen from one seat. The
# blocks are the seat itself, then the next and the previous seat clockwise,
# then the race-wide values. `remaining` is the suffix of this race's turn
# order that still has to manage (empty after the last manager).
StateFeatures := {}.{
	seat_names : List(Str)
	seat_names = ["active", "cash", "debt", "debt_row", "rent", "shares", "wealth", "lead_now", "bond_face", "company_face", "jockeysvc", "stable", "insurer", "trainer", "bank", "agency", "star", "horses", "horse_value", "age2", "age3", "age4", "age5", "winners", "wins", "sick", "e2", "e3", "e4", "e5", "e6", "e7", "e8", "e9", "e10", "entry_fee", "to_act", "cur_best", "cur_top2", "r10_best", "r10_top2", "race_chance", "r10_chance", "lead_if_win", "expected_lead", "turn_pos", "top_two_lead", "toto_fraction"]

	global_names : List(Str)
	global_names = ["race", "remaining", "active_seats", "pot", "stakes_left", "shares_out", "bank_age3", "bank_age4", "bank_winners", "bank_stars", "gap", "rank"]

	# Per horse: who owns it seen from this seat (0 bank, 1 me, 2 next, 3 previous) and its wins.
	horse_names : List(Str)
	horse_names = HorseData.all.map_with_index(|_, i| ["h${i.to_str()}_owner", "h${i.to_str()}_wins"]).join_map(|x| x)

	names : List(Str)
	names = ["me", "nx", "pv"].join_map(|p| seat_names.map(|n| "${p}_${n}")).concat(global_names).concat(horse_names)

	# Total movement over the twelve programme rounds, a static speed proxy.
	strength : U8 -> I64
	strength = |id| (HorseData.all.get(id.to_u64()) ?? return 0).program.sum().to_i64_wrap()

	top : List(I64), U64 -> I64
	top = |xs, n| xs.sort_with(|a, b| if a > b { Before } else if a < b { After } else { Same }).take_first(n).sum()

	flag : Bool -> I64
	flag = |b| if b { 1 } else { 0 }

	wins_of : Market.World, U8 -> I64
	wins_of = |world, id| world.wins.find_first(|v| v.id == id).map_ok(|v| v.wins.to_i64_wrap()).ok_or(0)

	Shared : { blocks : List(List(I64)), global : List(I64), wealth : List(I64), active : List(Bool), owners : List(I64), wins : List(I64) }

	# Everything that does not depend on the point of view, computed once per state.
	# `order` is this race's whole turn order, `remaining` its suffix still to manage.
	shared : Market.World, List(U8), List(U8) -> Try(Shared, Str)
	shared = |world, order, remaining| {
		c = world.context
		race = c.race.to_i64()
		mark = FinancialRaceEnd.marked(world, ExcludeJockeys).map_err(|e| Str.inspect(e))?
		current = Programme.race_spec(race) ?? return Err("Invalid race")
		var $blocks = []
		var $wealth = []
		var $active = []
		for seat in Chance.seats {
			p = c.players.get(seat.to_u64()) ?? return Err("Missing seat")
			me = Player(seat)
			active = Chance.active(c, seat)
			row = Economy.debts.find_first_index(|d| d == p.debt) ?? return Err("Invalid debt")
			rent = Economy.rents.get(row) ?? 0
			owns = |k| Market.owner_of_company(c.companies, k) == me
			company_face = Market.companies.keep_if(owns).map(Economy.company_price).sum()
			bond_face = world.lots.keep_if(|l| l.asset.kind == Bond and l.owner == me).map(|l| l.asset.sale_price).sum()
			star = world.lots.any(|l| l.asset.kind == Jockey and l.owner == me)
			own = c.horses.keep_if(|h| h.owner == me)
			sound = own.keep_if(|h| !h.sick)
			age = |a| sound.count_if(|h| h.age.to_i64() == a).to_i64_wrap()
			eligible = |n| match Programme.race_spec(n) {
				Ok(spec) if n >= race => own.count_if(|h| Programme.eligible(spec, h.age.to_i64(), wins_of(world, h.id), h.sick and n == race)).to_i64_wrap()
				_ => 0
			}
			entry = current.fee * own.count_if(|h| Programme.eligible(current, h.age.to_i64(), wins_of(world, h.id), h.sick)).min(2).to_i64_wrap()
			to_act = remaining.find_first_index(|s| s == seat).map_ok(|i| i.to_i64_wrap()).ok_or(-1)
			wealth = TournamentSettlement.value_at(mark.wealth_sixths, seat) // 6
			block = [
				flag(active),
				p.cash,
				p.debt,
				row.to_i64_wrap(),
				rent,
				p.shares,
				wealth,
				TournamentSettlement.value_at(mark.utility_sixths, seat),
				bond_face,
				company_face,
				flag(owns(JockeyService)),
				flag(owns(Stable)),
				flag(owns(Insurer)),
				flag(owns(Trainer)),
				flag(owns(PrivateBank)),
				flag(owns(HorseAgency)),
				flag(star),
				own.len().to_i64_wrap(),
				own.map(|h| h.value).sum(),
				age(2),
				age(3),
				age(4),
				age(5),
				own.count_if(|h| wins_of(world, h.id) > 0).to_i64_wrap(),
				own.map(|h| wins_of(world, h.id)).sum(),
				own.count_if(|h| h.sick).to_i64_wrap(),
			].concat([2, 3, 4, 5, 6, 7, 8, 9, 10].map(eligible)).concat([entry, to_act])
			cur = own.keep_if(|h| Programme.eligible(current, h.age.to_i64(), wins_of(world, h.id), h.sick)).map(|h| strength(h.id))
			final = own.keep_if(|h| wins_of(world, h.id) > 0).map(|h| strength(h.id))
			block_all = block.concat([top(cur, 1), top(cur, 2), top(final, 1), top(final, 2)])
			$blocks = $blocks.append(block_all)
			$wealth = $wealth.append(wealth)
			$active = $active.append(active)
		}
		# Each seat enters its lowest-numbered eligible horses it can pay for, at most two, as the engine's default entry does.
		runners = |n, sick_counts| {
			spec = Programme.race_spec(n) ?? return []
			Chance.seats.join_map(
				|seat| {
					cash = (c.players.get(seat.to_u64()) ?? return []).cash
					fits = (if spec.fee > 0 { cash // spec.fee } else { 2 }).max(0).min(2).to_u64_wrap()
					c.horses.keep_if(|h| h.owner == Player(seat) and Programme.eligible(spec, h.age.to_i64(), wins_of(world, h.id), h.sick and sick_counts))
						.sort_with(|a, b| if a.id < b.id { Before } else if a.id > b.id { After } else { Same })
						.take_first(fits)
						.map(|h| { seat, w: RaceRatings.weight(n, h.id, wins_of(world, h.id)) })
				},
			)
		}
		field = |rs| {
			total = rs.map(|r| r.w).sum()
			if rs.len() < 2 or total <= 0 {
				[0, 0, 0]
			} else {
				Chance.seats.map(|seat| rs.keep_if(|r| r.seat == seat).map(|r| r.w).sum() / total)
			}
		}
		here = runners(race, True)
		chance = field(here)
		final = field(runners(10, False))
		prize = current.prizes.first() ?? 0
		second = current.prizes.get(1) ?? 0
		lead = |wealth| {
			best = Chance.seats.keep_if(|seat| $active.get(seat.to_u64()) ?? False).map(|seat| wealth.get(seat.to_u64()) ?? 0).max() ?? 0
			leaders = Chance.seats.count_if(|seat| ($active.get(seat.to_u64()) ?? False) and wealth.get(seat.to_u64()) == Ok(best)).max(1).to_f64()
			Chance.seats.map(|seat| if ($active.get(seat.to_u64()) ?? False) and wealth.get(seat.to_u64()) == Ok(best) { 1 / leaders } else { 0 })
		}
		now = lead($wealth)
		paid = |amounts| $wealth.map_with_index(|x, i| x + (amounts.get(i) ?? 0))
		scenario = Chance.seats.map(|w| lead(paid(Chance.seats.map(|s| if s == w { prize } else { 0 }))))
		nobody = 1 - chance.sum()
		expected = Chance.seats.map(
			|seat| {
				i = seat.to_u64()
				base = nobody * (now.get(i) ?? 0)
				base + Chance.seats.map(|w| (chance.get(w.to_u64()) ?? 0) * ((scenario.get(w.to_u64()) ?? []).get(i) ?? 0)).sum()
			},
		)
		# Who leads after the first two prizes, over Plackett-Luce first and second places.
		total_w = here.map(|r| r.w).sum()
		var $placed = [0.F64, 0, 0]
		var $mass = 0.F64
		if here.len() >= 2 and total_w > 0 {
			for (a, first) in here.iter().with_index() {
				for (b, runner_up) in here.iter().with_index() {
					if a != b {
						prob = first.w / total_w * runner_up.w / (total_w - first.w)
						amounts = Chance.seats.map(|s| (if s == first.seat { prize } else { 0 }) + (if s == runner_up.seat { second } else { 0 }))
						l = lead(paid(amounts))
						$placed = $placed.map_with_index(|x, i| x + prob * (l.get(i) ?? 0))
						$mass = $mass + prob
					}
				}
			}
		}
		top_two = $placed.map_with_index(|x, i| x + (1 - $mass) * (now.get(i) ?? 0))
		toto = Toto.liquidate(c.pot, { p0: (c.players.get(0) ?? return Err("Missing seat")).shares, p1: (c.players.get(1) ?? return Err("Missing seat")).shares, p2: (c.players.get(2) ?? return Err("Missing seat")).shares })
		toto_fraction = Chance.seats.map(
			|seat| match toto {
				Ok(t) if c.pot > 0 => TournamentSettlement.value_at(t.cash_sixths, seat).to_f64() / (6 * c.pot.to_f64())
				_ => 0
			},
		)
		milli = |x| (x * 1000).to_i64_wrap()
		$blocks = $blocks.map_with_index(
			|b, i| b.concat([
				milli(chance.get(i) ?? 0),
				milli(final.get(i) ?? 0),
				milli((scenario.get(i) ?? []).get(i) ?? 0),
				milli(expected.get(i) ?? 0),
				order.find_first_index(|seat| seat.to_u64() == i).map_ok(|k| k.to_i64_wrap()).ok_or(-1),
				milli(top_two.get(i) ?? 0),
				milli(toto_fraction.get(i) ?? 0),
			]),
		)
		bank = c.horses.keep_if(|h| h.owner == Bank and !h.sick)
		global = [
			race,
			remaining.len().to_i64_wrap(),
			$active.count_if(|a| a).to_i64_wrap(),
			c.pot,
			Programme.schedule.keep_if(|spec| spec.number >= race).map(|spec| Toto.stake(spec.number).ok_or(0)).sum(),
			c.players.map(|p| p.shares).sum(),
			bank.count_if(|h| h.age == 3).to_i64_wrap(),
			bank.count_if(|h| h.age == 4).to_i64_wrap(),
			bank.count_if(|h| wins_of(world, h.id) > 0).to_i64_wrap(),
			world.lots.count_if(|l| l.asset.kind == Jockey and l.owner == Bank).to_i64_wrap(),
		]
		owners = c.horses.map(
			|h| match h.owner {
				Player(p) => p.to_i64()
				_ => -1
			},
		)
		Ok({ blocks: $blocks, global, wealth: $wealth, active: $active, owners, wins: c.horses.map(|h| wins_of(world, h.id)) })
	}

	of : Shared, U8 -> List(F64)
	of = |s, seat| {
		at = |i| (seat.to_u64() + i) % 3
		mine = s.wealth.get(seat.to_u64()) ?? 0
		rivals = [at(1), at(2)].keep_if(|i| s.active.get(i) ?? False).map(|i| s.wealth.get(i) ?? 0)
		gap = mine - (rivals.max() ?? mine)
		rank = rivals.count_if(|w| w > mine).to_i64_wrap()
		relative = |o| if o < 0 { 0 } else { ((o - seat.to_i64() + 3) % 3) + 1 }
		horses = s.owners.map_with_index(|o, i| [relative(o), s.wins.get(i) ?? 0]).join_map(|x| x)
		[0, 1, 2].join_map(|i| s.blocks.get(at(i)) ?? []).concat(s.global).concat([gap, rank]).concat(horses).map(I64.to_f64)
	}
}

expect {
	opening = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? crash "opening"
	world = { ..opening, context: { ..opening.context, race: 2 } }
	match StateFeatures.shared(world, [0, 1, 2], [1, 2]) {
		Ok(s) => {
			f = StateFeatures.of(s, 1)
			at = |name| f.get(StateFeatures.names.find_first_index(|n| n == name) ?? 999) ?? -99
			f.len() == StateFeatures.names.len() and at("me_to_act") == 0 and at("nx_to_act") == 1 and at("pv_to_act") == -1 and at("remaining") == 2 and at("race") == 2 and at("me_horses") == 1 and at("me_turn_pos") == 1 and at("pv_turn_pos") == 0
		}
		Err(_) => False
	}
}
