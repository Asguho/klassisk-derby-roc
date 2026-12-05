import engine.Betting
import Endgame
import engine.HorseData
import engine.Matchups

DuelBetting := {}.{
	Numbers : { a : I64, b : I64, c : I64 }
	Wide : { a : I128, b : I128, c : I128 }
	Quote : [Printed(I64), Unmarked, Absent, Refund]
	Raw : { weight : I128, winner : I64, quote : Quote, runner : I64, lame : I64 }
	Terms : { names : List(Str), starter : I64, unmarked : I64, absent : I64, cash : Numbers, wealth : Numbers, prizes : Numbers, rows : List(Raw), mass : I128 }
	Row : { weight : I128, color : I64, odds : I64, base : Numbers }
	Move : { bet : Betting.Bet, marks : List(I64), ev : I128 }
	Choice : { a : U64, b : U64, c : U64, win : Wide, ev : Wide }
	at = |xs, i| Endgame.at(xs, i)
	zero : Wide
	zero = { a: 0, b: 0, c: 0 }

	triple : Str -> Try(Numbers, Str)
	triple = |line| match Endgame.numbers(line)? {
		[a, b, c] if [a, b, c].all(|v| v >= -1000000000000 and v <= 1000000000000) => Ok({ a, b, c })
		_ => Err("expected three amounts within one trillion kr")
	}
	parse : Str -> Try(Terms, Str)
	parse = |contents| {
		lines = contents.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		if lines.len() < 8 {
			return Err("expected two horse names, starter, odds, cash, wealth, awards and weighted cells")
		}
		x = HorseData.find(at(lines, 0)) ?? return Err("unknown color-zero horse")
		y = HorseData.find(at(lines, 1)) ?? return Err("unknown color-one horse")
		if x.color == y.color {
			return Err("this projection requires two distinct participating colors")
		}
		starter = I64.from_str(at(lines, 2)) ?? return Err("invalid initial mover")
		if starter != 0 and starter != 1 {
			return Err("starter must be 0 or 1")
		}
		(u, a) = match Endgame.numbers(at(lines, 3))? {
			[i, j] if i >= 0 and j >= 0 and i <= 1000000 and j <= 1000000 => (i, j)
			_ => return Err("expected two sensitivity multipliers 0..1000000")
		}
		cash = triple(at(lines, 4))?
		wealth = triple(at(lines, 5))?
		prizes = triple(at(lines, 6))?
		if [cash.a, cash.b, cash.c, prizes.a, prizes.b, prizes.c].any(|n| n < 0) {
			return Err("cash, winner premium, runner premium and lameness loss must be nonnegative")
		}
		var $rows = []
		var $mass = 0.I128
		for l in lines.drop_first(7) {
			(m, w, q, r, h) = match Matchups.words(l) {
				[t0, t1, t2, t3, t4] => (t0, t1, t2, t3, t4)
				_ => return Err("expected MASS WINNER PRINTED_OR_U_A_R RUNNER LAME_MASK")
			}
			weight = I128.from_str(m) ?? return Err("invalid weight")
			if weight <= 0 or weight > 2432902008176640000 - $mass {
				return Err("total weight must be positive and at most 20!")
			}
			winner = I64.from_str(w) ?? return Err("invalid winner")
			runner = I64.from_str(r) ?? return Err("invalid runner")
			lame = I64.from_str(h) ?? return Err("invalid lameness mask")
			if winner < -1 or winner > 1 or runner < -1 or runner > 1 or lame < 0 or lame > 3 {
				return Err("invalid placing or lameness mask")
			}
			quote = match q {
				"U" => Unmarked
				"A" => Absent
				"R" => Refund
				_ => {
					n = I64.from_str(q) ?? return Err("invalid quoted odds")
					if n < 0 or n > 1000000 {
						return Err("invalid quoted odds")
					}
					Printed(n)
				}
			}
			if winner == -1 {
				if runner != -1 or quote != Refund {
					return Err("abandoned race must refund all markers")
				}
			} else {
				if runner == winner or quote == Refund or (runner == -1) != (quote == Absent) {
					return Err("odds and runner inconsistent")
				}
				if (winner == 0 or runner == 0) and lame % 2 == 1 {
					return Err("lame placed horse")
				}
				if (winner == 1 or runner == 1) and lame >= 2 {
					return Err("lame placed horse")
				}
			}
			$mass = $mass + weight
			$rows = $rows.append({ weight, winner, quote, runner, lame })
		}
		Ok({ names: [x.name, y.name], starter, unmarked: u, absent: a, cash, wealth, prizes, rows: $rows, mass: $mass })
	}

	# Net expected gain per kr, as (a + b*unmarked + c*absent)/mass.
	coefficients : List(Raw), I64 -> Wide
	coefficients = |raw, color| raw.fold(
		zero,
		|t, r| {
			if r.quote == Refund {
				return t
			}
			k = { ..t, a: t.a - r.weight }
			if r.winner != color {
				return k
			}
			match r.quote {
				Printed(n) => { ..k, a: k.a + r.weight * n.to_i128() }
				Unmarked => { ..k, b: k.b + r.weight }
				Absent => { ..k, c: k.c + r.weight }
				Refund => k
			}
		},
	)
	rows : Terms -> List(Row)
	rows = |k| {
		var $out = []
		for r in k.rows {
			g = match r.quote {
				Printed(n) => n
				Unmarked => k.unmarked
				Absent => k.absent
				Refund => 0
			}
			bonus = |i, old, lost| old + (
				if r.winner == i {
					k.prizes.a
				} else if r.runner == i {
					k.prizes.b
				} else {
					0
				}
			) - (
				if lost {
					k.prizes.c
				} else {
					0
				}
			)
			base = { a: bonus(0, k.wealth.a, r.lame % 2 == 1), b: bonus(1, k.wealth.b, r.lame >= 2), c: k.wealth.c }
			match $out.find_first_index(|z| z.color == r.winner and z.odds == g and z.base == base) {
				Ok(i) => {
					$out = $out.update(i, |z| { ..z, weight: z.weight + r.weight }) ?? crash "missing matched betting cell"
				}
				Err(_) => {
					$out = $out.append({ color: r.winner, odds: g, base, weight: r.weight })
				}
			}
		}
		$out
	}
	moves : I64, I64, List(Row) -> List(Move)
	moves = |seat, cash, cells| Betting.legal(2, cash).map(
		|bet| {
			marks = cells.map(
				|r| (
					if seat == 0 {
						r.base.a
					} else if seat == 1 {
						r.base.b
					} else {
						r.base.c
					}
				) + Betting.delta(bet, r.color, r.odds),
			)
			ev = cells.fold_with_index(0.I128, |s, r, i| s + r.weight * at(marks, i).to_i128())
			{ bet, marks, ev }
		},
	)
	prefer = |win, ev, old_win, old_ev| win > old_win or (win == old_win and ev > old_ev)
	follower : List(Row), Move, Move, List(Move) -> U64
	follower = |cells, a, b, options| {
		var $max = -1.I128
		var $ev = 0.I128
		var $which = 0.U64
		for (j, c) in options.iter().with_index() {
			n = cells.fold_with_index(0.I128, |s, r, i| s + r.weight * Endgame.sixths(at(c.marks, i), at(a.marks, i), at(b.marks, i)).to_i128())
			if prefer(n, c.ev, $max, $ev) {
				$max = n
				$ev = c.ev
				$which = j
			}
		}
		$which
	}
	score : List(Row), Move, Move, Move -> Wide
	score = |cells, a, b, c| cells.fold_with_index(
		zero,
		|v, r, i| {
			x = at(a.marks, i)
			y = at(b.marks, i)
			z = at(c.marks, i)
			{
				a: v.a + r.weight * Endgame.sixths(x, y, z).to_i128(),
				b: v.b + r.weight * Endgame.sixths(y, x, z).to_i128(),
				c: v.c + r.weight * Endgame.sixths(z, x, y).to_i128(),
			}
		},
	)
	branches : List(Row), List(Move), List(Move), List(Move) -> List(Choice)
	branches = |cells, ma, mb, mc| ma.map_with_index(
		|a, i| {
			var $best = { a: i, b: 0, c: 0, win: { ..zero, b: -1 }, ev: zero }
			for (j, b) in mb.iter().with_index() {
				q = follower(cells, a, b, mc)
				c = at(mc, q)
				v = score(cells, a, b, c)
				if prefer(v.b, b.ev, $best.win.b, $best.ev.b) {
					$best = { a: i, b: j, c: q, win: v, ev: { a: a.ev, b: b.ev, c: c.ev } }
				}
			}
			$best
		},
	)
	wide = |v| "[${v.a.to_str()},${v.b.to_str()},${v.c.to_str()}]"
	json = |q, ma, mb, mc| {
		chips = [at(ma, q.a), at(mb, q.b), at(mc, q.c)].map(|m| Betting.describe(m.bet))
		"{\"chips\":[${Str.join_with(chips, ",")}],\"win_numerators\":${wide(q.win)},\"wealth_numerators\":${wide(q.ev)}}"
	}

	# Policies cannot change across an open interval with no terminal ties
	# between seat zero and an opponent. Own expected wealth shifts by the
	# same offset for all actions and the other two EVs do not change.
	cutoffs : List(Row), List(Move), List(Move), List(Move) -> List(I64)
	cutoffs = |cells, ma, mb, mc| {
		var $out = Dict.empty()
		both = mb.concat(mc)
		for (i, _) in cells.iter().with_index() {
			focal = ma.map(|m| at(m.marks, i))
			rivals = both.map(|m| at(m.marks, i))
			for x in focal {
				for y in rivals {
					$out = $out.insert(y - x, True)
				}
			}
		}
		$out.keys().sort()
	}
	leading = |opts| opts.fold(
		at(opts, 0),
		|old, z| if prefer(z.win.a, z.ev.a, old.win.a, old.ev.a) {
			z
		} else {
			old
		},
	)
	chip_word = |m| Str.join_with(
		m.bet.chips.map(
			|i| if i == 0 {
				"F"
			} else if i == 1 {
				"S"
			} else {
				"-"
			},
		),
		"",
	)
	Family : { low : Str, high : Str, exemplar : I64 }
	family = |cuts| {
		var $all = [{ low: "-inf", high: (at(cuts, 0) - 1).to_str(), exemplar: at(cuts, 0) - 1 }]
		for (i, n) in cuts.iter().with_index() {
			$all = $all.append({ low: n.to_str(), high: n.to_str(), exemplar: n })
			match cuts.get(i + 1) {
				Ok(next) if next > n + 1 => {
					$all = $all.append({ low: (n + 1).to_str(), high: (next - 1).to_str(), exemplar: n + 1 })
				}
				Err(_) => {
					$all = $all.append({ low: (n + 1).to_str(), high: "+inf", exemplar: n + 1 })
				}
				_ => {}
			}
		}
		$all
	}
	leads : Str -> Try(Str, Str)
	leads = |input| {
		k = parse(input)?
		cells = rows(k)
		ma = moves(0, k.cash.a, cells)
		mb = moves(1, k.cash.b, cells)
		mc = moves(2, k.cash.c, cells)
		ranges = family(cutoffs(cells, ma, mb, mc))
		var $lines = ["lead_from,lead_to,first_color_second_color_chips_0,chips_1,chips_2,win0,win1,win2,wealth0_at_zero,wealth1,wealth2"]
		for zone in ranges {
			z = zone.exemplar
			shift = z.to_i128() * k.mass
			shifted = ma.map(|m| { ..m, marks: m.marks.map(|v| v + z), ev: m.ev + shift })
			q = leading(branches(cells, shifted, mb, mc))
			chips = [at(shifted, q.a), at(mb, q.b), at(mc, q.c)].map(chip_word)
			v = [q.win.a, q.win.b, q.win.c, q.ev.a - shift, q.ev.b, q.ev.c].map(I128.to_str)
			$lines = $lines.append(Str.join_with([zone.low, zone.high].concat(chips).concat(v), ","))
		}
		Ok(Str.join_with($lines, "\n"))
	}

	run : Str -> Try(Str, Str)
	run = |input| {
		k = parse(input)?
		cells = rows(k)
		ma = moves(0, k.cash.a, cells)
		mb = moves(1, k.cash.b, cells)
		mc = moves(2, k.cash.c, cells)
		opts = branches(cells, ma, mb, mc)
		first = at(opts, 0)
		pick = leading(opts)
		ev = opts.fold(
			first,
			|old, z| if z.ev.a > old.ev.a {
				z
			} else {
				old
			},
		)
		coeff = Str.join_with([0.I64, 1].map(|c| wide(coefficients(k.rows, c))), ",")
		won = [0.I64, 1, -1].map(
			|c| k.rows.fold(
				0.I128,
				|n, r| if r.winner == c {
					n + r.weight
				} else {
					n
				},
			).to_str(),
		)
		names = Str.join_with(k.names.map(Str.inspect), ",")
		Ok("{\"status\":\"exact_conditional_sequential_betting\",\"mode\":\"three_public_bettors_fixed_nonbet_wealth\",\"horses_by_color\":[${names}],\"first_runner\":${k.starter.to_str()},\"unmarked_assumption\":${k.unmarked.to_str()},\"absent_assumption\":${k.absent.to_str()},\"mass_denominator\":${k.mass.to_str()},\"winner_and_refund_mass\":[${Str.join_with(won, ",")}],\"net_per_kr_constant_unmarked_absent\":[${coeff}],\"win_denominator\":${(k.mass * 6).to_str()},\"wealth_denominator\":${k.mass.to_str()},\"rows\":${cells.len().to_str()},\"legal_counts\":[${ma.len().to_str()},${mb.len().to_str()},${mc.len().to_str()}],\"complete_profiles\":${(ma.len() * mb.len() * mc.len()).to_str()},\"optimal\":${json(pick, ma, mb, mc)},\"root_ev_max_with_replies\":${json(ev, ma, mb, mc)},\"root_pass_with_replies\":${json(first, ma, mb, mc)}}")
	}
}

