app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import Calibration
import engine.RaceFinance
import pf.OsStr
import pf.Stdout

# On the last straight, write down the settlement if the next horse gets a
# finishing draw. At a chosen number of earlier draws also consider waits
# with their actual frequency. Look at the same finishes for take and pass.
project : Calibration.Case, RaceFinance.State, U64, I64 -> Try(Calibration.Leaf, Str)
project = |c, state, depth, mass| {
	s = RaceFinance.advance(state)
	if s.race.phase == Won {
		score = Calibration.close(c, s)?
		return Ok({ u: mass * score.utility_sixths.p0, w: mass * score.wealth_sixths.p0 })
	}
	branches = RaceFinance.outcomes(s)
	first = branches.first() ?? return Err("no public draw")
	if depth == 0 {
		# The +2 card finishes from field 31. Where none remains, take the
		# printed forced queue head, or the lowest numbered available card.
		take = branches.find_first(|b| b.card == 1) ?? first
		child = RaceFinance.apply_card(s, take.card) ?? return Err("invalid projected draw")
		return project(c, child, 0, mass)
	}
	var $u = 0.I64
	var $w = 0.I64
	for b in branches {
		total = b.total.to_i64_wrap()
		if mass % total != 0 {
			return Err("inexact branch weight")
		}
		child = RaceFinance.apply_card(s, b.card) ?? return Err("invalid observed draw")
		v = project(c, child, depth - 1, mass // total * b.weight.to_i64_wrap())?
		$u = $u + v.u
		$w = $w + v.w
	}
	Ok({ u: $u, w: $w })
}

study : U64 -> Try(Str, Str)
study = |id| {
	c = Calibration.case_for(id)
	children = Calibration.children(c)
	exact = Calibration.reference(c, children)?
	var $out = [id.to_str(), c.kind, Calibration.hue(c.tip), exact.mass.to_str(), exact.pass.u.to_str(), exact.stake.u.to_str(), exact.pass.w.to_str(), exact.stake.w.to_str()]
	for depth in (0.U64).to(3) {
		a = project(c, Calibration.at(children, 0), depth, exact.mass)?
		b = project(c, Calibration.at(children, 1), depth, exact.mass)?
		$out = $out.append(
			if Calibration.choose_stake(a.u, b.u, a.w, b.w) {
				"1"
			} else {
				"0"
			},
		)
	}
	Ok(Str.join_with($out, ","))
}

main! = |args| {
	match args {
		[start, length] => {
			i = U64.from_str(OsStr.display(start))?
			n = U64.from_str(OsStr.display(length))?
			Stdout.line!("id,cohort,tip,mass,pass_u,take_u,pass_w,take_w,depth0,depth1,depth2,depth3")?
			for id in i.until(i + n) {
				row = study(id) ?? return Err(InvalidGeneratedCase)
				Stdout.line!(row)?
			}
			Ok({})
		}
		_ => Err(ExpectedStartAndCount)
	}
}
