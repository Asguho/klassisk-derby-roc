import engine.Betting
import DuelBetting
import Endgame
import engine.Matchups

JointBetStudy := {}.{
	# Caller supplies one mutually exclusive row per terminal outcome or group
	# of outcomes with identical payoffs under every personal allocation.
	options : I64, I64, I64, List(DuelBetting.Row) -> List(DuelBetting.Move)
	options = |seat, cash, colors, rows| Betting.legal(colors, cash).map(
		|bet| {
			marks = rows.map(
				|r| {
					base = if seat == 0 {
						r.base.a
					} else if seat == 1 {
						r.base.b
					} else {
						r.base.c
					}
					base + Betting.delta(bet, r.color, r.odds)
				},
			)
			ev = rows.fold_with_index(0.I128, |acc, r, i| acc + r.weight * Endgame.at(marks, i).to_i128())
			{ bet, marks, ev }
		},
	)
	run = |input| {
		lines = input.trim().split_on("\n").map(Str.trim).keep_if(|s| !s.is_empty() and !s.starts_with("#"))
		if lines.len() < 3 {
			return Err("Expected color count, three bankrolls, then payoff rows")
		}
		colors = I64.from_str(Endgame.at(lines, 0)) ?? return Err("Invalid color count")
		if colors < 1 or colors > 3 {
			return Err("Expected 1..3 distinct colors")
		}
		cash = DuelBetting.triple(Endgame.at(lines, 1))?
		if [cash.a, cash.b, cash.c].any(|n| n < 0) {
			return Err("Require nonnegative bankrolls")
		}
		var $rows = []
		var $mass = 0.I128
		for line in lines.drop_first(2) {
			(weight, color, odds, base) = match Matchups.words(line) {
				[w, h, q, x, y, z] => (
					I128.from_str(w) ?? return Err("Invalid probability weight"),
					I64.from_str(h) ?? return Err("Invalid winner color"),
					I64.from_str(q) ?? return Err("Invalid multiplier"),
					DuelBetting.triple(Str.join_with([x, y, z], " "))?,
				)
				_ => return Err("Expected mass, color (-1 for refund), odds, and three pre-bet terminal wealths")
			}
			if weight <= 0 or weight > 2432902008176640000 - $mass {
				return Err("Weights must sum to at most 20!")
			}
			if color < -1 or color >= colors or odds < 0 or odds > 20 or (color == -1 and odds != 0) {
				return Err("Invalid winner or odds")
			}
			$mass = $mass + weight
			$rows = $rows.append({ weight, color, odds, base })
		}
		ma = options(0, cash.a, colors, $rows)
		mb = options(1, cash.b, colors, $rows)
		mc = options(2, cash.c, colors, $rows)
		roots = DuelBetting.branches($rows, ma, mb, mc)
		best = DuelBetting.leading(roots)
		output = roots.map(|q| DuelBetting.json(q, ma, mb, mc))
		counts = [ma.len(), mb.len(), mc.len()]
		Ok("{\"status\":\"exact-conditional\",\"scope\":\"fixed terminal wealth rows; three public sequential betting choices\",\"seat_action_counts\":${Json.to_str(counts)},\"full_profiles\":${(ma.len() * mb.len() * mc.len()).to_str()},\"win_denominator\":\"${(6 * $mass).to_str()}\",\"wealth_denominator\":\"${$mass.to_str()}\",\"optimal\":${DuelBetting.json(best, ma, mb, mc)},\"root_actions_with_optimal_replies\":[${Str.join_with(output, ",")}]}")
	}
}
