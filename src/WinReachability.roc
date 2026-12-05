import engine.Programme

WinReachability := {}.{
	# Projection which keeps only one horse's age and lifetime victories.
	# To stay an upper bound, every eligible horse may either win or miss.
	layers : I64 -> List(List(I64))
	layers = |age| {
		var $counts = [0.I64]
		var $layers = [$counts]
		for race in Programme.schedule {
			winning = $counts.keep_if(|n| Programme.eligible(race, age, n, False)).map(|n| n + 1)
			$counts = Set.from_list($counts.concat(winning)).to_list().sort()
			$layers = $layers.append($counts)
		}
		$layers
	}

	# Independent enumeration branches on a win/no-win result at each remaining race.
	histories : I64, List(Programme.RaceSpec), I64 -> List(I64)
	histories = |age, races, wins| match races.first() {
		Err(_) => [wins]
		Ok(race) => {
			later = races.drop_first(1)
			no_win = histories(age, later, wins)
			if Programme.eligible(race, age, wins, False) {
				no_win.concat(histories(age, later, wins + 1))
			} else {
				no_win
			}
		}
	}
	expect [2.I64, 3, 4, 5].map(|age| layers(age).last().ok_or([])) == [
		[0, 1, 2, 3, 4],
		[0, 1, 2, 3, 4, 5],
		[0, 1, 2, 3, 4, 5],
		[0, 1, 2, 3, 4],
	]
	expect [2.I64, 3, 4, 5].all(|age| layers(age).map_with_index(|counts, n|
		counts == Set.from_list(histories(age, Programme.schedule.take_first(n), 0)).to_list().sort()).all(|good| good))
}
