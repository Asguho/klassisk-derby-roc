app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import SimpleBetRules
import engine.Betting
import DuelBetting
import Endgame
import pf.Path
import pf.Stdout
import pf.Stderr

# Each row fully specifies public rival stakes, pre-stake terminal endowments,
# and horse ownership exposure. Seat 2 owns no entrant in this projection.
row : DuelBetting.Terms, Str, [Fixed, Public, Guide] -> Try(Str, Str)
row = |kernel, line, mode| {
	ns = Endgame.numbers(line)?
	(a0, a1, a2, a3, b0, b1, b2, b3, wa, wb, wc, first, second, lame, cash) = match ns {
		[x0, x1, x2, x3, y0, y1, y2, y3, x, y, z, f, s, l, c] => (x0, x1, x2, x3, y0, y1, y2, y3, x, y, z, f, s, l, c)
		_ => return Err("Need two four-marker declarations, three estates, three horse exposures and spendable cash")
	}
	if [wa, wb, wc, first, second, lame, cash].any(|v| v < 0 or v > 1_000_000_000) {
		return Err("Invalid study amount")
	}
	cells = DuelBetting.rows({ ..kernel, wealth: { a: wa, b: wb, c: wc }, prizes: { a: first, b: second, c: lame } })
	if mode == Public {
		# All three bettors choose publicly, one at a time. Re-use the exact
		# rational continuation for every root commitment.
		tree = DuelBetting.branches(cells, DuelBetting.moves(0, cash, cells), DuelBetting.moves(1, 1800, cells), DuelBetting.moves(2, 1800, cells))
		return Ok(Str.join_with(tree.map(|r| "${r.win.a.to_str()}:${r.ev.a.to_str()}"), " "))
	}
	options = DuelBetting.moves(2, cash, cells)
	# The last bettor observes actual marker destinations of the earlier bettors.
	a = Betting.legal(2, 1800).find_first(|m| m.chips == [a0, a1, a2, a3]) ?? return Err("Illegal rival markers")
	b = Betting.legal(2, 1800).find_first(|m| m.chips == [b0, b1, b2, b3]) ?? return Err("Illegal rival markers")
	left = cells.map(|r| r.base.a + Betting.delta(a, r.color, r.odds))
	right = cells.map(|r| r.base.b + Betting.delta(b, r.color, r.odds))
	menu = if mode == Guide {
		options.keep_if(|m| SimpleBetRules.shortlisted(m.bet, a, b))
	} else {
		options
	}
	utility = |m| cells.fold_with_index(0.I128, |v, r, i| v + r.weight * Endgame.sixths(Endgame.at(m.marks, i), Endgame.at(left, i), Endgame.at(right, i)).to_i128())
	wins = menu.map(utility)
	if mode == Guide {
		if cash != 1800 {
			return Err("The fitted guide was validated with all four markers available. Specify 1800.")
		}
		var $best = 0.U64
		for i in (1.U64).until(menu.len()) {
			p = Endgame.at(wins, i)
			old = Endgame.at(wins, $best)
			if DuelBetting.prefer(p, Endgame.at(menu, i).ev, old, Endgame.at(menu, $best).ev) {
				$best = i
			}
		}
		chosen = Endgame.at(menu, $best).bet
		return Ok(Json.to_str({ status: "pooled-kernel-forecast", seat: 2, chips: chosen.chips, stake: chosen.total, candidates: menu.len(), forecast_win_numerator: Endgame.at(wins, $best).to_str(), forecast_denominator: (6 * kernel.mass).to_str() }))
	}
	values = menu.map_with_index(|m, i| "${Endgame.at(wins, i).to_str()}:${m.ev.to_str()}")
	Ok(Str.join_with(values, " "))
}

main! = |args| match args {
	[f] => {
		text = Path.from_os_str(f).read_utf8!()?
		parts = text.split_on("\n---\n")
		parsed = || {
			(a, b) = match parts {
				[x, y] => (x, y)
				_ => return Err("Expected duel kernel and situations")
			}
			k = DuelBetting.parse(a)?
			var $rows = []
			mode = if b.starts_with("public\n") {
				Public
			} else if b.starts_with("guide\n") {
				Guide
			} else {
				Fixed
			}
			lines = match mode {
				Public => b.drop_prefix("public\n")
				Guide => b.drop_prefix("guide\n")
				Fixed => b
			}
			for s in lines.trim().split_on("\n") {
				$rows = $rows.append(row(k, s, mode)?)
			}
			Ok(Str.join_with($rows, "\n"))
		}
		match parsed() {
			Ok(out) => Stdout.line!(out)
			Err(e) => {
				Stderr.line!(e)?
				Err(InvalidStudy)
			}
		}
	}
	_ => Err(NeedStudyPath)
}
