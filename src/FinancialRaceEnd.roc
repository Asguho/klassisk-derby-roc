import Board
import Chance
import Economy
import HorseData
import Ledger
import Market
import Programme
import Race
import Scoring
import Toto

FinancialRaceEnd := {}.{
	Bet : { seat : U8, color : Chance.Color, amount : I64 }
	Tip : { seat : U8, color : Chance.Color }
	Terms : { odds : I64, bets : List(Bet), toto_colors : List(Chance.Color), tips : List(Tip), jockey_rule : Ledger.PayoutRule, abandoned : [InterestAndCoupons, NoScheduledIncome] }
	Error : [InvalidWorld, MissingHorseValue, InvalidResult, InvalidBet, AlreadySettled, InvalidOwner, InvalidCount, InvalidRace, InvalidDebt, InvalidAmount, InvalidContext, OutOfRange, InvalidTransfer, InsufficientSyndicate, LiquidationRequired(U8, I64), BadHorse, InvalidHoldings, IllegalMove]

	Pending : { world : Market.World, remaining : List(Chance.Transfer), winner : [None, WonBy(U8)] }
	Progress : [Complete(Market.World), NeedSale(U8, I64, Pending)]

	runner_id : Race.Runner -> Try(U8, Error)
	runner_id = |r| {
		n = HorseData.all.find_first_index(|h| h == r.horse) ?? return Err(InvalidResult)
		Ok(n.to_u8_wrap())
	}

	scheduled : Market.World -> Try(List(Chance.Transfer), Error)
	scheduled = |w| {
		c = w.context
		var $payments = []
		for l in w.lots {
			if l.asset.kind == Bond {
				match l.owner {
					Player(p) => {
						$payments = $payments.concat(Ledger.coupon(p, l.asset.buy_price)?)
					}
					Bank => {}
					_ => return Err(InvalidWorld)
				}
			}
		}
		for p in Chance.seats {
			player = c.players.get(p.to_u64()) ?? return Err(InvalidWorld)
			if !player.eliminated {
				$payments = $payments.concat(Ledger.debt_interest(p, player.debt, c.companies.lender)?)
			}
		}
		Ok($payments)
	}

	# Pre-start cancellation has no winner, no marked win, and no stakes or
	# fees submitted yet. The historical record does not settle its scheduled
	# interest/coupon timing for the 2023 edition.
	cancel : Market.World, [InterestAndCoupons, NoScheduledIncome] -> Try(Progress, Error)
	cancel = |w, rule| {
		if !Chance.validate(w.context) {
			return Err(InvalidWorld)
		}
		if w.last_settled >= w.context.race {
			return Err(AlreadySettled)
		}
		payments = if rule == InterestAndCoupons {
			scheduled(w)?
		} else {
			[]
		}
		resume({ world: w, remaining: payments, winner: None })
	}

	prepare : Market.World, Race.State, Terms -> Try(Pending, Error)
	prepare = |w, r, t| prepare_in(w, r, t, Strict)

	prepare_in : Market.World, Race.State, Terms, [Strict, Multiplier(I64)] -> Try(Pending, Error)
	prepare_in = |w, r, t, outside| {
		c = w.context
		if !Chance.validate(c) {
			return Err(InvalidWorld)
		}
		if w.last_settled >= c.race {
			return Err(AlreadySettled)
		}
		if ![Won, Abandoned].contains(r.phase) {
			return Err(InvalidResult)
		}
		if r.runners.len() < 2 or r.runners.len() > 6 {
			return Err(InvalidResult)
		}
		if !r.runners.all(|a| r.runners.count_if(|b| b.horse.name == a.horse.name) == 1) {
			return Err(InvalidResult)
		}
		if t.bets.len() > 12 or !t.bets.all(|b| b.seat < 3 and [100, 200, 500, 1000].contains(b.amount) and t.bets.count_if(|other| other.seat == b.seat and b.amount == other.amount) == 1 and r.runners.any(|a| a.horse.color == b.color)) {
			return Err(InvalidBet)
		}
		if t.tips.len() > 5 or !t.tips.all(|z| z.seat < 3 and t.tips.count_if(|other| other.color == z.color) == 1) {
			return Err(InvalidBet)
		}
		var $payments = []
		var $winner = None
		var $tip_outcome = Cancelled
		if r.phase == Won {
			places = Race.placing(r)
			leading = places.first() ?? return Err(InvalidResult)
			if leading.pos < Board.goal(leading.horse.lane) {
				return Err(InvalidResult)
			}
			if t.odds < 0 or t.odds > 1000000 {
				return Err(InvalidResult)
			}
			match Race.finish_odds_in(places, outside) {
				Ok(n) => if n.to_i64_wrap() != t.odds {
					return Err(InvalidResult)
				}
				Err(_) => return Err(InvalidResult)
			}
			$winner = WonBy(runner_id(leading)?)
			for (i, a) in places.iter().with_index() {
				id = runner_id(a)?
				card = c.horses.find_first(|h| h.id == id) ?? return Err(InvalidWorld)
				seat = match card.owner {
					Player(p) => p
					_ => return Err(InvalidWorld)
				}
				$payments = $payments.concat(Ledger.prize(c.race.to_i64(), i.to_i64_wrap() + 1, seat, a.star, c.companies.jockey, t.jockey_rule)?)
			}
			color = leading.horse.color
			stakes = Chance.seats.map(|p| t.bets.keep_if(|b| b.seat == p and b.color == color).map(|b| b.amount).sum())
			$payments = $payments.concat(Ledger.pay_bets(c.race.to_i64(), stakes, t.toto_colors.contains(color), t.odds)?)
			$tip_outcome = Winner(color, t.odds)
		} else {
			if !Race.active(r).is_empty() {
				return Err(InvalidResult)
			}
			for b in t.bets {
				$payments = $payments.concat(Chance.transfer(Bank, Player(b.seat), b.amount))
			}
		}
		for tip in t.tips {
			$payments = $payments.concat(Chance.close_tip(c, tip.seat, tip.color, $tip_outcome)?)
		}
		if r.phase == Won or t.abandoned == InterestAndCoupons {
			$payments = $payments.concat(scheduled(w)?)
		}
		Ok({ world: w, remaining: $payments, winner: $winner })
	}

	finish : Pending -> Try(Market.World, Error)
	finish = |pending| {
		w = pending.world
		var $c = w.context
		var $wins = w.wins
		match pending.winner {
			WonBy(id) => {
				tally = $wins.find_first(|h| h.id == id) ?? return Err(InvalidWorld)
				if tally.wins > 10 {
					return Err(InvalidWorld)
				}
				card = HorseData.all.get(id.to_u64()) ?? return Err(InvalidWorld)
				price = HorseData.value(card, tally.wins + 1).map_err(|_| MissingHorseValue)?
				$wins = $wins.map(
					|h| if h.id == id {
						{ ..h, wins: h.wins + 1 }
					} else {
						h
					},
				)
				$c = {
					..$c,
					horses: $c.horses.map(
						|h| if h.id == id {
							{ ..h, value: price.to_i64_wrap(), buy_price: price.to_i64_wrap() }
						} else {
							h
						},
					),
				}
			}
			None => {}
		}
		$c = { ..$c, players: $c.players.map(|p| { ..p, insured: False }), horses: $c.horses.map(|h| { ..h, in_race: False }) }
		Ok({ ..w, context: $c, wins: $wins, last_settled: $c.race })
	}

	# Process transfers in order. Keep a resumable position if mandatory
	# payment requires a strategic choice about which title to liquidate.
	resume : Pending -> Try(Progress, Error)
	resume = |pending| {
		var $w = pending.world
		for (i, payment) in pending.remaining.iter().with_index() {
			batch : Chance.Settlement
			batch = { state: $w.context, bank_delta: $w.bank_delta, escrow_delta: { p0: 0, p1: 0, p2: 0 }, ledger: [] }
			match Chance.post(batch, payment) {
				Err(LiquidationRequired(seat, _)) => {
					$w = Market.credit_limit($w, seat)?
					if Market.forced_sales($w, seat)?.is_empty() {
						$w = Market.eliminate($w, seat)?
					} else {
						player = $w.context.players.get(seat.to_u64()) ?? return Err(InvalidWorld)
						remaining = pending.remaining.drop_first(i)
						return Ok(NeedSale(seat, payment.amount - player.cash, { ..pending, world: $w, remaining }))
					}
				}
				Err(err) => return Err(err)
				Ok(s) => {
					$w = { ..$w, context: s.state, bank_delta: s.bank_delta }
				}
			}
		}
		Ok(Complete(finish({ ..pending, world: $w })?))
	}

	sell : Progress, U64 -> Try(Progress, Error)
	sell = |progress, slot| match progress {
		NeedSale(seat, _, p) => {
			w = Market.force_sell(p.world, seat, slot)?
			resume({ ..p, world: w })
		}
		_ => Err(IllegalMove)
	}

	settle : Market.World, Race.State, Terms -> Try(Market.World, Error)
	settle = |world, race, terms| match resume(prepare(world, race, terms)?)? {
		Complete(w) => Ok(w)
		NeedSale(seat, due, _) => Err(LiquidationRequired(seat, due))
	}

	# Begin the next between-races cycle. Sickness survives until that race's
	# starts have been selected, so it still prohibits entry and sale.
	next_race : Market.World -> Try(Market.World, Error)
	next_race = |w| {
		if w.last_settled != w.context.race or w.context.race >= 10 {
			return Err(InvalidResult)
		}
		Ok({ ..w, context: { ..w.context, race: w.context.race + 1 } })
	}

	# Compute official component candidates independently of cash: company
	# face, bond face and current horse value. Settled jockey resale is an
	# explicit variant because historic final valuation omits jockeys.
	score_with : Market.World, [ExcludeJockeys, CountJockeys] -> Try(Scoring.Score, Error)
	score_with = |w, rule| {
		if w.last_settled != 10 or w.context.race != 10 {
			return Err(InvalidResult)
		}
		marked(w, rule)
	}

	# Mark-to-liquidation for an explicitly approximate midgame policy.
	# This snapshot assumes immediate Toto liquidation; future values differ.
	marked : Market.World, [ExcludeJockeys, CountJockeys] -> Try(Scoring.Score, Error)
	marked = |w, rule| {
		var $base = []
		var $shares = []
		for seat in Chance.seats {
			ph = Market.phase(w, seat, [])?
			horse_value = w.context.horses.keep_if(|h| h.owner == Player(seat)).map(|h| h.value).sum()
			companies = Market.companies.keep_if(|k| Market.owner_of_company(w.context.companies, k) == Player(seat)).map(Economy.company_price).sum()
			bonds = ph.assets.keep_if(|a| a.kind == Bond and a.stock == Owned).map(|a| a.sale_price).sum()
			jockey = if rule == CountJockeys {
				ph.assets.keep_if(|a| a.kind == Jockey and a.stock == Owned).map(|a| a.sale_price).sum()
			} else {
				0
			}
			n = Scoring.net({ cash: ph.cash, horses: horse_value, companies: companies + jockey, bonds, debt: ph.debt })?
			$base = $base.append(n)
			$shares = $shares.append(ph.assets.count_if(|a| a.kind == Share and a.stock == Owned).to_i64_wrap())
		}
		match ($base, $shares) {
			([p0, p1, p2], [s0, s1, s2]) => {
				original = Scoring.terminal({ p0, p1, p2 }, w.context.pot, { p0: s0, p1: s1, p2: s2 })?
				mask = Scoring.mask(w.context.players.map(|p| !p.eliminated))
				Ok(Scoring.survivors(original, mask)?)
			}
			_ => Err(InvalidWorld)
		}
	}

	score : Market.World -> Try(Scoring.Score, Error)
	score = |w| score_with(w, ExcludeJockeys)
}

