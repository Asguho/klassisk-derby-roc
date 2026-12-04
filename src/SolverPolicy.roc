import Economy
import Macros
import Market
import SolverRules

# The `solver` management policy: the first applicable macro that
# SolverRules chooses, then the standard second step.
SolverPolicy := {}.{
	## A management menu index (`legal[k-1]` for index k; 0 passes).
	manage : Market.World, U8, U64, Economy.Phase, List(Economy.Action) -> Try(U64, Str)
	manage = |world, seat, order_pos, phase, legal| {
		choices = if phase.used.is_empty() {
			SolverRules.choose(world, seat, order_pos)?
		} else {
			[]
		}
		follow(world, seat, phase, legal, choices, SolverRules.horse_order)
	}

	## At the first stage, the first applicable macro among `choices` and
	## finally checklist; at the second stage, Macros.second.
	follow : Market.World, U8, Economy.Phase, List(Economy.Action), List(Str), List(U64) -> Try(U64, Str)
	follow = |world, seat, phase, legal, choices, order| {
		index = |a| legal.find_first_index(|b| b == a).map_ok(|i| i + 1).map_err(|_| "Macro action is not on the menu")
		if !phase.used.is_empty() {
			return match Macros.second(world, seat, phase, order) {
				Ok(a) => index(a)
				Err(_) => Ok(0)
			}
		}
		for name in choices.append("checklist") {
			match Macros.first(world, seat, phase, order, name)? {
				Pass => return Ok(0)
				Use(a) => return index(a)
				Inapplicable => {}
			}
		}
		Err("No applicable macro")
	}
}
