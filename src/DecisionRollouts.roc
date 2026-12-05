import engine.Game
import engine.Matchups
import engine.Scoring

DecisionRollouts := {}.{
	Continue : U64, U64 -> Try(Game.Outcome, Str)
	Wide : { p0 : I128, p1 : I128, p2 : I128 }
	Pair : { both : U64, wins : U64, losses : U64, sum : I64, sum_sq : I64 }
	Row : { id : U64, label : Str, trials : U64, missing : U64, u : Scoring.Seats, w : Wide, reasons : Dict(Str, U64), pair : Pair }
	Band : { lo : F64, hi : F64 }
	Stats : { rows : List(Row), seat : U8, selected : [None, Chosen(U64)], distinction : Str, margin : F64 }
	at = |xs, i| xs.get(i) ?? crash "decision table index"
	seat_value = |v, i| match i {
		0 => v.p0
		1 => v.p1
		_ => v.p2
	}

	# Separate analysis streams from the history seed. All legal alternatives
	# share exactly one fresh stream per trial, numbered from zero.
	trial_seed : U64, U64 -> U64
	trial_seed = |seed, t| Matchups.race_seed(seed.bitwise_xor(0xAD560D17DEC1510F), t)

	row : U64, Str -> Row
	row = |id, label| {
		id,
		label,
		trials: 0,
		missing: 0,
		u: { p0: 0, p1: 0, p2: 0 },
		w: { p0: 0, p1: 0, p2: 0 },
		reasons: Dict.empty(),
		pair: { both: 0, wins: 0, losses: 0, sum: 0, sum_sq: 0 },
	}

	add : Row, U8, Game.Outcome, Game.Outcome -> Try(Row, Str)
	add = |r, seat, current, reference| {
		next = { ..r, trials: r.trials + 1 }
		match current {
			Frontier(f) => {
				key = "race ${f.race.to_str()}: ${f.reason}"
				Ok({ ..next, missing: r.missing + 1, reasons: r.reasons.insert(key, (r.reasons.get(key) ?? 0) + 1) })
			}
			Terminal(t) => {
				u = t.utility_sixths
				if [u.p0, u.p1, u.p2].any(|v| v < 0 or v > 6) or u.p0 + u.p1 + u.p2 != 6 {
					return Err("Invalid terminal winning utility")
				}
				w = t.wealth_sixths
				total = { p0: r.u.p0 + u.p0, p1: r.u.p1 + u.p1, p2: r.u.p2 + u.p2 }
				estate = { p0: r.w.p0 + w.p0.to_i128(), p1: r.w.p1 + w.p1.to_i128(), p2: r.w.p2 + w.p2.to_i128() }
				pair = match reference {
					Frontier(_) => r.pair
					Terminal(other) => {
						d = seat_value(u, seat) - seat_value(other.utility_sixths, seat)
						old = r.pair
						{
							both: old.both + 1,
							wins: old.wins + (
								if d > 0 {
									1
								} else {
									0
								}
							),
							losses: old.losses + (
								if d < 0 {
									1
								} else {
									0
								}
							),
							sum: old.sum + d,
							sum_sq: old.sum_sq + d * d,
						}
					}
				}
				Ok({ ..next, u: total, w: estate, pair })
			}
		}
	}
	# 3K marginal intervals and K paired intervals, each requiring two tails.
	# log(160 K) rounded upward via powers of two.
	radius : U64, U64 -> F64
	radius = |k, n| {
		var $power = 1.U64
		var $bits = 0.U64
		while $power < 160 * k {
			$power = $power * 2
			$bits = $bits + 1
		}
		F64.sqrt($bits.to_f64() * 0.693148.F64 / (2.F64 * n.to_f64()))
	}
	empirical : Row, U8 -> Band
	empirical = |r, i| {
		den = 6.F64 * r.trials.to_f64()
		sum = seat_value(r.u, i)
		{ lo: sum.to_f64() / den, hi: (sum + 6 * r.missing.to_i64_wrap()).to_f64() / den }
	}
	absolute : Band, F64 -> Band
	absolute = |s, h| { lo: (s.lo - h).max(0), hi: (s.hi + h).min(1) }
	gap : Row, Row, U8, F64 -> Band
	gap = |r, reference, seat, h| {
		if r.id == reference.id {
			return { lo: 0, hi: 0 }
		}
		a = empirical(r, seat)
		b = empirical(reference, seat)
		{ lo: (a.lo - b.hi - 2 * h).max(-1), hi: (a.hi - b.lo + 2 * h).min(1) }
	}
	distinguishes : Row, Row, Row, U8, F64 -> Bool
	distinguishes = |a, b, ref, seat, h| absolute(empirical(a, seat), h).lo > absolute(empirical(b, seat), h).hi or gap(a, ref, seat, h).lo > gap(b, ref, seat, h).hi

	analyze : List(Str), U8, U64, U64, Continue -> Try(Stats, Str)
	analyze = |labels, seat, n, seed, continuation| {
		if seat > 2 or labels.is_empty() or n == 0 or n > 1000000 {
			return Err("Need a seat 0..2, legal actions and 1..1000000 future trials")
		}
		var $reference = []
		for t in (0.U64).until(n) {
			$reference = $reference.append(continuation(0, trial_seed(seed, t))?)
		}
		var $rows = []
		for (i, label) in labels.iter().with_index() {
			var $r = row(i, label)
			for (t, ref) in $reference.iter().with_index() {
				out = if i == 0 {
					ref
				} else {
					continuation(i, trial_seed(seed, t))?
				}
				$r = add($r, seat, out, ref)?
			}
			$rows = $rows.append($r)
		}
		rows = $rows
		h = radius(rows.len(), n)
		ref = at(rows, 0)
		var $best = ref
		for other in rows.drop_first(1) {
			a = seat_value(other.u, seat)
			b = seat_value($best.u, seat)
			if a > b or (a == b and other.missing == 0 and $best.missing == 0 and seat_value(other.w, seat) > seat_value($best.w, seat)) {
				$best = other
			}
		}
		best = $best
		if rows.len() == 1 {
			return Ok({ rows, seat, margin: h, selected: Chosen(0), distinction: "only-legal-action" })
		}
		safe = rows.all(|r| r.id == best.id or (r.missing == 0 and best.missing == 0) or seat_value(best.u, seat) > seat_value(r.u, seat) + 6 * r.missing.to_i64_wrap())
		resolved = safe and best.missing < n
		distinguished = resolved and rows.all(|r| r.id == best.id or distinguishes(best, r, ref, seat, h))
		selection = if resolved {
			Chosen(best.id)
		} else {
			None
		}
		distinction = if distinguished {
			"statistically-distinguished"
		} else if resolved {
			"empirical-ranking"
		} else {
			"unresolved-outcomes"
		}
		Ok({ rows, seat, margin: h, selected: selection, distinction })
	}
	band_json : Band, F64 -> Str
	band_json = |b, scale| "[${(scale * b.lo).to_str()},${(scale * b.hi).to_str()}]"
	wealth_json : Row, U8 -> Str
	wealth_json = |r, p| if r.missing > 0 {
		"null"
	} else {
		(seat_value(r.w, p).to_f64() / (6.F64 * r.trials.to_f64())).to_str()
	}
	prob_json : Row, U8 -> Str
	prob_json = |r, p| if r.missing > 0 {
		"null"
	} else {
		empirical(r, p).lo.to_str()
	}

	write_row : Row, Row, U8, F64 -> Str
	write_row = |r, ref, seat, h| {
		a = empirical(r, seat)
		b = empirical(ref, seat)
		diff = if r.id == ref.id {
			"0"
		} else if r.missing > 0 or ref.missing > 0 {
			"null"
		} else {
			(100 * (a.lo - b.lo)).to_str()
		}
		seat_stats = [0.U8, 1, 2].map(|p| "{\"seat\":${p.to_str()},\"win_probability\":${prob_json(r, p)},\"win_interval\":${band_json(absolute(empirical(r, p), h), 1)},\"utility_sixths_sum_resolved\":${seat_value(r.u, p).to_str()},\"expected_final_wealth_kr\":${wealth_json(r, p)},\"wealth_sixths_sum_resolved\":${Json.to_str(seat_value(r.w, p).to_str())}}")
		outliers = r.reasons.to_list().map(|(why, count)| { reason: why, count })
		conditional = if r.pair.both == 0 {
			"null"
		} else {
			(100 * r.pair.sum.to_f64() / (6 * r.pair.both.to_f64())).to_str()
		}
		# Conditional paired standard error is descriptive. It omits incomplete
		# pairs, whereas the simultaneous intervals below include their mass.
		se = if r.pair.both < 2 {
			"null"
		} else {
			n = r.pair.both.to_f64()
			ss = r.pair.sum_sq.to_f64() - r.pair.sum.to_f64() * r.pair.sum.to_f64() / n
			(100 * F64.sqrt(ss.max(0) / (n * (n - 1))) / 6).to_str()
		}
		"{\"id\":${r.id.to_str()},\"label\":${Json.to_str(r.label)},\"win_probability\":${prob_json(r, seat)},\"win_interval\":${band_json(absolute(a, h), 1)},\"empirical_win_bounds\":${band_json(a, 1)},\"delta_pp\":${diff},\"delta_interval_pp\":${band_json(gap(r, ref, seat, h), 100)},\"expected_final_wealth_kr\":${wealth_json(r, seat)},\"trials\":${r.trials.to_str()},\"unresolved\":${r.missing.to_str()},\"frontier_reasons\":${Json.to_str(outliers)},\"paired_complete\":${r.pair.both.to_str()},\"paired_gains\":${r.pair.wins.to_str()},\"paired_losses\":${r.pair.losses.to_str()},\"paired_delta_pp_complete\":${conditional},\"paired_standard_error_pp_complete\":${se},\"seats\":[${Str.join_with(seat_stats, ",")}]}"
	}

	evaluate : List(Str), U8, U8, Str, U64, U64, Continue -> Try(Str, Str)
	evaluate = |labels, seat, race, phase, n, seed, continuation| {
		if race < 1 or race > 10 {
			return Err("Invalid decision race")
		}
		s = analyze(labels, seat, n, seed, continuation)?
		chosen = match s.selected {
			Chosen(i) => i.to_str()
			None => "null"
		}
		rows = s.rows.map(|r| write_row(r, at(s.rows, 0), seat, s.margin))
		Ok("{\"race\":${race.to_str()},\"phase\":${Json.to_str(phase)},\"seat\":${seat.to_str()},\"status\":\"estimated-fixed-policy\",\"selection_status\":${Json.to_str(s.distinction)},\"reference_id\":0,\"recommended_id\":${chosen},\"legal_action_count\":${s.rows.len().to_str()},\"analysis_seed\":${Json.to_str(seed.to_str())},\"paired_trials_per_action\":${n.to_str()},\"simultaneous_confidence\":0.95,\"actions\":[${Str.join_with(rows, ",")}]}")
	}
}