fixture_world = || Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? crash "broken opening fixture"

fixture_result = || {
	horses = HorseData.all.take_first(3).map(Race.runner)
	r = Race.start(horses) ?? crash "invalid fixture lineup"
	placed = horses.map_with_index(
		|h, i| {
			..h,
			pos: if i == 0 {
				32
			} else if i == 1 {
				30
			} else {
				26
			},
		},
	)
	{ ..r, phase: Won, runners: placed }
}

fixture_terms : FinancialRaceEnd.Terms
fixture_terms = { odds: 10, bets: [], tips: [], toto_colors: [Blue], jockey_rule: ServicePaidByBank, abandoned: InterestAndCoupons }

expect {
	w = fixture_world()
	c = w.context
	prepaid = c.players.map_with_index(
		|p, i| {
			..p,
			cash: p.cash - (
				if i == 0 {
					500
				} else if i == 2 {
					200
				} else {
					0
				}
			),
		},
	)
	terms = { ..fixture_terms, bets: [{ seat: 0, color: Blue, amount: 500 }, { seat: 2, color: Blue, amount: 200 }] }
	race = fixture_result()
	match FinancialRaceEnd.settle({ ..w, context: { ..c, players: prepaid } }, race, terms) {
		Err(_) => False
		Ok(after) => after.context.players.map(|p| p.cash) == [7800, 2800, 4200]
			and after.context.pot == 10000 and after.wins.first() == Ok({ id: 0, wins: 1 })
			and after.context.horses.first().map_ok(|h| h.value) == Ok(4000)
			and FinancialRaceEnd.settle(after, race, terms) == Err(AlreadySettled)
	}
}
expect {
	w = fixture_world()
	c = w.context
	# Seat 1 has exhausted its credit. Its 1000 prize can already be spent
	# when the later 11000 interest invoice requires selling the trainer.
	p = c.players.map_with_index(
		|a, i| if i == 1 {
			{ ..a, cash: 0, debt: 100000 }
		} else {
			a
		},
	)
	world = { ..w, context: { ..c, players: p, companies: { ..c.companies, trainer: Player(1) } } }
	match FinancialRaceEnd.prepare(world, fixture_result(), fixture_terms) {
		Err(_) => False
		Ok(todo) => match FinancialRaceEnd.resume(todo) {
			Ok(NeedSale(1, 10000, _)) => match FinancialRaceEnd.sell(FinancialRaceEnd.resume(todo) ?? crash "fixture", 23) {
				Ok(Complete(saved)) => saved.context.companies.trainer == Bank and saved.context.players.get(1).map_ok(|a| a.cash) == Ok(0)
				_ => False
			}
			_ => False
		}
	}
}
expect {
	w = fixture_world()
	final = { ..w, last_settled: 10, context: { ..w.context, race: 10 } }
	match FinancialRaceEnd.score(final) {
		Ok(s) => s.utility_sixths == { p0: 2, p1: 2, p2: 2 } and s.wealth_sixths == { p0: 12000, p1: 12000, p2: 12000 }
		Err(_) => False
	}
}
expect {
	w = fixture_world()
	bad = { ..fixture_terms, bets: [{ seat: 1, color: White, amount: 100 }, { seat: 1, color: Blue, amount: 100 }] }
	FinancialRaceEnd.settle(w, fixture_result(), bad) == Err(InvalidBet)
}

