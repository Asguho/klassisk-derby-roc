import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.HorseData
import engine.Market
import engine.Programme
import engine.Scoring

Cancelled :: [].{
	Terms : { income : [InterestAndCoupons, NoScheduledIncome], jockeys : [CountJockeys, ExcludeJockeys], grouped : Bool }
	Stats : { nodes : U64, leaves : U64, branches : U64, merged : U64, stranded : U64, remaining : U64 }
	Value : { low : Scoring.Seats, high : Scoring.Seats, wealth : Scoring.Seats, exact : Bool, primary : Str, line : List(Str) }
	Branch : { move : Str, value : Value }
	Node : { value : Value, stats : Stats }
	MenuOrder : [ClassRanked, PublicMenu(List(U8))]
	Group : { indices : List(U64), exemplar : Economy.Asset }
	PlanKey : { cash : I64, debt : I64, held : List(U64) }
	zero = { p0: 0.I64, p1: 0.I64, p2: 0.I64 }
	unknown : Value
	unknown = { low: zero, high: { p0: 6, p1: 6, p2: 6 }, wealth: zero, exact: False, primary: "", line: [] }
	get : List(a), U64 -> a
	get = |xs, i| xs.get(i) ?? crash "cancelled table index"
	own : Scoring.Seats, U8 -> I64
	own = |v, s| match s {
		0 => v.p0
		1 => v.p1
		_ => v.p2
	}
	lo = |x, y| { p0: x.p0.min(y.p0), p1: x.p1.min(y.p1), p2: x.p2.min(y.p2) }
	hi = |x, y| { p0: x.p0.max(y.p0), p1: x.p1.max(y.p1), p2: x.p2.max(y.p2) }
	# Every terminal split awards exactly six points; this also holds for
	# any continuation still compatible with a budget-limited search.
	tighten : Value -> Value
	tighten = |v| {
		a = v.low
		b = v.high
		{ ..v, low: { p0: a.p0.max(6 - b.p1 - b.p2), p1: a.p1.max(6 - b.p0 - b.p2), p2: a.p2.max(6 - b.p0 - b.p1) }, high: { p0: b.p0.min(6 - a.p1 - a.p2), p1: b.p1.min(6 - a.p0 - a.p2), p2: b.p2.min(6 - a.p0 - a.p1) } }
	}

	select : List(Branch), U8 -> Value
	select = |branches, seat| select_mode(branches, seat, ClassRanked)

	select_mode : List(Branch), U8, MenuOrder -> Value
	select_mode = |branches, seat, mode| {
		threshold = branches.fold(0, |x, b| x.max(own(b.value.low, seat)))
		possible = branches.keep_if(|b| own(b.value.high, seat) >= threshold)
		first = get(possible, 0)
		if possible.all(|b| b.value.exact) {
			best = possible.fold(
				first,
				|old, b| if own(b.value.wealth, seat) > own(old.value.wealth, seat) {
					b
				} else {
					old
				},
			)
			return { ..best.value, primary: best.move, line: [best.move].concat(best.value.line) }
		}
		maximum = possible.fold(0, |v, b| v.max(own(b.value.high, seat)))
		primary = if possible.len() == 1 and first.move != "unexpanded" {
			first.move
		} else {
			possible.find_first(|b| b.move != "unexpanded" and own(b.value.low, seat) >= maximum).map_ok(|b| b.move).ok_or("")
		}
		lower = possible.fold(first.value.low, |v, b| lo(v, b.value.low))
		actor_lower = match seat {
			0 => { ..lower, p0: threshold }
			1 => { ..lower, p1: threshold }
			_ => { ..lower, p2: threshold }
		}
		bounds = {
			..unknown,
			low: actor_lower,
			primary,
			high: possible.fold(first.value.high, |v, b| hi(v, b.value.high)),
			line: if possible.len() == 1 and first.move != "unexpanded" {
				[first.move].concat(first.value.line)
			} else {
				[]
			},
		}
		match mode {
			ClassRanked => tighten(bounds)
			# A still-unseen all-bankrupt frontier has undefined utility.
			# Keep componentwise bounds independent on the public path.
			PublicMenu(_) => bounds
		}
	}

	groups : Economy.Phase -> List(Group)
	groups = |p| {
		var $gs = []
		for (i, asset) in p.assets.iter().with_index() {
			exemplar = { ..asset, stock: Available }
			match $gs.find_first_index(|g| g.exemplar == exemplar) {
				Ok(j) => {
					g = get($gs, j)
					$gs = $gs.set(j, { ..g, indices: g.indices.append(i) }) ?? crash "group index"
				}
				Err(_) => {
					$gs = $gs.append({ exemplar, indices: [i] })
				}
			}
		}
		$gs
	}

	# Tertiary preferences use asset classes, since physical slot numbers
	# may permute across states in the same proven economic equivalence class.
	class_indices : Economy.Phase, List(Group) -> List(U64)
	class_indices = |p, gs| p.assets.map_with_index(|_, i| gs.find_first_index(|g| g.indices.contains(i)) ?? crash "missing lot class")
	code : List(U64), Economy.Action -> U64
	code = |classes, a| match a {
		Borrow => 1
		RepayTo(n) => 2 + n.to_u64_wrap()
		Buy(i) => 200000 + get(classes, i)
		Sell(i) => 300000 + get(classes, i)
	}
	rank : List(U64), List(Economy.Action) -> U64
	rank = |classes, moves| match moves {
		[] => 0
		[a] => 1000000000000 + code(classes, a)
		[a, b] => 2000000000000 + 1000000 * code(classes, a) + code(classes, b)
		_ => crash "invalid plan length"
	}

	plans : Economy.Phase, Bool -> { kept : List(Economy.Plan), removed : U64 }
	plans = |p, grouped| {
		gs = groups(p)
		classes = class_indices(p, gs)
		all = Economy.plans(p).sort_by(|plan| rank(classes, plan.actions))
		if !grouped {
			return { kept: all, removed: 0 }
		}
		var $keys = Set.empty()
		var $kept = []
		for plan in all {
			after = plan.result
			key : PlanKey
			key = { cash: after.cash, debt: after.debt, held: gs.map(|g| g.indices.count_if(|i| get(after.assets, i).stock == Owned)) }
			if !$keys.contains(key) {
				$keys = $keys.insert(key)
				$kept = $kept.append(plan)
			}
		}
		{ kept: $kept, removed: all.len() - $kept.len() }
	}

	# Preserve the priority of every distinct public menu action. Within a
	# contiguous exchangeable block, every later manager must see only
	# one action type until buying or selling has already been consumed.
	# Jockey ownership is capped at one. A later manager starting without
	# shares can only buy a share, then (optionally) sell that same share.
	# Forced sales after the last manager have just one action type.
	public_blocks : Market.World, Economy.Phase, List(U8), Bool -> List(Group)
	public_blocks = |world, phase, later, pool| {
		var $blocks = []
		var $last_pool = False
		# The guard is global to the share kind, also for custom inventories.
		future_shares = world.lots.any(|l| l.asset.kind == Share and later.any(|p| l.owner == Player(p)))
		for (i, item) in phase.assets.iter().with_index() {
			# Healthy horses with the same quotes also become economically
			# interchangeable after the final regular manager. Eligibility
			# cannot restore a race, and only marks and sale receipts remain.
			final_horse = later.is_empty() and item.kind == Horse and item.sellable and item.purchasable
			can_pool = pool and (item.kind == Jockey or (item.kind == Share and !future_shares) or final_horse)
			exemplar = { ..item, stock: Available }
			block = { indices: [i], exemplar }
			match $blocks.last() {
				Ok(previous) if can_pool and $last_pool and previous.exemplar == exemplar => {
					$blocks = $blocks.set($blocks.len() - 1, { ..previous, indices: previous.indices.append(i) }) ?? crash "last public block"
				}
				_ => {
					$blocks = $blocks.append(block)
				}
			}
			$last_pool = can_pool
		}
		$blocks
	}

	public_plans : Economy.Phase, List(Group) -> { kept : List(Economy.Plan), removed : U64 }
	public_plans = |p, blocks| {
		all = Economy.plans(p)
		var $seen = Set.empty()
		var $kept = []
		for plan in all {
			r = plan.result
			key : PlanKey
			key = { cash: r.cash, debt: r.debt, held: blocks.map(|b| b.indices.count_if(|i| get(r.assets, i).stock == Owned)) }
			if !$seen.contains(key) {
				$seen = $seen.insert(key)
				$kept = $kept.append(plan)
			}
		}
		{ kept: $kept, removed: all.len() - $kept.len() }
	}

	lot_name : Market.World, U64 -> Str
	lot_name = |w, i| {
		lot = get(w.lots, i)
		label = match lot.asset.kind {
			Share => "Toto share"
			Bond => "bond ${lot.asset.buy_price.to_str()}"
			Jockey => "star jockey"
			Horse => match lot.horse {
				HorseId(id) => get(HorseData.all, id.to_u64()).name
				None => crash "unknown horse"
			}
			Company(kind) => match kind {
				JockeyService => "Jockey-tjenesten"
				Stable => "Galopstald"
				Insurer => "Galopforsikringen"
				Trainer => "Traenertjenesten"
				PrivateBank => "Den private bank"
				HorseAgency => "Hesteagenturet"
			}
		}
		"${label} (slot ${i.to_str()})"
	}
	action_text : Market.World, Economy.Action -> Str
	action_text = |world, a| match a {
		Borrow => "borrow one step"
		RepayTo(n) => "repay to ${n.to_str()}"
		Buy(i) => "buy ${lot_name(world, i)}"
		Sell(i) => "sell ${lot_name(world, i)}"
	}

	terminal : FinancialRaceEnd.Progress, Terms, Stats -> Try(Node, Str)
	terminal = |state, terms, stats| terminal_ordered(state, terms, stats, ClassRanked)

	terminal_ordered : FinancialRaceEnd.Progress, Terms, Stats, MenuOrder -> Try(Node, Str)
	terminal_ordered = |state, terms, stats, mode| match state {
		Complete(world) => {
			if world.context.players.all(|p| p.eliminated) {
				return Ok({ stats: { ..stats, stranded: stats.stranded + 1 }, value: unknown })
			}
			score = FinancialRaceEnd.score_with(world, terms.jockeys) ?? return Err("terminal wealth unavailable")
			Ok({ stats: { ..stats, leaves: stats.leaves + 1 }, value: { low: score.utility_sixths, high: score.utility_sixths, wealth: score.wealth_sixths, exact: True, primary: "", line: [] } })
		}
		NeedSale(seat, _, pending) => {
			phase = Market.phase(pending.world, seat, []) ?? return Err("invalid forced sale phase")
			var $children = []
			var $stats = stats
			classes = class_indices(phase, groups(phase))
			slots = Market.forced_sales(pending.world, seat) ?? return Err("invalid sale menu")
			ordered = match mode {
				ClassRanked => slots.map(|i| Sell(i)).sort_by(|a| code(classes, a))
				PublicMenu(_) => slots.map(|i| Sell(i))
			}
			for a in ordered {
				match a {
					Sell(i) => {
						if $stats.remaining == 0 {
							$children = $children.append({ move: "unexpanded", value: unknown })
							break
						}
						next = FinancialRaceEnd.sell(state, i) ?? return Err("sale rejected")
						child = terminal_ordered(next, terms, { ..$stats, nodes: $stats.nodes + 1, remaining: $stats.remaining - 1, branches: $stats.branches + 1 }, mode)?
						$stats = child.stats
						$children = $children.append({ move: "seat-${seat.to_str()} forced sale of ${lot_name(pending.world, i)}", value: child.value })
					}
					_ => {}
				}
			}
			Ok({ stats: $stats, value: select_mode($children, seat, mode) })
		}
	}

	visit : Market.World, List(U8), List(Economy.Category), Terms, Stats -> Try(Node, Str)
	visit = |world, order, used, terms, stats| visit_ordered(world, order, used, terms, stats, ClassRanked)

	visit_ordered : Market.World, List(U8), List(Economy.Category), Terms, Stats, MenuOrder -> Try(Node, Str)
	visit_ordered = |world, order, used, terms, stats, mode| {
		if stats.remaining == 0 {
			return Ok({ stats, value: unknown })
		}
		spent = { ..stats, remaining: stats.remaining - 1, nodes: stats.nodes + 1 }
		match order {
			[] => {
				# Illness persists throughout trading. The public frame releases
				# the retained illness cards only after registration closes.
				end_world = match mode {
					PublicMenu(ids) if !ids.is_empty() => {
						c = world.context
						{
							..world,
							context: {
								..c,
								horses: c.horses.map(
									|h| if ids.contains(h.id) {
										{ ..h, sick: False }
									} else {
										h
									},
								),
							},
						}
					}
					_ => world
				}
				pending = FinancialRaceEnd.cancel(end_world, terms.income) ?? return Err("cancellation settlement rejected")
				terminal_ordered(pending, terms, spent, mode)
			}
			[seat, .. as rest] => {
				if !Chance.active(world.context, seat) {
					return visit_ordered(world, rest, [], terms, spent, mode)
				}
				phase = Market.phase(world, seat, used) ?? return Err("invalid management phase")
				options = match mode {
					ClassRanked => plans(phase, terms.grouped)
					PublicMenu(_) => public_plans(phase, public_blocks(world, phase, rest, terms.grouped))
				}
				var $stats = { ..spent, merged: spent.merged + options.removed }
				var $children = []
				for plan in options.kept {
					if $stats.remaining == 0 {
						$children = $children.append({ move: "unexpanded", value: unknown })
						break
					}
					# Economy.plans has already run every action in order.
					successor = Market.install(world, seat, phase, plan.result) ?? return Err("market rejected generated plan")
					child = visit_ordered(successor, rest, [], terms, { ..$stats, branches: $stats.branches + 1 }, mode)?
					$stats = child.stats
					move = if plan.actions.is_empty() {
						"pass"
					} else {
						Str.join_with(plan.actions.map(|a| action_text(world, a)), " then ")
					}
					$children = $children.append({ move: "seat-${seat.to_str()} ${move}", value: child.value })
				}
				Ok({ stats: $stats, value: select_mode($children, seat, mode) })
			}
		}
	}

	check : Market.World, List(U8), List(Economy.Category) -> Try({}, Str)
	check = |w, order, used| {
		if w.last_settled != 9 or w.context.race != 10 or !Chance.validate(w.context) {
			return Err("expected pre-management race ten world")
		}
		if w.context.horses.len() != 20 or w.wins.len() != 20 or w.context.horses.any(|h| h.in_race) {
			return Err("expected all twenty horses before registration")
		}
		if order.len() > 3 or !order.all(|s| s < 3 and order.count_if(|v| v == s) == 1) {
			return Err("expected distinct remaining managers")
		}
		if used.len() > 2 or !used.all(|a| used.count_if(|c| a == c) == 1) or (order.is_empty() and !used.is_empty()) {
			return Err("invalid used action categories")
		}
		spec = Programme.race_spec(10) ?? crash "race ten programme"
		var $bank_eligible = 0.U64
		var $owned_eligible = 0.U64
		for h in w.context.horses {
			prior = w.wins.find_first(|entry| entry.id == h.id) ?? return Err("missing win count")
			if prior.wins > 9 or h.id > 19 or w.wins.count_if(|t| t.id == h.id) != 1 {
				return Err("invalid horse identifier or win tally")
			}
			if Programme.eligible(spec, h.age.to_i64(), prior.wins.to_i64_wrap(), h.sick) {
				if h.owner == Bank {
					$bank_eligible = $bank_eligible + 1
				} else {
					$owned_eligible = $owned_eligible + 1
				}
			}
		}
		# Every increase in player-held eligible horses consumes a buy action.
		# A sale can release an eligible horse to the bank but cannot increase
		# the number available for entry. There are no cards before entry.
		first_active = order.first().map_ok(|seat| Chance.active(w.context, seat)).ok_or(False)
		first_exhausted = first_active and (used.contains(Buying) or used.len() >= 2)
		buying_phases = order.count_if(|seat| Chance.active(w.context, seat)) - (
			if first_exhausted {
				1
			} else {
				0
			}
		)
		if $owned_eligible + $bank_eligible.min(buying_phases) > 1 {
			return Err("the remaining purchase opportunities do not guarantee final cancellation")
		}
		Ok({})
	}

	triple = |v| "[${v.p0.to_str()},${v.p1.to_str()},${v.p2.to_str()}]"
	report : Market.World, List(U8), List(Economy.Category), Terms, U64 -> Try(Str, Str)
	report = |w, order, used, terms, budget| {
		check(w, order, used)?
		result = visit(w, order, used, terms, { nodes: 0, leaves: 0, branches: 0, merged: 0, stranded: 0, remaining: budget })?
		v = result.value
		s = result.stats
		line = Str.join_with(v.line.map(|m| "\"${m}\""), ",")
		status = if v.exact {
			"exact_conditional_management"
		} else {
			"bounded_conditional_management"
		}
		wealth = if v.exact {
			triple(v.wealth)
		} else {
			"null"
		}
		primary_action = if v.primary.is_empty() {
			"null"
		} else {
			"\"${v.primary}\""
		}
		income = if terms.income == NoScheduledIncome {
			"none"
		} else {
			"interest_and_coupons"
		}
		jockeys = if terms.jockeys == CountJockeys {
			"face_value"
		} else {
			"expired"
		}
		Ok("{\"status\":\"${status}\",\"cancellation_income\":\"${income}\",\"terminal_jockeys\":\"${jockeys}\",\"win_denominator\":6,\"lower\":${triple(v.low)},\"upper\":${triple(v.high)},\"wealth_sixths\":${wealth},\"certified_primary_action\":${primary_action},\"principal_variation\":[${line}],\"nodes\":${s.nodes.to_str()},\"branches\":${s.branches.to_str()},\"terminal_states\":${s.leaves.to_str()},\"equivalent_plans_removed\":${s.merged.to_str()},\"insolvency_frontiers\":${s.stranded.to_str()}}")
	}
}
expect {
	tightened = Cancelled.tighten({ ..Cancelled.unknown, low: { p0: 6, p1: 0, p2: 0 } })
	tightened.high == { p0: 6, p1: 0, p2: 0 } and !tightened.exact
}