test_win : U8, I64 -> Game.Outcome
test_win = |winner, estate| {
	u = match winner {
		0 => { p0: 6.I64, p1: 0.I64, p2: 0.I64 }
		1 => { p0: 0.I64, p1: 6.I64, p2: 0.I64 }
		_ => { p0: 0.I64, p1: 0.I64, p2: 6.I64 }
	}
	Terminal({ utility_sixths: u, wealth_sixths: { p0: estate + u.p0, p1: estate + u.p1, p2: estate + u.p2 }, toto: 0 })
}

expect {
	p = DecisionRollouts.analyze(["keep", "other"], 0, 17, 22, |_, seed| Ok(test_win((seed % 3).to_u8_wrap(), 600))) ?? crash "invalid test table"
	ref = DecisionRollouts.at(p.rows, 0)
	other = DecisionRollouts.at(p.rows, 1)
	p.selected == Chosen(0) and p.distinction == "empirical-ranking" and ref.u == other.u and
		other.pair == { both: 17, wins: 0, losses: 0, sum: 0, sum_sq: 0 } and ref.trials == 17 and other.trials == 17 and
			DecisionRollouts.gap(ref, ref, 0, p.margin) == { lo: 0, hi: 0 } and DecisionRollouts.trial_seed(22, 0) != 22
}

