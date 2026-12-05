import ExactActionTable
import engine.Betting
import engine.Scoring
import MixedPlay
import MixedSupport
import ThreeMixed

Endgame :: [].{

	## A finite terminal kernel. Each row keeps race and all other payoff shocks
	## together. Cash limits are amounts available BEFORE stakes are posted.
	Vector : { a : I64, b : I64, c : I64 }
	Outcome : { weight : I64, color : I64, odds : I64, base : Vector }
	MixEntry : { seat : U64, count : I64, chips : List(I64) }
	Kernel : { mode : [Sequential, Raw, UnmergedRows, NoBounds, NoMemo, Fixed, Simultaneous, Mixed, Support, VerifyMixed], mixture : List(MixEntry), raw_rows : U64, common_ev : I64, steps : U64, scale : I64, cash : Vector, colors : I64, rows : List(Outcome), mass : I64 }
	Action : { bet : Betting.Bet, wealth : List(I64), ev : I64 }
	Choice : { a : U64, b : U64, c : U64, utility : Vector, ev : Vector }
	Stats : { profiles : U64, hits : U64, misses : U64, last_candidates : U64, outcome_checks : U64, cutoffs : U64 }
	Answer : { choices : List(Choice), stats : Stats, bets_a : List(Action), bets_b : List(Action), bets_c : List(Action) }

	zero : Vector
	zero = { a: 0, b: 0, c: 0 }
	empty_stats : Stats
	empty_stats = { profiles: 0, hits: 0, misses: 0, last_candidates: 0, outcome_checks: 0, cutoffs: 0 }

	## All get calls through this helper index parallel tables built from the
	## same validated data. A violated shape invariant must fail loudly.
	at : List(item), U64 -> item
	at = |list, i| match list.get(i) {
		Ok(value) => value
		Err(_) => crash "endgame table index"
	}

	numbers : Str -> Try(List(I64), Str)
	numbers = |line| {
		words = line.trim().split_on(" ").keep_if(|word| !word.is_empty())
		words.fold_try([], |acc, word| I64.from_str(word).map_ok(|n| acc.append(n)).map_err(|_| "invalid integer ${word}"))
	}

	parse : Str -> Try(Kernel, Str)
	parse = |source| {
		lines = source.trim().split_on("\n").map(|line| line.trim()).keep_if(|line| !line.is_empty())
		if lines.len() < 4 {
			return Err("expected mode, seat cash, number of colors and joint outcome rows")
		}
		(mode_word, scale) = match at(lines, 0).split_on(" ") {
			[word] => (word, 1)
			[word, "sixths"] => (word, 6)
			_ => return Err("expected mode optionally followed by sixths")
		}
		(mode_name, steps) = match mode_word.split_on("=") {
			[word] => (word, 64.U64)
			["simultaneous-mixed", count] => {
				n = U64.from_str(count) ?? return Err("expected 0..999 mixed iterations")
				if n > 999 {
					return Err("expected 0..999 mixed iterations")
				}
				("simultaneous-mixed", n)
			}
			_ => return Err("unexpected mode parameter")
		}
		mode = match mode_name {
			"sequential" => Sequential
			"sequential-raw" => Raw
			"sequential-unmerged-rows" => UnmergedRows
			"sequential-no-bounds" => NoBounds
			"sequential-no-memo" => NoMemo
			"best-response" => Fixed
			"simultaneous-pure" => Simultaneous
			"simultaneous-mixed" => Mixed
			"verify-mixed" => VerifyMixed
			"simultaneous-support" => Support
			_ => return Err("mode must be sequential, sequential-raw, best-response or simultaneous-pure/mixed or verify-mixed")
		}
		cash = match numbers(at(lines, 1))? {
			[a, b, c] if a >= 0 and b >= 0 and c >= 0 => { a, b, c }
			_ => return Err("expected three nonnegative cash balances")
		}
		colors = match numbers(at(lines, 2))? {
			[n] if n >= 1 and n <= 5 => n
			_ => return Err("expected 1..5 participating colors")
		}
		var $rows = []
		var $mass = 0
		var $mixture = []
		for line in lines.drop_first(3).keep_if(|l| l.starts_with("mix ")) {
			if mode != VerifyMixed {
				return Err("mix entries require verify-mixed mode")
			}
			vals = numbers(Str.join_with(line.split_on(" ").drop_first(1), " "))?
			match vals {
				[seat, count, c0, c1, c2, c3] if seat >= 0 and seat < 3 and count > 0 and count <= 1000 => {
					$mixture = $mixture.append({ seat: seat.to_u64_wrap(), count, chips: [c0, c1, c2, c3] })
				}
				_ => return Err("expected mix SEAT COUNT CHIP0 CHIP1 CHIP2 CHIP3")
			}
		}
		for line in lines.drop_first(3).keep_if(|l| !l.starts_with("mix ")) {
			row = match numbers(line)? {
				[weight, color, odds, a, b, c] => { weight, color, odds, base: { a, b, c } }
				_ => return Err("expected weight, winner, gross odds and three conditional pre-bet wealths")
			}
			if row.weight <= 0 or row.weight > 1_000_000_000 - $mass {
				return Err("positive weights must sum to at most 1000000000")
			}
			if row.color < -1 or row.color >= colors or row.odds < 0 or row.odds > 1_000_000 or (row.color == -1 and row.odds != 0) {
				return Err("invalid winning color or odds; use -1 0 for a refund")
			}
			if row.odds * 1800 * scale > 7_000_000_000 {
				return Err("odds too large for exact numeric range")
			}
			if [row.base.a, row.base.b, row.base.c].any(|w| w < -1_000_000_000 or w > 1_000_000_000) {
				return Err("base wealth outside supported range +/-1000000000")
			}
			$mass = $mass + row.weight
			$rows = $rows.append(row)
		}
		if $rows.is_empty() {
			return Err("expected at least one outcome")
		}
		Ok({ mode, mixture: $mixture, raw_rows: $rows.len(), common_ev: 0, steps, scale, cash, colors, rows: $rows, mass: $mass })
	}

	## This projection is sound only after every economically relevant choice
	## except posting these bets has been settled into the conditional rows.
	## Keeping the common shift's expectation preserves the secondary objective.
	coalesce : Kernel -> Kernel
	coalesce = |k| {
		var $index = Dict.empty()
		var $rows = []
		var $offset = 0
		for row in k.rows {
			base = { a: 0, b: row.base.b - row.base.a, c: row.base.c - row.base.a }
			key = (row.color, row.odds, base.b, base.c)
			$offset = $offset + row.weight * row.base.a
			match $index.get(key) {
				Ok(i) => {
					$rows = $rows.update(i, |r| { ..r, weight: r.weight + row.weight }) ?? crash "coalesced row index"
				}
				Err(_) => {
					$index = $index.insert(key, $rows.len())
					$rows = $rows.append({ ..row, base })
				}
			}
		}
		if $rows.len() == k.rows.len() {
			k
		} else {
			{ ..k, rows: $rows, common_ev: k.common_ev + $offset }
		}
	}

	actions : Kernel, I64, I64 -> List(Action)
	actions = |k, seat, cash| {
		base = k.rows.map(
			|r| if seat == 0 {
				r.base.a
			} else if seat == 1 {
				r.base.b
			} else {
				r.base.c
			},
		)
		Betting.legal(k.colors, cash).map(
			|bet| {
				wealth = k.rows.map_with_index(|r, i| at(base, i) + k.scale * Betting.delta(bet, r.color, r.odds))
				ev = k.common_ev + k.rows.fold_with_index(0, |sum, row, i| sum + row.weight * at(wealth, i))
				{ bet, wealth, ev }
			},
		)
	}

	## Winning probabilities share denominator 6 * total outcome weight.
	sixths : I64, I64, I64 -> I64
	sixths = |own, rival1, rival2| {
		if own < rival1 or own < rival2 {
			return 0
		}
		if own == rival1 and own == rival2 {
			return 2
		}
		if own == rival1 or own == rival2 {
			return 3
		}
		6
	}

	score : List(Outcome), Action, Action, Action -> Vector
	score = |rows, a, b, c| rows.fold_with_index(
		zero,
		|v, row, i| {
			x = at(a.wealth, i)
			y = at(b.wealth, i)
			z = at(c.wealth, i)
			u = Scoring.utility({ p0: x, p1: y, p2: z })
			{ a: v.a + row.weight * u.p0, b: v.b + row.weight * u.p1, c: v.c + row.weight * u.p2 }
		},
	)

	better : I64, I64, I64, I64 -> Bool
	better = |prob, ev, old_prob, old_ev| prob > old_prob or (prob == old_prob and ev > old_ev)

	## Binary search for rival maximum among the last mover's attainable
	## wealths. Duplicates only affect index spacing and preserve equality.
	signature : List(List(I64)), Action, Action -> List(U64)
	signature = |levels, a, b| levels.map_with_index(
		|sorted, i| {
			x = at(a.wealth, i)
			y = at(b.wealth, i)
			threshold = if x > y {
				x
			} else {
				y
			}
			var $low = 0
			var $high = sorted.len()
			while $low < $high {
				mid = $low + ($high - $low) // 2
				if at(sorted, mid) < threshold {
					$low = mid + 1
				} else {
					$high = mid
				}
			}
			tie_kind = if $low == sorted.len() or at(sorted, $low) != threshold {
				0
			} else if x == y {
				2
			} else {
				1
			}
			$low * 3 + tie_kind
		},
	)

	last_reply : Kernel, Action, Action, List(Action), Stats -> (U64, Stats)
	last_reply = |k, a, b, choices, old_stats| {
		var $best_index = 0
		var $best = -1
		var $best_ev = 0
		var $j = 0
		var $checks = 0
		var $cuts = 0
		for action in choices {
			var $sum = 0
			var $left = 6 * k.mass
			var $i = 0
			var $live = True
			while $i < k.rows.len() and $live {
				row = at(k.rows, $i)
				$sum = $sum + row.weight * sixths(at(action.wealth, $i), at(a.wealth, $i), at(b.wealth, $i))
				$left = $left - 6 * row.weight
				$i = $i + 1
				if k.mode != Raw and k.mode != NoBounds and $left > 0 and !better($sum + $left, action.ev, $best, $best_ev) {
					$live = False
					$cuts = $cuts + 1
				}
			}
			$checks = $checks + $i
			if $live and better($sum, action.ev, $best, $best_ev) {
				$best = $sum
				$best_ev = action.ev
				$best_index = $j
			}
			$j = $j + 1
		}
		($best_index, { ..old_stats, misses: old_stats.misses + 1, last_candidates: old_stats.last_candidates + choices.len(), outcome_checks: old_stats.outcome_checks + $checks, cutoffs: old_stats.cutoffs + $cuts })
	}

	solve : Kernel -> Answer
	solve = |k| {
		moves_a = actions(k, 0, k.cash.a)
		moves_b = actions(
			k,
			1,
			if k.mode == Fixed {
				0
			} else {
				k.cash.b
			},
		)
		moves_c = actions(
			k,
			2,
			if k.mode == Fixed {
				0
			} else {
				k.cash.c
			},
		)
		memoize = k.mode == Sequential or k.mode == UnmergedRows or k.mode == NoBounds
		levels = if memoize {
			wealth_levels(k, moves_c)
		} else {
			[]
		}
		var $cache = Dict.empty()
		var $stats = empty_stats
		var $alternatives = []
		var $i = 0
		for a in moves_a {
			var $j = 0
			var $reply = { a: $i, b: 0, c: 0, utility: { a: 0, b: -1, c: 0 }, ev: zero }
			for b in moves_b {
				key = if memoize {
					signature(levels, a, b)
				} else {
					[]
				}
				cached = if memoize {
					$cache.get(key)
				} else {
					Err(KeyNotFound)
				}
				c_index = match cached {
					Ok(idx) => {
						$stats = { ..$stats, hits: $stats.hits + 1 }
						idx
					}
					Err(_) => {
						(idx, updated) = last_reply(k, a, b, moves_c, $stats)
						$stats = updated
						if memoize {
							$cache = $cache.insert(key, idx)
						}
						idx
					}
				}
				c = at(moves_c, c_index)
				v = score(k.rows, a, b, c)
				if better(v.b, b.ev, $reply.utility.b, $reply.ev.b) {
					$reply = { a: $i, b: $j, c: c_index, utility: v, ev: { a: a.ev, b: b.ev, c: c.ev } }
				}
				$j = $j + 1
			}
			$alternatives = $alternatives.append($reply)
			$i = $i + 1
		}
		ranked = $alternatives.sort_with(
			|x, y| {
				if better(x.utility.a, x.ev.a, y.utility.a, y.ev.a) {
					Before
				} else if better(y.utility.a, y.ev.a, x.utility.a, x.ev.a) {
					After
				} else if x.a < y.a {
					Before
				} else if x.a > y.a {
					After
				} else {
					Same
				}
			},
		)
		{ choices: ranked, stats: { ..$stats, profiles: moves_a.len() * moves_b.len() }, bets_a: moves_a, bets_b: moves_b, bets_c: moves_c }
	}

	ReplyCache : Dict(List(U64), List(U64))
	replies : Kernel, List(Action), List(List(I64)), Action, Action, ReplyCache -> (List(U64), ReplyCache)
	replies = |k, choices, levels, x, y, cache| {
		key = signature(levels, x, y)
		match cache.get(key) {
			Ok(indices) => (indices, cache)
			Err(_) => {
				var $u = -1
				var $e = 0
				var $indices = []
				var $i = 0
				for act in choices {
					value = k.rows.fold_with_index(0, |t, r, n| t + r.weight * sixths(at(act.wealth, n), at(x.wealth, n), at(y.wealth, n)))
					if better(value, act.ev, $u, $e) {
						$u = value
						$e = act.ev
						$indices = [$i]
					} else if value == $u and act.ev == $e {
						$indices = $indices.append($i)
					}
					$i = $i + 1
				}
				($indices, cache.insert(key, $indices))
			}
		}
	}

	wealth_levels : Kernel, List(Action) -> List(List(I64))
	wealth_levels = |k, choices| k.rows.map_with_index(|_, i| choices.map(|act| at(act.wealth, i)).sort())

	pure_equilibria : Kernel -> Str
	pure_equilibria = |k| {
		a_list = actions(k, 0, k.cash.a)
		b_list = actions(k, 1, k.cash.b)
		c_list = actions(k, 2, k.cash.c)
		al = wealth_levels(k, a_list)
		bl = wealth_levels(k, b_list)
		cl = wealth_levels(k, c_list)
		var $ac = Dict.empty()
		var $bc = Dict.empty()
		var $cc = Dict.empty()
		var $ia = 0
		var $examples = []
		var $count = 0.U64
		var $examined = 0.U64
		for a in a_list {
			var $ib = 0
			for b in b_list {
				(c_set, cc) = replies(k, c_list, cl, a, b, $cc)
				$cc = cc
				for ic in c_set {
					$examined = $examined + 1
					c = at(c_list, ic)
					(a_set, ac) = replies(k, a_list, al, b, c, $ac)
					$ac = ac
					if a_set.contains($ia) {
						(b_set, bc) = replies(k, b_list, bl, a, c, $bc)
						$bc = bc
						if b_set.contains($ib) {
							$count = $count + 1
							if $examples.len() < 4 {
								profile = Str.join_with([Betting.describe(a.bet), Betting.describe(b.bet), Betting.describe(c.bet)], ",")
								v = score(k.rows, a, b, c)
								$examples = $examples.append("{\"chips\":[${profile}],\"win_numerators\":${vector_json(v)},\"wealth_numerators\":${vector_json({ a: a.ev, b: b.ev, c: c.ev })}}")
							}
						}
					}
				}
				$ib = $ib + 1
			}
			$ia = $ia + 1
		}
		distinct_ev = [a_list, b_list, c_list].all(|xs| Set.from_list(xs.map(|act| act.ev)).len() == xs.len())
		no_lex = if $count == 0 and distinct_ev {
			"true"
		} else {
			"false"
		}
		"{\"status\":\"exact_pure_equilibrium_census_conditional_kernel\",\"mode\":\"simultaneous_pure\",\"source_rows\":${k.raw_rows.to_str()},\"value_rows\":${k.rows.len().to_str()},\"win_denominator\":${(6 * k.mass).to_str()},\"wealth_denominator\":${(k.mass * k.scale).to_str()},\"pure_equilibria\":${$count.to_str()},\"proved_no_lexicographic_equilibrium\":${no_lex},\"mixed_equilibria_examined\":false,\"profiles_passing_seat2\":${$examined.to_str()},\"examples\":[${Str.join_with($examples, ",")}]}"
	}

	specified : List(List(Action)), List(MixEntry) -> Try((MixedPlay.Counts, I64), Str)
	specified = |actions_by_seat, entries| {
		var $counts = actions_by_seat.map(|seat| List.repeat(0, seat.len()))
		var $totals = [0, 0, 0]
		for e in entries {
			total = at($totals, e.seat) + e.count
			if total > 1000 {
				return Err("mixture denominator exceeds 1000")
			}
			$totals = MixedPlay.replace($totals, e.seat, total)
			moves = at(actions_by_seat, e.seat)
			var $i = 0
			while $i < moves.len() and at(moves, $i).bet.chips != e.chips {
				$i = $i + 1
			}
			if $i == moves.len() {
				return Err("mixture contains an unavailable or unaffordable bet")
			}
			hist = at($counts, e.seat)
			$counts = MixedPlay.replace($counts, e.seat, MixedPlay.replace(hist, $i, at(hist, $i) + e.count))
		}
		total = at($totals, 0)
		if total == 0 or !$totals.all(|n| n == total) {
			return Err("all seats require the same positive mixture total")
		}
		Ok(($counts, total))
	}

	mixed_json : Kernel -> Try(Str, Str)
	mixed_json = |k| {
		acts = [actions(k, 0, k.cash.a), actions(k, 1, k.cash.b), actions(k, 2, k.cash.c)]
		tbl = MixedPlay.prepare(k.rows.map(|r| r.weight), acts.map(|seat| seat.map(|a| { wealth: a.wealth, ev: a.ev })))
		(cert, method, pairs, checked) = match k.mode {
			VerifyMixed => {
				(counts, n) = specified(acts, k.mixture)?
				(MixedPlay.certify(tbl, counts, n), "supplied_profile", 0, 0)
			}
			Support if tbl.seats.all(|seat| seat.len() > 1) => {
				output = ThreeMixed.discover(tbl)?
				match output.search {
					Found(found) => (found, "three_seat_two_action_support_grid_sixths", output.reply_tables, output.profiles)
					Absent => return Ok("{\"status\":\"unresolved_three_seat_two_action_support_grid_sixths\",\"opponent_pairs_examined\":${output.reply_tables.to_str()},\"candidate_profiles_examined\":${output.profiles.to_str()}}")
				}
			}
			Support => {
				output = MixedSupport.discover(tbl)?
				match output.search {
					Found(found) => (found, "exact_support_enumeration", output.pairs, output.checked)
					Absent => return Ok("{\"status\":\"unresolved_bounded_support_search\",\"support_pairs_examined\":${output.pairs.to_str()},\"candidate_profiles_verified\":${output.checked.to_str()}}")
				}
			}
			_ => (MixedPlay.search(tbl, k.steps), "empirical_best_responses", 0, 0)
		}
		support = cert.counts.map_with_index(
			|counts, s| {
				moves = at(acts, s)
				entries = counts.map_with_index(
					|count, i| if count == 0 {
						""
					} else {
						"{\"chips\":${Betting.describe(at(moves, i).bet)},\"count\":${count.to_str()}}"
					},
				).keep_if(|e| !e.is_empty())
				"[${Str.join_with(entries, ",")}]"
			},
		)
		responses = cert.best.map_with_index(|idx, s| Betting.describe(at(at(acts, s), idx).bet))
		n = cert.turns
		primary = if cert.worst == 0 {
			"true"
		} else {
			"false"
		}
		lex = if cert.worst == 0 and cert.tie_gain.all(|g| g == 0) {
			"true"
		} else {
			"false"
		}
		Ok("{\"status\":\"certified_regret_conditional_kernel\",\"mode\":\"simultaneous_independent_mixed\",\"method\":\"${method}\",\"support_pairs_examined\":${pairs.to_str()},\"candidate_profiles_verified\":${checked.to_str()},\"primary_equilibrium\":${primary},\"lexicographic_equilibrium\":${lex},\"source_rows\":${k.raw_rows.to_str()},\"value_rows\":${k.rows.len().to_str()},\"win_denominator\":${(6 * k.mass * n * n * n).to_str()},\"win_numerators\":[${Str.join_with(cert.win.map(I64.to_str), ",")}],\"wealth_denominator\":${(k.mass * k.scale * n).to_str()},\"wealth_numerators\":[${Str.join_with(cert.wealth.map(I128.to_str), ",")}],\"unilateral_win_gain_numerators\":[${Str.join_with(cert.regret.map(I64.to_str), ",")}],\"tie_wealth_gain_numerators_when_win_gain_zero\":[${Str.join_with(cert.tie_gain.map(I128.to_str), ",")}],\"best_response_chips\":[${Str.join_with(responses, ",")}],\"mix_denominator\":${n.to_str()},\"seat_mixtures\":[${Str.join_with(support, ",")}] }")
	}

	vector_json : Vector -> Str
	vector_json = |v| "[${v.a.to_str()},${v.b.to_str()},${v.c.to_str()}]"

	action_table : Str -> Try(Str, Str)
	action_table = |input| {
		original = parse(input)?
		k = match original.mode {
			Fixed | Sequential | NoBounds | NoMemo => coalesce(original)
			Raw | UnmergedRows => original
			_ => return Err("A simultaneous betting kernel requires an explicit joint opponent policy or equilibrium selection for an action table")
		}
		solution = solve(k)
		choices = solution.choices.sort_with(
			|x, y| if x.a < y.a {
				Before
			} else if x.a > y.a {
				After
			} else {
				Same
			},
		)
		amounts = [100.I64, 200, 500, 1000]
		rows = choices.map(
			|r| {
				bet = at(solution.bets_a, r.a).bet
				var $parts = []
				for i in (0.U64).until(4) {
					d = at(bet.chips, i)
					if d >= 0 {
						$parts = $parts.append("${at(amounts, i).to_str()} kr on color ${d.to_str()}")
					}
				}
				label = if $parts.is_empty() {
					"Pass"
				} else {
					Str.join_with($parts, ", ")
				}
				{ id: r.a, label, raw: Betting.describe(bet), lo: r.utility.a.to_i128(), hi: r.utility.a.to_i128(), money_known: True, money_lo: r.ev.a.to_i128(), money_hi: r.ev.a.to_i128() }
			},
		)
		model = if k.mode == Fixed {
			"best-response-vs-two-no-bet-opponents"
		} else {
			"public-sequential-backward-induction"
		}
		ExactActionTable.json_with_chips({ scope: "terminal-betting-kernel", phase: "bet", model, race: -1, seat: 0, reference: 0, den: 6 * k.mass.to_i128(), money_den: k.mass.to_i128() * k.scale.to_i128(), work: solution.stats.profiles }, rows, choices.map(|r| at(solution.bets_a, r.a).bet.chips))
	}
	run : Str -> Try(Str, Str)
	run = |source| {
		original = parse(source)?
		k = if original.mode == Raw or original.mode == UnmergedRows {
			original
		} else {
			coalesce(original)
		}
		if k.mode == Mixed or k.mode == VerifyMixed or k.mode == Support {
			return mixed_json(k)
		}
		if k.mode == Simultaneous {
			return Ok(pure_equilibria(k))
		}
		res = solve(k)
		stats = res.stats
		best = at(res.choices, 0)
		entries = res.choices.take_first(4).map(
			|r| {
				bets = Str.join_with([Betting.describe(at(res.bets_a, r.a).bet), Betting.describe(at(res.bets_b, r.b).bet), Betting.describe(at(res.bets_c, r.c).bet)], ",")
				"{\"chips\":[${bets}],\"win_numerators\":${vector_json(r.utility)},\"wealth_numerators\":${vector_json(r.ev)},\"seat0_gap_numerator\":${(best.utility.a - r.utility.a).to_str()}}"
			},
		)
		mode = if k.mode == Fixed {
			"best_response_fixed_opponents"
		} else {
			"public_sequential_backward_induction"
		}
		Ok("{\"status\":\"exact_conditional_kernel\",\"mode\":\"${mode}\",\"source_rows\":${k.raw_rows.to_str()},\"value_rows\":${k.rows.len().to_str()},\"win_denominator\":${(6 * k.mass).to_str()},\"wealth_denominator\":${(k.mass * k.scale).to_str()},\"seat_action_counts\":[${res.bets_a.len().to_str()},${res.bets_b.len().to_str()},${res.bets_c.len().to_str()}],\"ranked_root_actions\":[${Str.join_with(entries, ",")}],\"first_two_profiles\":${stats.profiles.to_str()},\"cache_hits\":${stats.hits.to_str()},\"last_reply_solves\":${stats.misses.to_str()},\"last_candidates\":${stats.last_candidates.to_str()},\"last_outcome_checks\":${stats.outcome_checks.to_str()},\"bound_cutoffs\":${stats.cutoffs.to_str()}}")
	}
}

