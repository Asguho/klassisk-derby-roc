import engine.Deck
import engine.FinanceSearch
import engine.FinalSearch
import engine.Game
import engine.GameInput
import PublicMarketBackup
import PublicMarketPlans
import PublicCancelled
import engine.RaceFinance
import SurvivorCertificate
import engine.TrainingPlay

# A bounded public backward induction over all remaining scheduled races.
# Prefix replay is deliberately outside this module. At every random event
# the posterior card weights replace the simulator's random draw.
TournamentBound := {}.{
	Bounds : FinanceSearch.Bounds
	MemoEntry : { state : TrainingPlay.State, point : Bounds }
	Stats : { flat_market : Bool, flat_calls : U64, market_paths : U64, market_worlds : U64, survivor_calls : U64, survivor_proofs : U64, end_cache : Dict(U64, MemoEntry), endgame_hits : U64, end_deck_projections : U64, cache : Dict(U64, MemoEntry), memo_on : Bool, memo_hits : U64, visited : U64, forced : U64, chance : U64, decision : U64, terminal : U64, boundaries : U64, budget_cuts : U64, depth_cuts : U64, rule_cuts : U64, excluded : U64, endgame_calls : U64, endgame_nodes : U64 }
	empty : Stats
	empty = { flat_market: False, flat_calls: 0, market_paths: 0, market_worlds: 0, survivor_calls: 0, survivor_proofs: 0, end_cache: Dict.empty(), endgame_hits: 0, end_deck_projections: 0, cache: Dict.empty(), memo_on: True, memo_hits: 0, visited: 0, forced: 0, chance: 0, decision: 0, terminal: 0, boundaries: 0, budget_cuts: 0, depth_cuts: 0, rule_cuts: 0, excluded: 0, endgame_calls: 0, endgame_nodes: 0 }
	Node : [Draw(TrainingPlay.State, RaceFinance.State, List(Deck.Branch)), Decision(TrainingPlay.State, TrainingPlay.Menu), End(Game.Outcome), Failed]
	Answer : { v : Bounds, stats : Stats, chosen : I64, rows : List(Bounds) }
	simplex : Bounds -> Bounds
	simplex = |v| {
		d = FinanceSearch.grid
		l = v.lo
		h = v.hi
		{ ..v, hi: { p0: h.p0.min(d - l.p1 - l.p2), p1: h.p1.min(d - l.p0 - l.p2), p2: h.p2.min(d - l.p0 - l.p1) } }
	}
	short = |v, stats| { v: simplex(v), stats, chosen: -1.I64, rows: [] }
	blocked = |stats| short(FinanceSearch.vacuous, { ..stats, rule_cuts: stats.rule_cuts + 1 })

	event : TrainingPlay.State, GameInput.Config, Stats, Bool -> (Node, Stats, U8)
	event = |initial, cfg, stats, root| {
		var $s = initial
		var $stats = stats
		var $winner = 3.U8
		while True {
			if $winner == 3 and $s.phase == Boundary and $s.f.world.last_settled < 10 and Game.turn_order($s.f).len() == 1 {
				$stats = { ..$stats, survivor_calls: $stats.survivor_calls + 1 }
				match SurvivorCertificate.prove($s.f, cfg) {
					Ok(Certified(w)) => {
						$winner = w.seat
						$stats = { ..$stats, survivor_proofs: $stats.survivor_proofs + 1 }
					}
					_ => {}
				}
			}
			if $s.phase == Running {
				r = match $s.live {
					Live(x) => x
					NoLive => return (Failed, $stats, $winner)
				}
				if $s.steps >= 10000 and !(r.pending == Idle and (r.race.phase == Won or r.race.phase == Abandoned)) {
					return (Failed, $stats, $winner)
				}
				cards = RaceFinance.outcomes(r)
				if !cards.is_empty() {
					return (Draw($s, r, cards), $stats, $winner)
				}
			}
			match TrainingPlay.transition($s, cfg) {
				Err(_) => return (Failed, $stats, $winner)
				Ok(End(x)) => return (End(x), $stats, $winner)
				Ok(Choose(m)) => {
					if root or m.actions.len() != 1 {
						return (Decision($s, m), $stats, $winner)
					}
					$s = TrainingPlay.apply($s, m, 0) ?? return (Failed, $stats, $winner)
				}
				Ok(Continue(next)) => {
					if $s.phase == Boundary and next.spec.number != $s.spec.number {
						$stats = { ..$stats, boundaries: $stats.boundaries + 1 }
					}
					$s = next
				}
			}
			$stats = { ..$stats, forced: $stats.forced + 1 }
		}
	}

	# An action can exclude a rival if its primary lower bound exceeds the
	# rival upper bound, or touches it and its secondary lower bound wins.
	# The strongest of those lower-bound witnesses suffices, so large marker
	# menus need two linear scans rather than a quadratic pairwise comparison.
	selection : List(Bounds), U64 -> (Bounds, I64, U64)
	selection = |rows, seat| {
		best = rows.first() ?? return (FinanceSearch.vacuous, -1, 0)
		var $witness = best
		var $idx = 0.U64
		get = |vec| FinalSearch.component(vec, seat)
		for (i, x) in rows.iter().with_index() {
			if get(x.lo) > get($witness.lo) or (get(x.lo) == get($witness.lo) and x.known and (!$witness.known or get(x.wlo) > get($witness.wlo))) {
				$witness = x
				$idx = i
			}
		}
		var $v = $witness
		var $kept = 1.U64
		for (i, x) in rows.iter().with_index() {
			if i != $idx and !FinanceSearch.defeats($witness, x, seat, $idx < i) {
				$v = {
					lo: FinalSearch.low($v.lo, x.lo),
					hi: FinalSearch.high($v.hi, x.hi),
					wlo: FinalSearch.low($v.wlo, x.wlo),
					whi: FinalSearch.high($v.whi, x.whi),
					known: $v.known and x.known,
				}
				$kept = $kept + 1
			}
		}
		l = $v.lo
		primary = get($witness.lo)
		refined = match seat {
			0 => { ..l, p0: primary }
			1 => { ..l, p1: primary }
			_ => { ..l, p2: primary }
		}
		(
			simplex({ ..$v, lo: refined }),
			if $kept == 1 {
				$idx.to_i64_wrap()
			} else {
				-1
			},
			rows.len() - $kept,
		)
	}

	visit : TrainingPlay.State, GameInput.Config, U64, U64, Stats, Bool -> Answer
	visit = |s, cfg, depth, budget, old, root| {
		if !old.memo_on or root or budget == 0 or s.phase != Running {
			return expand(s, cfg, depth, budget, old, root)
		}
		r = match s.live {
			Live(x) => x
			NoLive => return blocked(old)
		}
		# A bounded hash indexes slots. Full public-state equality is required
		# before reuse. The complete posterior and safety counter are in the key.
		slot = FinanceSearch.memo_slot(r)
		match old.cache.get(slot) {
			Ok(e) if e.state == s => return short(e.point, { ..old, visited: old.visited + 1, memo_hits: old.memo_hits + 1 })
			_ => {}
		}
		answer = expand(s, cfg, depth, budget, old, root)
		b = answer.v
		if b.known and b.lo == b.hi and b.wlo == b.whi {
			return { ..answer, stats: { ..answer.stats, cache: answer.stats.cache.insert(slot, { state: s, point: b }) } }
		}
		answer
	}
	expand : TrainingPlay.State, GameInput.Config, U64, U64, Stats, Bool -> Answer
	expand = |s, cfg, depth, budget, old, root| {
		if budget == 0 {
			return short(FinanceSearch.vacuous, { ..old, budget_cuts: old.budget_cuts + 1 })
		}
		(node, start, winner) = event(s, cfg, { ..old, visited: old.visited + 1 }, root)
		a = evaluate(node, cfg, depth, budget, old.visited, start, root)
		if winner >= 3 {
			return a
		}
		g = FinanceSearch.grid
		u = {
			p0: if winner == 0 {
				g
			} else {
				0
			},
			p1: if winner == 1 {
				g
			} else {
				0
			},
			p2: if winner == 2 {
				g
			} else {
				0
			},
		}
		{ ..a, v: { ..a.v, lo: u, hi: u } }
	}
	evaluate : Node, GameInput.Config, U64, U64, U64, Stats, Bool -> Answer
	evaluate = |node, cfg, depth, budget, previous_visited, start, root| {
		match node {
			End(Terminal(t)) => {
				factor = FinanceSearch.grid // 6
				u = FinalSearch.times(t.utility_sixths, factor)
				w = FinalSearch.times(t.wealth_sixths, factor)
				short({ lo: u, hi: u, wlo: w, whi: w, known: True }, { ..start, terminal: start.terminal + 1 })
			}
			Failed | End(Frontier(_)) => blocked(start)
			Draw(state, r, cards) => {
				if depth == 0 {
					return short(FinanceSearch.vacuous, { ..start, depth_cuts: start.depth_cuts + 1 })
				}
				var $stats = { ..start, chance: start.chance + 1 }
				var $total = FinanceSearch.blank
				denom = (cards.first() ?? return blocked($stats)).total
				if denom == 0 or denom > 30 or cards.any(|b| b.total != denom or b.weight == 0) or cards.map(|b| b.weight).sum() != denom {
					return blocked($stats)
				}
				for b in cards {
					used = $stats.visited - previous_visited
					child = if used >= budget {
						short(FinanceSearch.vacuous, { ..$stats, budget_cuts: $stats.budget_cuts + 1 })
					} else {
						match RaceFinance.apply_card(r, b.card) {
							Err(_) => blocked($stats)
							Ok(next) => visit({ ..TrainingPlay.with_live(state, next), steps: state.steps + 1 }, cfg, depth - 1, budget - used, $stats, False)
						}
					}
					$stats = child.stats
					$total = FinanceSearch.weighted_add($total, child.v, b.weight.to_i128())
				}
				short(FinanceSearch.average($total, denom.to_i128()), $stats)
			}
			Decision(state, m) => {
				if depth == 0 {
					return short(FinanceSearch.vacuous, { ..start, depth_cuts: start.depth_cuts + 1 })
				}
				if !root and budget > 1 and state.spec.number == 10 {
					# Only a proved final cancellation can populate this table.
					# With no held cards there is no card to release: final
					# management, registration and settlement never inspect any
					# red card. A matching projected state has the very same
					# cancellation proof because that proof inspects holdings.
					project = state.f.held.is_empty() and state.live == NoLive
					identity = if project {
						{ ..state, f: { ..state.f, deck: { unknown: [], bottom: [], held: [] } } }
					} else {
						state
					}
					c = state.f.world.context
					mix = |x, y| x.times_wrap(1099511628211).bitwise_xor(y)
					people = c.players.fold(c.pot.to_u64_wrap(), |k, p| mix(mix(k, p.cash.to_u64_wrap()), p.debt.to_u64_wrap()))
					cards = state.f.world.wins.fold(people, |k, w| mix(k, w.wins))
					hashed = c.horses.fold(cards, |k, h| mix(k, h.value.to_u64_wrap()))
					key = hashed.bitwise_xor(hashed.shr_zf_wrap(32)) % 2048
					if start.memo_on {
						match start.end_cache.get(key) {
							Ok(e) if e.state == identity => return short(
								e.point,
								{
									..start,
									endgame_hits: start.endgame_hits + 1,
									end_deck_projections: start.end_deck_projections + (
										if project {
											1
										} else {
											0
										}
									),
								},
							)
							_ => {}
						}
					}
					match PublicCancelled.solve(state, budget - 1, cfg.cancel_income) {
						Skip => {}
						Evaluated(endgame) => {
							v = endgame.value
							factor = FinanceSearch.grid // 6
							coin = FinalSearch.times(v.wealth, factor)
							stats = {
								..start,
								visited: start.visited + endgame.stats.nodes,
								terminal: start.terminal + endgame.stats.leaves,
								endgame_calls: start.endgame_calls + 1,
								endgame_nodes: start.endgame_nodes + endgame.stats.nodes,
								rule_cuts: start.rule_cuts + endgame.stats.stranded,
								budget_cuts: start.budget_cuts + (
									if !v.exact and endgame.stats.remaining == 0 {
										1
									} else {
										0
									}
								),
							}
							point = { lo: FinalSearch.times(v.low, factor), hi: FinalSearch.times(v.high, factor), wlo: coin, whi: coin, known: v.exact }
							cached = if stats.memo_on and v.exact {
								{ ..stats, end_cache: stats.end_cache.insert(key, { state: identity, point }) }
							} else {
								stats
							}
							return short(point, cached)
						}
					}
				}
				if start.flat_market and depth >= 2 {
					match state.phase {
						Management(at, _) => {
							plans = PublicMarketPlans.enumerate(state, m, cfg) ?? return blocked(start)
							var $stats = { ..start, flat_calls: start.flat_calls + 1, decision: start.decision + 1, market_paths: start.market_paths + plans.paths, market_worlds: start.market_worlds + plans.branches.len() }
							var $values = []
							for (idx, b) in plans.branches.iter().with_index() {
								left = budget - ($stats.visited - previous_visited)
								share = left // (plans.branches.len() - idx)
								next = { ..state, f: { ..state.f, world: b.world }, phase: Management(at + 1, []) }
								child = visit(next, cfg, depth - 2, share, $stats, False)
								$stats = child.stats
								$values = $values.append(child.v)
							}
							seat = m.seat.to_u64()
							(rows, follow_excluded) = PublicMarketBackup.rows(plans, $values, m.actions.len(), seat, selection) ?? return blocked($stats)
							(v, chosen, excluded) = selection(rows, seat)
							return {
								v,
								chosen,
								stats: { ..$stats, excluded: $stats.excluded + excluded + follow_excluded },
								rows: if root {
									rows
								} else {
									[]
								},
							}
						}
						_ => {}
					}
				}
				if m.actions.is_empty() {
					return blocked(start)
				}
				var $stats = { ..start, decision: start.decision + 1 }
				var $rows = []
				for i in (0.U64).until(m.actions.len()) {
					remaining = budget - ($stats.visited - previous_visited)
					allocation = remaining // (m.actions.len() - i)
					child = if allocation == 0 {
						short(FinanceSearch.vacuous, { ..$stats, budget_cuts: $stats.budget_cuts + 1 })
					} else {
						match TrainingPlay.apply(state, m, i) {
							Ok(next) => visit(next, cfg, depth - 1, allocation, $stats, False)
							Err(_) => blocked($stats)
						}
					}
					$stats = child.stats
					$rows = $rows.append(child.v)
				}
				(v, chosen, excl) = selection($rows, m.seat.to_u64())
				{
					v,
					chosen,
					stats: { ..$stats, excluded: $stats.excluded + excl },
					rows: if root {
						$rows
					} else {
						[]
					},
				}
			}
		}
	}
	search = |s, cfg, depth, budget| run(s, cfg, depth, budget, True)
	run = |s, cfg, depth, budget, memo| run_modes(s, cfg, depth, budget, memo, False)
	run_modes = |s, cfg, depth, budget, memo, flat| visit({ ..s, history: Unrecorded, f: { ..s.f, seed: 0, used: [], log: [], record: False } }, { ..cfg, seed: 0, overrides: [] }, depth, budget, { ..empty, memo_on: memo, flat_market: flat }, True)
}

