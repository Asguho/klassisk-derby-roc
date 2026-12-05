import engine.FinanceSearch
import PublicMarketPlans

PublicMarketBackup := {}.{
	Value : FinanceSearch.Bounds
	Follow : { id : U64, v : Value }
	# Restore the public first and second menus before either preference
	# comparison. Successor enumeration order is not a preference order.
	rows : PublicMarketPlans.Result, List(Value), U64, U64, (List(Value), U64 -> (Value, I64, U64)) -> Try((List(Value), U64), Str)
	rows = |plans, values, count, seat, select| {
		if plans.branches.len() != values.len() {
			return Err("Missing management successor value")
		}
		var $next = List.repeat([], count)
		for (idx, branch) in plans.branches.iter().with_index() {
			value = values.get(idx) ?? return Err("Missing management successor")
			for p in branch.paths {
				follows = $next.get(p.first) ?? return Err("Missing first management action")
				item : Follow
				item = { id: p.second.first() ?? 0, v: value }
				$next = $next.set(p.first, follows.append(item)) ?? return Err("Invalid first management action")
			}
		}
		var $rows = []
		var $excluded = 0
		for follows in $next {
			if follows.is_empty() {
				return Err("Empty follow-up management action menu")
			}
			(v, _, excluded) = select(follows.sort_by(|k| k.id).map(|k| k.v), seat)
			$rows = $rows.append(v)
			$excluded = $excluded + excluded
		}
		Ok(($rows, $excluded))
	}
}
