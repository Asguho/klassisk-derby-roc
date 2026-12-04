import Chance
import Deck
import Economy
import Ledger
import Market
import Matchups
import Race
import RaceFinance

FinancialReplay := {}.{
	Policy : [PreserveCash, SeekShares, FirstLegal]
	Status : [RaceWon, AllOut, Budget, NoCard]
	Trace : [ExitedSeats(List(U8)), BlueCard(U8), RedCard(U8), Choice(U8, RaceFinance.Action), CardMenu(U64, U8, List(RaceFinance.Action), U64)]
	Sample : { state : RaceFinance.State, seed : U64, status : Status, actions : List(RaceFinance.Action), trace : List(Trace), steps : U64, searches : U64, certified : U64, changed : U64, nodes : U64 }
	CardChoice : { number : U64, seat : U8, index : U64 }
	Order : { round : U64, seat : U8, swap : Bool }
	Source : [Policies(List(Policy)), Recorded(List(RaceFinance.Action))]

	# An unused special trade may be waived. SeekShares takes that offer
	# precisely when a standard-priced share is affordable at this instant.
	share_target : Economy.Phase -> Try(Economy.Action, [None])
	share_target = |phase| {
		for a in Economy.legal(phase) {
			match a {
				Buy(i) => if (phase.assets.get(i) ?? return Err(None)).kind == Share {
					return Ok(a)
				}
				_ => {}
			}
		}
		Err(None)
	}

	choose : Policy, RaceFinance.State, U8, List(RaceFinance.Action) -> Try(RaceFinance.Action, Str)
	choose = |policy, s, seat, options| {
		first = options.first() ?? return Err("No available action")
		if policy == FirstLegal {
			return Ok(first)
		}
		if options.contains(Jockey(True)) {
			return Ok(Jockey(True))
		}
		if policy == SeekShares and (
			options.contains(RedChoice(OneTradeOrLoan)) or options.any(
				|a| match a {
					Trade(_) => True
					_ => False
				},
			)
		) {
			phase = Market.phase(s.world, seat, []) ?? return Err("Invalid financial inventory")
			match share_target(phase) {
				Ok(buy) => {
					if options.contains(RedChoice(OneTradeOrLoan)) {
						return Ok(RedChoice(OneTradeOrLoan))
					}
					if options.contains(Trade(buy)) {
						return Ok(Trade(buy))
					}
				}
				Err(_) => {}
			}
		}
		if options.contains(RedChoice(Pass)) {
			return Ok(RedChoice(Pass))
		}
		# For mandatory purchase buy the least expensive offer. Other choices,
		# including tied free lottery horses, use the stable inventory order.
		var $lowest = 9223372036854775807.I64
		var $choice = first
		for a in options {
			match a {
				RedChoice(AcquireHorse(_, price)) if price < $lowest => {
					$lowest = price
					$choice = a
				}
				_ => {}
			}
		}
		Ok($choice)
	}

	play : RaceFinance.State, U64, U64, Source, Bool, List(Order) -> Try(Sample, Str)
	play = |s, seed, budget, source, record, orders| play_choices(s, seed, budget, source, record, orders, [])

	Decision : { action : RaceFinance.Action, nodes : U64, certified : Bool }
	Chooser : RaceFinance.State, U8, List(RaceFinance.Action), RaceFinance.Action -> Decision
	baseline : RaceFinance.Action -> Decision
	baseline = |action| { action, nodes: 0, certified: False }

	play_choices : RaceFinance.State, U64, U64, Source, Bool, List(Order), List(CardChoice) -> Try(Sample, Str)
	play_choices = |s, seed, budget, source, record, orders, cards| play_with(s, seed, budget, source, record, orders, cards, |_, _, _, a| baseline(a))

	play_with : RaceFinance.State, U64, U64, Source, Bool, List(Order), List(CardChoice), Chooser -> Try(Sample, Str)
	play_with = |initial, seed, budget, source, record, orders, card_choices, chooser| {
		match source {
			Policies(ps) if ps.len() != 3 => return Err("Three seat policies required")
			_ => {}
		}
		if !orders.all(|o| o.seat <= 2 and o.round >= 1 and orders.count_if(|a| a.seat == o.seat and a.round == o.round) == 1) {
			return Err("Duplicate or illegal owner-order override")
		}
		if !card_choices.all(|c| c.seat < 3 and c.number > 0 and card_choices.count_if(|a| a.number == c.number) == 1) {
			return Err("Duplicate or invalid in-race decision number")
		}
		var $used_cards = 0.U64
		var $number = 0.U64
		var $used_orders = 0.U64
		var $s = initial
		var $seed = seed
		var $searches = 0.U64
		var $certified = 0.U64
		var $changed = 0.U64
		var $nodes = 0.U64
		var $steps = 0.U64
		var $actions = []
		var $trace = []
		var $status = Budget
		while True {
			if $s.pending == Idle and $s.race.phase == Won {
				$status = RaceWon
				break
			}
			if $s.pending == Idle and $s.race.phase == Abandoned {
				$status = AllOut
				break
			}
			if $steps >= budget {
				break
			}
			$steps = $steps + 1
			before = if record {
				$s.world.context.players
			} else {
				[]
			}
			if $s.pending == Idle and $s.race.phase == Turn {
				$s = RaceFinance.step($s)
			} else if $s.pending == Idle and (
				$s.race.phase == Red or (
					match $s.race.phase {
						Blue(_) => True
						_ => False
					}
				)
			) {
				blue = $s.race.phase != Red
				d = if blue {
					$s.race.galop
				} else {
					$s.deck
				}
				if d.unknown.is_empty() and d.bottom.is_empty() {
					$status = NoCard
					break
				}
				(new_seed, card) = Matchups.pick(d, $seed)
				$seed = new_seed
				$s = RaceFinance.apply_card($s, card) ?? return Err("Rejected sampled card")
				if record {
					$trace = $trace.append(
						if blue {
							BlueCard(card)
						} else {
							RedCard(card)
						},
					)
				}
			} else {
				moves = RaceFinance.choices($s) ?? return Err("Could not expand financial actions")
				if moves.is_empty() {
					return Err("No continuation in financial decision state")
				}
				seat = RaceFinance.actor($s) ?? return Err("Decision without an acting player")
				is_order = $s.pending == ChooseOrder(seat)
				if !is_order {
					$number = $number + 1
				}
				chosen = if !is_order and !card_choices.is_empty() {
					card_choices.find_first(|c| c.number == $number)
				} else {
					Err(NotFound)
				}
				a = match chosen {
					Ok(c) => {
						if c.seat != seat {
							return Err("Wrong seat for selected in-race decision")
						}
						$used_cards = $used_cards + 1
						moves.get(c.index) ?? return Err("Invalid in-race choice index")
					}
					Err(_) => match source {
						Policies(ps) => {
							requested = if $s.pending == ChooseOrder(seat) and !orders.is_empty() {
								orders.find_first(|o| o.seat == seat and o.round == $s.race.round + 1)
							} else {
								Err(NotFound)
							}
							match requested {
								Ok(o) => {
									$used_orders = $used_orders + 1
									HorseOrder(o.swap)
								}
								Err(_) => {
									default = choose(ps.get(seat.to_u64()) ?? return Err("Unknown seat"), $s, seat, moves)?
									advice = chooser($s, seat, moves, default)
									if advice.nodes > 0 {
										$searches = $searches + 1
										$nodes = $nodes + advice.nodes
									}
									if advice.certified {
										$certified = $certified + 1
									}
									if advice.action != default {
										$changed = $changed + 1
									}
									advice.action
								}
							}
						}
						Recorded(actions) => actions.get($actions.len()) ?? return Err("Replay ended before required player action")
					}
				}
				if record and !is_order {
					idx = moves.find_first_index(|m| m == a) ?? return Err("Illegal in-race action")
					$trace = $trace.append(CardMenu($number, seat, moves, idx))
				}
				$s = RaceFinance.apply_listed($s, moves, a) ?? return Err("Illegal replay action")
				if record {
					$trace = $trace.append(Choice(seat, a))
					$actions = $actions.append(a)
				}
			}
			if record {
				var $departed = []
				for (i, p) in before.iter().with_index() {
					if !p.eliminated and !Chance.active($s.world.context, i.to_u8_wrap()) {
						$departed = $departed.append(i.to_u8_wrap())
					}
				}
				if !$departed.is_empty() {
					$trace = $trace.append(ExitedSeats($departed))
				}
			}
		}
		match source {
			Recorded(actions) if $actions.len() != actions.len() => return Err("Replay has unused player actions")
			_ => {}
		}
		if $used_cards != card_choices.len() {
			return Err("Unused in-race choice override")
		}
		if $used_orders != orders.len() {
			return Err("Unused owner-order override")
		}
		Ok({ state: $s, seed: $seed, steps: $steps, trace: $trace, status: $status, actions: $actions, searches: $searches, certified: $certified, changed: $changed, nodes: $nodes })
	}

	run : RaceFinance.State, U64, U64, List(Policy) -> Try(Sample, Str)
	run = |s, seed, budget, profiles| play(s, seed, budget, Policies(profiles), True, [])
	run_ordered : RaceFinance.State, U64, U64, List(Policy), List(Order), Bool -> Try(Sample, Str)
	run_ordered = |s, seed, budget, profiles, orders, record| play(s, seed, budget, Policies(profiles), record, orders)
	run_unlogged : RaceFinance.State, U64, U64, List(Policy) -> Try(Sample, Str)
	run_unlogged = |s, seed, budget, profiles| play(s, seed, budget, Policies(profiles), False, [])
	replay : RaceFinance.State, U64, U64, List(RaceFinance.Action) -> Try(Sample, Str)
	replay = |s, seed, budget, actions| play(s, seed, budget, Recorded(actions), True, [])

	# Ambiguous finishes and omitted continuation utility each contribute [0,1]
	# per player. Utilities may be fractional from tied winners. Apply a
	# two-sided Hoeffding bound with Bonferroni correction over the three seats.
	Utilities : { p0 : I64, p1 : I64, p2 : I64 }
	Tally : { sums : Utilities, total : U64, frontier : U64 }
	zero : Tally
	zero = { sums: { p0: 0, p1: 0, p2: 0 }, total: 0, frontier: 0 }
	observe : Tally, [Utility(Utilities), Unresolved] -> Try(Tally, Str)
	observe = |t, value| {
		if t.total >= 1000000000000 or t.frontier > t.total {
			return Err("Invalid sample count")
		}
		match value {
			Unresolved => Ok({ ..t, total: t.total + 1, frontier: t.frontier + 1 })
			Utility(v) => {
				if v.p0 < 0 or v.p1 < 0 or v.p2 < 0 or v.p0 > 6 or v.p1 > 6 or v.p2 > 6 or v.p0 + v.p1 + v.p2 != 6 {
					return Err("Expected six terminal utility units")
				}
				Ok({ ..t, total: t.total + 1, sums: { p0: t.sums.p0 + v.p0, p1: t.sums.p1 + v.p1, p2: t.sums.p2 + v.p2 } })
			}
		}
	}

	Interval : { lo : F64, hi : F64 }
	intervals95 : Tally -> Try(List(Interval), Str)
	intervals95 = |t| {
		if t.total == 0 or t.frontier > t.total {
			return Err("Need at least one sample")
		}
		n = t.total.to_f64()
		# 2*3/0.05 = 120. Six one-sided failures each have probability <= 1/120.
		half_width = F64.sqrt(4.787491742782046.F64 / (2.F64 * n))
		Ok(
			[t.sums.p0, t.sums.p1, t.sums.p2].map(
				|points| {
					mean = points.to_f64() / (6.F64 * n)
					{ lo: (mean - half_width).max(0.F64), hi: (mean + t.frontier.to_f64() / n + half_width).min(1.F64) }
				},
			),
		)
	}
	expect observe(zero, Utility({ p0: 3, p1: 3, p2: 0 })) == Ok({ sums: { p0: 3, p1: 3, p2: 0 }, total: 1, frontier: 0 })
	expect observe(zero, Utility({ p0: 4, p1: 4, p2: 0 })).is_err()
	expect (intervals95({ sums: { p0: 60000, p1: 0, p2: 0 }, total: 10100, frontier: 100 }) ?? crash "fixture").all(|b| b.lo <= b.hi and b.lo >= 0 and b.hi <= 1)

	trace_check : {} -> Bool
	trace_check = |_| {
		s = RaceFinance.example({})
		sample = run(s, 2023, 2000, [PreserveCash, SeekShares, FirstLegal]) ?? return False
		replayed = replay(s, 2023, 2000, sample.actions) ?? return False
		replayed == sample and (sample.status == RaceWon or sample.status == AllOut) and !sample.trace.is_empty()
	}
	expect trace_check({})
}

