Toto := {}.{
	Seats : { p0 : I64, p1 : I64, p2 : I64 }
	Dividend : { cash : Seats, balance : I64 }
	Liquidation : { cash_sixths : Seats, unclaimed_sixths : I64 }
	Error : [InvalidHoldings, OutOfRange]

	# Deliberately wider than any supplied fixture. The limit certifies all
	# intermediate signed products including ten shares and six fractional units.
	money_limit : I64
	money_limit = 10000000000000000
	zero : Seats
	zero = { p0: 0, p1: 0, p2: 0 }

	ordinary : I64, Seats -> Try(Dividend, Error)
	ordinary = |pot, shares| ordinary_with(pot, shares, ByHolder)
	Rounding : [ByHolder, ByShare]
	SmallFinal : [ResidualToLeaders, NoPayout]
	ordinary_with : I64, Seats, Rounding -> Try(Dividend, Error)
	ordinary_with = |pot, shares, rounding| {
		if pot < 0 or pot > money_limit {
			return Err(OutOfRange)
		}
		if shares.p0 < 0 or shares.p0 > 10 or shares.p1 < 0 or shares.p1 > 10 or shares.p2 < 0 or shares.p2 > 10 {
			return Err(InvalidHoldings)
		}
		if shares.p0 + shares.p1 + shares.p2 > 10 {
			return Err(InvalidHoldings)
		}
		if pot < 10000 {
			return Ok({ cash: zero, balance: pot })
		}
		# Round each shareholder's entire entitlement once (historical rule).
		per_owner = |n| if rounding == ByHolder {
			(pot * n // 1000) * 100
		} else {
			(pot // 1000) * 100 * n
		}
		cash = { p0: per_owner(shares.p0), p1: per_owner(shares.p1), p2: per_owner(shares.p2) }
		Ok({ cash, balance: pot - cash.p0 - cash.p1 - cash.p2 })
	}

	liquidate : I64, Seats -> Try(Liquidation, Error)
	liquidate = |pot, shares| liquidate_with(pot, shares, ByHolder, ResidualToLeaders)
	liquidate_with : I64, Seats, Rounding, SmallFinal -> Try(Liquidation, Error)
	liquidate_with = |pot, shares, rounding, small_final| {
		d = ordinary_with(pot, shares, rounding)?
		if pot < 10000 and small_final == NoPayout {
			return Ok({ cash_sixths: zero, unclaimed_sixths: pot * 6 })
		}
		max_shares = shares.p0.max(shares.p1).max(shares.p2)
		if max_shares == 0 {
			return Ok({ cash_sixths: zero, unclaimed_sixths: 6 * pot })
		}
		flag = |n| if n == max_shares {
			1.I64
		} else {
			0.I64
		}
		n_leaders = flag(shares.p0) + flag(shares.p1) + flag(shares.p2)
		residual_sixths = (6 // n_leaders) * d.balance
		total = |cash, n| 6 * cash + flag(n) * residual_sixths
		Ok({ cash_sixths: { p0: total(d.cash.p0, shares.p0), p1: total(d.cash.p1, shares.p1), p2: total(d.cash.p2, shares.p2) }, unclaimed_sixths: 0 })
	}

	# The row of colors is a physical insert. Accept its resolved colors as
	# inputs so flipping or replacing it cannot silently change the model.
	stake : I64 -> Try(I64, [InvalidRace])
	stake = |race| match race {
		1 | 2 | 3 => Ok(1000)
		4 | 6 => Ok(2000)
		5 | 7 => Ok(3000)
		8 => Ok(5000)
		9 | 10 => Ok(10000)
		_ => Err(InvalidRace)
	}

	# The removable strip in the supplied photograph is upside down. These
	# rows give its photographed physical alignment with the numbered grid.
	Color : [Blue, Black, White, Yellow, Red]
	pictured_colors : I64 -> Try(List(Color), [InvalidRace])
	pictured_colors = |race| match race {
		1 => Ok([Blue, Black, White, Yellow, Red])
		2 => Ok([Black, White, Yellow, Red])
		3 => Ok([Blue, White, Yellow, Red])
		4 => Ok([Black, White, Red])
		5 => Ok([Blue, Black, Yellow])
		6 => Ok([Black, White])
		7 => Ok([Red, Blue])
		8 => Ok([Yellow, Red])
		9 => Ok([White, Yellow])
		10 => Ok([Blue, Black])
		_ => Err(InvalidRace)
	}
	expect [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(|i| pictured_colors(i).ok_or([]).len()) == [5, 4, 4, 3, 3, 2, 2, 2, 2, 2]
	expect [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(|i| stake(i).ok_or(0)) == [1000, 1000, 1000, 2000, 3000, 2000, 3000, 5000, 10000, 10000]

	# Historical wording credits the printed stake as already paid. Each
	# selected winning color receives the row stake once, even if two horses
	# share that color. Personal bets use the very same outcome.
	credit : I64, I64, Bool, I64 -> Try(I64, [InvalidRace, OutOfRange])
	credit = |pot, race, winning_color_is_selected, odds| {
		amount = stake(race)?
		if pot < 0 or pot > money_limit or odds < 0 or odds > (money_limit - pot) // amount {
			return Err(OutOfRange)
		}
		Ok(
			if winning_color_is_selected {
				pot + amount * odds
			} else {
				pot
			},
		)
	}

	expect liquidate_with(10500, { p0: 3, p1: 2, p2: 0 }, ByHolder, ResidualToLeaders) == Ok({ cash_sixths: { p0: 50400, p1: 12600, p2: 0 }, unclaimed_sixths: 0 })
	expect liquidate_with(10500, { p0: 3, p1: 2, p2: 0 }, ByShare, ResidualToLeaders) == Ok({ cash_sixths: { p0: 51000, p1: 12000, p2: 0 }, unclaimed_sixths: 0 })
	expect liquidate_with(9900, { p0: 1, p1: 0, p2: 0 }, ByHolder, NoPayout) == Ok({ cash_sixths: zero, unclaimed_sixths: 59400 })
	expect ordinary(9999, { p0: 2, p1: 1, p2: 0 }) == Ok({ cash: zero, balance: 9999 })
	expect ordinary(10500, { p0: 2, p1: 1, p2: 0 }) == Ok({ cash: { p0: 2100, p1: 1000, p2: 0 }, balance: 7400 })
	expect ordinary(10000, { p0: 9, p1: 1, p2: 1 }) == Err(InvalidHoldings)
	expect liquidate(400000, { p0: 2, p1: 1, p2: 0 }) == Ok({ cash_sixths: { p0: 2160000, p1: 240000, p2: 0 }, unclaimed_sixths: 0 })
	expect liquidate(200, { p0: 1, p1: 1, p2: 1 }) == Ok({ cash_sixths: { p0: 400, p1: 400, p2: 400 }, unclaimed_sixths: 0 })
	expect liquidate(10000, zero) == Ok({ cash_sixths: zero, unclaimed_sixths: 60000 })
	expect credit(12000, 10, True, 8) == Ok(92000)
	expect credit(12000, 10, False, 8) == Ok(12000)
}
