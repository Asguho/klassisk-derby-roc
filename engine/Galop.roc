Galop := {}.{
	Context : [Field, Stretch]
	Effect : [Move(U64), OrdinaryTurn, Cap(U64), Steady, Repeat, Finish, Skip, Fall, DecideFall, AdvanceBehind, Protest, WaitFollowing, Pause, Lame]

	# The public number identifies the corresponding entry in the 2023 deck.
	# Canonical copies in a shuffled deck have the same current and future effects.
	cards : List(U8)
	cards = [1, 1, 1, 1, 1, 6, 7, 8, 9, 10, 11, 12, 12, 12, 15, 16, 17, 18, 19, 20]

	effect : U8, Context, Bool, Bool -> Try(Effect, [InvalidCard])
	effect = |number, context, leader, star| {
		stretch = context == Stretch
		match number {
			n if n == 0 or n > 20 => Err(InvalidCard)
			n if n <= 5 => Ok(Move(2))
			6 => Ok(Move(4))
			7 => Ok(Move(5))
			8 => Ok(
				if stretch {
					Cap(2)
				} else {
					OrdinaryTurn
				},
			)
			9 => Ok(
				if stretch {
					Cap(4)
				} else {
					Steady
				},
			)
			10 => Ok(
				if stretch {
					Finish
				} else if leader {
					OrdinaryTurn
				} else {
					Repeat
				},
			)
			11 => Ok(
				if stretch {
					Skip
				} else {
					OrdinaryTurn
				},
			)
			n if n <= 14 => Ok(Skip)
			15 => Ok(
				if star {
					DecideFall
				} else {
					Fall
				},
			)
			16 => Ok(
				if stretch {
					Finish
				} else if leader {
					OrdinaryTurn
				} else {
					AdvanceBehind
				},
			)
			17 => Ok(Move(1))
			18 => Ok(
				if stretch and !star {
					Protest
				} else {
					OrdinaryTurn
				},
			)
			19 => Ok(
				if stretch {
					if leader {
						Pause
					} else {
						Finish
					}
				} else {
					WaitFollowing
				},
			)
			_ => Ok(Lame)
		}
	}

	expect [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20].map(|n| effect(n, Field, False, False)) == [Ok(Move(2)), Ok(Move(2)), Ok(Move(2)), Ok(Move(2)), Ok(Move(2)), Ok(Move(4)), Ok(Move(5)), Ok(OrdinaryTurn), Ok(Steady), Ok(Repeat), Ok(OrdinaryTurn), Ok(Skip), Ok(Skip), Ok(Skip), Ok(Fall), Ok(AdvanceBehind), Ok(Move(1)), Ok(OrdinaryTurn), Ok(WaitFollowing), Ok(Lame)]
	expect [8, 9, 10, 11, 12, 15, 16, 18, 19, 20].map(|n| effect(n, Stretch, True, False)) == [Ok(Cap(2)), Ok(Cap(4)), Ok(Finish), Ok(Skip), Ok(Skip), Ok(Fall), Ok(Finish), Ok(Protest), Ok(Pause), Ok(Lame)]
	expect effect(15, Field, True, True) == Ok(DecideFall) and effect(18, Stretch, False, True) == Ok(OrdinaryTurn)
	expect effect(19, Stretch, False, True) == Ok(Finish) and effect(10, Field, True, False) == Ok(OrdinaryTurn)
	expect cards.len() == 20 and cards.count_if(|n| n == 1) == 5 and cards.count_if(|n| n == 12) == 3
	expect effect(0, Field, False, False) == Err(InvalidCard) and effect(21, Stretch, True, False) == Err(InvalidCard)
}