pair_order_checks = || {
	initial = RaceFinance.example({})
	c = initial.world.context
	horses = c.horses.map(
		|h| if h.id == 1 {
			{ ..h, owner: Player(0) }
		} else {
			h
		},
	)
	runners = initial.race.runners.map_with_index(
		|r, i| if i < 2 {
			{ ..r, pos: 31 }
		} else {
			r
		},
	)
	deck : Deck
	deck = { unknown: [], bottom: [10], held: [] }
	s = { ..initial, world: { ..initial.world, context: { ..c, horses } }, race: { ..initial.race, runners, galop: deck } }
	next = RaceFinance.advance(s)
	if next.pending != ChooseOrder(0) or RaceFinance.choices(next) != Ok([HorseOrder(False), HorseOrder(True)]) {
		return False
	}
	p = [PreserveCash, PreserveCash, PreserveCash]
	keep = FinancialReplay.run(s, 10, 100, p) ?? return False
	swap = FinancialReplay.run_ordered(s, 10, 100, p, [{ round: 1, seat: 0, swap: True }], True) ?? return False
	replayed = FinancialReplay.replay(s, 10, 100, swap.actions) ?? return False
	if keep.status != RaceWon or swap.status != RaceWon or replayed != swap {
		return False
	}
	k = Race.placing(keep.state.race).map(|r| r.horse.name)
	v = Race.placing(swap.state.race).map(|r| r.horse.name)
	prior_to_card = RaceFinance.apply_choice(next, HorseOrder(True)) ?? return False
	pending_rank = Race.placing(prior_to_card.race).map(|r| r.horse.name)
	k == ["Caruso", "Tristan", "Figaro"] and v == ["Tristan", "Caruso", "Figaro"] and pending_rank == v and
		FinancialReplay.run_ordered(s, 10, 100, p, [{ round: 9, seat: 0, swap: True }], False).is_err()
}
expect pair_order_checks()

