import Chance
import Economy
import HorseData
import Setup
import Toto

Market := {}.{
	Lot : { asset : Economy.Asset, owner : Chance.Account, horse : [None, HorseId(U8)] }
	Wins : { id : U8, wins : U64 }
	World : { context : Chance.Context, lots : List(Lot), wins : List(Wins), bank_delta : I64, last_settled : U8 }
	Error : [InvalidWorld, MissingHorseValue]
	companies : List(Economy.Company)
	companies = [JockeyService, Stable, Insurer, Trainer, PrivateBank, HorseAgency]

	owner_of_company : Chance.Companies, Economy.Company -> Chance.Account
	owner_of_company = |c, k| match k {
		JockeyService => c.jockey
		Stable => c.stable
		Insurer => c.insurer
		Trainer => c.trainer
		PrivateBank => c.lender
		HorseAgency => c.agency
	}

	change_company : Chance.Companies, Economy.Company, Chance.Account -> Chance.Companies
	change_company = |c, k, owner| match k {
		JockeyService => { ..c, jockey: owner }
		Stable => { ..c, stable: owner }
		Insurer => { ..c, insurer: owner }
		Trainer => { ..c, trainer: owner }
		PrivateBank => { ..c, lender: owner }
		HorseAgency => { ..c, agency: owner }
	}

	# For horses and companies the context is authoritative. Chance cards may
	# transfer a title between regular management turns.
	effective_owner : World, Lot -> Try(Chance.Account, Error)
	effective_owner = |w, lot| match (lot.asset.kind, lot.horse) {
		(Horse, HorseId(id)) => w.context.horses.find_first(|h| h.id == id).map_ok(|h| h.owner).map_err(|_| InvalidWorld)
		(Company(k), None) => Ok(owner_of_company(w.context.companies, k))
		(Horse, None) => Err(InvalidWorld)
		(_, HorseId(_)) => Err(InvalidWorld)
		(_, None) => if Chance.valid_owner(lot.owner) {
			Ok(lot.owner)
		} else {
			Err(InvalidWorld)
		}
	}

	# Full-price trading with the bank, with the agent's horse discount.
	# Danish card inventory + historic Scandinavian price terms.
	make_lot : Economy.Kind, Chance.Account, I64 -> Lot
	make_lot = |kind, owner, price| {
		asset = {
			kind,
			stock: Available,
			buy_price: price,
			sale_price: price,
			agency_buy_price: if kind == Horse {
				price // 2
			} else {
				price
			},
			agency_sale_price: price,
			purchasable: True,
			sellable: True,
		}
		{ asset, owner, horse: None }
	}

	from_context : Chance.Context, List(Wins), List(Chance.Account), List(Chance.Account) -> Try(World, Error)
	from_context = |context, wins, bond_owners, jockeys| {
		if !Chance.validate(context) or bond_owners.len() != 2 or jockeys.len() != 5 {
			return Err(InvalidWorld)
		}
		if context.players.any(|p| p.eliminated and (p.shares != 0 or p.insured)) or
			context.horses.any(|h| Chance.exited(context, h.owner)) or
				Chance.company_list(context.companies).any(|o| Chance.exited(context, o)) {
			return Err(InvalidWorld)
		}
		if !bond_owners.concat(jockeys).all(
			|o| match o {
				Player(p) => Chance.active(context, p)
				Bank => True
				_ => False
			},
		) {
			return Err(InvalidWorld)
		}
		if wins.len() != context.horses.len() or !context.horses.all(|h| wins.count_if(|v| v.id == h.id) == 1) {
			return Err(InvalidWorld)
		}
		if Chance.seats.any(|p| jockeys.count_if(|o| o == Player(p)) > 1) {
			return Err(InvalidWorld)
		}
		var $lots = context.horses.map(|h| { ..make_lot(Horse, Bank, h.value), horse: HorseId(h.id) })
		for k in companies {
			$lots = $lots.append(make_lot(Company(k), Bank, Economy.company_price(k)))
		}
		for p in Chance.seats {
			n = context.players.get(p.to_u64()).map_ok(|v| v.shares).ok_or(0)
			for _ in (0.I64).until(n) {
				$lots = $lots.append(make_lot(Share, Player(p), 6000))
			}
		}
		remaining = 10 - (context.players.map(|p| p.shares)).sum()
		for _ in (0.I64).until(remaining) {
			$lots = $lots.append(make_lot(Share, Bank, 6000))
		}
		for item in bond_owners.map_with_index(
			|o, i| make_lot(
				Bond,
				o,
				if i == 0 {
					25000
				} else {
					50000
				},
			),
		) {
			$lots = $lots.append(item)
		}
		for o in jockeys {
			$lots = $lots.append(make_lot(Jockey, o, 5000))
		}
		Ok({ context, lots: $lots, wins, bank_delta: 0, last_settled: context.race - 1 })
	}

	# Complete three-player ownership and zero wins before the first entry.
	# The starting Toto balance is supplied explicitly until its printed rule is recovered.
	opening : Setup.Deal, I64 -> Try(World, Error)
	opening = |deal, pot| {
		if deal.first > 2 or deal.horses.len() != 3 or !deal.horses.all(|id| id < 5 and deal.horses.count_if(|k| k == id) == 1) {
			return Err(InvalidWorld)
		}
		var $horses = []
		for i in (0.U64).until(HorseData.all.len()) {
			h = HorseData.all.get(i) ?? return Err(InvalidWorld)
			price = HorseData.value(h, 0).map_err(|_| MissingHorseValue)?
			who = match deal.horses.find_first_index(|k| k == i) {
				Ok(p) => Player(p.to_u8_wrap())
				Err(_) => Bank
			}
			$horses = $horses.append({ id: i.to_u8_wrap(), owner: who, age: Setup.age(h.lane).to_u8_wrap(), color: h.color, value: price.to_i64_wrap(), buy_price: price.to_i64_wrap(), in_race: False, sick: False })
		}
		c : Chance.Companies
		c = { agency: Bank, insurer: Bank, stable: Bank, trainer: Bank, jockey: Bank, lender: Bank }
		player = { eliminated: False, cash: 2000, debt: 2000, insured: False, shares: 0 }
		context = { race: 1, drawer: deal.first.to_u8_wrap(), players: [player, player, player], horses: $horses, companies: c, pot }
		from_context(context, $horses.map(|h| { id: h.id, wins: 0 }), [Bank, Bank], [Bank, Bank, Bank, Bank, Bank])
	}

	phase : World, U8, List(Economy.Category) -> Try(Economy.Phase, Error)
	phase = |w, seat, used| {
		if !Chance.validate(w.context) or used.len() > 2 or !used.all(|t| used.count_if(|b| b == t) == 1) {
			return Err(InvalidWorld)
		}
		p = w.context.players.get(seat.to_u64()) ?? return Err(InvalidWorld)
		var $assets = List.with_capacity(w.lots.len())
		for l in w.lots {
			o = effective_owner(w, l)?
			stock = if o == Bank {
				Available
			} else if o == Player(seat) {
				Owned
			} else {
				Elsewhere
			}
			asset = match l.horse {
				None => { ..l.asset, stock }
				HorseId(id) => {
					h = w.context.horses.find_first(|v| v.id == id) ?? return Err(InvalidWorld)
					{ ..l.asset, stock, buy_price: h.value, sale_price: h.value, agency_buy_price: h.value // 2, agency_sale_price: h.value, purchasable: l.asset.purchasable and !h.sick, sellable: l.asset.sellable and !h.sick }
				}
			}
			$assets = $assets.append(asset)
		}
		if $assets.count_if(|a| a.stock == Owned and a.kind == Share).to_i64_wrap() != p.shares {
			return Err(InvalidWorld)
		}
		Ok({ active: !p.eliminated, cash: p.cash, debt: p.debt, used, bank_change: w.bank_delta, assets: $assets })
	}

	commit : World, U8, Economy.Phase, Economy.Phase -> Try(World, Error)
	commit = |w, seat, before, after| {
		actual = phase(w, seat, before.used)?
		if before != actual or before.assets.len() != after.assets.len() {
			return Err(InvalidWorld)
		}
		# Replay one legal action, including restoration of the action budget on
		# a chance-card transaction. Reject a forged balance or asset change.
		ordinary = Economy.legal(before).any(|a| Economy.produces(before, a, after))
		if !ordinary {
			unmetered = { ..before, used: [] }
			valid_special = Economy.legal(unmetered).any(
				|a| match Economy.apply(unmetered, a) {
					Err(_) => False
					Ok(next) => { ..next, used: before.used } == after
				},
			)
			if !valid_special {
				return Err(InvalidWorld)
			}
		}
		install(w, seat, before, after)
	}

	# Internal successor installation; caller has validated the action.
	install : World, U8, Economy.Phase, Economy.Phase -> Try(World, Error)
	install = |w, seat, before, after| {
		if !Chance.active(w.context, seat) {
			if before == after and seat < 3 {
				return Ok(w)
			}
			return Err(InvalidWorld)
		}
		var $context = w.context
		var $lots = w.lots
		for i in (0.U64).until(before.assets.len()) {
			old = before.assets.get(i) ?? return Err(InvalidWorld)
			updated = after.assets.get(i) ?? return Err(InvalidWorld)
			if old.stock != updated.stock {
				new_owner = if updated.stock == Owned {
					Player(seat)
				} else {
					Bank
				}
				l = $lots.get(i) ?? return Err(InvalidWorld)
				match (l.asset.kind, l.horse) {
					(Horse, HorseId(id)) => {
						$context = {
							..$context,
							horses: $context.horses.map(
								|h| if h.id == id {
									{ ..h, owner: new_owner }
								} else {
									h
								},
							),
						}
					}
					(Company(k), None) => {
						$context = { ..$context, companies: change_company($context.companies, k, new_owner) }
					}
					_ => {
						$lots = $lots.set(i, { ..l, owner: new_owner }).ok_or($lots)
					}
				}
			}
		}
		shares = $lots.count_if(|l| l.asset.kind == Share and l.owner == Player(seat)).to_i64_wrap()
		player = $context.players.get(seat.to_u64()) ?? return Err(InvalidWorld)
		players = $context.players.set(seat.to_u64(), { ..player, cash: after.cash, debt: after.debt, shares }).ok_or($context.players)
		Ok({ ..w, lots: $lots, context: { ..$context, players }, bank_delta: after.bank_change })
	}

	act : World, U8, List(Economy.Category), Economy.Action -> Try({ world : World, used : List(Economy.Category) }, [InvalidWorld, MissingHorseValue, IllegalMove])
	act = |w, seat, used, action| {
		before = phase(w, seat, used)?
		after = Economy.apply(before, action).map_err(|_| IllegalMove)?
		next = install(w, seat, before, after)?
		Ok({ world: next, used: after.used })
	}

	# A failed mandatory invoice exhausts remaining public credit before a
	# title is offered for sale. A private-bank owner is barred from borrowing
	# while retaining the private-bank title.
	credit_limit : World, U8 -> Try(World, Error)
	credit_limit = |w, seat| {
		p = w.context.players.get(seat.to_u64()) ?? return Err(InvalidWorld)
		if p.eliminated or !Economy.debts.contains(p.debt) {
			return Err(InvalidWorld)
		}
		if w.context.companies.lender == Player(seat) or p.debt == 100000 {
			return Ok(w)
		}
		borrowed = 100000 - p.debt
		if p.cash > Toto.money_limit - borrowed or w.bank_delta < -Toto.money_limit + borrowed {
			return Err(InvalidWorld)
		}
		ps = w.context.players.set(seat.to_u64(), { ..p, debt: 100000, cash: p.cash + borrowed }) ?? return Err(InvalidWorld)
		Ok({ ..w, bank_delta: w.bank_delta - borrowed, context: { ..w.context, players: ps } })
	}
	forced_sales : World, U8 -> Try(List(U64), Error)
	forced_sales = |w, seat| {
		ph = phase(w, seat, [])?
		if !ph.active {
			return Ok([])
		}
		var $sales = []
		for (slot, a) in ph.assets.iter().with_index() {
			if a.stock == Owned and a.sellable and Economy.apply(ph, Sell(slot)).is_ok() {
				$sales = $sales.append(slot)
			}
		}
		Ok($sales)
	}
	# Card opportunities and emergency sales share the live-runner and
	# sickness locks while a race is in progress.
	locked_slots : World -> List(U64)
	locked_slots = |w| {
		var $out = []
		for (slot, lot) in w.lots.iter().with_index() {
			match lot.horse {
				HorseId(id) if w.context.horses.any(|h| h.id == id and (h.in_race or h.sick)) => {
					$out = $out.append(slot)
				}
				_ => {}
			}
		}
		$out
	}
	live_forced_sales : World, U8 -> Try(List(U64), Error)
	live_forced_sales = |w, seat| {
		unlocked = forced_sales(w, seat)?
		locked = locked_slots(w)
		Ok(unlocked.keep_if(|i| !locked.contains(i)))
	}
	live_force_sell : World, U8, U64 -> Try(World, [InvalidWorld, MissingHorseValue, IllegalMove])
	live_force_sell = |w, seat, slot| {
		if locked_slots(w).contains(slot) {
			return Err(IllegalMove)
		}
		force_sell(w, seat, slot)
	}

	force_sell : World, U8, U64 -> Try(World, [InvalidWorld, MissingHorseValue, IllegalMove])
	force_sell = |w, seat, slot| {
		l = w.lots.get(slot) ?? return Err(IllegalMove)
		next = act(w, seat, [], Sell(slot))?
		after = next.world
		match l.horse {
			None => Ok(after)
			HorseId(id) => Ok({
				..after,
				context: {
					..after.context,
					horses: after.context.horses.map(
						|h| if h.id == id {
							{ ..h, in_race: False }
						} else {
							h
						},
					),
				},
			})
		}
	}
	# Retain the frozen cash and principal for the account history. Normally
	# only an unsaleable sick horse can remain after all eligible sales.
	eliminate : World, U8 -> Try(World, Error)
	eliminate = |w, seat| eliminate_in(w, seat, AfterFinish)
	live_eliminate : World, U8 -> Try(World, Error)
	live_eliminate = |w, seat| eliminate_in(w, seat, LiveRace)
	eliminate_in : World, U8, [AfterFinish, LiveRace] -> Try(World, Error)
	eliminate_in = |w, seat, stage| {
		available = match stage {
			AfterFinish => forced_sales(w, seat)?
			LiveRace => live_forced_sales(w, seat)?
		}
		if !Chance.active(w.context, seat) or !available.is_empty() {
			return Err(InvalidWorld)
		}
		c = w.context
		player = c.players.get(seat.to_u64()) ?? return Err(InvalidWorld)
		if player.debt != 100000 and c.companies.lender != Player(seat) {
			return Err(InvalidWorld)
		}
		players = c.players.set(seat.to_u64(), { ..player, shares: 0, insured: False }) ?? return Err(InvalidWorld)
		hs = c.horses.map(
			|h| if h.owner == Player(seat) {
				{ ..h, owner: Bank, in_race: False }
			} else {
				h
			},
		)
		cs = companies.fold(
			c.companies,
			|owners, k| if owner_of_company(owners, k) == Player(seat) {
				change_company(owners, k, Bank)
			} else {
				owners
			},
		)
		lots = w.lots.map(
			|l| if l.owner == Player(seat) {
				{ ..l, owner: Bank }
			} else {
				l
			},
		)
		state = Chance.eliminate({ ..c, companies: cs, horses: hs, players }, seat) ?? return Err(InvalidWorld)
		Ok({ ..w, context: state, lots })
	}

	expect match opening({ horses: [0, 1, 2], first: 1 }, 0) {
		Err(_) => False
		Ok(w) => w.lots.len() == 43 and w.context.horses.count_if(|h| h.owner == Bank) == 17 and w.wins.len() == 20
	}
	expect match opening({ horses: [0, 1, 2], first: 1 }, 0) {
		Err(_) => False
		Ok(w) => match act(w, 0, [], Buy(20)) {
			Err(_) => False
			Ok(next) => next.world.context.companies.jockey == Player(0) and next.world.bank_delta == 2000 and next.used == [Buying] and act(next.world, 1, [], Buy(20)) == Err(IllegalMove)
		}
	}
}