expect {
	dead = Frontier({ race: 4.U8, reason: "rule frontier" })
	p = DecisionRollouts.analyze(
		["pass", "buy"],
		0,
		4,
		59,
		|a, seed| if (a == 0 and seed == DecisionRollouts.trial_seed(59, 0)) or (a == 1 and seed == DecisionRollouts.trial_seed(59, 1)) {
			Ok(dead)
		} else {
			Ok(test_win(0, 600))
		},
	) ?? crash "invalid test table"
	b = DecisionRollouts.at(p.rows, 1)
	p.selected == None and p.distinction == "unresolved-outcomes" and DecisionRollouts.empirical(b, 0) == { lo: 0.75, hi: 1 } and b.missing == 1 and b.pair.both == 2 and DecisionRollouts.prob_json(b, 0) == "null" and DecisionRollouts.wealth_json(b, 0) == "null" and b.reasons.get("race 4: rule frontier") == Ok(1)
}

expect {
	s = DecisionRollouts.analyze(
		["lose", "win", "win with larger estate"],
		0,
		512,
		23,
		|i, _| Ok(
			if i == 0 {
				test_win(1, 60)
			} else {
				test_win(0, i.to_i64_wrap() * 60)
			},
		),
	) ?? crash "invalid test table"
	s.selected == Chosen(2) and s.distinction == "empirical-ranking" and DecisionRollouts.at(s.rows, 2).pair.wins == 512 and DecisionRollouts.gap(DecisionRollouts.at(s.rows, 1), DecisionRollouts.at(s.rows, 0), 0, s.margin).lo > 0
}

expect {
	s = DecisionRollouts.analyze(
		["lose", "win"],
		0,
		512,
		23,
		|i, _| Ok(
			test_win(
				if i == 0 {
					1
				} else {
					0
				},
				60,
			),
		),
	) ?? crash "invalid test table"
	s.selected == Chosen(1) and s.distinction == "statistically-distinguished"
}

expect {
	out = DecisionRollouts.evaluate(["pass", "bet \"A\""], 1, 3, "card-2", 1, 45, |_, _| Ok(test_win(0, 120))) ?? crash "invalid test table"
	out.contains("\"legal_action_count\":2") and out.contains("\"win_interval\":[") and out.contains("\"reference_id\":0") and out.contains("\"delta_interval_pp\":[0") and out.contains("bet \\\"A\\\"")
}

expect DecisionRollouts.analyze(["pass"], 2, 1, 3, |_, _| Err("malformed checkpoint")) == Err("malformed checkpoint")
