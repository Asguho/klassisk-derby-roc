app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.OsStr
import pf.Path
import pf.Stdout
import LiveTable
import PublicMarketSolve
import PublicMarketPlans
import engine.FinalSearch
import engine.FinanceSearch
import TrainingView
import engine.TrainingPlay

run = |raw| {
	request = LiveTable.parse(raw)?
	(s, m) = match LiveTable.reach(request)? {
		Decision(state, menu) => (state, menu)
		_ => return Err("Expected management decision")
	}
	result = PublicMarketPlans.enumerate(s, m, request.cfg)?
	counts = result.branches.map(|b| b.paths.len())
	if counts.sum() != result.paths { return Err("Incomplete path coverage") }
	Ok(Json.to_str({ race: s.spec.number, seat: m.seat, phase: m.phase, actions: m.actions.len(), paths: result.paths, worlds: result.branches.len(), most_paths_to_world: counts.max() ?? 0 }))
}

advise = |raw, depth, nodes, future| {
	request = LiveTable.parse(raw)?
	(s, m) = match LiveTable.reach(request)? {
		Decision(state, menu) => (state, menu)
		_ => return Err("Expected a public decision")
	}
	income = match future {
		"transcript" => request.cfg.cancel_income
		"future-scheduled" => InterestAndCoupons
		"future-none" => NoScheduledIncome
		_ => return Err("Use future-scheduled or future-none")
	}
	cfg = { ..request.cfg, cancel_income: income }
	r = PublicMarketSolve.solve(s, m, cfg, depth, nodes)?
	labels = TrainingView.labels(s, m)
	vec = |v| [v.p0.to_str(), v.p1.to_str(), v.p2.to_str()]
	seat = m.seat.to_u64()
	pass = r.moves.first() ?? return Err("Missing pass")
	second_label = |first, second| {
		if second < 0 { return "" }
		next = TrainingPlay.apply(s, m, first) ?? return ""
		match TrainingPlay.transition(next, request.cfg) {
			Ok(Choose(after)) => TrainingView.labels(next, after).get(second.to_u64_wrap()) ?? ""
			_ => ""
		}
	}
	actions = r.moves.map_with_index(|a, i| {
		second_label: second_label(i, a.second),
		label: labels.get(i) ?? "?",
		id: i, second_menu_index: a.second, needs_second: a.needs_second,
		win_lower: vec(a.v.lo), win_upper: vec(a.v.hi),
		wealth_lower: if a.v.known { vec(a.v.wlo) } else { [] },
		wealth_upper: if a.v.known { vec(a.v.whi) } else { [] },
		delta_from_pass_lower: (if i == 0 { 0 } else { FinalSearch.component(a.v.lo, seat) - FinalSearch.component(pass.v.hi, seat) }).to_str(),
		delta_from_pass_upper: (if i == 0 { 0 } else { FinalSearch.component(a.v.hi, seat) - FinalSearch.component(pass.v.lo, seat) }).to_str(),
	})
	Ok(Json.to_str({ cancellation_income: Str.inspect(income), race: s.spec.number, phase: m.phase, seat: m.seat, chosen: r.first, primary_vector_exact: r.v.lo == r.v.hi, win_lower: vec(r.v.lo), win_upper: vec(r.v.hi), denominator: FinanceSearch.grid.to_str(), paths: r.paths, worlds: r.worlds, visited: r.stats.visited, terminal: r.stats.terminal, actions }))
}

main! : List(OsStr) => Try({}, _)
main! = |args| {
	file = args.first() ?? return Err(MissingTranscript)
	raw = Path.from_os_str(file).read_utf8!()?
	result = match args.drop_first(1).map(OsStr.display) {
		[] => run(raw)
		[d, n] => advise(raw, U64.from_str(d) ?? return Err(InvalidDepth), U64.from_str(n) ?? return Err(InvalidBudget), "transcript")
		[d, n, future] => advise(raw, U64.from_str(d) ?? return Err(InvalidDepth), U64.from_str(n) ?? return Err(InvalidBudget), future)
		_ => return Err(Usage)
	}
	match result {
		Ok(out) => Stdout.line!(out)
		Err(reason) => {
			Stdout.line!(reason)?
			Err(InvalidTranscript)
		}
	}
}
