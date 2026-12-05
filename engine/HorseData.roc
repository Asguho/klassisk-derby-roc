import Board

HorseData := {}.{
	Color : [Blue, Black, White, Yellow, Red]
	Horse : { name : Str, color : Color, lane : Board.Lane, program : List(U64), purchase : [Known(U64), Unverified] }

	all : List(Horse)
	all = [
		{ name: "Caruso", color: Blue, lane: Two, program: [1, 2, 3, 3, 4, 2, 4, 3, 1, 3, 2, 4], purchase: Known(2000) },
		{ name: "Tristan", color: Black, lane: Two, program: [4, 3, 2, 2, 2, 3, 2, 4, 2, 3, 1, 4], purchase: Known(2000) },
		{ name: "Figaro", color: White, lane: Two, program: [4, 3, 2, 3, 2, 3, 4, 1, 4, 3, 2, 1], purchase: Known(2000) },
		{ name: "Rigoletto", color: Yellow, lane: Two, program: [3, 2, 3, 4, 4, 2, 3, 1, 1, 3, 2, 4], purchase: Known(2000) },
		{ name: "Isolde", color: Red, lane: Two, program: [4, 1, 2, 3, 3, 4, 2, 3, 1, 4, 2, 3], purchase: Known(2000) },
		{ name: "Orkan", color: Blue, lane: Three, program: [2, 3, 5, 4, 1, 3, 2, 4, 5, 1, 2, 4], purchase: Known(3000) },
		{ name: "Rapid", color: Black, lane: Three, program: [5, 2, 1, 3, 4, 1, 5, 2, 4, 3, 5, 1], purchase: Known(3000) },
		{ name: "Vitesse", color: White, lane: Three, program: [3, 4, 5, 2, 1, 3, 2, 4, 5, 1, 2, 4], purchase: Known(3000) },
		{ name: "Comet", color: Yellow, lane: Three, program: [5, 3, 4, 2, 1, 5, 1, 3, 2, 4, 5, 1], purchase: Known(4000) },
		{ name: "Rusch", color: Red, lane: Three, program: [4, 5, 1, 2, 3, 4, 4, 5, 3, 2, 1, 2], purchase: Known(4000) },
		{ name: "Avalon", color: Blue, lane: Four, program: [1, 3, 5, 2, 4, 6, 4, 3, 6, 2, 1, 6], purchase: Known(5000) },
		{ name: "Whispering", color: Black, lane: Four, program: [2, 3, 4, 5, 6, 1, 1, 2, 3, 4, 5, 6], purchase: Known(5000) },
		{ name: "Solitude", color: White, lane: Four, program: [6, 1, 3, 3, 5, 5, 2, 2, 4, 4, 6, 1], purchase: Known(5000) },
		{ name: "Sweet Sue", color: Yellow, lane: Four, program: [6, 6, 5, 5, 3, 3, 2, 1, 1, 2, 4, 4], purchase: Known(5000) },
		{ name: "Rose Room", color: Red, lane: Four, program: [3, 3, 3, 3, 3, 3, 6, 6, 3, 3, 6, 1], purchase: Known(5000) },
		{ name: "Cassiopeja", color: Blue, lane: Five, program: [3, 4, 5, 6, 3, 3, 4, 5, 6, 3, 3, 3], purchase: Known(10000) },
		{ name: "Castor", color: Black, lane: Five, program: [1, 1, 4, 6, 5, 5, 5, 5, 3, 5, 5, 3], purchase: Known(10000) },
		{ name: "Aldebaran", color: White, lane: Five, program: [6, 2, 3, 3, 4, 4, 5, 5, 6, 6, 6, 2], purchase: Known(15000) },
		{ name: "Rigel", color: Yellow, lane: Five, program: [6, 6, 6, 1, 3, 6, 4, 5, 6, 2, 3, 4], purchase: Known(15000) },
		{ name: "Pollux", color: Red, lane: Five, program: [1, 1, 4, 6, 5, 5, 5, 5, 5, 5, 5, 1], purchase: Known(10000) },
	]

	find : Str -> Try(Horse, [UnknownHorse])
	find = |name| match all.keep_if(|h| h.name == name) {
		[horse] => Ok(horse)
		_ => Err(UnknownHorse)
	}

	# Each racer reads the same zero-based round index, including after skipping.
	movement : Horse, U64 -> U64
	movement = |horse, round| match horse.program.get(round % 12) {
		Ok(distance) => distance
		Err(_) => crash "Invalid horse program"
	}

	fingerprint : Horse -> U64
	fingerprint = |horse| horse.program.fold_rev(0, |n, acc| acc * 7 + n)

	expect all.len() == 20
	expect all.all(|h| h.program.len() == 12 and h.program.all(|m| m > 0 and m <= 6))
	expect all.all(|h| movement(h, 12) == movement(h, 0))
	expect find("Unknown") == Err(UnknownHorse)
	expect all.map(fingerprint) == [8604068726, 8327958146, 2687747780, 8602304336, 6666891452, 8547019014, 3536085852, 8547018336, 3565322640, 4339793868, 12264784351, 13456843416, 3858631482, 9126798456, 3816239437, 6939703872, 7568223174, 5930999416, 8876725780, 3625099290]

	# For known five-win entries, later wins use the printed top value only if
	# that convention is externally established. Missing components stay explicit.
	value : Horse, U64 -> Try(U64, [MissingValue])
	value = |h, wins| match h.purchase {
		Unverified => Err(MissingValue)
		Known(price) => {
			if wins > 5 {
				Err(MissingValue)
			}
			else if wins == 5 and price == 15000 {
				Err(MissingValue)
			}
			else if wins == 5 and (price == 2000 or price == 10000) {
				Ok(5 * price)
			}
			else {
				Ok((1 + wins) * price)
			}
		}
	}
	expect all.all(
		|h| match h.purchase {
			Known(p) => value(h, 0) == Ok(p)
			Unverified => False
		},
	)
	expect match find("Rusch") {
		Ok(h) => value(h, 5) == Ok(24000)
		Err(_) => False
	}
	expect match find("Aldebaran") {
		Ok(h) => value(h, 4) == Ok(75000) and value(h, 5) == Err(MissingValue)
		Err(_) => False
	}
	expect match find("Figaro") {
		Ok(h) => value(h, 5) == Ok(10000)
		Err(_) => False
	}
}