# Numeric quotes, unknown live runner-up, unknown sole survivor and refund
# coexist. One-kr returns include the stake cost exactly once on a played finish.
expect {
	k = DuelBetting.parse("Figaro\nTristan\n0\n2 7\n300 200 100\n900 1000 1000\n0 0 0\n3 0 5 1 0\n2 0 A -1 2\n1 1 U 0 0\n4 -1 R -1 3") ?? crash "test fixture"
	DuelBetting.coefficients(k.rows, 0) == { a: 9, b: 0, c: 2 } and DuelBetting.coefficients(k.rows, 1) == { a: -6, b: 1, c: 0 }
}

# Endgame's older bounded I64 solver provides a second exact implementation
# for suitably small weights. Compare every root continuation after sorting
# its ranked output back into the physical enumeration order.
expect {
	k = DuelBetting.parse("Figaro\nTristan\n0\n2 7\n300 200 100\n900 1000 1000\n0 0 0\n3 0 5 1 0\n2 0 A -1 2\n1 1 U 0 0\n4 -1 R -1 3") ?? crash "test fixture"
	ordinary = Endgame.parse("sequential-raw\n300 200 100\n2\n3 0 5 900 1000 1000\n2 0 7 900 1000 1000\n1 1 2 900 1000 1000\n4 -1 0 900 1000 1000") ?? crash "test reference"
	known = Endgame.solve(ordinary)
	cells = DuelBetting.rows(k)
	actual = DuelBetting.branches(cells, DuelBetting.moves(0, 300, cells), DuelBetting.moves(1, 200, cells), DuelBetting.moves(2, 100, cells))
	actual.all(
		|q| {
			z = known.choices.find_first(|row| row.a == q.a) ?? return False
			z.b == q.b and z.c == q.c and q.win == { a: z.utility.a.to_i128(), b: z.utility.b.to_i128(), c: z.utility.c.to_i128() } and q.ev == { a: z.ev.a.to_i128(), b: z.ev.b.to_i128(), c: z.ev.c.to_i128() }
		},
	)
}
expect DuelBetting.parse("Figaro\nTristan\n0\n2 2\n100 100 100\n0 0 0\n0 0 0\n1 0 A 1 0").is_err()
expect DuelBetting.parse("Figaro\nTristan\n0\n2 2\n100 100 100\n0 0 0\n0 0 0\n2432902008176640001 0 2 1 0").is_err()

expect {
	z = DuelBetting.family([-1.I64, 0, 4])
	z.map(|v| (v.low, v.high, v.exemplar)) == [("-inf", "-2", -2), ("-1", "-1", -1), ("0", "0", 0), ("1", "3", 1), ("4", "4", 4), ("5", "+inf", 5)]
}
