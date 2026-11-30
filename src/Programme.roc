Programme := {}.{

	# Physical 2023 race programme. Places and round numbers start at 1.
	RaceSpec : {
		number : I64,
		fee : I64,
		prizes : List(I64),
		ages : List(I64),
		wins : [Any, Maiden, PreviousWinner],
		delay_veterans : Bool,
		maiden_head_start : I64,
	}

	schedule : List(RaceSpec)
	schedule = [
		{ number: 1, fee: 200, prizes: [1500, 1000, 600, 300], ages: [2], wins: Any, delay_veterans: False, maiden_head_start: 0 },
		{ number: 2, fee: 200, prizes: [2000, 1000, 500], ages: [2, 3, 4, 5], wins: Any, delay_veterans: False, maiden_head_start: 0 },
		{ number: 3, fee: 200, prizes: [2500, 1500, 1000, 500], ages: [2, 3, 4, 5], wins: Maiden, delay_veterans: False, maiden_head_start: 0 },
		{ number: 4, fee: 500, prizes: [10000, 5000, 2000, 1000], ages: [3, 4, 5], wins: Any, delay_veterans: True, maiden_head_start: 0 },
		{ number: 5, fee: 200, prizes: [3000, 2000, 1000, 800, 500, 300], ages: [2, 3, 4, 5], wins: Maiden, delay_veterans: False, maiden_head_start: 0 },
		{ number: 6, fee: 1000, prizes: [25000, 10000, 5000, 2000], ages: [3], wins: Any, delay_veterans: False, maiden_head_start: 0 },
		{ number: 7, fee: 1000, prizes: [10000, 5000, 3000, 1500], ages: [2, 3, 4, 5], wins: Any, delay_veterans: False, maiden_head_start: 3 },
		{ number: 8, fee: 1500, prizes: [40000, 15000, 10000, 5000], ages: [4], wins: Any, delay_veterans: False, maiden_head_start: 0 },
		{ number: 9, fee: 1000, prizes: [15000, 10000, 5000, 3000, 2000], ages: [2, 3, 4, 5], wins: Maiden, delay_veterans: False, maiden_head_start: 0 },
		{ number: 10, fee: 2000, prizes: [100000, 25000, 10000, 5000], ages: [2, 3, 4, 5], wins: PreviousWinner, delay_veterans: False, maiden_head_start: 0 },
	]

	race_spec : I64 -> Try(RaceSpec, [InvalidRace])
	race_spec = |n| {
		if n < 1 or n > 10 {
			Err(InvalidRace)
		} else {
			schedule.get(((n - 1).to_u64_try() ?? 0)).map_err(|_| InvalidRace)
		}
	}

	fee : I64 -> I64
	fee = |race| match race_spec(race) {
		Ok(spec) => spec.fee
		Err(_) => 0
	}

	prize : I64, I64 -> I64
	prize = |race, place| {
		if place < 1 {
			0
		} else {
			match race_spec(race) {
				Ok(spec) => spec.prizes.get(((place - 1).to_u64_try() ?? 0)) ?? 0
				Err(_) => 0
			}
		}
	}

	eligible : RaceSpec, I64, I64, Bool -> Bool
	eligible = |spec, age, wins, sick| {
		win_requirement = match spec.wins {
			Any => True
			Maiden => wins == 0
			PreviousWinner => wins > 0
		}
		!sick and wins >= 0 and spec.ages.contains(age) and win_requirement
	}

	can_move : RaceSpec, I64, I64 -> Bool
	can_move = |spec, age, round| round > 0 and (round > 1 or !spec.delay_veterans or age == 3)

	start_field : RaceSpec, I64 -> I64
	start_field = |spec, wins| if wins == 0 {
		spec.maiden_head_start
	} else {
		0
	}

	expect schedule.len() == 10
	expect schedule.map(|r| r.fee) == [200, 200, 200, 500, 200, 1000, 1000, 1500, 1000, 2000]
	expect schedule.map(|r| r.prizes.sum()) == [3400, 3500, 5500, 18000, 7600, 42000, 19500, 70000, 35000, 140000]
	expect prize(5, 6) == 300 and prize(1, 5) == 0 and prize(10, 0) == 0
	expect race_spec(0) == Err(InvalidRace) and race_spec(11) == Err(InvalidRace)
	expect match race_spec(4) {
		Ok(r) => can_move(r, 3, 1) and !can_move(r, 4, 1) and can_move(r, 5, 2)
		Err(_) => False
	}
	expect schedule.map(|r| eligible(r, 2, 0, False)) == [True, True, True, False, True, False, True, False, True, False]
	expect schedule.map(|r| eligible(r, 4, 1, False)) == [False, True, False, True, False, False, True, True, False, True]
	expect schedule.all(|r| !eligible(r, 3, 0, True))
	expect schedule.map(|r| start_field(r, 0)) == [0, 0, 0, 0, 0, 0, 3, 0, 0, 0]
}
