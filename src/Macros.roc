import Chance
import Checklist
import Economy
import Features
import Market

# Concrete management plans: a first action F, then the standard second step S.
# S depends only on the world after F, so a policy needs no memory between stages.
Macros := {}.{
	Plan : { name : Str, actions : List(Economy.Action) }
	First : [Pass, Use(Economy.Action), Inapplicable]

	names : List(Str)
	names = ["pass", "checklist", "repay", "share_reserve", "share_control", "h3", "h4", "borrow_h", "winner", "fee_company", "bank", "bond", "sell_idle", "sell_share", "company", "borrow_company"]

	asset_is : Economy.Phase, U64, (Economy.Asset -> Bool) -> Bool
	asset_is = |phase, slot, keep| phase.assets.get(slot).map_ok(keep).ok_or(False)

	cash_after : Economy.Phase, Economy.Action -> I64
	cash_after = |phase, a| Economy.apply(phase, a).map_ok(|next| next.cash).ok_or(-1)

	# The first legal purchase of an asset satisfying `keep`, in slot order.
	buy : Economy.Phase, (Economy.Asset -> Bool) -> Try(Economy.Action, [NotFound])
	buy = |phase, keep| Economy.legal(phase).find_first(
		|a| match a {
			Buy(slot) => asset_is(phase, slot, keep)
			_ => False
		},
	)

	share_buy : Economy.Phase -> Try(Economy.Action, [NotFound])
	share_buy = |phase| buy(phase, |x| x.kind == Share)

	# Repay to the lowest row that keeps 2,000 cash.
	repay : Economy.Phase -> Try(Economy.Action, [NotFound])
	repay = |phase| Economy.legal(phase).find_first(
		|a| match a {
			RepayTo(row) => phase.cash - (phase.debt - row) >= 2000
			_ => False
		},
	)

	# The first horse in `order` that is `wanted` and can be bought keeping `reserve`.
	ordered_buy : Market.World, Economy.Phase, List(U64), (Chance.Horse -> Bool), I64 -> Try(Economy.Action, [NotFound])
	ordered_buy = |world, phase, order, wanted, reserve| {
		for id in order {
			for (slot, lot) in world.lots.iter().with_index() {
				match lot.horse {
					HorseId(h) if h.to_u64() == id and world.context.horses.any(|x| x.id == h and wanted(x)) and cash_after(phase, Buy(slot)) >= reserve => return Ok(Buy(slot))
					_ => {}
				}
			}
		}
		Err(NotFound)
	}

	age_buy : Market.World, U8, Economy.Phase, List(U64), U8, I64 -> Try(Economy.Action, [NotFound])
	age_buy = |world, seat, phase, order, age, reserve| {
		if world.context.horses.any(|h| h.owner == Player(seat) and h.age == age and !h.sick) {
			return Err(NotFound)
		}
		ordered_buy(world, phase, order, |h| h.age == age, reserve)
	}

	# A classic cover horse: a 3yo through race 6 keeping 1,000, else a 4yo
	# through race 8 keeping 1,500, for a stable without a sound one of that age.
	cover : Market.World, U8, Economy.Phase, List(U64) -> Try(Economy.Action, [NotFound])
	cover = |world, seat, phase, order| {
		race = world.context.race
		three = if race <= 6 {
			age_buy(world, seat, phase, order, 3, 1000)
		} else {
			Err(NotFound)
		}
		match three {
			Ok(a) => Ok(a)
			Err(_) if race <= 8 => age_buy(world, seat, phase, order, 4, 1500)
			Err(_) => Err(NotFound)
		}
	}

	# The Trainer, else the Stable.
	company : Economy.Phase -> Try(Economy.Action, [NotFound])
	company = |phase| match buy(phase, |x| x.kind == Company(Trainer)) {
		Ok(a) => Ok(a)
		Err(_) => buy(phase, |x| x.kind == Company(Stable))
	}

	# The phase before this turn's loan, which is exactly one ladder step.
	before_loan : Economy.Phase -> Try(Economy.Phase, [NotFound])
	before_loan = |phase| {
		row = Economy.debts.find_first_index(|d| d == phase.debt) ?? return Err(NotFound)
		if row == 0 {
			return Err(NotFound)
		}
		previous = Economy.debts.get(row - 1) ?? return Err(NotFound)
		loan = phase.debt - previous
		Ok({ ..phase, cash: phase.cash - loan, debt: previous, bank_change: phase.bank_change + loan, used: phase.used.keep_if(|c| c != Borrowing) })
	}

	# Whether this turn's loan is what makes a cover horse affordable.
	loan_buys_cover : Market.World, U8, Economy.Phase, List(U64) -> Bool
	loan_buys_cover = |world, seat, borrowed, order| match before_loan(borrowed) {
		Ok(before) => cover(world, seat, before, order).is_err() and cover(world, seat, borrowed, order).is_ok()
		Err(_) => False
	}

	## S: after a loan that did not pay for a cover horse, the Trainer, else
	## the Stable; otherwise a cover horse, else the first share, else repay
	## keeping 2,000. After a sale S buys no share, so a share sale is never
	## undone by a rebuy.
	second : Market.World, U8, Economy.Phase, List(U64) -> Try(Economy.Action, [NotFound])
	second = |world, seat, phase, order| {
		if phase.used.contains(Borrowing) and !loan_buys_cover(world, seat, phase, order) {
			match company(phase) {
				Ok(a) => return Ok(a)
				Err(_) => {}
			}
		}
		match cover(world, seat, phase, order) {
			Ok(a) => Ok(a)
			Err(_) if phase.used.contains(Selling) => repay(phase)
			Err(_) => shares_default(phase)
		}
	}

	## Action `a` from the start of a turn, then S.
	complete : Market.World, U8, Economy.Phase, List(U64), Economy.Action -> Try(List(Economy.Action), Str)
	complete = |world, seat, phase, order, a| {
		next = Market.act(world, seat, phase.used, a) ?? return Err("Rejected macro action")
		after = Market.phase(next.world, seat, next.used) ?? return Err("Invalid management inventory")
		Ok(
			match second(next.world, seat, after, order) {
				Ok(b) => [a, b]
				Err(_) => [a]
			},
		)
	}

	# The Shares policy's management rule: the first share, else repay keeping 2,000.
	shares_default : Economy.Phase -> Try(Economy.Action, [NotFound])
	shares_default = |phase| match share_buy(phase) {
		Ok(a) => Ok(a)
		Err(_) => repay(phase)
	}

	shares_of : Market.World, U8 -> I64
	shares_of = |world, seat| world.context.players.get(seat.to_u64()).map_ok(|p| p.shares).ok_or(0)

	max_rival_shares : Market.World, U8 -> I64
	max_rival_shares = |world, seat| Chance.seats.keep_if(|p| p != seat).map(|p| shares_of(world, p)).max() ?? 0

	# The legal action satisfying `keep` that leaves the most cash: the
	# cheapest purchase or the dearest sale. The first in menu order wins a tie.
	richest : Economy.Phase, (Economy.Action -> Bool) -> Try(Economy.Action, [NotFound])
	richest = |phase, keep| {
		var $best = Err(NotFound)
		var $cash = 0
		for a in Economy.legal(phase).keep_if(keep) {
			cash = cash_after(phase, a)
			if $best.is_err() or cash > $cash {
				$best = Ok(a)
				$cash = cash
			}
		}
		$best
	}

	## The first action of macro `name`.
	first : Market.World, U8, Economy.Phase, List(U64), Str -> Try(First, Str)
	first = |world, seat, phase, order, name| {
		use_if = |found, keep| match found {
			Ok(a) if keep(a) => Use(a)
			_ => Inapplicable
		}
		use = |found| use_if(found, |_| True)
		race = world.context.race
		match name {
			"pass" => Ok(Pass)
			"checklist" => {
				legal = Economy.legal(phase)
				match Checklist.manage(world, seat, phase, legal)? {
					Use(i) => legal.get(i - 1).map_ok(|a| Use(a)).map_err(|_| "Invalid checklist index")
					Default => Ok(
						match shares_default(phase) {
							Ok(a) => Use(a)
							Err(_) => Pass
						},
					)
				}
			}
			"repay" => Ok(use(repay(phase)))
			"share_reserve" => {
				fees = Features.entry_cost(world, seat)?
				Ok(use_if(share_buy(phase), |a| cash_after(phase, a) >= fees))
			}
			"share_control" => Ok(use_if(share_buy(phase), |_| shares_of(world, seat) + 1 >= max_rival_shares(world, seat)))
			"h3" if race <= 6 => Ok(use(age_buy(world, seat, phase, order, 3, 1000)))
			"h4" if race <= 8 => Ok(use(age_buy(world, seat, phase, order, 4, 1500)))
			"h3" | "h4" => Ok(Inapplicable)
			"borrow_h" => {
				borrowed = Economy.apply(phase, Borrow) ?? return Ok(Inapplicable)
				Ok(
					if loan_buys_cover(world, seat, borrowed, order) {
						Use(Borrow)
					} else {
						Inapplicable
					},
				)
			}
			"borrow_company" => {
				borrowed = Economy.apply(phase, Borrow) ?? return Ok(Inapplicable)
				Ok(
					if !loan_buys_cover(world, seat, borrowed, order) and company(borrowed).is_ok() {
						Use(Borrow)
					} else {
						Inapplicable
					},
				)
			}
			"company" => Ok(use(company(phase)))
			"winner" => {
				winner = |h| !h.sick and Features.wins(world, h.id) >= 1
				if world.context.horses.any(|h| h.owner == Player(seat) and winner(h)) {
					return Ok(Inapplicable)
				}
				Ok(use(ordered_buy(world, phase, order, winner, 0)))
			}
			"fee_company" => {
				fee_company = |a| match a {
					Buy(slot) => asset_is(phase, slot, |x| [Company(Stable), Company(Insurer), Company(Trainer)].contains(x.kind))
					_ => False
				}
				Ok(use(richest(phase, fee_company)))
			}
			"bank" => Ok(use(buy(phase, |x| x.kind == Company(PrivateBank))))
			"bond" => Ok(use(buy(phase, |x| x.kind == Bond and x.sale_price == 25000)))
			"sell_idle" => {
				idle = |a| match a {
					Sell(slot) => match world.lots.get(slot).map_ok(|l| l.horse) {
						Ok(HorseId(id)) => world.context.horses.any(|h| h.id == id and !Features.has_remaining_race(world, h))
						_ => False
					}
					_ => False
				}
				Ok(use(richest(phase, idle)))
			}
			"sell_share" => {
				share_sale = |a| match a {
					Sell(slot) => asset_is(phase, slot, |x| x.kind == Share)
					_ => False
				}
				Ok(use_if(Economy.legal(phase).find_first(share_sale), |_| shares_of(world, seat) - 1 > max_rival_shares(world, seat)))
			}
			_ => Err("Unknown macro ${name}")
		}
	}

	## Every applicable macro from the start of a turn (`phase.used` empty).
	plans : Market.World, U8, Economy.Phase, List(U64) -> Try(List(Plan), Str)
	plans = |world, seat, phase, order| {
		var $out = []
		for name in names {
			match first(world, seat, phase, order, name)? {
				Pass => {
					$out = $out.append({ name, actions: [] })
				}
				Use(a) => {
					$out = $out.append({ name, actions: complete(world, seat, phase, order, a)? })
				}
				Inapplicable => {}
			}
		}
		Ok($out)
	}
}