expect {
	winning = { ..Cancelled.unknown, low: { p0: 6, p1: 0, p2: 0 }, high: { p0: 6, p1: 0, p2: 0 }, wealth: { p0: 400, p1: 80, p2: 10 }, exact: True }
	result = Cancelled.select([{ move: "buy share", value: winning }, { move: "unexpanded", value: Cancelled.unknown }], 0)
	result.primary == "buy share" and result.line == [] and !result.exact and result.low == winning.low and result.high == winning.high
}

# A future share owner may choose between buying and selling. A physical
# permutation of its shares could change the first equally good move.
expect {
	check = |_| {
		original = Market.opening({ first: 0, horses: [0, 1, 2] }, 0) ?? return False
		c = original.context
		ps = c.players.update(1, |p| { ..p, shares: 1 }) ?? return False
		world = Market.from_context({ ..c, players: ps }, original.wins, [Bank, Bank], [Bank, Bank, Bank, Bank, Bank]) ?? return False
		phase = Market.phase(world, 0, []) ?? return False
		future_owner = Cancelled.public_blocks(world, phase, [1, 2], True)
		future_buyer = Cancelled.public_blocks(world, phase, [2], True)
		final_manager = Cancelled.public_blocks(world, phase, [], True)
		future_owner.count_if(|b| b.exemplar.kind == Share) == 10 and
			future_buyer.count_if(|b| b.exemplar.kind == Share) == 1 and
				future_owner.count_if(|b| b.exemplar.kind == Jockey) == 1 and
					future_buyer.count_if(|b| b.exemplar.kind == Horse) == 20 and
						final_manager.count_if(|b| b.exemplar.kind == Horse) < 20
	}
	check({})
}