expect Endgame.sixths(2, 1, 0) == 6 and Endgame.sixths(2, 2, 1) == 3 and Endgame.sixths(2, 2, 2) == 2 and Endgame.sixths(1, 1, 2) == 0

expect Endgame.parse("sequential\n0 0 0\n2\n1 2 3 0 0 0").is_err()
expect Endgame.parse("best-response\n0 0 0\n2\n1 -1 20 0 0 0").is_err()
expect Endgame.parse("sequential\n0 0 0\n2\n1000000000 0 20 0 0 0\n1 1 2 0 0 0").is_err()
expect Endgame.parse("simultaneous-mixed=1000\n0 0 0\n1\n1 0 2 0 0 0").is_err()
expect Endgame.parse("best-response sixths\n0 0 0\n3\n1 2 1000000 0 0 0").is_err()
expect {
	k = Endgame.parse("sequential sixths\n100 100 100\n1\n1 -1 0 601 601 600") ?? crash "valid fixture"
	solution = Endgame.solve(k)
	best = Endgame.at(solution.choices, 0)
	best.utility == { a: 3, b: 3, c: 0 } and best.ev == { a: 601, b: 601, c: 600 } and solution.stats.hits == 3
}
expect {
	k = Endgame.parse("best-response\n1800 0 0\n2\n3 0 3 2600 3000 2800\n2 1 4 2600 3000 2800") ?? crash "valid fixture"
	solution = Endgame.solve(k)
	best = Endgame.at(solution.choices, 0)
	Endgame.at(solution.bets_a, best.a).bet.chips == [1, 0, 1, 0] and best.utility.a == 30 and best.ev.a == 19600
}

