Board := {}.{

	Lane : [Two, Three, Four, Five]
	Field : [Start, Ordinary, Galop, Chance, Finish]

	# Between the two straights each bend spans five inner-lane fields.
	# The number of subdivisions is 5, 7, 9 or 11. The central card stripe
	# anchors both halves of each bend in the photographed 2023 printing.
	bend : Lane -> U64
	bend = |lane| match lane {
		Two => 5
		Three => 7
		Four => 9
		Five => 11
	}

	goal : Lane -> U64
	goal = |lane| 22 + 2 * bend(lane)

	Geometry : [PhotoAnchors, SimulatorBends]
	unit : U64
	unit = 13860

	# The blue/red stripe across a bend is one shared physical field. Divide
	# only the ordinary fields on either side into lane-specific fractions.
	bend_offset : Geometry, U64, U64 -> U64
	bend_offset = |geometry, n, at| {
		if geometry == SimulatorBends {
			return at * (5 * unit // n)
		}
		half = (n - 1) // 2
		if at <= half {
			return at * (2 * unit // half)
		}
		if at == half + 1 {
			return 3 * unit
		}
		3 * unit + (at - half - 1) * (2 * unit // half)
	}

	progress : Lane, U64 -> U64
	progress = |lane, pos| progress_in(PhotoAnchors, lane, pos)

	progress_in : Geometry, Lane, U64 -> U64
	progress_in = |geometry, lane, pos| {
		n = bend(lane)
		if pos <= 6 {
			pos * unit
		}
		else if pos <= 6 + n {
			6 * unit + bend_offset(geometry, n, pos - 6)
		}
		else if pos <= 14 + n {
			(pos - n + 5) * unit
		}
		else if pos <= 14 + 2 * n {
			19 * unit + bend_offset(geometry, n, pos - 14 - n)
		}
		else {
			(pos - 2 * n + 10) * unit
		}
	}

	galops : Lane -> List(U64)
	galops = |lane| match lane {
		Two => [2, 6, 12, 17, 22, 27]
		Three => [2, 6, 14, 19, 25, 31]
		Four => [2, 6, 16, 21, 28, 35]
		Five => [2, 6, 18, 23, 31, 39]
	}

	chances : Lane -> List(U64)
	chances = |lane| match lane {
		Two => [4, 9, 14, 19, 25, 29]
		Three => [4, 10, 16, 21, 29, 33]
		Four => [4, 11, 18, 23, 33, 37]
		Five => [4, 12, 20, 25, 37, 41]
	}

	field : Lane, U64 -> Try(Field, [OutsideLane])
	field = |lane, pos| {
		if pos > goal(lane) {
			Err(OutsideLane)
		}
		else if pos == goal(lane) {
			Ok(Finish)
		}
		else if pos == 0 {
			Ok(Start)
		}
		else if galops(lane).contains(pos) {
			Ok(Galop)
		}
		else if chances(lane).contains(pos) {
			Ok(Chance)
		}
		else {
			Ok(Ordinary)
		}
	}

	# Last field whose front edge is strictly behind another runner's front edge.
	behind : Lane, U64 -> U64
	behind = |lane, edge| behind_in(PhotoAnchors, lane, edge)

	behind_in : Geometry, Lane, U64 -> U64
	behind_in = |geometry, lane, edge| {
		var $p = 0
		while $p < goal(lane) and progress_in(geometry, lane, $p + 1) < edge {
			$p = $p + 1
		}
		$p
	}

	expect [Two, Three, Four, Five].map(goal) == [32, 36, 40, 44]
	expect progress(Five, 17) == progress(Two, 11)
	expect progress(Two, 7) > progress(Three, 7)
	expect progress(Four, 8) < progress(Three, 8)
	expect progress(Two, 9) == progress(Five, 12)
	expect progress(Two, 8) == progress(Five, 11)
	expect progress(Two, 22) == progress(Five, 31)
	expect progress_in(SimulatorBends, Two, 9) > progress_in(SimulatorBends, Five, 12)
	expect progress(Three, 14) == progress(Five, 18)
	expect behind(Five, progress(Three, 14)) == 17
	expect [Two, Three, Four, Five].all(|lane| progress(lane, goal(lane)) == 32 * unit)
	expect field(Five, 45) == Err(OutsideLane)

	# The six printed bands immediately before the finish on the 2023 board.
	odds : Lane, U64 -> Try(U64, [OutsideLane])
	odds = |lane, pos| odds_in(lane, pos, 0)

	odds_in : Lane, U64, U64 -> Try(U64, [OutsideLane])
	odds_in = |lane, pos, outside| {
		if pos >= goal(lane) {
			Err(OutsideLane)
		}
		else {
			match goal(lane) - pos {
				1 => Ok(20)
				2 => Ok(10)
				3 => Ok(5)
				4 => Ok(4)
				5 => Ok(3)
				6 => Ok(2)
				_ => Ok(outside)
			}
		}
	}
	expect [Two, Three, Four, Five].all(|l| [1, 2, 3, 4, 5, 6, 7].map(|d| odds(l, goal(l) - d)) == [Ok(20), Ok(10), Ok(5), Ok(4), Ok(3), Ok(2), Ok(0)])
expect [Two, Three, Four, Five].all(|lane| {
		for pos in (0.U64).until(goal(lane) - 6) {
			if odds(lane, pos) != Ok(0) { return False }
		}
		True
	})
expect odds(Two, 32) == Err(OutsideLane)
}
