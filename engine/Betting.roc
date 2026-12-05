Betting :: [].{

	## Compact colors 0..n-1 are distinct participating colors. Destinations are
	## recorded in chip order; -1 means unused. All money is in whole kroner.
	Bet : { chips : List(I64), total : I64 }

	legal : I64, I64 -> List(Bet)
	legal = |colors, cash| {
		if colors < 1 or colors > 5 or cash < 0 {
			return []
		}
		var $bets = [{ chips: [], total: 0 }]
		for chip in [100, 200, 500, 1000] {
			var $next = []
			for bet in $bets {
				$next = $next.append({ chips: bet.chips.append(-1), total: bet.total })
				if bet.total + chip <= cash {
					var $color = 0
					while $color < colors {
						$next = $next.append({ chips: bet.chips.append($color), total: bet.total + chip })
						$color = $color + 1
					}
				}
			}
			$bets = $next
		}
		$bets
	}

	chip_values : List(I64)
	chip_values = [100, 200, 500, 1000]

	# Bets in `legal` that extend a prefix staking `total` up to chip `chip`.
	completions : I64, I64, U64, I64 -> U64
	completions = |colors, cash, chip, total| {
		value = chip_values.get(chip) ?? return 1
		skip = completions(colors, cash, chip + 1, total)
		if total + value <= cash {
			skip + colors.to_u64_wrap() * completions(colors, cash, chip + 1, total + value)
		} else {
			skip
		}
	}

	count : I64, I64 -> U64
	count = |colors, cash| {
		if colors < 1 or colors > 5 or cash < 0 {
			return 0
		}
		completions(colors, cash, 0, 0)
	}

	# `legal(colors, cash).get(position)` without building the whole list.
	nth : I64, I64, U64 -> Try(Bet, [OutOfBounds])
	nth = |colors, cash, position| {
		if position >= count(colors, cash) {
			return Err(OutOfBounds)
		}
		var $rest = position
		var $bet = { chips: List.with_capacity(4), total: 0 }
		for chip in (0.U64).until(chip_values.len()) {
			skip = completions(colors, cash, chip + 1, $bet.total)
			if $rest < skip {
				$bet = { ..$bet, chips: $bet.chips.append(-1) }
			} else {
				total = $bet.total + (chip_values.get(chip) ?? 0)
				each = completions(colors, cash, chip + 1, total)
				$bet = { chips: $bet.chips.append((($rest - skip) // each).to_i64_wrap()), total }
				$rest = ($rest - skip) % each
			}
		}
		Ok($bet)
	}

	# Inverse of `nth`: the position of `chips` in `legal(colors, cash)`.
	index : I64, I64, List(I64) -> Try(U64, [OutOfBounds])
	index = |colors, cash, chips| {
		if count(colors, cash) == 0 or chips.len() != chip_values.len() {
			return Err(OutOfBounds)
		}
		var $index = 0.U64
		var $total = 0
		for (chip, destination) in chips.iter().with_index() {
			if destination != -1 {
				value = chip_values.get(chip) ?? return Err(OutOfBounds)
				if destination < 0 or destination >= colors or $total + value > cash {
					return Err(OutOfBounds)
				}
				skip = completions(colors, cash, chip + 1, $total)
				$total = $total + value
				$index = $index + skip + destination.to_u64_wrap() * completions(colors, cash, chip + 1, $total)
			}
		}
		Ok($index)
	}

	delta : Bet, I64, I64 -> I64
	delta = |bet, winner, gross| {
		if winner == -1 {
			return 0
		}
		amounts : List(I64)
		amounts = [100, 200, 500, 1000]
		var $win_stake = 0
		var $i = 0
		for destination in bet.chips {
			if destination == winner {
				$win_stake = $win_stake + amounts.get($i).ok_or(0)
			}
			$i = $i + 1
		}
		$win_stake * gross - bet.total
	}

	describe : Bet -> Str
	describe = |bet| "[${Str.join_with(bet.chips.map(|color| color.to_str()), ",")}]"

}

expect Betting.legal(3, 1800).len() == 256
expect Betting.legal(5, 1800).len() == 1296
expect Betting.legal(3, 199).len() == 4
expect Betting.legal(3, 200).len() == 7
expect Betting.legal(5, 0) == [{ chips: [-1, -1, -1, -1], total: 0 }]
expect Betting.delta({ chips: [1, 0, -1, -1], total: 300 }, 0, 5) == 700
expect Betting.delta({ chips: [1, 0, -1, -1], total: 300 }, -1, 0) == 0
expect {
	var $agrees = True
	for colors in [0.I64, 1, 2, 3, 4, 5, 6] {
		for cash in [-1.I64, 0, 99, 100, 299, 300, 799, 800, 1300, 1799, 1800, 50000] {
			legal = Betting.legal(colors, cash)
			$agrees = $agrees and Betting.count(colors, cash) == legal.len() and Betting.nth(colors, cash, legal.len()).is_err()
			for (bet, i) in legal.map_with_index(|bet, i| (bet, i)) {
				$agrees = $agrees and Betting.nth(colors, cash, i) == Ok(bet)
			}
		}
	}
	$agrees
}
expect {
	var $agrees = Betting.index(0, 1800, [-1, -1, -1, -1]).is_err() and Betting.index(3, 1800, [0, 0, 0]).is_err() and
		Betting.index(3, 1800, [3, -1, -1, -1]).is_err() and Betting.index(3, 199, [-1, 0, -1, -1]).is_err() and
			Betting.index(3, 1800, [-2, -1, -1, -1]).is_err()
	for colors in [1.I64, 2, 3, 4, 5] {
		for cash in [0.I64, 99, 100, 199, 200, 1800, 5000] {
			legal = Betting.legal(colors, cash)
			for i in (0.U64).until(Betting.count(colors, cash)) {
				$agrees = $agrees and match Betting.nth(colors, cash, i) {
					Ok(bet) => Betting.index(colors, cash, bet.chips) == Ok(i) and legal.find_first_index(|b| b.chips == bet.chips) == Ok(i)
					Err(_) => False
				}
			}
		}
	}
	$agrees
}