expect match FinancialRaceEnd.cancel(fixture_world(), InterestAndCoupons) {
	Ok(Complete(w)) => w.context.players.map(|p| p.cash) == [1800, 1800, 1800] and w.wins.all(|v| v.wins == 0) and w.last_settled == 1
	_ => False
}

expect {
	r = fixture_result()
	places = r.runners.map_with_index(
		|horse, i| if i == 0 {
			horse
		} else {
			{ ..horse, status: Lame }
		},
	)
	race = { ..r, runners: places }
	# Stakes were collected at entry. A sole winner still earns its race prize.
	bet = { ..fixture_terms, odds: 0, bets: [{ seat: 1, color: Blue, amount: 100 }] }
	w = fixture_world()
	actual = FinancialRaceEnd.settle(w, race, bet)
	actual.is_ok() and actual == FinancialRaceEnd.settle(w, race, { ..bet, bets: [], toto_colors: [] })
		and actual.map_ok(|end| end.context.pot) == Ok(w.context.pot)
		and actual.map_ok(|end| end.wins.first()) == Ok(Ok({ id: 0, wins: 1 }))
		and FinancialRaceEnd.settle(w, race, { ..bet, odds: 1 }) == Err(InvalidResult)
}

# The failed bill is wholly unpaid. A preceding credit, proceeds from the
# last forced sale, and later unrelated transfers each appear exactly once.
expect {
	check = |_| {
		w = fixture_world()
		c = w.context
		ps = c.players.update(0, |p| { ..p, cash: 100, debt: 90000 }) ?? return False
		hs = c.horses.map(|h| { ..h, in_race: h.owner == Player(0) })
		open = { ..w, context: { ..c, players: ps, horses: hs } }
		transfers = Chance.transfer(Bank, Player(1), 100).concat(Chance.transfer(Player(0), Player(1), 50000)).concat(Chance.transfer(Bank, Player(2), 1500)).concat(Chance.transfer(Player(1), Player(0), 400))
		pending = FinancialRaceEnd.resume({ world: open, remaining: transfers, winner: None }) ?? return False
		before = match pending {
			NeedSale(0, 39900, bill) => bill.world
			_ => return False
		}
		if Market.forced_sales(before, 0) != Ok([0]) or Market.live_forced_sales(before, 0) != Ok([]) {
			return False
		}
		if Market.live_force_sell(before, 0, 0) != Err(IllegalMove) or Market.eliminate(before, 0).is_ok() {
			return False
		}
		player = before.context.players.first() ?? return False
		if player.cash != 10100 or player.debt != 100000 or before.bank_delta != -10100 {
			return False
		}
		written = FinancialRaceEnd.sell(pending, 0) ?? return False
		after = match written {
			Complete(v) => v
			_ => return False
		}
		phase = Market.phase(after, 0, []) ?? return False
		if !Economy.legal(phase).is_empty() or Market.act(after, 0, [], Borrow).is_ok() {
			return False
		}
		advanced = FinancialRaceEnd.next_race(after) ?? return False
		after.bank_delta == -13600 and after.context.players.map(|p| p.cash) == [12100, 2100, 3500] and
			after.context.players.map(|p| p.debt) == [100000, 2000, 2000] and !Chance.active(advanced.context, 0) and
				after.context.horses.find_first(|h| h.id == 0).map_ok(|h| (h.owner, h.in_race)) == Ok((Bank, False))
	}
	check({})
}