# Global training fee with invoices before, at and after the default. Seat 1
# owns one saleable idle horse and one locked entrant. Selling its idle horse
# raises 2,000, still short of the 6,000 invoice. Its tipped stake was paid.
live_funding_fixture = || {
	base = RaceFinance.example({})
	c = base.world.context
	horses = c.horses.map(
		|h| if h.id == 3 {
			{ ..h, owner: Player(1) }
		} else {
			h
		},
	)
	players = c.players.map_with_index(
		|p, i| if i == 1 {
			{ ..p, cash: 500, debt: 100000 }
		} else {
			{ ..p, cash: 5000 }
		},
	)
	runners = base.race.runners.map_with_index(
		|r, i| match i {
			0 => { ..r, pos: 30, waiting: Fallen }
			1 => { ..r, pos: 4, steady: True }
			_ => { ..r, pos: 31 }
		},
	)
	blue : Deck
	blue = { unknown: [], bottom: [10], held: [9, 15] }
	red : Deck
	red = { unknown: [], bottom: [28], held: [20] }
	{ ..base, race: { ..base.race, runners, cursor: 1, phase: Red, galop: blue }, deck: red, held: [Tip(20, 1, Blue)], world: { ..base.world, context: { ..c, horses, players } } }
}

bankruptcy_checks = || {
	s = live_funding_fixture()
	before = RaceFinance.apply_card(s, 28) ?? return False
	if RaceFinance.choices(before) != Ok([SellForDebt(Sell(3))]) or before.world.context.players.map(|p| p.cash) != [2000, 500, 5000] or before.world.bank_delta != 3000 {
		return False
	}
	after = RaceFinance.apply_choice(before, SellForDebt(Sell(3))) ?? return False
	c = after.world.context
	if c.players.map(|p| p.cash) != [2000, 2500, 2000] or c.players.map(|p| p.eliminated) != [False, True, False] or after.world.bank_delta != 4000 {
		return False
	}
	if c.horses.any(|h| h.owner == Player(1)) or after.race.cursor != 2 or after.race.phase != Turn or after.race.galop.bottom != [10, 9, 15] or !after.race.galop.held.is_empty() or after.deck.bottom != [28] {
		return False
	}
	if (after.race.runners.get(1) ?? return False).status != Withdrawn or (after.race.runners.get(0) ?? return False).waiting != Free {
		return False
	}
	sample = FinancialReplay.run(s, 12, 88, [PreserveCash, PreserveCash, PreserveCash]) ?? return False
	if sample.status != RaceWon or !sample.trace.contains(ExitedSeats([1])) or sample.actions != [SellForDebt(Sell(3))] or FinancialReplay.replay(s, 12, 88, sample.actions) != Ok(sample) {
		return False
	}
	finished = RaceFinance.finish_tips(sample.state, Winner(White, 10)) ?? return False
	finished.world.context.players == c.players and finished.world.bank_delta == 5000 and finished.deck.held.is_empty() and Race.placing(finished.race).map(|r| r.horse.name) == ["Figaro", "Caruso"]
}
expect bankruptcy_checks()

