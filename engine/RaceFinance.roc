import Board
import Chance
import Deck
import Economy
import Galop
import HorseData
import Ledger
import Market
import Race

RaceFinance := {}.{
	Rules : { chance : Chance.Rules, lameness : Ledger.ClaimRule }
	Held : [Tip(U8, U8, Chance.Color), Illness(U8, List(U8))]
	Resume : [FinishRed(U8), ResumeBlue, ExtraTrade(U8, Chance.Amendment), FinishTips]
	Bill : { amendment : Chance.Amendment, resume : Resume }
	Pending : [Idle, ChooseOrder(U8), SelectRed(U8), Special(U8, Chance.Amendment), Liquidate(U8, I64, Bill), SettledTips]
	State : { race : Race.State, world : Market.World, deck : Deck, held : List(Held), pending : Pending, rules : Rules }
	Action : [HorseOrder(Bool), RedChoice(Chance.Decision), Trade(Economy.Action), SellForDebt(Economy.Action), Jockey(Bool)]
	Error : [InvalidWorld, InvalidLineup, InvalidState, NotHeld, Unavailable, WrongPhase, InvalidCard, BadChoice, PendingChoice, InvalidContext, InvalidHoldings, OutOfRange, NoQuotedPrice, InvalidTransfer, InvalidAmount, InvalidDebt, InsufficientSyndicate, BadHorse, MissingHorseValue, IllegalChoice, FundingRequired, NeedsOdds]

	horse_id : Race.Runner -> Try(U8, Error)
	horse_id = |r| {
		index = HorseData.all.find_first_index(|h| h.name == r.horse.name) ?? return Err(InvalidLineup)
		Ok(index.to_u8_wrap())
	}

	owner : State -> Try(U8, Error)
	owner = |s| {
		id = horse_id(Race.current(s.race))?
		h = s.world.context.horses.find_first(|a| a.id == id) ?? return Err(InvalidLineup)
		match h.owner {
			Player(p) if Chance.active(s.world.context, p) => Ok(p)
			_ => Err(InvalidLineup)
		}
	}

	# Call after entries have been selected, entry fees paid and the new race
	# started. Only then does the previous race's illness restriction expire.
	start : Race.State, Market.World, Deck, List(Held), Rules -> Try(State, Error)
	start = |race, world, deck, held, rules| {
		if !Chance.validate(world.context) {
			return Err(InvalidWorld)
		}
		var $ids = []
		var $seats = []
		for r in race.runners {
			id = horse_id(r)?
			h = world.context.horses.find_first(|a| a.id == id) ?? return Err(InvalidLineup)
			if $ids.contains(id) or h.sick or (
				match h.owner {
					Player(p) => !Chance.active(world.context, p)
					_ => True
				}
			) {
				return Err(InvalidLineup)
			}
			$ids = $ids.append(id)
			$seats = $seats.append(h.owner)
		}
		for (p, i) in $seats.iter().with_index() {
			# Each owner takes at most two slots and acts in one contiguous group.
			if $seats.count_if(|q| q == i) > 2 or $seats.drop_first(p + 2).contains(i) {
				return Err(InvalidLineup)
			}
		}
		var $deck = deck
		var $expired = []
		for card in held {
			match card {
				Illness(n, ids) => {
					$deck = Deck.release($deck, n)?
					$expired = $expired.concat(ids)
				}
				Tip(_, _, _) => return Err(InvalidState)
			}
		}
		horses = world.context.horses.map(|h| { ..h, in_race: $ids.contains(h.id), sick: h.sick and !$expired.contains(h.id) })
		w = { ..world, context: { ..world.context, horses } }
		Ok({ race, world: w, deck: $deck, held: [], pending: Idle, rules })
	}

	# When a stable has two still-running entrants this is a public decision
	# at the start of its turn in each round. Eliminated horses cannot rejoin
	# another stable's group even if a later trade changes their title.
	step : State -> State
	step = |s| {
		if s.pending != Idle or s.race.phase != Turn {
			return s
		}
		match s.race.runners.get(s.race.cursor + 1) {
			Ok(next) if Race.current(s.race).status == Running and next.status == Running => {
				p = owner(s) ?? crash "runner has no owner"
				id = horse_id(next) ?? crash "unknown adjacent runner"
				if s.world.context.horses.any(|h| h.id == id and h.owner == Player(p)) {
					return { ..s, pending: ChooseOrder(p) }
				}
			}
			_ => {}
		}
		{ ..s, race: Race.step(s.race) }
	}

	advance : State -> State
	advance = |s| {
		var $out = s
		while $out.pending == Idle and $out.race.phase == Turn {
			$out = step($out)
		}
		$out
	}

	outcomes : State -> List(Deck.Branch)
	outcomes = |s| {
		if s.pending != Idle {
			return []
		}
		match s.race.phase {
			Blue(_) => Deck.outcomes(s.race.galop)
			Red => Deck.outcomes(s.deck)
			_ => []
		}
	}

	# Advance to an event before querying branches or decisions.
	# Only status-bearing held cards may persist across race boundaries.
	next_race_deck : State -> Try(Deck, Error)
	next_race_deck = |s| {
		if s.pending != SettledTips {
			return Err(WrongPhase)
		}
		Ok(Deck.shuffle_available(s.deck))
	}

	# Loan and sale proceeds can change the next card's legal choices.
	# Process payments before advancing the drawing horse's turn.
	complete : State, Chance.Amendment, Resume -> Try(State, Error)
	complete = |s, amend, resume| {
		match resume {
			ResumeBlue => Ok({ ..s, pending: Idle })
			FinishTips => {
				var $deck = s.deck
				var $held = []
				for card in s.held {
					match card {
						Tip(n, _, _) => {
							$deck = Deck.release($deck, n)?
						}
						Illness(_, _) => {
							$held = $held.append(card)
						}
					}
				}
				Ok({ ..s, pending: SettledTips, held: $held, deck: $deck })
			}
			ExtraTrade(n, _) => if Chance.active(s.world.context, s.world.context.drawer) {
				Ok({ ..s, pending: Special(n, amend) })
			} else {
				complete(s, amend, FinishRed(n))
			}
			FinishRed(n) => {
				var $deck = s.deck
				var $held = s.held
				match (amend.duration, amend.tip) {
					(Immediate, _) => {
						$deck = Deck.release($deck, n)?
					}
					(UntilNextRaceStart, _) => {
						$held = $held.append(Illness(n, amend.sicken))
					}
					(ThroughRace, Staked(color)) => {
						$held = $held.append(Tip(n, s.world.context.drawer, color))
					}
					_ => return Err(InvalidState)
				}
				race = Race.end_chance(s.race)?
				Ok({ ..s, race, deck: $deck, held: $held, pending: Idle })
			}
		}
	}

	# Synchronize entrants after a forced title change. Other financial effects
	# and the drawer's red card still finish in their original order.
	with_world : State, Market.World -> State
	with_world = |s, world| {
		var $withdrawn = []
		for r in s.race.runners {
			if r.status == Running {
				id = horse_id(r) ?? crash "Invalid financial race entrant"
				h = world.context.horses.find_first(|a| a.id == id) ?? crash "Missing financial race horse"
				match h.owner {
					Player(p) if h.in_race and Chance.active(world.context, p) => {}
					_ => {
						$withdrawn = $withdrawn.append(r.horse.name)
					}
				}
			}
		}
		race = if $withdrawn.is_empty() {
			s.race
		} else {
			Race.withdraw(s.race, $withdrawn)
		}
		{ ..s, world, race }
	}

	post : State, Bill -> Try(State, Error)
	post = |s, bill| {
		var $state = s
		var $amend = bill.amendment
		while True {
			staged = Chance.stage($state.world.context, $amend) ?? return Err(InvalidState)
			match staged {
				Posted(done) => {
					w = { ..$state.world, context: done.state, bank_delta: $state.world.bank_delta + done.bank_delta }
					return complete({ ..$state, world: w }, $amend, bill.resume)
				}
				Short(prefix, seat, _, unpaid) => {
					w = { ..$state.world, context: prefix.state, bank_delta: $state.world.bank_delta + prefix.bank_delta }
					funded = Market.credit_limit(w, seat)?
					if !(Market.live_forced_sales(funded, seat)?).is_empty() {
						first = unpaid.transfers.first() ?? return Err(InvalidState)
						person = funded.context.players.get(seat.to_u64()) ?? return Err(InvalidState)
						short = first.amount - person.cash
						return Ok({ ..$state, world: funded, pending: Liquidate(seat, short, { ..bill, amendment: unpaid }) })
					}
					# The creditor receives zero on this invoice. No subsequent
					# transfer involving the departed seat is collectible.
					$amend = Chance.drop_exited_effects(funded.context, unpaid, seat)
					$state = with_world($state, Market.live_eliminate(funded, seat)?)
				}
			}
		}
	}

	# `r` is the card's resolution in `s.world.context`.
	red_effect : State, U8, Chance.Resolution, Chance.Selection -> Try(State, Error)
	red_effect = |s, n, r, selection| {
		a = Chance.apply_resolved(r, s.world.context, selection)?
		resume = if a.continuation == Done {
			FinishRed(n)
		} else {
			ExtraTrade(n, a)
		}
		post(s, { amendment: a, resume })
	}

	apply_card : State, U8 -> Try(State, Error)
	apply_card = |s, physical_id| {
		if s.pending != Idle {
			return Err(PendingChoice)
		}
		match s.race.phase {
			Blue(_) => {
				n = if physical_id >= 1 and physical_id <= 5 {
					1.U8
				} else if physical_id >= 12 and physical_id <= 14 {
					12.U8
				} else {
					physical_id
				}
				racer = Race.current(s.race)
				id = horse_id(racer)?
				seat = owner(s)?
				race = Race.apply_galop(s.race, n)?
				after = race.runners.get(s.race.cursor) ?? return Err(InvalidLineup)
				if after.status == Running {
					return Ok({ ..s, race })
				}
				c = s.world.context
				horses = c.horses.map(
					|h| if h.id == id {
						{
							..h,
							in_race: False,
							owner: if after.status == Lame {
								Bank
							} else {
								h.owner
							},
						}
					} else {
						h
					},
				)
				dropped = { ..s, race, world: { ..s.world, context: { ..c, horses } } }
				if after.status == Disqualified {
					return Ok(dropped)
				}
				who = c.players.get(seat.to_u64()) ?? return Err(InvalidWorld)
				transfers = if who.insured {
					Ledger.claim(Lameness, seat, c.companies.insurer, s.rules.lameness) ?? return Err(InvalidWorld)
				} else {
					[]
				}
				a = Ledger.amendment(transfers)
				post(dropped, { amendment: a, resume: ResumeBlue })
			}
			Red => {
				n = Chance.canonical_card(physical_id)
				deck = Deck.draw(s.deck, n)?
				seat = owner(s)?
				w = { ..s.world, context: { ..s.world.context, drawer: seat } }
				drawn = { ..s, deck, world: w }
				r = Chance.resolve(n, w.context, s.rules.chance)?
				if r.choices.is_empty() {
					red_effect(drawn, n, r, Automatic)
				}
				else if r.choices.len() == 1 {
					red_effect(drawn, n, r, Chosen(r.choices.first() ?? return Err(InvalidCard)))
				}
				else {
					Ok({ ..drawn, pending: SelectRed(n) })
				}
			}
			_ => Err(WrongPhase)
		}
	}

	locked_slots : Market.World -> List(U64)
	locked_slots = Market.locked_slots

	choices : State -> Try(List(Action), Error)
	choices = |s| match s.pending {
		ChooseOrder(_) => Ok([HorseOrder(False), HorseOrder(True)])
		Idle => match s.race.phase {
			DecideFall(_) => Ok([Jockey(True), Jockey(False)])
			_ => Ok([])
		}
		SelectRed(n) => {
			r = Chance.resolve(n, s.world.context, s.rules.chance)?
			var $all = []
			for act in r.choices {
				# Remove nested offers with no legal completion from the current
				# decision. Never send a pass-only draw into a dead-end.
				match act {
					OneTradeOrLoan | OneLoan | OneOrdinarySale => {
						a = Chance.apply_resolved(r, s.world.context, Chosen(act))?
						phase = Market.phase(s.world, s.world.context.drawer, [])?
						if !Chance.special_actions(a, phase, locked_slots(s.world)).is_empty() {
							$all = $all.append(RedChoice(act))
						}
					}
					_ => {
						$all = $all.append(RedChoice(act))
					}
				}
			}
			Ok($all)
		}
		Special(_, a) => {
			phase = Market.phase(s.world, s.world.context.drawer, [])?
			Ok(Chance.special_actions(a, phase, locked_slots(s.world)).map(|act| Trade(act)))
		}
		Liquidate(p, _, _) => Ok((Market.live_forced_sales(s.world, p)?).map(|slot| SellForDebt(Sell(slot))))
		SettledTips => Ok([])
	}

	actor : State -> Try(U8, Error)
	actor = |s| match s.pending {
		ChooseOrder(p) => Ok(p)
		SelectRed(n) => Ok((Chance.resolve(n, s.world.context, s.rules.chance)?).actor)
		Special(_, _) => Ok(s.world.context.drawer)
		Liquidate(p, _, _) => Ok(p)
		Idle => if s.race.phase == DecideFall(Field) or s.race.phase == DecideFall(Stretch) {
			owner(s)
		} else {
			Err(WrongPhase)
		}
		SettledTips => Err(WrongPhase)
	}

	apply_choice : State, Action -> Try(State, Error)
	apply_choice = |s, act| apply_listed(s, choices(s)?, act)

	# `apply_choice` for a caller that already holds `menu == choices(s)`.
	apply_listed : State, List(Action), Action -> Try(State, Error)
	apply_listed = |s, menu, act| {
		if !menu.contains(act) {
			return Err(BadChoice)
		}
		match (s.pending, act) {
			(ChooseOrder(_), HorseOrder(swap)) => {
				opts = Race.pair_options(s.race)
				r = opts.get(
					if swap {
						1
					} else {
						0
					},
				) ?? return Err(BadChoice)
				# Consume the chosen first horse's turn dispatch once, even
				# when that dispatch produces a card instead of movement.
				Ok({ ..s, pending: Idle, race: Race.step(r) })
			}
			(SelectRed(n), RedChoice(choice)) => red_effect(s, n, Chance.resolve(n, s.world.context, s.rules.chance)?, Chosen(choice))
			(Special(n, a), Trade(trade)) => {
				seat = s.world.context.drawer
				phase = Market.phase(s.world, seat, [])?
				result = Chance.special_apply(a, phase, locked_slots(s.world), trade) ?? return Err(BadChoice)
				world = Market.commit(s.world, seat, phase, result)?
				complete({ ..s, world }, a, FinishRed(n))
			}
			(Liquidate(seat, _, bill), SellForDebt(Sell(slot))) => {
				world = Market.live_force_sell(s.world, seat, slot) ?? return Err(BadChoice)
				post(with_world(s, world), bill)
			}
			(Idle, Jockey(ignore)) => Ok({ ..s, race: Race.decide_fall(s.race, ignore)? })
			_ => Err(BadChoice)
		}
	}

	finish_tips : State, [Winner(Chance.Color, I64), Cancelled] -> Try(State, Error)
	finish_tips = |s, result| {
		if s.pending != Idle {
			return Err(WrongPhase)
		}
		match (s.race.phase, result) {
			(Won, Winner(color, _)) => if Race.current(s.race).horse.color != color {
				return Err(InvalidState)
			}
			(Abandoned, Cancelled) => {}
			_ => return Err(WrongPhase)
		}
		var $t = []
		for card in s.held {
			match card {
				Tip(_, seat, color) => {
					$t = $t.concat(Chance.close_tip(s.world.context, seat, color, result)?)
				}
				Illness(_, _) => {}
			}
		}
		post(s, { amendment: Ledger.amendment($t), resume: FinishTips })
	}

	example : {} -> State
	example = |_| {
		w = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? crash "opening fixture"
		rs = [0.U64, 1, 2].map(|id| Race.runner(HorseData.all.get(id) ?? crash "horse fixture"))
		race = Race.start(rs) ?? crash "race fixture"
		start(race, w, Chance.fresh_deck({}), [], { chance: Chance.example_rules, lameness: BankPaysClaim }) ?? crash "finance fixture"
	}
	red = |s| { ..s, race: { ..s.race, phase: Red } }
	checks : {} -> Bool
	checks = |_| {
		s = red(example({}))
		received = apply_card(s, 16) ?? return False
		if received.world.context.players.map(|p| p.cash) != [7000, 2000, 2000] or received.race.cursor != 1 or received.deck.bottom != [16] {
			return False
		}
		r = apply_card(s, 20) ?? return False
		placed = apply_choice(r, RedChoice(PlaceTip(Blue))) ?? return False
		if placed.held != [Tip(20, 0, Blue)] or placed.deck.held != [20] or placed.world.context.players.map(|p| p.cash) != [1000, 2000, 2000] {
			return False
		}
		w = { ..placed, race: { ..placed.race, cursor: 0, phase: Won } }
		done = finish_tips(w, Winner(Blue, 5)) ?? return False
		if done.world.context.players.map(|p| p.cash) != [6000, 2000, 2000] or !done.held.is_empty() or done.deck.bottom != [20] {
			return False
		}
		trade = apply_card(s, 12) ?? return False
		optional = apply_choice(trade, RedChoice(OneTradeOrLoan)) ?? return False
		borrowed = apply_choice(optional, Trade(Borrow)) ?? return False
		if borrowed.world.context.players.map(|p| p.debt) != [4000, 2000, 2000] or borrowed.deck.bottom != [10] {
			return False
		}
		dead = apply_card({ ..s, race: { ..s.race, phase: Blue(Field) } }, 20) ?? return False
		if (dead.world.context.horses.get(0) ?? return False).owner != Bank or (dead.race.runners.get(0) ?? return False).status != Lame {
			return False
		}
		forced = apply_card(s, 13) ?? return False
		if !(choices(forced) ?? return False).contains(RedChoice(AcquireHorse(3, 2000))) {
			return False
		}
		bought = apply_choice(forced, RedChoice(AcquireHorse(3, 2000))) ?? return False
		if (bought.world.context.horses.get(3) ?? return False).owner != Player(0) {
			return False
		}
		sick = apply_card(red({ ..bought, race: { ..bought.race, cursor: 0 } }), 7) ?? return False
		if sick.held != [Illness(7, [3])] or !(sick.world.context.horses.get(3) ?? return False).sick {
			return False
		}
		ended = finish_tips({ ..sick, race: { ..sick.race, phase: Abandoned } }, Cancelled) ?? return False
		shuffled = next_race_deck(ended) ?? return False
		again = start(s.race, ended.world, shuffled, ended.held, s.rules) ?? return False
		!((again.world.context.horses.get(3) ?? return False).sick) and again.deck.bottom == [7] and Deck.inventory(again.deck) == Chance.cards
	}
	expect checks({})
}