expect Endgame.run("verify-mixed\n100 100 0\n2\n1 0 2 0 0 0\nmix 0 1 0 0 0 0\nmix 1 1 -1 -1 -1 -1\nmix 2 1 -1 -1 -1 -1").is_err()
expect Endgame.run("verify-mixed\n0 0 0\n1\n1 0 2 0 0 0\nmix 0 2 -1 -1 -1 -1\nmix 1 1 -1 -1 -1 -1\nmix 2 1 -1 -1 -1 -1").is_err()

expect {
	k = Endgame.parse("sequential sixths\n300 100 200\n2\n2 0 5 6000 5900 5850\n3 1 3 -200 -200 10\n7 0 5 3010 2910 2860") ?? crash "test kernel"
	projected = Endgame.coalesce(k)
	actual = Endgame.solve(projected)
	exhaustive = Endgame.solve({ ..k, mode: Raw })
	projected.rows.len() == 2 and projected.common_ev == 32470 and actual.choices == exhaustive.choices
}

expect {
	k = Endgame.parse("simultaneous-support\n100 100 0\n3\n4 0 2 1050 1000 0\n2 1 2 1050 1000 0\n1 2 2 1050 1000 0") ?? crash "test kernel"
	moves = [Endgame.actions(k, 0, 100), Endgame.actions(k, 1, 100), Endgame.actions(k, 2, 0)]
	table = MixedPlay.prepare(k.rows.map(|r| r.weight), moves.map(|xs| xs.map(|m| { wealth: m.wealth, ev: m.ev })))
	answer = MixedSupport.discover(table) ?? crash "small two-active game"
	match answer.search {
		Found(c) => c.worst == 0 and c.counts == [[7, 9, 1, 0], [4, 3, 10, 0], [17]] and c.tie_gain == [1100, 4400, 0]
		Absent => False
	}
}
