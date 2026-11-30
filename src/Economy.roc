Economy := {}.{
	# Print order on the user-supplied 2023 Lånekasse.
	debts : List(I64)
	debts = [0, 2000, 4000, 8000, 12000, 18000, 24000, 30000, 40000, 50000, 60000, 70000, 80000, 90000, 100000]
	rents : List(I64)
	rents = [0, 200, 400, 1000, 1500, 2000, 3000, 4000, 5000, 6000, 7000, 8000, 9000, 10000, 11000]

	interest : I64 -> Try(I64, [InvalidDebt])
	interest = |debt| {
		for i in (0.U64).until(debts.len()) {
			if debts.get(i) == Ok(debt) {
				return Ok(rents.get(i).ok_or(0))
			}
		}
		Err(InvalidDebt)
	}

	emergency_loan : I64, I64 -> Try(I64, [InvalidDebt, InsufficientCredit])
	emergency_loan = |debt, shortage| {
		if !debts.contains(debt) {
			return Err(InvalidDebt)
		}
		if shortage <= 0 {
			return Ok(debt)
		}
		for row in debts {
			if row - debt >= shortage {
				return Ok(row)
			}
		}
		Err(InsufficientCredit)
	}

	Company : [JockeyService, Stable, Insurer, Trainer, PrivateBank, HorseAgency]
	company_price : Company -> I64
	company_price = |c| match c {
		JockeyService => 2000
		Stable => 6000
		Insurer | Trainer => 10000
		PrivateBank => 25000
		HorseAgency => 50000
	}

	Kind : [Horse, Company(Company), Bond, Share, Jockey]
	Stock : [Available, Owned, Elsewhere]
	# Each slot is one physical asset. Quotes are inputs, permitting verification
	# of sequences before every company card's terms are recovered.
	Asset : {
		kind : Kind,
		stock : Stock,
		buy_price : I64,
		sale_price : I64,
		agency_buy_price : I64,
		agency_sale_price : I64,
		purchasable : Bool,
		sellable : Bool,
	}
	Action : [Buy(U64), Sell(U64), Borrow, RepayTo(I64)]
	Category : [Buying, Selling, Borrowing, Repaying]
	Phase : { active : Bool, cash : I64, debt : I64, bank_change : I64, assets : List(Asset), used : List(Category) }
	Plan : { actions : List(Action), result : Phase }
	Error : [BadPhase, ActionLimit, RepeatedType, IllegalAction, InsufficientCash]

	category : Action -> Category
	category = |a| match a {
		Buy(_) => Buying
		Sell(_) => Selling
		Borrow => Borrowing
		RepayTo(_) => Repaying
	}

	owns : Phase, Kind -> Bool
	owns = |s, kind| s.assets.any(|a| a.stock == Owned and a.kind == kind)

	# The signed bank delta records the counter-entry for every movement of
	# player cash. An ordinary action never spends a future loan.
	apply : Phase, Action -> Try(Phase, Error)
	apply = |s, a| {
		if !s.active {
			return Err(IllegalAction)
		}
		if s.cash < 0 or s.cash > Toto.money_limit or !debts.contains(s.debt) or s.bank_change < -Toto.money_limit or s.bank_change > Toto.money_limit {
			return Err(BadPhase)
		}
		if s.used.len() >= 2 {
			return Err(ActionLimit)
		}
		cat = category(a)
		if s.used.contains(cat) {
			return Err(RepeatedType)
		}
		used = s.used.append(cat)
		match a {
			Borrow => {
				if owns(s, Company(PrivateBank)) {
					return Err(IllegalAction)
				}
				match emergency_loan(s.debt, 1) {
					Ok(row) => {
						amount = row - s.debt
						Ok({ ..s, cash: s.cash + amount, bank_change: s.bank_change - amount, debt: row, used })
					}
					Err(_) => Err(IllegalAction)
				}
			}
			RepayTo(row) => {
				if row >= s.debt or !debts.contains(row) {
					return Err(IllegalAction)
				}
				amount = s.debt - row
				if amount > s.cash {
					return Err(InsufficientCash)
				}
				Ok({ ..s, cash: s.cash - amount, bank_change: s.bank_change + amount, debt: row, used })
			}
			Buy(i) | Sell(i) => {
				asset = match s.assets.get(i) {
					Ok(v) => v
					Err(_) => return Err(IllegalAction)
				}
				agency = owns(s, Company(HorseAgency))
				buying = cat == Buying
				if buying and (asset.stock != Available or !asset.purchasable) {
					return Err(IllegalAction)
				}
				if !buying and (asset.stock != Owned or !asset.sellable) {
					return Err(IllegalAction)
				}
				if buying and asset.kind == Company(PrivateBank) and s.debt != 0 {
					return Err(IllegalAction)
				}
				if buying and asset.kind == Jockey and owns(s, Jockey) {
					return Err(IllegalAction)
				}
				buy_price = if agency {
					asset.agency_buy_price
				} else {
					asset.buy_price
				}
				sale_price = if agency {
					asset.agency_sale_price
				} else {
					asset.sale_price
				}
				price = if buying {
					buy_price
				} else {
					sale_price
				}
				if price < 0 or price > Toto.money_limit {
					return Err(BadPhase)
				}
				if buying and price > s.cash {
					return Err(InsufficientCash)
				}
				bank_delta = if buying {
					price
				} else {
					-price
				}
				updated = {
					..asset,
					stock: if buying {
						Owned
					} else {
						Available
					},
				}
				assets = s.assets.set(i, updated).ok_or(s.assets)
				Ok({ ..s, cash: s.cash - bank_delta, bank_change: s.bank_change + bank_delta, assets, used })
			}
		}
	}

	legal : Phase -> List(Action)
	legal = |s| {
		var $choices = [Borrow]
		for d in debts {
			$choices = $choices.append(RepayTo(d))
		}
		for i in (0.U64).until(s.assets.len()) {
			$choices = $choices.append(Buy(i)).append(Sell(i))
		}
		$choices.keep_if(|a| apply(s, a).is_ok())
	}

	# The ten shares and five classic jockey cards have no individual
	# identity in the printed rules. Collapse exchangeable slots in the same
	# stock class; different horses always remain distinct.
	representatives : Phase, List(Action) -> List(Action)
	representatives = |s, actions| {
		var $kept = []
		var $seen = []
		for a in actions {
			match a {
				Buy(i) | Sell(i) => {
					asset = s.assets.get(i) ?? return actions
					if asset.kind != Share and asset.kind != Jockey {
						$kept = $kept.append(a)
					} else if !$seen.contains(asset) {
						$kept = $kept.append(a)
						$seen = $seen.append(asset)
					}
				}
				_ => {
					$kept = $kept.append(a)
				}
			}
		}
		$kept
	}

	# Prefix-closed enumeration includes passing and stopping after one action.
	plans : Phase -> List(Plan)
	plans = |s| generate_plans(s, False)

	generate_plans : Phase, Bool -> List(Plan)
	generate_plans = |s, collapse| {
		enumerate = |state| if collapse {
			representatives(state, legal(state))
		} else {
			legal(state)
		}
		var $all = [{ actions: [], result: s }]
		for a in enumerate(s) {
			match apply(s, a) {
				Ok(next) => {
					$all = $all.append({ actions: [a], result: next })
					for b in enumerate(next) {
						match apply(next, b) {
							Ok(last) => {
								$all = $all.append({ actions: [a, b], result: last })
							}
							Err(_) => {}
						}
					}
				}
				Err(_) => {}
			}
		}
		$all
	}

	# Merging is valid only at the end of the turn: future players need the
	# assets and financial balances, while the finished player's used types expire.
	unique_plans : Phase -> List(Plan)
	unique_plans = |s| unique(s, False)

	unique : Phase, Bool -> List(Plan)
	unique = |s, collapse| {
		var $out = []
		for p in generate_plans(s, collapse) {
			retired = { ..p.result, used: [] }
			if !$out.any(|q| { ..q.result, used: [] } == retired) {
				$out = $out.append(p)
			}
		}
		$out
	}

	# Fund mandatory obligations in the historical emergency-credit branch.
	# Returning a shortfall delegates forced-sale decisions to the caller.
	Funding : [Funded({ cash : I64, debt : I64, borrowed : I64 }), RequiresLiquidation(I64)]
	fund_due : I64, I64, I64, Bool -> Try(Funding, [InvalidAmount, InvalidDebt])
	fund_due = |cash, debt, due, owns_private_bank| {
		if !debts.contains(debt) {
			return Err(InvalidDebt)
		}
		if cash < 0 or due < 0 or cash > Toto.money_limit or due > Toto.money_limit {
			return Err(InvalidAmount)
		}
		if due <= cash {
			return Ok(Funded({ cash: cash - due, debt, borrowed: 0 }))
		}
		shortage = due - cash
		if owns_private_bank {
			return Ok(RequiresLiquidation(shortage))
		}
		match emergency_loan(debt, shortage) {
			Ok(row) => Ok(Funded({ cash: cash + row - debt - due, debt: row, borrowed: row - debt }))
			Err(_) => Ok(RequiresLiquidation(shortage))
		}
	}

	expect debts.map(|d| interest(d).ok_or(-1)) == rents
	expect interest(6000) == Err(InvalidDebt)
	expect emergency_loan(4000, 4001) == Ok(12000)
	expect emergency_loan(90000, 10001) == Err(InsufficientCredit)
	expect fund_due(2000, 2000, 7000, False) == Ok(Funded({ cash: 1000, debt: 8000, borrowed: 6000 }))
	expect fund_due(2000, 0, 7000, True) == Ok(RequiresLiquidation(5000))

	example_asset : Kind, Stock, I64 -> Asset
	example_asset = |kind, stock, price| { kind, stock, buy_price: price, sale_price: price, agency_buy_price: price, agency_sale_price: price, purchasable: True, sellable: True }
	example : Phase
	example = { active: True, cash: 1000, debt: 4000, bank_change: 0, assets: [example_asset(Share, Available, 5000), example_asset(Bond, Owned, 10000)], used: [] }
	expect legal(example) == [Borrow, Sell(1)]
	expect plans(example).any(|p| p.actions == [Borrow, Buy(0)] and p.result.cash == 0 and p.result.debt == 8000)
	expect plans(example).any(|p| p.actions == [Sell(1), RepayTo(0)] and p.result.cash == 7000)
	expect !plans(example).any(|p| p.actions == [Buy(0), Borrow])
	expect !plans(example).any(|p| p.actions == [Borrow, Borrow])
	expect !plans(example).any(|p| p.actions.len() > 2)
	expect plans(example).all(|p| p.result.cash + p.result.bank_change == example.cash)
	expect unique_plans(example).len() < plans(example).len()
	expect apply({ ..example, used: [Buying, Selling] }, Borrow) == Err(ActionLimit)
	expect apply({ ..example, used: [Borrowing] }, Borrow) == Err(RepeatedType)
	expect apply({ ..example, assets: [example_asset(Company(PrivateBank), Owned, 25000)] }, Borrow) == Err(IllegalAction)
	expect apply({ ..example, cash: 50000, assets: [example_asset(Company(PrivateBank), Available, 25000)] }, Buy(0)) == Err(IllegalAction)
}
import Toto
