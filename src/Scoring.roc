Scoring := {}.{
	Seats : { p0 : I64, p1 : I64, p2 : I64 }

	# Net assets use the caller's current marked horse values. Toto share
	# purchase cost is sunk and liquidation is handled separately.
	Holdings : { cash : I64, horses : I64, companies : I64, bonds : I64, debt : I64 }
	net : Holdings -> Try(I64, [OutOfRange])
	net = |h| {
		allowed = |v| v >= 0 and v <= Toto.money_limit // 4
		if !(allowed(h.cash) and allowed(h.horses) and allowed(h.companies) and allowed(h.bonds) and allowed(h.debt)) {
			return Err(OutOfRange)
		}
		Ok(h.cash + h.horses + h.companies + h.bonds - h.debt)
	}

	# Bits 1, 2, and 4 track the three stable owners still eligible to win.
	mask : List(Bool) -> U8
	mask = |active| match active {
		[a, b, c] => (
			if a {
				1.U8
			} else {
				0
			}
		) + (
			if b {
				2
			} else {
				0
			}
		) + (
			if c {
				4
			} else {
				0
			}
		)
		_ => 0
	}
	utility_for : Seats, U8 -> Try(Seats, [InvalidResult])
	utility_for = |wealth, eligible| {
		if eligible == 0 or eligible > 7 {
			return Err(InvalidResult)
		}
		floor = -9_223_372_036_854_775_808.I64
		a = eligible.bitwise_and(1) != 0
		b = eligible.bitwise_and(2) != 0
		c = eligible.bitwise_and(4) != 0
		x = if a {
			wealth.p0
		} else {
			floor
		}
		y = if b {
			wealth.p1
		} else {
			floor
		}
		z = if c {
			wealth.p2
		} else {
			floor
		}
		high = x.max(y).max(z)
		won = |value, active| if active and value == high {
			1.I64
		} else {
			0
		}
		first = won(x, a)
		second = won(y, b)
		third = won(z, c)
		share = 6 // (first + second + third)
		Ok({ p0: share * first, p1: share * second, p2: share * third })
	}
	utility : Seats -> Seats
	utility = |wealth| utility_for(wealth, 7) ?? crash "three eligible seats"
	Score : { wealth_sixths : Seats, utility_sixths : Seats, eligible_mask : U8, unclaimed_sixths : I64 }
	survivors : Score, U8 -> Try(Score, [InvalidResult])
	survivors = |score, eligible| {
		u = utility_for(score.wealth_sixths, eligible)?
		Ok({ ..score, eligible_mask: eligible, utility_sixths: u })
	}
	terminal : Seats, I64, Seats -> Try(Score, [InvalidHoldings, OutOfRange])
	terminal = |base, pot, shares| terminal_with(base, pot, shares, ByHolder, ResidualToLeaders)

	terminal_with : Seats, I64, Seats, Toto.Rounding, Toto.SmallFinal -> Try(Score, [InvalidHoldings, OutOfRange])
	terminal_with = |base, pot, shares, rounding, small_final| {
		allowed = |v| v >= -Toto.money_limit and v <= Toto.money_limit
		if !(allowed(base.p0) and allowed(base.p1) and allowed(base.p2)) {
			return Err(OutOfRange)
		}
		t = Toto.liquidate_with(pot, shares, rounding, small_final)?
		wealth_sixths = { p0: 6 * base.p0 + t.cash_sixths.p0, p1: 6 * base.p1 + t.cash_sixths.p1, p2: 6 * base.p2 + t.cash_sixths.p2 }
		Ok({ eligible_mask: 7, wealth_sixths, utility_sixths: utility(wealth_sixths), unclaimed_sixths: t.unclaimed_sixths })
	}

	expect net({ cash: 10000, horses: 2000, companies: 6000, bonds: 25000, debt: 4000 }) == Ok(39000)
	expect utility({ p0: 8, p1: 8, p2: 7 }) == { p0: 3, p1: 3, p2: 0 }
	expect utility({ p0: 0, p1: 0, p2: 0 }) == { p0: 2, p1: 2, p2: 2 }
	expect terminal({ p0: 0, p1: 0, p2: 0 }, 200, { p0: 1, p1: 1, p2: 1 }) == Ok({ eligible_mask: 7, wealth_sixths: { p0: 400, p1: 400, p2: 400 }, utility_sixths: { p0: 2, p1: 2, p2: 2 }, unclaimed_sixths: 0 })
}
import Toto

expect {
	w = { p0: 1000000.I64, p1: -7, p2: -7 }
	Scoring.utility_for(w, 6) == Ok({ p0: 0, p1: 3, p2: 3 }) and
		Scoring.utility_for(w, 4) == Ok({ p0: 0, p1: 0, p2: 6 }) and
			Scoring.utility_for(w, 0) == Err(InvalidResult) and Scoring.utility_for(w, 8) == Err(InvalidResult)
}
expect {
	n = -9_223_372_036_854_775_808.I64
	Scoring.utility_for({ p0: 77, p1: n, p2: n }, 6) == Ok({ p0: 0, p1: 3, p2: 3 }) and Scoring.mask([False, True, True]) == 6
}
