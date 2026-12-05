import engine.FinanceSearch
import engine.Chance
import engine.Matchups
import engine.Race
import engine.RaceFinance
import Weight

FinanceProof := {}.{
	Witness : { trace : List(U8), mass : Weight, utility : List(Weight) }
	Stop : [Witness(Witness), Strategic, Outside, Capped]
	# Only deterministic continuations and realized draws. No choice of an
	# opponent is taken on faith in certification mode.
	# At the first mandatory stretch draw each immediate finish is a disjoint
	# member of this prefix. Deferred branches stay in the unknown remainder.
	stretch : RaceFinance.State, List(U8), Weight, FinanceSearch.Payoff -> Stop
	stretch = |s, trace, mass, payoff| {
		var $coverage = Weight.zero
		var $credit = [Weight.zero, Weight.zero, Weight.zero]
		settle = |card| {
			child = RaceFinance.apply_card(s, card) ?? return Err(Deferred)
			if child.pending != Idle or !(child.race.phase == Won or child.race.phase == Abandoned) {
				return Err(Deferred)
			}
			settled = FinanceSearch.close_tips(child) ?? return Err(Deferred)
			if settled.pending != SettledTips {
				return Err(Deferred)
			}
			FinanceSearch.checked_score(payoff, settled).map_err(|_| Deferred)
		}
		for branch in RaceFinance.outcomes(s) {
			match settle(branch.card) {
				Err(_) => {}
				Ok(result) => {
					u = result.utility_sixths
					portion = Weight.times(Weight.div_exact(mass, branch.total.to_u32_wrap()) ?? crash "bad stretch mass", branch.weight.to_u32_wrap())
					$coverage = Weight.plus($coverage, portion)
					$credit = $credit.map_with_index(|old, i| Weight.plus(old, Weight.times(portion, ([u.p0, u.p1, u.p2].get(i) ?? crash "seat").to_u32_wrap())))
				}
			}
		}
		if Weight.decimal($coverage) == "0" {
			Outside
		} else {
			Witness({ trace, mass: $coverage, utility: $credit })
		}
	}
	one : RaceFinance.State, U64, U64, Weight, FinanceSearch.Payoff, Bool -> Stop
	one = |initial, initial_seed, limit, total, payoff, close_stretch| {
		var $s = initial
		var $seed = initial_seed
		var $trace = []
		var $mass = total
		var $i = 0.U64
		while $i < limit {
			$i = $i + 1
			if close_stretch and $s.pending == Idle and $s.race.phase == Blue(Stretch) {
				return stretch($s, $trace, $mass, payoff)
			}
			if $s.pending == SettledTips {
				score = FinanceSearch.checked_score(payoff, $s) ?? return Outside
				u = score.utility_sixths
				return Witness({ trace: $trace, mass: $mass, utility: [u.p0, u.p1, u.p2].map(|n| Weight.times($mass, n.to_u32_wrap())) })
			}
			if $s.pending == Idle and ($s.race.phase == Won or $s.race.phase == Abandoned) {
				$s = FinanceSearch.close_tips($s) ?? return Outside
			} else if $s.pending == Idle and $s.race.phase == Turn {
				active = Race.active($s.race)
				if !active.is_empty() and active.all(|r| r.waiting != Free) {
					return Capped
				}
				$s = RaceFinance.advance($s)
			} else {
				outcomes = RaceFinance.outcomes($s)
				if outcomes.is_empty() {
					actor = RaceFinance.actor($s) ?? return Outside
					if !Chance.active($s.world.context, actor) {
						return Outside
					}
					actions = RaceFinance.choices($s) ?? return Outside
					match actions {
						[a] => {
							$s = RaceFinance.apply_choice($s, a) ?? return Outside
						}
						[] => return Outside
						_ => return Strategic
					}
				} else {
					red = $s.race.phase == Red
					d = if red {
						$s.deck
					} else {
						$s.race.galop
					}
					(next_seed, id) = Matchups.pick(d, $seed)
					$seed = next_seed
					if outcomes.len() > 1 {
						b = outcomes.find_first(|x| x.card == id) ?? return Outside
						unit = Weight.div_exact($mass, b.total.to_u32_wrap()) ?? crash "inconsistent permutation count"
						$mass = Weight.times(unit, b.weight.to_u32_wrap())
						$trace = $trace.append(
							if red {
								32 + id
							} else {
								id
							},
						)
					}
					$s = RaceFinance.apply_card($s, id) ?? return Outside
				}
			}
		}
		Capped
	}
	report : RaceFinance.State, U64, U64, U64, FinanceSearch.Payoff -> Str
	report = |s, seed, trials, steps, payoff| collect(s, seed, trials, steps, payoff, False)
	collect : RaceFinance.State, U64, U64, U64, FinanceSearch.Payoff, Bool -> Str
	collect = |s, seed, trials, steps, payoff, close_stretch| {
		total = Weight.factorial_times(Weight.factorial_times(Weight.one, s.deck.unknown.len().to_u32_wrap()), s.race.galop.unknown.len().to_u32_wrap())
		denom = Weight.times(total, 6)
		var $seen = Set.empty()
		var $lower = [Weight.zero, Weight.zero, Weight.zero]
		var $covered = Weight.zero
		var $skipped = 0.U64
		var $errors = 0.U64
		var $capped = 0.U64
		var $duplicate = 0.U64
		for i in (0.U64).until(trials) {
			match one(s, Matchups.mix(seed.plus_wrap(i)), steps, total, payoff, close_stretch) {
				Strategic => {
					$skipped = $skipped + 1
				}
				Outside => {
					$errors = $errors + 1
				}
				Capped => {
					$capped = $capped + 1
				}
				Witness(w) => {
					if $seen.contains(w.trace) {
						$duplicate = $duplicate + 1
					} else {
						$seen = $seen.insert(w.trace)
						$lower = $lower.map_with_index(|v, j| Weight.plus(v, w.utility.get(j) ?? crash "seat"))
						$covered = Weight.plus($covered, w.mass)
					}
				}
			}
		}
		remainder = Weight.minus(total, $covered) ?? crash "overlapping cylinders"
		eligible = FinanceSearch.eligible(s)
		upper = $lower.map_with_index(
			|l, i| {
				bit = [1.U8, 2, 4].get(i) ?? crash "seat"
				if eligible != 0 and eligible.bitwise_and(bit) == 0 {
					l
				} else {
					Weight.plus(l, Weight.times(remainder, 6))
				}
			},
		)
		method = if close_stretch {
			"first-stretch"
		} else {
			"terminal-word"
		}
		json = |v| "[${Str.join_with(v.map(|x| Str.inspect(Weight.decimal(x))), ",")}]"
		"{\"status\":\"certified-policy-independent-envelope\",\"method\":\"${method}\",\"denominator\":\"${Weight.decimal(denom)}\",\"win_lower_numerators\":${json($lower)},\"win_upper_numerators\":${json(upper)},\"covered_permutations\":\"${Weight.decimal($covered)}\",\"total_permutations\":\"${Weight.decimal(total)}\",\"unique_certificates\":${$seen.len().to_str()},\"duplicates\":${$duplicate.to_str()},\"strategic_frontiers\":${$skipped.to_str()},\"rule_frontiers\":${$errors.to_str()},\"budget_frontiers\":${$capped.to_str()},\"candidates\":${trials.to_str()}}"
	}
}

