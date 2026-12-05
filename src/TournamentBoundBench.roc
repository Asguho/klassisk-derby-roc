app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.OsStr
import pf.Path
import pf.Stdout
import engine.GameInput
import engine.FinalSearch
import engine.FinanceSearch
import LiveTable
import TournamentBound
import TrainingView

vec : FinalSearch.Vec -> List(Str)
vec = |v| [v.p0.to_str(), v.p1.to_str(), v.p2.to_str()]

report = |s, phase, actor, labels, cfg, depth, budget, memo, flat| {
	a = TournamentBound.run_modes(s, cfg, depth, budget, memo, flat)
	v = a.v
	status = if v.known and v.lo == v.hi and v.wlo == v.whi {
		"exact-conditional"
	} else {
		"bounded-conditional"
	}
	rows = a.rows.map_with_index(
		|x, i| {
			id: i,
			label: labels.get(i) ?? "?",
			win_lower_numerators: vec(x.lo),
			win_upper_numerators: vec(x.hi),
			wealth_bounds_known: x.known,
			wealth_lower_numerators: if x.known {
				vec(x.wlo)
			} else {
				[]
			},
			wealth_upper_numerators: if x.known {
				vec(x.whi)
			} else {
				[]
			},
		},
	)
	base = Json.to_str({
		status,
		scope: "tournament-public-continuation",
		cancel_income: GameInput.cancel_name(cfg.cancel_income),
		phase,
		race: s.spec.number,
		denominator: FinanceSearch.grid.to_str(),
		win_lower_numerators: vec(v.lo),
		win_upper_numerators: vec(v.hi),
		wealth_bounds_known: v.known,
		wealth_lower_numerators: if v.known {
			vec(v.wlo)
		} else {
			[]
		},
		wealth_upper_numerators: if v.known {
			vec(v.whi)
		} else {
			[]
		},
		stats: { visited: a.stats.visited, forced: a.stats.forced, chance: a.stats.chance, decision: a.stats.decision, terminal: a.stats.terminal, boundaries: a.stats.boundaries, budget_cuts: a.stats.budget_cuts, depth_cuts: a.stats.depth_cuts, rule_cuts: a.stats.rule_cuts, excluded: a.stats.excluded, endgame_calls: a.stats.endgame_calls, endgame_nodes: a.stats.endgame_nodes, memo_hits: a.stats.memo_hits, memo_slots: a.stats.cache.len(), endgame_hits: a.stats.endgame_hits, endgame_slots: a.stats.end_cache.len(), end_deck_projections: a.stats.end_deck_projections, survivor_calls: a.stats.survivor_calls, survivor_proofs: a.stats.survivor_proofs, flat_calls: a.stats.flat_calls, market_paths: a.stats.market_paths, market_worlds: a.stats.market_worlds },
		primary_vector_exact: v.lo == v.hi,
		memo_enabled: memo,
		flat_market: flat,
		actions: rows,
		depth_limit: depth,
		node_limit: budget,
	})
	chosen = if a.chosen < 0 {
		"null"
	} else {
		a.chosen.to_str()
	}
	"${base.drop_suffix("}")},\"seat\":${actor},\"root_action_id\":${chosen}}"
}

run = |input, depth, budget, memo, flat| {
	request = LiveTable.parse(input)?
	match LiveTable.reach(request)? {
		Decision(s, m) => Ok(report(s, m.phase, m.seat.to_str(), TrainingView.labels(s, m), request.cfg, depth, budget, memo, flat))
		Ended(s, Terminal(_)) => Ok(report(s, "terminal", "null", [], request.cfg, depth, budget, memo, flat))
		Ended(s, Frontier(_)) => Ok(report(s, "frontier", "null", [], request.cfg, depth, budget, memo, flat))
	}
}

main! : List(OsStr) => Try({}, _)
main! = |args| {
	match args {
		[file, depth_, budget_, .. as rest] => {
			(memo, flat) = match rest.map(OsStr.display) {
				[] => (True, False)
				["no-memo"] => (False, False)
				["flat-market"] => (True, True)
				["flat-market", "no-memo"] => (False, True)
				_ => return Err(BadMode)
			}
			depth = U64.from_str(OsStr.display(depth_)) ?? return Err(InvalidDepth)
			budget = U64.from_str(OsStr.display(budget_)) ?? return Err(InvalidBudget)
			input = Path.from_os_str(file).read_utf8!()?
			match run(input, depth, budget, memo, flat) {
				Ok(body) => Stdout.line!(body)
				Err(reason) => {
					Stdout.line!(reason)?
					Err(InvalidTranscript)
				}
			}
		}
		_ => Err(NeedTranscriptDepthBudget)
	}
}
