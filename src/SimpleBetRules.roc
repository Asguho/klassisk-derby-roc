import engine.Betting

SimpleBetRules := {}.{
	# Color zero moves first. Each rival's already visible bet can also be copied.
	shortlisted : Betting.Bet, Betting.Bet, Betting.Bet -> Bool
	shortlisted = |m, a, b| {
		if m == a or m == b or m.total == 0 {
			return True
		}
		amounts = [100.I64, 200, 500, 1000]
		var $x = 0.I64
		for (i, d) in m.chips.iter().with_index() {
			if d == 0 {
				$x = $x + (amounts.get(i) ?? crash "invalid marker count")
			}
		}
		y = m.total - $x
		($x.min(y) == 0 and (m.total == 1800 or m.total == 1100)) or ($x.min(y) == 600 and $x.max(y) == 1200)
	}

	# Applies to the final bettor with all four markers, both rivals passing
	# and fixed finish estates. Pot, horse and prize exposures must already be
	# neutral. Tail inputs are joint masses on a common scale.
	neutral : I64, U8, I128, I128, I128, I128 -> Try(Betting.Bet, Str)
	neutral = |deficit, tied_rivals, first10, first20, second10, second20| {
		if (tied_rivals != 1 and tied_rivals != 2) or [first10, first20, second10, second20].any(|x| x < 0 or x > 2432902008176640000) {
			return Err("Invalid leaders or joint 10x/20x masses")
		}
		if deficit < 0 or deficit > 34200 {
			return Ok({ total: 0, chips: [-1, -1, -1, -1] })
		}
		if deficit <= 6200 {
			return Ok({ total: 1800, chips: [1, 1, 1, 0] })
		}
		if deficit <= 10199 {
			return Ok({ total: 1800, chips: [1, 0, 1, 0] })
		}
		divisor = tied_rivals.to_i128() + 1
		rate = |ten, twenty| if deficit < 16200 {
			ten + twenty
		} else if deficit == 16200 {
			ten + divisor * twenty
		} else {
			twenty
		}
		dest = if rate(first10, first20) >= rate(second10, second20) {
			0
		} else {
			1
		}
		Ok({ total: 1800, chips: [dest, dest, dest, dest] })
	}
}
expect SimpleBetRules.neutral(1, 1, 1, 2, 3, 4).map_ok(|a| a.chips) == Ok([1, 1, 1, 0])
expect SimpleBetRules.neutral(16200, 1, 17, 1, 2, 7).map_ok(|a| a.chips) == Ok([0, 0, 0, 0]) and SimpleBetRules.neutral(16200, 2, 17, 1, 2, 7).map_ok(|a| a.chips) == Ok([1, 1, 1, 1])
expect SimpleBetRules.neutral(34201, 1, 1, 2, 3, 4).map_ok(|a| a.total) == Ok(0)
expect {
	pass = { chips: [-1, -1, -1, -1], total: 0 }
	copy = { chips: [1, -1, 1, -1], total: 600 }
	Betting.legal(2, 1800).count_if(|b| SimpleBetRules.shortlisted(b, pass, pass)) == 7 and Betting.legal(2, 1800).count_if(|b| SimpleBetRules.shortlisted(b, pass, copy)) == 8
}

expect SimpleBetRules.neutral(6201, 2, 3, 8, 4, 3).map_ok(|a| a.chips) == Ok([1, 0, 1, 0])