# Seat 0 at `race` with the given finances, owning exactly the horses in
# `mine`; horses in `won` have one win. Rivals keep their opening horses.
example : U8, I64, I64, I64, List(U8), List(U8) -> Try(Market.World, Market.Error)
example = |race, cash, debt, shares, mine, won| {
	opening = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? return Err(InvalidWorld)
	c = opening.context
	horses = c.horses.map(
		|h| {
			..h,
			owner: if mine.contains(h.id) {
				Player(0)
			} else if h.owner == Player(0) {
				Bank
			} else {
				h.owner
			},
			value: if won.contains(h.id) {
				2 * h.value
			} else {
				h.value
			},
		},
	)
	players = c.players.map_with_index(|p, i| if i == 0 { { ..p, cash, debt, shares } } else { p })
	wins = opening.wins.map(|v| if won.contains(v.id) { { ..v, wins: 1 } } else { v })
	Market.from_context({ ..c, race, players, horses }, wins, [Bank, Bank], [Bank, Bank, Bank, Bank, Bank])
}

inventory : List(U64)
inventory = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19]

example_plans : U8, I64, I64, I64, List(U8), List(U8) -> Try(List(Macros.Plan), Str)
example_plans = |race, cash, debt, shares, mine, won| {
	w = example(race, cash, debt, shares, mine, won) ?? return Err("Invalid example")
	phase = Market.phase(w, 0, []) ?? return Err("Invalid phase")
	Macros.plans(w, 0, phase, inventory)
}

