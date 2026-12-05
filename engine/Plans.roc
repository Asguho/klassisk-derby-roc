import Economy
import Market

# Management plans: up to two actions of distinct categories in one turn.
Plans := {}.{
	Successor : { actions : List(Economy.Action), key : Economy.Phase, world : Market.World }

	apply_actions : Market.World, U8, List(Economy.Category), List(Economy.Action) -> Try({ world : Market.World, used : List(Economy.Category) }, Str)
	apply_actions = |world, seat, used, actions| {
		var $step = { world, used }
		for a in actions {
			$step = Market.act($step.world, seat, $step.used, a) ?? return Err("Rejected management action")
		}
		Ok($step)
	}

	## The distinct end-of-turn successors, share and jockey slot copies
	## collapsed; pass comes first.
	canonical : Market.World, U8, List(Economy.Category) -> Try(List(Successor), Str)
	canonical = |world, seat, used| {
		phase = Market.phase(world, seat, used) ?? return Err("Invalid management inventory")
		var $out = []
		for plan in Economy.unique(phase, True) {
			after = apply_actions(world, seat, used, plan.actions)?
			$out = $out.append({ actions: plan.actions, key: { ..plan.result, used: [] }, world: after.world })
		}
		Ok($out)
	}

	successor_id : List(Successor), Market.World, U8 -> Try(U64, Str)
	successor_id = |succ, world, seat| {
		key = Market.phase(world, seat, []) ?? return Err("Invalid management inventory")
		succ.find_first_index(|s| s.key == key).map_err(|_| "No successor matches the plan")
	}
}