# Counting labelled cards gives six equiprobable orders for [1,1,18].
# On mandatory stretch +2 wins now; disqualification lets runner two win
# on a known +2 continuation. The first-stretch census covers only +2.
expect {
	s = RaceFinance.example({})
	empty = { unknown: [], bottom: [], held: [] }
	blue = { ..empty, unknown: [1, 1, 18] }
	runners = s.race.runners.map(|r| { ..r, pos: 31 })
	start = { ..s, deck: empty, race: { ..s.race, runners, galop: blue, phase: Blue(Stretch), pending_move: 4 } }
	payoff = |end| {
		six = |i| if end.race.cursor == i {
			6.I64
		} else {
			0
		}
		w = { p0: six(0), p1: six(1), p2: six(2) }
		Ok({ wealth_sixths: w, utility_sixths: w, eligible_mask: 7, unclaimed_sixths: 0 })
	}
	words = FinanceProof.collect(start, 2023, 64, 12, payoff, False)
	stretch = FinanceProof.collect(start, 2023, 64, 12, payoff, True)
	words.contains("\"win_lower_numerators\":[\"24\",\"12\",\"0\"]") and words.contains("\"win_upper_numerators\":[\"24\",\"12\",\"0\"]") and words.contains("\"unique_certificates\":2") and stretch.contains("\"win_lower_numerators\":[\"24\",\"0\",\"0\"]") and stretch.contains("\"win_upper_numerators\":[\"36\",\"12\",\"12\"]") and stretch.contains("\"unique_certificates\":1")
}

expect {
	s = RaceFinance.example({})
	done = { ..s, pending: SettledTips }
	bad = |_| Ok({ wealth_sixths: { p0: 3, p1: 2, p2: 1 }, utility_sixths: { p0: -1, p1: 7, p2: 0 }, eligible_mask: 7, unclaimed_sixths: 0 })
	match FinanceProof.one(done, 1, 1, Weight.one, bad, False) {
		Outside => True
		_ => False
	}
}

# Even with no witness trials, an earlier exit rules out that seat on all
# defined terminal continuations. Other seats retain the full uncertainty.
expect {
	s = RaceFinance.example({})
	players = s.world.context.players.map_with_index(|p, i| { ..p, eliminated: i == 0 })
	left = { ..s, world: { ..s.world, context: { ..s.world.context, players } }, deck: { unknown: [], bottom: [], held: [] }, race: { ..s.race, galop: { unknown: [], bottom: [], held: [] } } }
	FinanceProof.collect(left, 0, 0, 0, |_| Err("unused"), False).contains("\"win_upper_numerators\":[\"0\",\"6\",\"6\"]")
}
