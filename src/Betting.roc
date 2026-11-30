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
