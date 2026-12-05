app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.OsStr
import pf.Stdout
import FullRaceEnvelope
import engine.Matchups

main! : List(OsStr) => Try({}, _)
main! = |args| {
	count = args.map(OsStr.display).first() ?? return Err(Usage)
	n = U64.from_str(count) ?? return Err(Usage)
	if n > 100000 {
		return Err(InvalidCount)
	}
	Stdout.line!("profile,unmarked_ceiling,status,analytical_margin,minimum_net_cash,independently_sampled,smallest_realized_margin_sixths")?
	for (label, state) in [("credit", FullRaceEnvelope.modest), ("cash", FullRaceEnvelope.cash_only), ("all-cli", FullRaceEnvelope.all_cli_odds)] {
		b = FullRaceEnvelope.bounds(state) ?? return Err(InvalidInput)
		if !b.certified {
			return Err(Uncertified)
		}
		var $lowest = 900000000.I64
		for i in (0.U64).until(n) {
			seed = Matchups.race_seed(670000, i)
			# Fixed non-adaptive smoke policies cover both endpoints of the
			# unprinted-odds range and both betting/insurance choices.
			gross = if (i % 4) < 2 {
				0
			} else {
				state.cap
			}
			v = FullRaceEnvelope.play(state, seed, gross, i % 2 == 0) ?? return Err(Frontier)
			margin = v.wealth_sixths.p2 - v.wealth_sixths.p0.max(v.wealth_sixths.p1)
			if v.utility_sixths != { p0: 0, p1: 0, p2: 6 } or margin < 6 * b.margin {
				return Err(Counterexample)
			}
			$lowest = $lowest.min(margin)
		}
		low = if n == 0 {
			"NA"
		} else {
			$lowest.to_str()
		}
		Stdout.line!("${label},${state.cap.to_str()},exact-primary,${b.margin.to_str()},${b.credit_floor.to_str()},${n.to_str()},${low}")?
	}
	Ok({})
}