# Every debtor may leave on the same card, including its drawer. Visit each
# invoice exactly once, release the held draw, and settle the cancelled race.
expect {
	base = live_funding_fixture()
	c = base.world.context
	ps = c.players.map(|p| { ..p, cash: 0, debt: 100000 })
	hs = c.horses.map(
		|h| if h.id == 3 {
			{ ..h, owner: Bank }
		} else {
			h
		},
	)
	w = { ..base.world, context: { ..c, horses: hs, players: ps } }
	sample = FinancialReplay.run({ ..base, world: w }, 9, 10, [FirstLegal, FirstLegal, FirstLegal]) ?? crash "global fee"
	s = sample.state
	done = RaceFinance.finish_tips(s, Cancelled) ?? crash "escrow"
	sample.status == AllOut and sample.actions.is_empty() and sample.trace.contains(ExitedSeats([0, 1, 2])) and
		s.world.context.players.all(|p| p.eliminated) and s.world.bank_delta == 0 and s.race.runners.all(|h| h.status == Withdrawn) and
			s.deck.bottom == [28] and done.deck.bottom == [28, 20] and done.world.bank_delta == 1000
}
# At the loan ceiling a sale can still save the stable. The runner stays in
# the race; its idle horse is sold, and the invoice is paid only once.
expect {
	base = live_funding_fixture()
	c = base.world.context
	players = c.players.map_with_index(
		|p, i| if i == 1 {
			{ ..p, cash: 5000 }
		} else {
			p
		},
	)
	w = { ..base.world, context: { ..c, players } }
	draw = RaceFinance.apply_card({ ..base, world: w }, 28) ?? crash "fee"
	paid = RaceFinance.apply_choice(draw, SellForDebt(Sell(3))) ?? crash "forced sale"
	paid.world.context.players.all(|p| !p.eliminated) and paid.world.context.players.map(|p| p.cash) == [2000, 1000, 2000] and paid.race.runners.all(|r| r.status == Running) and paid.world.bank_delta == 10000
}

