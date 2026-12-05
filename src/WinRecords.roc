import engine.Programme

WinRecords := {}.{
	# A base-six digit counts one named horse's wins. Only in the eligibility
	# projection may we sort the five digits of each age group.
	powers : List(U64)
	powers = {
		var $p = 1.U64
		var $out = []
		for _ in (0.U64).to(19) {
			$out = $out.append($p)
			$p = $p * 6
		}
		$out
	}

	orbit_size : U64 -> U64
	orbit_size = |key| {
		var $n = key
		var $product = 1.U64
		for _ in [2, 3, 4, 5] {
			var $last = 6.U64
			var $run = 0.U64
			var $den = 1.U64
			for _ in [0, 1, 2, 3, 4] {
				digit = $n % 6
				$run = if digit == $last {
					$run + 1
				} else {
					1
				}
				$last = digit
				$den = $den * $run
				$n = $n // 6
			}
			$product = $product * (120 // $den)
		}
		$product
	}

	Layer : { shapes : U64, labelled : U64 }
	layers : () -> List(Layer)
	layers = || {
		var $states = Set.single(0.U64)
		var $out = []
		for race in Programme.schedule {
			# Include no winner, even where that outcome might be unreachable.
			var $next = $states
			for key in $states.to_list() {
				var $remaining = key
				var $i = 0.I64
				for p in powers {
					wins = $remaining % 6
					$remaining = $remaining // 6
					end_of_block = $i % 5 == 4
					last_equal = end_of_block or $remaining % 6 != wins
					age = 2 + $i // 5
					if last_equal and Programme.eligible(race, age, wins.to_i64_try().ok_or(0), False) {
						$next = $next.insert(key + p)
					}
					$i = $i + 1
				}
			}
			$states = $next
			labelled = $states.fold(0.U64, |total, key| total + orbit_size(key))
			$out = $out.append({ shapes: $states.len(), labelled })
		}
		$out
	}

	expect orbit_size(0) == 1 and orbit_size(1296) == 5
	expect layers() == [
		{ shapes: 2, labelled: 6 },
		{ shapes: 10, labelled: 111 },
		{ shapes: 30, labelled: 996 },
		{ shapes: 98, labelled: 7326 },
		{ shapes: 228, labelled: 37841 },
		{ shapes: 436, labelled: 140787 },
		{ shapes: 1251, labelled: 643360 },
		{ shapes: 2306, labelled: 2117655 },
		{ shapes: 4604, labelled: 7025020 },
		{ shapes: 10731, labelled: 23325785 },
	]
}
