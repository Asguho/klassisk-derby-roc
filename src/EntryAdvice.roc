import engine.Game
import ExactActionTable
import engine.FinancialRaceEnd
import engine.HorseData
import engine.GameInput
import engine.Programme
import engine.TournamentSettlement

EntryAdvice := {}.{
	Position : { income : GameInput.CancelIncome, frame : Game.Frame, seat : U8, prior : List(U64), cap : U64, current : List(List(U64)) }
	prepare : Str -> Try(Position, Str)
	prepare = |contents| {
		lines = contents.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		header = (lines.first() ?? return Err("Missing entry header")).split_on(" ").keep_if(|word| !word.is_empty())
		seat = match header {
			["registration", id] => U8.from_str(id) ?? return Err("Invalid seat")
			_ => return Err("Expected registration SEAT, followed by a game profile")
		}
		if seat > 2 {
			return Err("Seat must be 0, 1 or 2")
		}
		cfg = GameInput.parse(Str.join_with(lines.drop_first(1), "\n"))?
		f = Game.final_open(cfg, True)?
		spec = Programme.race_spec(10) ?? return Err("Missing programme")
		order = Game.turn_order(f)
		idx = order.find_first_index(|p| p == seat) ?? return Err("Missing actor")
		var $frame = Game.manage_remaining(f, cfg, order)?
		var $seen = []
		for (i, p) in order.take_first(idx).iter().with_index() {
			selected = Game.select_entries($frame, cfg, p, spec, $seen.len(), order.drop_first(i + 1))?
			$frame = selected.f
			$seen = $seen.concat(selected.ids)
		}
		if cfg.overrides.len() != $frame.used.len() {
			return Err("Supply only overrides at or before the completed prefix")
		}
		var $cap = 0.U64
		for p in order.drop_first(idx + 1) {
			options = Game.entry_options($frame, p, spec)?
			$cap = $cap + (options.map(|ids| ids.len()).max() ?? 0)
		}
		current = Game.entry_options($frame, seat, spec)?
		Ok({ income:cfg.cancel_income, frame: $frame, seat, prior: $seen, cap: $cap, current })
	}

	run : Str -> Try(Str, Str)
	run = |contents| {
		p = prepare(contents)?
		seat = p.seat
		current = p.current
		closed = Game.cancellation_score(p.frame, p.income)
		alternative = Game.cancellation_score(p.frame, if p.income == InterestAndCoupons { NoScheduledIncome } else { InterestAndCoupons })
		wins = closed.map_ok(|score| TournamentSettlement.value_at(score.utility_sixths, seat) == 6).ok_or(False)
		forced = current.keep_if(|ids| ids.len() + p.prior.len() + p.cap < 2)
		certified = wins and !forced.is_empty()
		status = if certified {
			"certified-primary"
		} else if forced.len() == current.len() and closed.is_ok() {
			"exact-conditional"
		} else {
			"unresolved"
		}
		robust = certified and alternative.map_ok(|v| TournamentSettlement.value_at(v.utility_sixths, seat) == 6).ok_or(False)
		score = closed.map_ok(|v| Json.to_str({ utility_sixths: v.utility_sixths, wealth_sixths: v.wealth_sixths })).ok_or("null")
		out = "{\"scope\":\"public-final-registration\",\"cancel_income\":${Json.to_str(GameInput.cancel_name(p.income))},\"status\":${Json.to_str(status)},\"seat\":${seat.to_str()},\"registered_horse_ids\":${Json.to_str(p.prior)},\"later_entry_upper_bound\":${p.cap.to_str()},\"entry_options\":${Json.to_str(current)},\"guaranteed_cancellation_options\":${Json.to_str(forced)},\"withdrawal_certifies_unique_win\":${Json.to_str(certified)},\"both_income_rules_certify_win\":${Json.to_str(robust)},\"hypothetical_cancellation\":${score},\"verified_history\":[${Str.join_with(p.frame.log, ",")}]}"
		Ok(out)
	}

	# Compute the common cancellation continuation once. A completed forced
	# sale tree lets each payer choose lexicographically optimal liquidation.
	cancel_value : Game.Frame, GameInput.CancelIncome -> Try(TournamentSettlement.SaleResult, Str)
	cancel_value = |f, income| {
		cleared = Game.clear_cancelled(f)?
		progress = FinancialRaceEnd.cancel(cleared.world, income) ?? return Err("Cancellation ledger unavailable")
		TournamentSettlement.liquidate(progress, 10000)
	}
	action_table : Str -> Try(Str, Str)
	action_table = |input| {
		p = prepare(input)?
		forces = |ids| ids.len() + p.prior.len() + p.cap < 2
		closed = if p.current.any(forces) {
			cancel_value(p.frame, p.income)
		} else {
			Err("Every roster can start a race")
		}
		var $alternatives = []
		var $forced = []
		var $primary = []
		for (i, ids) in p.current.iter().with_index() {
			names = ids.map(|id| (HorseData.all.get(id) ?? crash "validated entry").name)
			label = if ids.is_empty() {
				"Enter no horses"
			} else {
				"Enter ${Str.join_with(names, ", ")}"
			}
			raw = Json.to_str(ids)
			empty = { id: i, label, raw, lo: 0.I128, hi: 6.I128, money_known: False, money_lo: 0.I128, money_hi: 0.I128 }
			r = if forces(ids) {
				$forced = $forced.append(i)
				match closed {
					Ok(v) => {
						utility = TournamentSettlement.value_at(v.score.utility_sixths, p.seat).to_i128()
						money = TournamentSettlement.value_at(v.score.wealth_sixths, p.seat).to_i128()
						{ ..empty, lo: utility, hi: utility, money_known: True, money_lo: money, money_hi: money }
					}
					Err(_) => empty
				}
			} else {
				empty
			}
			$alternatives = $alternatives.append(r)
		}
		for r in $alternatives {
			if $alternatives.all(|b| r.id == b.id or r.lo >= b.hi) {
				$primary = $primary.append(r.id)
			}
		}
		reference = p.current.find_first_index(List.is_empty) ?? return Err("Missing no-entry option")
		work = closed.map_ok(|v| 10000 - v.remaining).ok_or(0)
		body = ExactActionTable.json({ phase: "registration", scope: "reached-final-race-registration", model: "all legal entries, arbitrary later rosters, rational forced sales after guaranteed cancellation", race: 10, seat: p.seat.to_u64(), reference, den: 6, money_den: 6, work }, $alternatives)?
		Ok("${body.drop_suffix("}")},\"cancel_income\":${Json.to_str(GameInput.cancel_name(p.income))},\"horse_ids_by_action_id\":${Json.to_str(p.current)},\"registered_horse_ids\":${Json.to_str(p.prior)},\"later_entry_upper_bound\":${p.cap.to_str()},\"forced_cancellation_ids\":${Json.to_str($forced)},\"primary_optimal_ids\":${Json.to_str($primary)}}")
	}
}

expect {
	t = EntryAdvice.action_table("registration 2\ngame 6161334104521223021 0 strict\npolicies cash horses protect-lead") ?? crash "verified registration fixture"
	t.contains("\"legal_action_count\":2") and t.contains("\"horse_ids_by_action_id\":[[],[1]]") and t.contains("Enter Tristan") and t.contains("\"forced_cancellation_ids\":[0,1]") and t.contains("\"primary_optimal_ids\":[0,1]")
}
