app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import Calibration
import DecisionRollouts
import engine.FinancialReplay
import engine.RaceFinance
import pf.Stdout

# Independent exact oracle at a live red-card decision with a conditioned
# public deck. Each alternative follows the normal race and financial rules.
audit = |trials| {
	c = Calibration.case_for(0)
	menu = RaceFinance.choices(c.state) ?? return Err("missing tip menu")
	children = Calibration.children(c)
	if menu.len() != 2 or RaceFinance.actor(c.state) != Ok(0) {
		return Err("unexpected audit menu")
	}
	oracle = Calibration.reference(c, children)?
	reply = |index, seed| {
		next = RaceFinance.apply_choice(c.state, DecisionRollouts.at(menu, index)) ?? return Err("invalid card decision")
		sampled = FinancialReplay.run_unlogged(next, seed, 500, [PreserveCash, PreserveCash, PreserveCash])?
		if sampled.status != RaceWon {
			return Err("unexpected frontier in audit race")
		}
		out = Calibration.close(c, sampled.state)?
		Ok(Terminal({ utility_sixths: out.utility_sixths, wealth_sixths: out.wealth_sixths, toto: sampled.state.world.context.pot }))
	}
	labels = menu.map(Str.inspect)
	seed = 0xA7C9038BA.U64
	stats = DecisionRollouts.analyze(labels, 0, trials, seed, reply)?
	opportunities = [oracle.pass.u, oracle.stake.u]
	den = 6 * oracle.mass
	if !stats.rows.all(
		|r| {
			x = DecisionRollouts.at(opportunities, r.id).to_f64() / den.to_f64()
			band = DecisionRollouts.absolute(DecisionRollouts.empirical(r, 0), stats.margin)
			r.missing == 0 and band.lo <= x and x <= band.hi
		},
	) {
		return Err("chosen fixed audit seed outside analytic envelope")
	}
	diff = (oracle.stake.u - oracle.pass.u).to_f64() / den.to_f64()
	band = DecisionRollouts.gap(DecisionRollouts.at(stats.rows, 1), DecisionRollouts.at(stats.rows, 0), 0, stats.margin)
	if diff < band.lo or diff > band.hi {
		return Err("paired interval missed analytic value")
	}
	table = DecisionRollouts.evaluate(labels, 0, 10, "red-card-stable-tip", trials, seed, reply)?
	Ok("{\"exact_denominator\":${den.to_str()},\"exact_win_numerators\":${Json.to_str(opportunities)},\"table\":${table}}")
}

main! = |_| {
	out = audit(1024).map_err(|_| FailedAudit)?
	Stdout.line!(out)
}

expect audit(64).is_ok()
