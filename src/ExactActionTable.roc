# Shared acting-seat table for exact or interval-valued subgames. Branches
# have common denominators; all comparisons use signed integer numerators.
ExactActionTable := {}.{
	Row : { id : U64, label : Str, raw : Str, lo : I128, hi : I128, money_known : Bool, money_lo : I128, money_hi : I128 }
	Meta : { phase : Str, scope : Str, model : Str, race : I64, seat : U64, reference : U64, den : I128, money_den : I128, work : U64 }
	null_int = |x| if x < 0 {
		"null"
	} else {
		x.to_str()
	}
	no_decision : Str, Str, I64 -> Str
	no_decision = |scope, event, race| "{\"status\":\"no-decision\",\"scope\":${Json.to_str(scope)},\"phase\":${Json.to_str(event)},\"race\":${null_int(race)},\"seat\":null,\"reference_id\":null,\"recommended_id\":null,\"legal_action_count\":0,\"actions\":[]}"
	defeats : Row, Row -> Bool
	defeats = |a, b| {
		if a.lo > b.hi {
			return True
		}
		if a.lo != b.hi or !a.money_known or !b.money_known {
			return False
		}
		a.money_lo > b.money_hi or (a.money_lo == b.money_hi and a.id < b.id)
	}
	# Decimal endpoints are outward to 12 decimal places. These inputs are
	# bounded by 100*6*20!; no monetary numerator uses this multiplication.
	prob_endpoint : I128, I128, Bool -> Str
	prob_endpoint = |n, den, up| {
		scale = 1_000_000_000_000.I128
		z = n * scale
		floor = |x| if x < 0 {
			-((-x + den - 1) // den)
		} else {
			x // den
		}
		rounded = if up {
			-floor(-z)
		} else {
			floor(z)
		}
		(rounded.to_f64() / scale.to_f64()).to_str()
	}
	decimal = |n, den| (n.to_f64() / den.to_f64()).to_str()
	winner : List(Row) -> Try(Row, [NotFound])
	winner = |rows| {
		var $candidate = rows.first() ?? return Err(NotFound)
		for row in rows {
			if defeats(row, $candidate) {
				$candidate = row
			}
		}
		# A universally certified action displaces any incumbent on arrival
		# and cannot be displaced. The second pass verifies that it exists.
		if rows.all(|b| b.id == $candidate.id or defeats($candidate, b)) {
			Ok($candidate)
		} else {
			Err(NotFound)
		}
	}
	json : Meta, List(Row) -> Try(Str, Str)
	json = |m, rows| json_with_chips(m, rows, [])
	json_with_chips : Meta, List(Row), List(List(I64)) -> Try(Str, Str)
	json_with_chips = |m, rows, chips| {
		if !chips.is_empty() and chips.len() != rows.len() {
			return Err("Invalid betting row count")
		}
		ref = rows.find_first(|x| x.id == m.reference) ?? return Err("Missing comparison action")
		if m.den <= 0 or m.money_den <= 0 {
			return Err("Invalid action value denominator")
		}
		selected = winner(rows)
		best = selected.map_ok(|win| win.id.to_str()) ?? "null"
		all_exact = rows.all(|a| a.lo == a.hi and a.money_known and a.money_lo == a.money_hi)
		status = if all_exact {
			"exact-conditional"
		} else if selected.is_ok() {
			"certified-conditional"
		} else {
			"bounded-conditional"
		}
		out = rows.map_with_index(
			|r, i| {
				allocation = chips.get(i).map_ok(|v| ",\"chips\":${Json.to_str(v)}") ?? ""
				# A reference compared with itself has zero difference, even
				# when its value is only partly known.
				dlo = if r.id == ref.id {
					0
				} else {
					r.lo - ref.hi
				}
				dhi = if r.id == ref.id {
					0
				} else {
					r.hi - ref.lo
				}
				prob = if r.lo == r.hi {
					decimal(r.lo, m.den)
				} else {
					"null"
				}
				delta = if dlo == dhi {
					decimal(100 * dlo, m.den)
				} else {
					"null"
				}
				pint = "[${prob_endpoint(r.lo, m.den, False)},${prob_endpoint(r.hi, m.den, True)}]"
				dint = "[${prob_endpoint(100 * dlo, m.den, False)},${prob_endpoint(100 * dhi, m.den, True)}]"
				wealth = if r.money_known and r.money_lo == r.money_hi {
					decimal(r.money_lo, m.money_den)
				} else {
					"null"
				}
				wlo = if r.money_known {
					Json.to_str(r.money_lo.to_str())
				} else {
					"null"
				}
				whi = if r.money_known {
					Json.to_str(r.money_hi.to_str())
				} else {
					"null"
				}
				"{\"id\":${r.id.to_str()},\"label\":${Json.to_str(r.label)},\"raw_action\":${Json.to_str(r.raw)}${allocation},\"win_probability\":${prob},\"win_interval\":${pint},\"delta_pp\":${delta},\"delta_interval_pp\":${dint},\"win_lower_numerator\":\"${r.lo.to_str()}\",\"win_upper_numerator\":\"${r.hi.to_str()}\",\"delta_lower_numerator\":\"${dlo.to_str()}\",\"delta_upper_numerator\":\"${dhi.to_str()}\",\"expected_final_wealth_kr\":${wealth},\"wealth_lower_numerator\":${wlo},\"wealth_upper_numerator\":${whi}}"
			},
		)
		Ok("{\"status\":${Json.to_str(status)},\"scope\":${Json.to_str(m.scope)},\"model\":${Json.to_str(m.model)},\"phase\":${Json.to_str(m.phase)},\"race\":${null_int(m.race)},\"seat\":${m.seat.to_str()},\"reference_id\":${ref.id.to_str()},\"recommended_id\":${best},\"legal_action_count\":${rows.len().to_str()},\"win_denominator\":\"${m.den.to_str()}\",\"wealth_denominator\":\"${m.money_den.to_str()}\",\"work\":${m.work.to_str()},\"actions\":[${Str.join_with(out, ",")}]}")
	}
}

expect {
	a : ExactActionTable.Row
	a = { id: 0, label: "Pass", raw: "pass", lo: 2, hi: 3, money_known: False, money_lo: 0, money_hi: 0 }
	b = { ..a, id: 1, lo: 3, hi: 4 }
	ExactActionTable.winner([a, b]).is_err() and ExactActionTable.winner([a, { ..b, lo: 4 }]).map_ok(|r| r.id) == Ok(1)
}

expect {
	a : ExactActionTable.Row
	a = { id: 0, label: "Pass", raw: "pass", lo: 1, hi: 1, money_known: True, money_lo: -10, money_hi: -10 }
	b = { ..a, id: 1, money_lo: -9, money_hi: -9 }
	ExactActionTable.winner([a, b]).map_ok(|r| r.id) == Ok(1) and
		ExactActionTable.winner([a, { ..b, money_lo: -10, money_hi: -10 }]).map_ok(|r| r.id) == Ok(0)
}

expect ExactActionTable.prob_endpoint(-1, 3, False) == "-0.333333333334" and ExactActionTable.prob_endpoint(-1, 3, True) == "-0.333333333333"