# Compare the linear elimination pass against all-pairs elimination on
# crossing intervals, unknown wealth and identical primary/secondary ties.
expect {
	base = FinanceSearch.vacuous
	d = FinanceSearch.grid
	exact = |p, w| {
		u = { p0: p, p1: d - p, p2: 0 }
		money = FinalSearch.same(w)
		{ lo: u, hi: u, wlo: money, whi: money, known: True }
	}
	cases = [base, exact(0, 0), exact(d // 2, 2), exact(d // 2, 4), exact(d // 2, 4), exact(d, 0), { ..base, lo: { p0: d // 2, p1: 0, p2: 0 } }, { ..exact(d // 2, 2), whi: FinalSearch.same(9) }]
	check = |_| {
		for a in cases {
			for b in cases {
				for c in cases {
					xs = [a, b, c]
					for seat in (0.U64).until(3) {
						(v, choice, excluded) = TournamentBound.selection(xs, seat)
						ids = [0.U64, 1, 2]
						keep = ids.keep_if(
							|i| {
								y = xs.get(i) ?? crash "index"
								!ids.any(|j| i != j and FinanceSearch.defeats(xs.get(j) ?? crash "index", y, seat, j < i))
							},
						)
						if keep.len() != 3 - excluded or (
							if keep.len() == 1 {
								(keep.first() ?? crash "empty").to_i64_wrap()
							} else {
								-1
							}
						) != choice or FinalSearch.component(v.lo, seat) < xs.fold(0.I128, |l, x| l.max(FinalSearch.component(x.lo, seat))) {
							return False
						}
					}
				}
			}
		}
		True
	}
	check({})
}

expect {
	g = FinanceSearch.grid
	x = TournamentBound.simplex({ ..FinanceSearch.vacuous, lo: { p0: 0, p1: 0, p2: g } })
	x.lo == x.hi and x.lo == { p0: 0, p1: 0, p2: g } and !x.known
}

# An unresolved all-bankrupt branch can receive zero total utility.
expect {
	v = { ..FinanceSearch.vacuous, hi: { p0: FinanceSearch.grid, p1: 0, p2: 0 } }
	TournamentBound.simplex(v).lo == FinanceSearch.zeros
}
