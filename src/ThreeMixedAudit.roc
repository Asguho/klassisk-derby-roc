import engine.Betting
import Endgame
import MixedPlay
import ThreeMixed

## Verification for the small fixed regression kernels, by expanding every joint
## pure rival action and every outcome. Separate from the rank/CDF algorithm.
ThreeMixedAudit := {}.{
	Row : { color : I64, base : List(I64) }
	Value : { points : I64, wealth : I64 }
	at = |xs, i| xs.get(i) ?? crash "invalid audit fixture"

	measure : List(Row), List(Betting.Bet), U64 -> Value
	measure = |rows, bets, seat| {
		rows.fold(
			{ points: 0, wealth: 0 },
			|sum, row| {
				marks = bets.map_with_index(|bet, i| at(row.base, i) + Betting.delta(bet, row.color, rows.len().to_i64_wrap()))
				top = marks.max() ?? crash "missing seat"
				w = at(marks, seat)
				points = if w == top {
					6 // marks.count_if(|m| m == top).to_i64_wrap()
				} else {
					0
				}
				{ points: sum.points + points, wealth: sum.wealth + w }
			},
		)
	}
	better = |a, b| a.points > b.points or (a.points == b.points and a.wealth > b.wealth)
	ordered = |seat, ours, next, prev| match seat {
		0 => [ours, next, prev]
		1 => [prev, ours, next]
		_ => [next, prev, ours]
	}
	# Given independent rival counts, return unnormalized exact deviation
	# values, and test every positive-weight action is lexicographically best.
	deviations : List(Row), List(Betting.Bet), List(List(I64)), U64 -> List(Value)
	deviations = |rows, menu, counts, seat| {
		next = at(counts, (seat + 1) % 3)
		prev = at(counts, (seat + 2) % 3)
		menu.map(
			|a| {
				var $sum = { points: 0.I64, wealth: 0.I64 }
				for (i, b) in menu.iter().with_index() {
					if at(next, i) > 0 {
						for (j, c) in menu.iter().with_index() {
							weight = at(next, i) * at(prev, j)
							if weight > 0 {
								value = measure(rows, ordered(seat, a, b, c), seat)
								$sum = { points: $sum.points + value.points * weight, wealth: $sum.wealth + value.wealth * weight }
							}
						}
					}
				}
				$sum
			},
		)
	}
	census = |rows, menu| {
		var $pure = 0.U64
		for a in menu {
			for b in menu {
				for c in menu {
					bets = [a, b, c]
					if [0.U64, 1, 2].all(
						|s| {
							old = measure(rows, bets, s)
							!menu.any(|dev| better(measure(rows, ordered(s, dev, at(bets, (s + 1) % 3), at(bets, (s + 2) % 3)), s), old))
						},
					) {
						$pure = $pure + 1
					}
				}
			}
		}
		$pure
	}

	check : Str, U64 -> Bool
	check = |text, pures| {
		k = Endgame.parse(text) ?? return False
		acts = [0.U64, 1, 2].map(|s| Endgame.actions(k, s.to_i64_wrap(), 100))
		tbl = MixedPlay.prepare(k.rows.map(|r| r.weight), acts.map(|ss| ss.map(|a| { wealth: a.wealth, ev: a.ev })))
		answer = ThreeMixed.discover(tbl) ?? return False
		cert = match answer.search {
			Found(x) => x
			Absent => return False
		}
		menu = Betting.legal(k.colors, 100)
		rows = k.rows.map(|r| { color: r.color, base: [r.base.a, r.base.b, r.base.c] })
		census(rows, menu) == pures and [0.U64, 1, 2].all(
			|s| {
				all = deviations(rows, menu, cert.counts, s)
				counts = at(cert.counts, s)
				ok = all.map_with_index(|v, i| at(counts, i) == 0 or !all.any(|alt| better(alt, v)))
				from_atoms = all.fold_with_index(0, |sum, v, i| sum + v.points * at(counts, i))
				ok.all(|b| b) and counts.count_if(|c| c > 0) == 2 and from_atoms == at(cert.win, s)
			},
		)
	}
}

expect ThreeMixedAudit.check("simultaneous-support\n100 100 100\n2\n1 0 2 1000 1000 1000\n1 1 2 1000 1000 1000", 6)

expect ThreeMixedAudit.check("simultaneous-support\n100 100 100\n2\n1 0 2 1000 1150 950\n1 1 2 1000 1050 950", 0)

expect ThreeMixedAudit.check("simultaneous-support\n100 100 100\n3\n1 0 3 1000 1200 800\n1 1 3 1000 800 1100\n1 2 3 1000 1200 1200", 0)