# A private-bank owner sells the title before obtaining emergency credit.
# Once the invoice can be paid the player continues with its remaining cash.
expect {
	check = |_| {
		w = fixture_world()
		c = w.context
		ps = c.players.update(0, |p| { ..p, cash: 0, debt: 0 }) ?? return False
		horses = c.horses.map(
			|h| if h.owner == Player(0) {
				{ ..h, owner: Bank }
			} else {
				h
			},
		)
		hold = { ..w, context: { ..c, players: ps, horses, companies: { ..c.companies, lender: Player(0) } } }
		state = FinancialRaceEnd.resume({ world: hold, remaining: Chance.transfer(Player(0), Player(1), 30000), winner: None }) ?? return False
		match state {
			NeedSale(0, 30000, bill) => {
				if bill.world.bank_delta != 0 {
					return False
				}
				slots = Market.forced_sales(bill.world, 0) ?? return False
				if slots.len() != 1 {
					return False
				}
				sale = FinancialRaceEnd.sell(state, slots.first() ?? return False) ?? return False
				match sale {
					Complete(k) => Chance.active(k.context, 0) and k.context.players.first().map_ok(|p| (p.cash, p.debt)) == Ok((3000, 8000)) and k.context.companies.lender == Bank
					_ => False
				}
			}
			_ => False
		}
	}
	check({})
}