# Race 2 without horses: only a loan makes a 3yo affordable keeping 1,000.
expect example_plans(2, 3500, 2000, 0, [], []) == Ok([{ name: "pass", actions: [] }, { name: "checklist", actions: [] }, { name: "borrow_h", actions: [Borrow, Buy(5)] }])

# Race 6 with Orkan (3yo) and two of the ten shares: Avalon is the 4yo cover.
expect
	example_plans(6, 12000, 4000, 2, [0, 5], [])
	== Ok(
		[
			{ name: "pass", actions: [] },
			{ name: "checklist", actions: [Buy(10), RepayTo(0)] },
			{ name: "repay", actions: [RepayTo(0), Buy(10)] },
			{ name: "share_reserve", actions: [Buy(28), RepayTo(0)] },
			{ name: "share_control", actions: [Buy(28), RepayTo(0)] },
			{ name: "h4", actions: [Buy(10), RepayTo(0)] },
			{ name: "fee_company", actions: [Buy(21), RepayTo(0)] },
			{ name: "sell_share", actions: [Sell(26), Buy(10)] },
			{ name: "company", actions: [Buy(23)] },
			{ name: "borrow_company", actions: [Borrow, Buy(23)] },
		],
	)

# Race 10 with two maidens, Caruso and the dearer Avalon, and Rapid, a
# previous winner, in the bank.
expect
	example_plans(10, 30000, 0, 0, [0, 10], [6])
	== Ok(
		[
			{ name: "pass", actions: [] },
			{ name: "checklist", actions: [Buy(26)] },
			{ name: "share_reserve", actions: [Buy(26)] },
			{ name: "share_control", actions: [Buy(26)] },
			{ name: "winner", actions: [Buy(6)] },
			{ name: "fee_company", actions: [Buy(21)] },
			{ name: "bank", actions: [Buy(24)] },
			{ name: "bond", actions: [Buy(36)] },
			{ name: "sell_idle", actions: [Sell(10)] },
			{ name: "company", actions: [Buy(23)] },
			{ name: "borrow_company", actions: [Borrow, Buy(23)] },
		],
	)

# Race 2 without horses and 9,000 kr.: a 3yo is affordable without a loan, so
# after a loan S buys the Trainer; without one only the Stable is affordable.
expect {
	plans = example_plans(2, 9000, 2000, 0, [], []) ?? []
	plan = |name| plans.find_first(|m| m.name == name).map_ok(|m| m.actions)
	plan("borrow_company") == Ok([Borrow, Buy(23)]) and plan("company") == Ok([Buy(21)]) and plan("borrow_h").is_err()
}