# Exhaust remaining credit before offering property. Sale proceeds can then
# save the debtor, and the already quoted creditor receives the original bill.
expect {
	s = RaceFinance.example({})
	c = s.world.context
	players = c.players.map_with_index(
		|p, i| if i == 0 {
			{ ..p, cash: 0, debt: 90000 }
		} else {
			p
		},
	)
	w = { ..s.world, context: { ..c, players, companies: { ..c.companies, stable: Player(0) } } }
	t = Chance.transfer(Player(0), Player(2), 15000)
	pending = RaceFinance.post({ ..s, world: w }, { amendment: Ledger.amendment(t), resume: ResumeBlue }) ?? crash "credit"
	person = pending.world.context.players.get(0) ?? crash "borrower"
	slot = w.lots.find_first_index(|l| l.asset.kind == Company(Stable)) ?? crash "stable company"
	paid = RaceFinance.apply_choice(pending, SellForDebt(Sell(slot))) ?? crash "sale"
	person.cash == 10000 and person.debt == 100000 and pending.world.bank_delta == -10000 and
		RaceFinance.choices(pending) == Ok([SellForDebt(Sell(slot))]) and paid.world.context.players.map(|p| p.cash) == [1000, 2000, 17000] and
			paid.world.context.players.all(|p| !p.eliminated) and paid.world.context.companies.stable == Bank and paid.world.bank_delta == -16000
}
# An insurer can sell the company to finance its pre-existing claim. The
# amount and debtor come from the invoice issued before the sale.
expect {
	s = RaceFinance.example({})
	c = s.world.context
	players = c.players.map_with_index(
		|p, i| match i {
			0 => { ..p, insured: True }
			1 => { ..p, cash: 0, debt: 100000 }
			_ => p
		},
	)
	w = { ..s.world, context: { ..c, players, companies: { ..c.companies, insurer: Player(1) } } }
	before = { ..s, world: w, race: { ..s.race, phase: Blue(Field) }, rules: { ..s.rules, lameness: InsurerPaysClaim } }
	drawn = RaceFinance.apply_card(before, 20) ?? crash "claim"
	slot = w.lots.find_first_index(|l| l.asset.kind == Company(Insurer)) ?? crash "insurer"
	paid = RaceFinance.apply_choice(drawn, SellForDebt(Sell(slot))) ?? crash "claim sale"
	RaceFinance.choices(drawn) == Ok([SellForDebt(Sell(slot))]) and paid.world.context.players.map(|p| p.cash) == [12000, 0, 2000] and
		paid.world.context.companies.insurer == Bank and paid.world.bank_delta == -10000 and paid.race.cursor == 1 and paid.pending == Idle and
			(paid.race.runners.get(0) ?? crash "runner").status == Lame
}