# A sick title cannot be sold. Return it to the bank on exit with its
# condition intact. No-survivor default is an explicit unresolved terminal.
expect {
	check = |_| {
		w = fixture_world()
		c = w.context
		ps = c.players.map(|p| { ..p, cash: 0, debt: 100000 })
		hs = c.horses.map(|h| { ..h, sick: h.owner != Bank })
		state = { ..w, last_settled: 9, context: { ..c, race: 10, players: ps, horses: hs } }
		match FinancialRaceEnd.cancel(state, InterestAndCoupons) {
			Ok(Complete(k)) => k.context.players.all(|p| p.eliminated) and k.context.horses.all(|h| h.owner == Bank) and
				k.context.horses.count_if(|h| h.sick) == 3 and FinancialRaceEnd.score(k) == Err(InvalidResult)
			_ => False
		}
	}
	check({})
}

# Frozen bankrupt wealth cannot beat a poorer solvent survivor.
expect {
	check = |_| {
		w = fixture_world()
		c = w.context
		players = c.players.map_with_index(
			|p, i| {
				..p,
				cash: if i == 2 {
					1000
				} else {
					10000
				},
				debt: 100000,
			},
		)
		hs = c.horses.map(|h| { ..h, owner: Bank })
		start = { ..w, last_settled: 9, context: { ..c, race: 10, players, horses: hs } }
		remaining = Chance.transfer(Player(0), Bank, 11000).concat(Chance.transfer(Player(1), Bank, 11000))
		end = match FinancialRaceEnd.resume({ world: start, remaining, winner: None }) {
			Ok(Complete(done)) => done
			_ => return False
		}
		score = FinancialRaceEnd.score(end) ?? return False
		score.eligible_mask == 4 and score.utility_sixths == { p0: 0, p1: 0, p2: 6 } and
			score.wealth_sixths == { p0: -540000, p1: -540000, p2: -594000 } and
				FinancialRaceEnd.scheduled(end) == Ok(Chance.transfer(Player(2), Bank, 11000))
	}
	check({})
}
