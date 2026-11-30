import MixedPlay

## Support enumeration for two strategic seats. Candidate distributions
## are obtained by exact integer determinants and verified by all deviations.
MixedSupport :: [].{
	Found : [Absent, Found(MixedPlay.Certificate)]
	Answer : { search : Found, pairs : U64, checked : U64 }
	Matrix : List(List(I128))
	Distribution : { weights : List(I64), den : I64 }

	combinations : U64, U64, U64 -> List(List(U64))
	combinations = |start, n, k| {
		if k == 0 {
			return [[]]
		}
		var $out = []
		var $i = start
		while $i + k <= n {
			for tail in combinations($i + 1, n, k - 1) {
				$out = $out.append([$i].concat(tail))
			}
			$i = $i + 1
		}
		$out
	}

	det : Matrix -> I128
	det = |m| match m {
		[] => 1
		[first, .. as rest] => first.fold_with_index(
			0,
			|sum, value, i| {
				if value == 0 {
					return sum
				}
				term = value * det(rest.map(|r| r.drop_at(i)))
				if i % 2 == 0 {
					sum + term
				} else {
					sum - term
				}
			},
		)
	}

	gcd : I128, I128 -> I128
	gcd = |a, b| if b == 0 {
		a
	} else {
		gcd(b, a % b)
	}

	## For a fixed own support, solve the opposite seat's probabilities
	## from indifference among supported own moves and normalization.
	indifferent : Matrix, List(U64), List(U64) -> Try(Distribution, [Singular, NotPositive, LargeDenominator])
	indifferent = |pay, ours, theirs| {
		baseline = MixedPlay.at(pay, MixedPlay.at(ours, 0))
		var $m = [List.repeat(1.I128, theirs.len())]
		for action in ours.drop_first(1) {
			row = MixedPlay.at(pay, action)
			$m = $m.append(theirs.map(|j| MixedPlay.at(row, j) - MixedPlay.at(baseline, j)))
		}
		m = $m
		signed = det(m)
		if signed == 0 {
			return Err(Singular)
		}
		sign = if signed < 0 {
			-1.I128
		} else {
			1.I128
		}
		denom = signed * sign
		var $divisor = denom
		var $ns = []
		for j in (0.U64).until(theirs.len()) {
			col = m.map_with_index(
				|row, i| MixedPlay.replace(
					row,
					j,
					if i == 0 {
						1.I128
					} else {
						0.I128
					},
				),
			)
			numerator = sign * det(col)
			if numerator <= 0 {
				return Err(NotPositive)
			}
			$divisor = gcd($divisor, numerator)
			$ns = $ns.append(numerator)
		}
		divisor = $divisor
		d = denom // divisor
		if d > 1000 {
			return Err(LargeDenominator)
		}
		Ok({ weights: $ns.map(|x| (x // divisor).to_i64_wrap()), den: d.to_i64_wrap() })
	}

	paid : U64, U64, U64 -> I128
	paid = |own, r1, r2| {
		if own < r1 or own < r2 {
			return 0
		}
		if own == r1 and own == r2 {
			return 2
		}
		if own == r1 or own == r2 {
			return 3
		}
		6
	}
	matrix : MixedPlay.Table, U64, U64, U64 -> Matrix
	matrix = |table, own, other, fixed| MixedPlay.at(table.seats, own).map_with_index(
		|_, i|
			MixedPlay.at(table.seats, other).map_with_index(
				|_, j| table.rows.fold(
					0,
					|sum, row| {
						ours = MixedPlay.at(MixedPlay.at(row.ranks, own), i)
						theirs = MixedPlay.at(MixedPlay.at(row.ranks, other), j)
						passive = MixedPlay.at(MixedPlay.at(row.ranks, fixed), 0)
						sum + row.weight.to_i128() * paid(ours, theirs, passive)
					},
				),
			),
	)
	expand : U64, List(U64), Distribution, I64 -> List(I64)
	expand = |n, support, d, total| {
		var $counts = List.repeat(0.I64, n)
		for (j, i) in support.iter().with_index() {
			$counts = MixedPlay.replace($counts, i, MixedPlay.at(d.weights, j) * (total // d.den))
		}
		$counts
	}
	discover : MixedPlay.Table -> Try(Answer, Str)
	discover = |table| {
		active = [0.U64, 1, 2].keep_if(|s| MixedPlay.at(table.seats, s).len() > 1)
		(a, b) = match active {
			[x, y] => (x, y)
			_ => return Err("support search requires exactly two seats with choices")
		}
		c = 3 - a - b
		na = MixedPlay.at(table.seats, a).len()
		nb = MixedPlay.at(table.seats, b).len()
		if na > 7 or nb > 7 {
			return Err("this exact support search accepts at most seven actions per active seat")
		}
		pa = matrix(table, a, b, c)
		pb = matrix(table, b, a, c)
		var $answer = { search: Absent, pairs: 0.U64, checked: 0.U64 }
		for k in (1.U64).to(na.min(nb).min(4)) {
			sa = combinations(0, na, k)
			sb = combinations(0, nb, k)
			for ra in sa {
				for rb in sb {
					$answer = { ..$answer, pairs: $answer.pairs + 1 }
					match (indifferent(pa, ra, rb), indifferent(pb, rb, ra)) {
						(Ok(q), Ok(p)) => {
							common = p.den * q.den // gcd(p.den.to_i128(), q.den.to_i128()).to_i64_wrap()
							if common <= 1000 {
								counts_a = expand(na, ra, p, common)
								counts_b = expand(nb, rb, q, common)
								counts = [0.U64, 1, 2].map(
									|s| if s == a {
										counts_a
									} else if s == b {
										counts_b
									} else {
										[common]
									},
								)
								cert = MixedPlay.certify(table, counts, common)
								$answer = { ..$answer, checked: $answer.checked + 1 }
								if cert.worst == 0 {
									if cert.tie_gain.all(|g| g == 0) {
										return Ok({ ..$answer, search: Found(cert) })
									}
									match $answer.search {
										Absent => {
											$answer = { ..$answer, search: Found(cert) }
										}
										Found(_) => {}
									}
								}
							}
						}
						_ => {}
					}
				}
			}
		}
		Ok($answer)
	}
}
expect MixedSupport.det([[1, 1, 1], [1, 3, -1], [5, 2, 0]]) == -16
expect MixedSupport.combinations(0, 5, 2).len() == 10
