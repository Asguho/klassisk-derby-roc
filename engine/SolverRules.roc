import Features
import Market

SolverRules := {}.{
	# Fitted by benchmarks/management_solver_fit.py on round 1 (fit-r1.json); the company gate
	# (rival_horses >= 3) was then chosen by seat-rotated tournaments, see research/MANAGEMENT_SOLVER.md.
	## The macro names to try, in order, at the start of the seat's turn.
	choose : Market.World, U8, U64 -> Try(List(Str), Str)
	choose = |world, seat, order_pos| Ok(decide(Features.of(world, seat, order_pos)?))

	## A decision list of Macros names: the first applicable is played; checklist always applies.
	## Fee companies earn per rival horse, so they are bought only once a rival has added a horse.
	decide : List((Str, I64)) -> List(Str)
	decide = |features| {
		companies = feature(features, "rival_horses") >= 3
		race = feature(features, "race")
		if race <= 7 {
			if companies {
				["borrow_company", "borrow_h", "fee_company", "checklist"]
			} else {
				["borrow_h", "checklist"]
			}
		} else if race <= 8 {
			if companies {
				["borrow_h", "h4", "borrow_company", "checklist"]
			} else {
				["borrow_h", "h4", "checklist"]
			}
		} else if companies {
			["winner", "borrow_company", "sell_share", "checklist"]
		} else {
			["winner", "sell_share", "checklist"]
		}
	}

	feature : List((Str, I64)), Str -> I64
	feature = |features, name| match features.find_first(|(key, _)| key == name) {
		Ok((_, value)) => value
		Err(_) => crash "SolverRules uses a feature that Features.of does not provide"
	}

	# Preferred horse ids (HorseData.all index); horse macros buy the first eligible one.
	horse_order : List(U64)
	horse_order = [2, 0, 3, 4, 1, 9, 8, 5, 7, 6, 14, 12, 13, 10, 11, 19, 15, 17, 16, 18]

	expect decide([("race", 7), ("rival_horses", 3)]) == ["borrow_company", "borrow_h", "fee_company", "checklist"]
	expect decide([("race", 7), ("rival_horses", 2)]) == ["borrow_h", "checklist"]
	expect decide([("race", 8), ("rival_horses", 4)]) == ["borrow_h", "h4", "borrow_company", "checklist"]
	expect decide([("race", 8), ("rival_horses", 2)]) == ["borrow_h", "h4", "checklist"]
	expect decide([("race", 9), ("rival_horses", 5)]) == ["winner", "borrow_company", "sell_share", "checklist"]
	expect decide([("race", 10), ("rival_horses", 0)]) == ["winner", "sell_share", "checklist"]
}
