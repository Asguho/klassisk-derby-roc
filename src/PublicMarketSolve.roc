import engine.FinanceSearch
import engine.GameInput
import PublicMarketPlans
import TournamentBound
import engine.TrainingPlay

PublicMarketSolve := {}.{
	Follow : { id : U64, v : FinanceSearch.Bounds }
	Move : { v : FinanceSearch.Bounds, second : I64, needs_second : Bool }
	Report : { v : FinanceSearch.Bounds, first : I64, moves : List(Move), paths : U64, worlds : U64, stats : TournamentBound.Stats }

	solve : TrainingPlay.State, TrainingPlay.Menu, GameInput.Config, U64, U64 -> Try(Report, Str)
	solve = |s, m, cfg, depth, nodes| {
		if nodes == 0 or depth < 2 { return Err("The market search needs at least one node and two plies") }
		at = match s.phase {
			Management(i, _) => i
			_ => return Err("Expected management")
		}
		public = { ..s, history: Unrecorded, f: { ..s.f, seed: 0, used: [], log: [], record: False } }
		rules = { ..cfg, seed: 0, overrides: [] }
		plans = PublicMarketPlans.enumerate(public, m, rules)?
		var $stats = { ..TournamentBound.empty, visited: 1, decision: 1 }
		var $follows = List.repeat([], m.actions.len())
		var $requires = List.repeat(False, m.actions.len())
		for (i, b) in plans.branches.iter().with_index() {
			left = nodes - $stats.visited
			budget = left // (plans.branches.len() - i)
			end = { ..public, f: { ..public.f, world: b.world }, phase: Management(at + 1, []) }
			# One-ply paths can use the same conservative continuation depth as
			# a two-ply alias. The depth budget limits proof work only.
			answer = TournamentBound.visit(end, rules, depth - 2, budget, $stats, False)
			$stats = answer.stats
			for p in b.paths {
				row = $follows.get(p.first) ?? return Err("Missing first action")
				follow : Follow
				follow = { id: p.second.first() ?? 0, v: answer.v }
				$follows = $follows.set(p.first, row.append(follow)) ?? return Err("Invalid first action")
				if !p.second.is_empty() {
					$requires = $requires.set(p.first, True) ?? return Err("Invalid second action")
				}
			}
		}
		var $moves = []
		for (i, follows) in $follows.iter().with_index() {
			if follows.is_empty() { return Err("A legal first move has no continuation") }
			sorted = follows.sort_by(|e| e.id)
			(v, chosen, _) = TournamentBound.selection(sorted.map(|e| e.v), m.seat.to_u64())
			required = $requires.get(i) ?? return Err("Missing first action")
			$moves = $moves.append({ v, second: if required { chosen } else { -1 }, needs_second: required })
		}
		(value, first, _) = TournamentBound.selection($moves.map(|x| x.v), m.seat.to_u64())
		Ok({ v: value, first, moves: $moves, paths: plans.paths, worlds: plans.branches.len(), stats: $stats })
	}
}
