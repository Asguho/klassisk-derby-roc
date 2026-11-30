## Simultaneous one-shot product strategies for a finite betting kernel.
## Empirical play proposes profiles. Every reported unilateral regret is
## evaluated against every legal deviation using integer arithmetic.
MixedPlay :: [].{
	Move : { wealth : List(I64), ev : I64 }
	Row : { weight : I64, ranks : List(List(U64)), levels : U64 }
	Table : { rows : List(Row), seats : List(List(Move)) }
	Counts : List(List(I64))
	Cdf : { below : I64, equal : I64 }
	Certificate : { counts : Counts, turns : I64, win : List(I64), wealth : List(I128), best : List(U64), regret : List(I64), tie_gain : List(I128), worst : I64 }

	at : List(item), U64 -> item
	at = |xs, i| xs.get(i) ?? crash "mixed table index"
	replace : List(item), U64, item -> List(item)
	replace = |xs, i, x| xs.set(i, x) ?? crash "mixed table shape"

	prepare : List(I64), List(List(Move)) -> Table
	prepare = |weights, seats| {
		rows = weights.map_with_index(
			|weight, i| {
				values = seats.map(|moves| moves.map(|m| at(m.wealth, i)))
				var $lookup = Dict.empty()
				for value in List.join(values).sort() {
					if !$lookup.contains(value) {
						$lookup = $lookup.insert(value, $lookup.len())
					}
				}
				lookup = $lookup
				{ weight, levels: lookup.len(), ranks: values.map(|ws| ws.map(|w| lookup.get(w) ?? crash "unknown rank")) }
			},
		)
		{ rows, seats }
	}

	cdf : U64, List(U64), List(I64) -> List(Cdf)
	cdf = |levels, ranks, counts| {
		var $histogram = List.repeat(0, levels)
		var $i = 0
		for rank in ranks {
			$histogram = replace($histogram, rank, at($histogram, rank) + at(counts, $i))
			$i = $i + 1
		}
		var $out = []
		var $below = 0
		for equal in $histogram {
			$out = $out.append({ below: $below, equal })
			$below = $below + equal
		}
		$out
	}

	units : Cdf, Cdf -> I64
	units = |x, y| 6 * x.below * y.below + 3 * (x.equal * y.below + x.below * y.equal) + 2 * x.equal * y.equal

	utilities : Table, Counts -> List(List(I64))
	utilities = |table, counts| {
		var $out = table.seats.map(|s| List.repeat(0, s.len()))
		for row in table.rows {
			dist = row.ranks.map_with_index(|r, s| cdf(row.levels, r, at(counts, s)))
			var $s = 0
			var $new = []
			for previous in $out {
				other1 = at(dist, ($s + 1) % 3)
				other2 = at(dist, ($s + 2) % 3)
				ranks = at(row.ranks, $s)
				$new = $new.append(
					previous.map_with_index(
						|v, i| {
							rank = at(ranks, i)
							v + row.weight * units(at(other1, rank), at(other2, rank))
						},
					),
				)
				$s = $s + 1
			}
			$out = $new
		}
		$out
	}

	certify : Table, Counts, I64 -> Certificate
	certify = |table, counts, turns| {
		values = utilities(table, counts)
		var $win = []
		var $wealth = []
		var $regret = []
		var $tie_gain = []
		var $best = []
		var $s = 0
		var $worst = 0
		for seat_values in values {
			frequencies = at(counts, $s)
			moves = at(table.seats, $s)
			var $u = -1
			var $ev = 0
			var $idx = 0
			var $mix = 0
			var $money = 0.I128
			var $i = 0
			for v in seat_values {
				m = at(moves, $i)
				if v > $u or (v == $u and m.ev > $ev) {
					$u = v
					$ev = m.ev
					$idx = $i
				}
				frequency = at(frequencies, $i)
				$mix = $mix + frequency * v
				$money = $money + frequency.to_i128() * m.ev.to_i128()
				$i = $i + 1
			}
			gain = $u * turns - $mix
			$worst = $worst.max(gain)
			$win = $win.append($mix)
			$wealth = $wealth.append($money)
			$regret = $regret.append(gain)
			$tie_gain = $tie_gain.append(
				if gain == 0 {
					$ev.to_i128() * turns.to_i128() - $money
				} else {
					0
				},
			)
			$best = $best.append($idx)
			$s = $s + 1
		}
		{ counts, turns, win: $win, wealth: $wealth, regret: $regret, tie_gain: $tie_gain, best: $best, worst: $worst }
	}

	## Deterministic synchronous fictitious play. Retain the measured profile
	## with smallest maximum gain from unilateral deviation. Ties favor an
	## exactly lexicographic equilibrium when one has been reached.
	search : Table, U64 -> Certificate
	search = |table, steps| {
		var $counts = table.seats.map(|s| replace(List.repeat(0, s.len()), 0, 1))
		var $cert = certify(table, $counts, 1)
		var $best = $cert
		var $t = 0
		while $t < steps and ($best.worst != 0 or $best.tie_gain.any(|r| r != 0)) {
			hist = $counts
			$counts = $cert.best.map_with_index(
				|idx, s| {
					h = at(hist, s)
					replace(h, idx, at(h, idx) + 1)
				},
			)
			$cert = certify(table, $counts, $cert.turns + 1)
			old_n = $best.turns.to_i128()
			new_n = $cert.turns.to_i128()
			if $cert.worst.to_i128() * old_n * old_n * old_n < $best.worst.to_i128() * new_n * new_n * new_n or ($cert.worst == 0 and $cert.tie_gain.all(|r| r == 0)) {
				$best = $cert
			}
			$t = $t + 1
		}
		$best
	}
}

expect MixedPlay.units({ below: 0, equal: 1 }, { below: 0, equal: 1 }) == 2
expect MixedPlay.units({ below: 0, equal: 1 }, { below: 1, equal: 0 }) == 3
expect {
	pure_profile = [[{ wealth: [1], ev: 1 }], [{ wealth: [2], ev: 2 }], [{ wealth: [2], ev: 2 }]]
	cert = MixedPlay.search(MixedPlay.prepare([1], pure_profile), 16)
	cert.turns == 1 and cert.win == [0, 3, 3] and cert.worst == 0
}
