import Cancelled
import Economy
import GameInput
import ManagementSamples
import Market

ManagementTable := {}.{
	Row : { id : U64, origin : U64, actions : List(Economy.Action), profile : ManagementSamples.Profile }
	Bounds : { lo : F64, hi : F64 }
	bounds_json = |v| "[${v.lo.to_str()},${v.hi.to_str()}]"
	win : ManagementSamples.Evaluation, U64, F64 -> Bounds
	win = |e, n, margin| {
		x = e.sum.to_f64() / (6.F64 * n.to_f64())
		y = x + e.frontier.to_f64() / n.to_f64()
		{ lo: (x - margin).max(0), hi: (y + margin).min(1) }
	}
	moves : Market.World, Economy.Phase, List(Economy.Action) -> Try({ label : Str, parts : List(Str) }, Str)
	moves = |w, initial, actions| {
		var $phase = initial
		var $labels = []
		var $parts = []
		for a in actions {
			after = Economy.apply($phase, a) ?? return Err("invalid displayed management sequence")
			(label, fields) = match a {
				Buy(slot) | Sell(slot) => {
					lot = w.lots.get(slot) ?? return Err("missing management lot")
					kind = match lot.asset.kind {
						Horse => "horse"
						Company(_) => "company"
						Share => "toto_share"
						Bond => "bond"
						Jockey => "star_jockey"
					}
					title = Cancelled.lot_name(w, slot)
					buy = Economy.category(a) == Buying
					amount = if buy {
						$phase.cash - after.cash
					} else {
						after.cash - $phase.cash
					}
					verb = if buy {
						"buy"
					} else {
						"sell"
					}
					("${verb} ${title} for ${amount.to_str()} kr", "\"type\":${Json.to_str(verb)},\"asset\":${Json.to_str(title)},\"asset_kind\":${Json.to_str(kind)},\"slot\":${slot.to_str()},\"amount_kr\":${amount.to_str()}")
				}
				Borrow | RepayTo(_) => {
					borrow = Economy.category(a) == Borrowing
					verb = if borrow {
						"borrow"
					} else {
						"repay"
					}
					amount = if borrow {
						after.debt - $phase.debt
					} else {
						$phase.debt - after.debt
					}
					("${verb} ${amount.to_str()} kr (debt ${after.debt.to_str()} kr)", "\"type\":${Json.to_str(verb)},\"amount_kr\":${amount.to_str()},\"remaining_debt\":${after.debt.to_str()}")
				}
			}
			$labels = $labels.append(label)
			$parts = $parts.append("{${fields}}")
			$phase = after
		}
		label = if $labels.is_empty() {
			"Pass"
		} else {
			Str.join_with($labels, ", then ")
		}
		Ok({ label, parts: $parts })
	}
	entries : ManagementSamples.Position, U8, List(Economy.Plan) -> Try(List(Row), Str)
	entries = |p, seat, plans| {
		pass = plans.first() ?? return Err("no legal management plan")
		if !pass.actions.is_empty() {
			return Err("reference must be pass")
		}
		first = ManagementSamples.roll(p, seat, pass, RecordPass)?
		var $rows = [{ id: 0.U64, origin: 0.U64, actions: [], profile: first }]
		# Preserve physical stock identities. Two completed sequences may share
		# one rollout only when every resulting cash, debt, bank and asset field
		# matches after the acting seat's action budget expires.
		key = |plan| { ..plan.result, used: [] }
		var $seen = Dict.empty().insert(key(pass), 0.U64)
		for (idx, plan) in plans.drop_first(1).iter().with_index() {
			id = idx + 1
			end = key(plan)
			(origin, profile) = match $seen.get(end) {
				Ok(j) => (j, ($rows.get(j) ?? return Err("missing prior evaluation")).profile)
				Err(_) => {
					sample = ManagementSamples.roll(p, seat, plan, Compare(first.pass))?
					$seen = $seen.insert(end, id)
					(id, sample)
				}
			}
			$rows = $rows.append({ id, origin, actions: plan.actions, profile })
		}
		Ok($rows)
	}
	# Sample SE of the *paired* difference, in percentage points. The
	# simultaneous distribution-free interval does not require this SE.
	paired_se : ManagementSamples.Paired, U64 -> Str
	paired_se = |p, n| {
		if p.missing > 0 or n < 2 {
			return "null"
		}
		count = n.to_i64_wrap()
		variance = count * p.sq_sum - p.lo_sum * p.lo_sum
		scale = n.to_f64() * F64.sqrt((n - 1).to_f64())
		(F64.sqrt(variance.to_f64()) * 100.F64 / (6.F64 * scale)).to_str()
	}
	row_json : Market.World, Economy.Phase, Row, U64, F64 -> Try(Str, Str)
	row_json = |w, phase, row, n, margin| {
		e = row.profile.evaluation
		paired = row.profile.paired
		m = moves(w, phase, row.actions)?
		total = 6.F64 * n.to_f64()
		win_sample = win(e, n, 0)
		win_ci = win(e, n, margin)
		estimate = if e.frontier == 0 {
			win_sample.lo.to_str()
		} else {
			"null"
		}
		wealth = if e.frontier == 0 {
			(e.wealth.to_f64() / total).to_str()
		} else {
			"null"
		}
		same = row.origin == 0
		delta_sample = { lo: 100.F64 * paired.lo_sum.to_f64() / total, hi: 100.F64 * paired.hi_sum.to_f64() / total }
		delta_ci = if same {
			{ lo: 0.F64, hi: 0.F64 }
		} else {
			{ lo: (delta_sample.lo - 200.F64 * margin).max(-100), hi: (delta_sample.hi + 200.F64 * margin).min(100) }
		}
		delta = if same {
			"0"
		} else if paired.missing == 0 {
			delta_sample.lo.to_str()
		} else {
			"null"
		}
		se = if same {
			"0"
		} else {
			paired_se(paired, n)
		}
		why = e.reasons.to_list().map(|(reason, count)| Json.to_str({ reason, count }))
		Ok("{\"id\":${row.id.to_str()},\"label\":${Json.to_str(m.label)},\"moves\":[${Str.join_with(m.parts, ",")}],\"successor_representative_id\":${row.origin.to_str()},\"win_probability\":${estimate},\"win_interval\":${bounds_json(win_ci)},\"sample_win_bounds\":${bounds_json(win_sample)},\"delta_pp\":${delta},\"delta_interval_pp\":${bounds_json(delta_ci)},\"sample_delta_bounds_pp\":${bounds_json(delta_sample)},\"paired_standard_error_pp\":${se},\"unresolved_trials\":${e.frontier.to_str()},\"unresolved_pairs\":${paired.missing.to_str()},\"utility_sixths_sum\":${e.sum.to_str()},\"wealth_sixths_sum_resolved\":${Json.to_str(e.wealth.to_str())},\"expected_final_wealth_kr\":${wealth},\"frontier_reasons\":[${Str.join_with(why, ",")}],\"after_plan\":{\"cash\":${e.after.cash.to_str()},\"debt\":${e.after.debt.to_str()},\"toto_shares\":${e.after.shares.to_str()}}}")
	}
	run : ManagementSamples.Position -> Try(Str, Str)
	run = |p| {
		seat = p.order.first() ?? return Err("no management actor")
		world = p.frame.world
		phase = Market.phase(world, seat, p.used) ?? return Err("invalid market")
		data = entries(p, seat, Economy.plans(phase))?
		first = data.first() ?? return Err("empty action table")
		best = data.fold(
			first,
			|old, row| {
				v = row.profile.evaluation
				b = old.profile.evaluation
				if v.sum > b.sum or (v.sum == b.sum and v.frontier < b.frontier) or
					(v.sum == b.sum and v.frontier == b.frontier and v.wealth > b.wealth) {
					row
				} else {
					old
				}
			},
		)
		# Union bound across K two-sided probability intervals AND K paired
		# difference intervals. Draws have ranges of length one and two.
		margin = ManagementSamples.radius(2 * data.len(), p.trials)
		ci = win(best.profile.evaluation, p.trials, margin)
		possible = data.keep_if(|r| win(r.profile.evaluation, p.trials, margin).hi >= ci.lo).map(|r| r.id)
		complete = data.all(|r| r.profile.evaluation.frontier == 0)
		separated = possible.len() == 1
		recommend = if complete or separated {
			best.id.to_str()
		} else {
			"null"
		}
		basis = if recommend == "null" {
			"unresolved"
		} else if separated {
			"separated_at_simultaneous_95"
		} else {
			"empirical_only"
		}
		var $json = []
		for r in data {
			$json = $json.append(row_json(world, phase, r, p.trials, margin)?)
		}
		policies = Json.to_str(p.config.policies.map(GameInput.policy_name))
		odds = match p.config.outside {
			Strict => "strict"
			Multiplier(n) => n.to_str()
		}
		strip = match p.config.strip {
			AsLaid => "as-laid"
			Upright => "upright"
			Historical => "historical"
		}
		representatives = data.count_if(|r| r.origin == r.id)
		status = if data.all(|r| r.profile.evaluation.frontier == p.trials) {
			"unresolved"
		} else {
			"estimated"
		}
		Ok("{\"phase\":\"management\",\"status\":${Json.to_str(status)},\"seat\":${seat.to_str()},\"race\":${world.context.race.to_str()},\"reference_id\":0,\"recommended_id\":${recommend},\"recommendation_basis\":${Json.to_str(basis)},\"compatible_best_ids\":${Json.to_str(possible)},\"comparison\":\"pass\",\"objective\":\"terminal winning utility against fixed continuation policies\",\"policies\":${policies},\"unmarked_odds_profile\":${Json.to_str(odds)},\"toto_strip\":${Json.to_str(strip)},\"invoice_order\":${Json.to_str(GameInput.invoice_name(p.config.invoice_order))},\"seed\":${p.config.seed.to_str()},\"samples_per_action\":${p.trials.to_str()},\"legal_action_count\":${data.len().to_str()},\"distinct_evaluated_successors\":${representatives.to_str()},\"confidence\":0.95,\"interval_method\":\"simultaneous Hoeffding, paired deltas vs pass\",\"actions\":[${Str.join_with($json, ",")}]}")
	}
}
