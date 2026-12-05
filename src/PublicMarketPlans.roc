import engine.GameInput
import engine.Market
import engine.TrainingPlay

# A decision-free management turn ends after passing, stopping following one
# transaction, or completing two transactions. Paths use original public
# menu indices, in first-action and then second-action order.
PublicMarketPlans := {}.{
	Path : { first : U64, second : List(U64) }
	Branch : { world : Market.World, paths : List(Path) }
	Result : { paths : U64, branches : List(Branch), buckets : Dict((I64, I64), List(U64)) }
	record : Result, TrainingPlay.State, TrainingPlay.State, U8, Path -> Try(Result, Str)
	record = |summary, start, finish, seat, path| {
		manager = match start.phase {
			Management(i, _) => i
			_ => return Err("Expected management")
		}
		w = finish.f.world
		# Check the entire public transition. An extra side effect must cause
		# this reduction to fail, including new logs, held cards or turn order.
		if finish != { ..start, f: { ..start.f, world: w }, phase: Management(manager + 1, []) } {
			return Err("Management modified state outside the economic world or turn cursor")
		}
		p = w.context.players.get(seat.to_u64()) ?? return Err("Missing manager")
		key = (p.cash, p.debt)
		group = summary.buckets.get(key) ?? []
		for idx in group {
			b = summary.branches.get(idx) ?? return Err("Missing branch")
			if b.world == w {
				return Ok({ ..summary, paths: summary.paths + 1, branches: summary.branches.set(idx, { ..b, paths: b.paths.append(path) }) ?? return Err("Cannot replace branch") })
			}
		}
		Ok({ paths: summary.paths + 1, branches: summary.branches.append({ world: w, paths: [path] }), buckets: summary.buckets.insert(key, group.append(summary.branches.len())) })
	}

	enumerate : TrainingPlay.State, TrainingPlay.Menu, GameInput.Config -> Try(Result, Str)
	enumerate = |s, m, cfg| {
		idx = match s.phase {
			Management(i, _) => i
			_ => return Err("Not a public management decision")
		}
		var $summary = { paths: 0, branches: [], buckets: Dict.empty() }
		for i in (0.U64).until(m.actions.len()) {
			next = TrainingPlay.apply(s, m, i)?
			if next.phase == Management(idx + 1, []) {
				$summary = record($summary, s, next, m.seat, { first: i, second: [] })?
			} else {
				after = match TrainingPlay.transition(next, cfg)? {
					Choose(menu) if menu.seat == m.seat and menu.phase == "manage2" => menu
					_ => return Err("Another event intervened in the management turn")
				}
				for j in (0.U64).until(after.actions.len()) {
					end = TrainingPlay.apply(next, after, j)?
					$summary = record($summary, s, end, m.seat, { first: i, second: [j] })?
				}
			}
		}
		Ok($summary)
	}
}
