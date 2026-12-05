import Economy
import Deck
import Toto

Chance := {}.{
	Color : [Blue, Black, White, Yellow, Red]
	Account : [Bank, Player(U8), Syndicate, TipEscrow(U8)]
	Transfer : { payer : Account, payee : Account, amount : I64 }
	Horse : { id : U8, owner : Account, age : U8, color : Color, value : I64, buy_price : I64, in_race : Bool, sick : Bool }
	PlayerState : { cash : I64, debt : I64, insured : Bool, shares : I64, eliminated : Bool }
	Companies : { agency : Account, insurer : Account, stable : Account, trainer : Account, jockey : Account, lender : Account }
	Context : { race : U8, drawer : U8, players : List(PlayerState), horses : List(Horse), companies : Companies, pot : I64 }
	# The insured sickness card names the bank. An insurance certificate can
	# redirect that liability. Expose this choice until certificates are verified.
	InvoiceOrder : [AbsoluteSeats, DrawerClockwise]
	Rules : { global_invoices : InvoiceOrder, claim_payer : [BankOnCard, InsurerOnCertificate, HistoricalReinsurance], agency_tie : [DrawerChoice, AgencyChoice] }
	Error : [InvalidCard, InvalidContext, InvalidHoldings, OutOfRange]
	Decision : [Pass, AcquireHorse(U8, I64), SellHorse(U8, Account, I64), PlaceTip(Color), OneTradeOrLoan, OneLoan, OneOrdinarySale]
	Duration : [Immediate, ThroughRace, UntilNextRaceStart]
	Resolution : {
		transfers : List(Transfer),
		sicken : List(U8),
		duration : Duration,
		actor : U8,
		choices : List(Decision),
		force_loan_if_short : Bool,
	}

	cards : List(U8)
	cards = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10, 10, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 26, 28, 29, 29]

	fresh_deck : {} -> Deck
	fresh_deck = |_| Deck.shuffled(cards)

	# Keys 10, 26 and 29 each stand for all indistinguishable copies.
	canonical_card : U8 -> U8
	canonical_card = |id| match id {
		11 | 12 => 10
		27 => 26
		30 => 29
		_ => id
	}

	tip_color : U8 -> Try(Color, [InvalidCard])
	tip_color = |id| match id {
		20 => Ok(Blue)
		21 => Ok(Black)
		22 => Ok(White)
		23 => Ok(Yellow)
		24 => Ok(Red)
		_ => Err(InvalidCard)
	}

	transfer : Account, Account, I64 -> List(Transfer)
	transfer = |payer, payee, amount| if amount == 0 or payer == payee {
		[]
	} else {
		[{ payer, payee, amount }]
	}

	seats : List(U8)
	seats = [0, 1, 2]

	active : Context, U8 -> Bool
	active = |c, seat| c.players.get(seat.to_u64()).map_ok(|p| !p.eliminated).ok_or(False)

	## Freeze this seat's cash and debt. Market.eliminate disposes of remaining
	## titles and insurance. The retained cash does not partially pay the bill.
	eliminate : Context, U8 -> Try(Context, [InvalidContext])
	eliminate = |c, seat| {
		if !validate(c) {
			return Err(InvalidContext)
		}
		i = seat.to_u64()
		p = c.players.get(i) ?? return Err(InvalidContext)
		players = c.players.set(i, { ..p, eliminated: True }) ?? return Err(InvalidContext)
		Ok({ ..c, players })
	}

	exited : Context, Account -> Bool
	exited = |c, account| match account {
		Player(p) => c.players.get(p.to_u64()).map_ok(|v| v.eliminated).ok_or(False)
		_ => False
	}

	company_list = |c| [c.agency, c.insurer, c.stable, c.trainer, c.jockey, c.lender]

	valid_owner : Account -> Bool
	valid_owner = |owner| match owner {
		Bank => True
		Player(p) => p < 3
		_ => False
	}

	validate : Context -> Bool
	validate = |c| {
		if c.drawer > 2 or c.race < 1 or c.race > 10 or c.players.len() != 3 or c.horses.len() > 20 {
			return False
		}
		if c.pot < 0 or c.pot > Toto.money_limit {
			return False
		}
		if !company_list(c.companies).all(valid_owner) {
			return False
		}
		if !c.players.all(|p| p.cash >= 0 and p.cash <= Toto.money_limit and Economy.debts.contains(p.debt) and p.shares >= 0 and p.shares <= 10) {
			return False
		}
		if c.players.fold(0, |total, p| total + p.shares) > 10 {
			return False
		}
		c.horses.all(|h| h.age >= 2 and h.age <= 5 and valid_owner(h.owner) and h.value >= 0 and h.value <= Toto.money_limit and h.buy_price >= 0 and h.buy_price <= Toto.money_limit) and distinct_ids(c.horses)
	}

	distinct_ids : List(Horse) -> Bool
	distinct_ids = |horses| {
		var $low = 0.U128
		var $high = 0.U128
		for h in horses {
			bit = (1.U128).shl_wrap(h.id % 128)
			seen = if h.id < 128 {
				$low
			} else {
				$high
			}
			if seen.bitwise_and(bit) != 0 {
				return False
			}
			if h.id < 128 {
				$low = $low.bitwise_or(bit)
			} else {
				$high = $high.bitwise_or(bit)
			}
		}
		True
	}

	fees : Context, Account, (Horse -> Bool), I64 -> List(Transfer)
	fees = |c, payee, applies, per_horse| {
		seats.join_map(
			|p| {
				billed = c.horses.count_if(|h| h.owner == Player(p) and applies(h))
				transfer(Player(p), payee, billed.to_i64_wrap() * per_horse)
			},
		)
	}

	resolve : U8, Context, Rules -> Try(Resolution, Error)
	resolve = |physical_id, c, rules| {
		if !active(c, c.drawer) {
			return Err(InvalidContext)
		}
		raw = printed_effect(physical_id, c, rules)?
		r = { ..raw, transfers: raw.transfers.keep_if(|t| !exited(c, t.payer) and !exited(c, t.payee)) }
		if rules.global_invoices == AbsoluteSeats or ![1, 2, 4, 9, 19, 28].contains(canonical_card(physical_id)) {
			return Ok(r)
		}
		# These cards contain only per-player invoices. The drawer-relative
		# alternative rotates the existing bills without recomputing any amount.
		order = [c.drawer, (c.drawer + 1) % 3, (c.drawer + 2) % 3]
		Ok({ ..r, transfers: order.join_map(|p| r.transfers.keep_if(|t| t.payer == Player(p))) })
	}
	printed_effect : U8, Context, Rules -> Try(Resolution, Error)
	printed_effect = |physical_id, c, rules| {
		if !validate(c) {
			return Err(InvalidContext)
		}
		who = Player(c.drawer)
		player = match c.players.get(c.drawer.to_u64()) {
			Ok(p) => p
			Err(_) => return Err(InvalidContext)
		}
		blank : Resolution
		blank = { transfers: [], sicken: [], duration: Immediate, actor: c.drawer, choices: [], force_loan_if_short: False }
		owned_out = || c.horses.keep_if(|h| h.owner == who and !h.in_race)
		sellable = || c.horses.keep_if(|h| h.owner == who and !h.in_race and !h.sick)
		available = || c.horses.keep_if(|h| h.owner == Bank and !h.sick and !h.in_race)
		groups = || (company_list(c.companies).count_if(|a| a == who)).to_i64_wrap()
		key = canonical_card(physical_id)
		match key {
			1 => {
				fee = if c.race < 7 {
					2000
				} else {
					10000
				}
				Ok({ ..blank, transfers: seats.join_map(|p| transfer(Player(p), Bank, fee)) })
			}
			2 => {
				t = c.players.map_with_index(|p, i| transfer(Player(i.to_u8_wrap()), Bank, (p.cash // 2000) * 1000))
				Ok({ ..blank, transfers: List.join(t) })
			}
			3 => Ok({ ..blank, transfers: transfer(who, Bank, 10000 * groups()) })
			4 => {
				t = if c.race <= 5 {
					fees(c, Bank, |h| h.age == 3, 1000)
				}
				else if c.race <= 7 {
					fees(c, Bank, |h| h.age == 4, 2000)
				}
				else {
					[]
				}
				Ok({ ..blank, transfers: t })
			}
			5 | 13 => {
				price = |h| if key == 5 {
					h.buy_price // 2
				} else {
					h.buy_price
				}
				choices = available().keep_if(|h| price(h) <= player.cash).map(|h| AcquireHorse(h.id, price(h)))
				Ok({
					..blank,
					choices: if key == 5 and !choices.is_empty() {
						choices.prepend(Pass)
					} else {
						choices
					},
				})
			}
			6 => Ok({ ..blank, transfers: transfer(Bank, who, 10000 * groups()) })
			7 => {
				out = owned_out()
				claim = if player.insured {
					2000 * out.len().to_i64_wrap()
				} else {
					0
				}
				t = match rules.claim_payer {
					BankOnCard => transfer(Bank, who, claim)
					InsurerOnCertificate => transfer(c.companies.insurer, who, claim)
					HistoricalReinsurance => transfer(Bank, who, claim).concat(transfer(c.companies.insurer, Bank, claim // 5))
				}
				Ok({ ..blank, duration: UntilNextRaceStart, sicken: out.map(|h| h.id), transfers: t })
			}
			8 => Ok({
				..blank,
				transfers: if c.race >= 9 {
					transfer(who, Bank, 20000)
				} else {
					[]
				},
			})
			9 => Ok({ ..blank, transfers: fees(c, c.companies.insurer, |_| True, 2000) })
			10 => Ok({ ..blank, choices: [Pass, OneTradeOrLoan] })
			14 => {
				choices = available().keep_if(|h| h.age == 3).map(|h| AcquireHorse(h.id, 0))
				if choices.is_empty() {
					Ok({ ..blank, transfers: transfer(Bank, who, 3000) })
				}
				else {
					Ok({ ..blank, choices })
				}
			}
			15 => {
				t = c.players.map_with_index(|p, i| transfer(Bank, Player(i.to_u8_wrap()), p.cash.min(25000)))
				Ok({ ..blank, transfers: List.join(t) })
			}
			16 => Ok({ ..blank, transfers: transfer(Bank, who, 5000) })
			17 => {
				offers = sellable().map(|h| SellHorse(h.id, Bank, h.value))
				Ok({
					..blank,
					choices: if offers.is_empty() {
						[]
					} else {
						offers.prepend(Pass)
					},
				})
			}
			18 => {
				agency = c.companies.agency
				if who == agency {
					return Ok(blank)
				}
				candidates = sellable()
				match candidates.map(|h| h.value).max() {
					Err(_) => Ok(blank)
					Ok(top) => {
						offers = candidates.keep_if(|h| h.value == top).map(|h| SellHorse(h.id, agency, 10000))
						decider = match (rules.agency_tie, agency) {
							(AgencyChoice, Player(p)) => p
							_ => c.drawer
						}
						Ok({ ..blank, actor: decider, choices: offers })
					}
				}
			}
			19 => Ok({ ..blank, transfers: fees(c, c.companies.stable, |_| True, 2000), force_loan_if_short: True })
			20 | 21 | 22 | 23 | 24 => {
				color = tip_color(key)?
				if c.horses.any(|h| h.in_race and h.color == color) and player.cash >= 1000 {
					Ok({ ..blank, choices: [Pass, PlaceTip(color)] })
				} else {
					Ok(blank)
				}
			}
			25 => Ok({
				..blank,
				choices: if player.debt < 80000 and c.companies.lender != who {
					[Pass, OneLoan]
				} else {
					[]
				},
			})
			26 => {
				match c.players {
					[p0, p1, p2] => {
						d = Toto.ordinary(c.pot, { p0: p0.shares, p1: p1.shares, p2: p2.shares })?
						t = transfer(Syndicate, Player(0), d.cash.p0).concat(transfer(Syndicate, Player(1), d.cash.p1)).concat(transfer(Syndicate, Player(2), d.cash.p2))
						Ok({ ..blank, transfers: t })
					}
					_ => Err(InvalidContext)
				}
			}
			28 => Ok({ ..blank, transfers: fees(c, c.companies.trainer, |_| True, 3000) })
			29 => Ok({ ..blank, choices: [Pass, OneOrdinarySale] })
			_ => Err(InvalidCard)
		}
	}

	# Resolve one concrete choice into a list of transfers, horse titles and
	# retained cards. Ordinary transaction continuations are expanded by the
	# management engine against its live asset inventory.
	Selection : [Automatic, Chosen(Decision)]
	Amendment : {
		transfers : List(Transfer),
		titles : List({ id : U8, owner : Account }),
		sicken : List(U8),
		duration : Duration,
		tip : [NoTip, Staked(Color)],
		continuation : [Done, ManageOne, BorrowOne, SellOne],
		force_loan_if_short : Bool,
	}

	apply : U8, Context, Rules, Selection -> Try(Amendment, [InvalidCard, InvalidContext, InvalidHoldings, OutOfRange, IllegalChoice])
	apply = |id, c, rules, choice| apply_resolved(resolve(id, c, rules)?, c, choice)

	# `apply` for a caller that already holds `r == resolve(id, c, rules)`.
	apply_resolved : Resolution, Context, Selection -> Try(Amendment, [InvalidCard, InvalidContext, InvalidHoldings, OutOfRange, IllegalChoice])
	apply_resolved = |r, c, choice| {
		base : Amendment
		base = { transfers: r.transfers, titles: [], sicken: r.sicken, duration: r.duration, tip: NoTip, continuation: Done, force_loan_if_short: r.force_loan_if_short }
		who = Player(c.drawer)
		match choice {
			Automatic => if r.choices.is_empty() {
				Ok(base)
			} else {
				Err(IllegalChoice)
			}
			Chosen(act) => {
				if !r.choices.contains(act) {
					return Err(IllegalChoice)
				}
				match act {
					Pass => Ok(base)
					AcquireHorse(h, price) => Ok({ ..base, transfers: base.transfers.concat(transfer(who, Bank, price)), titles: [{ id: h, owner: who }] })
					SellHorse(h, buyer, price) => Ok({ ..base, transfers: base.transfers.concat(transfer(buyer, who, price)), titles: [{ id: h, owner: buyer }] })
					PlaceTip(color) => Ok({ ..base, transfers: base.transfers.concat(transfer(who, TipEscrow(c.drawer), 1000)), duration: ThroughRace, tip: Staked(color) })
					OneTradeOrLoan => Ok({ ..base, continuation: ManageOne })
					OneLoan => Ok({ ..base, continuation: BorrowOne })
					OneOrdinarySale => Ok({ ..base, continuation: SellOne })
				}
			}
		}
	}

	## Use the owners at the instant before the market removes their titles.
	## A previously funded tip remains in held cards until the race finishes.
	drop_exited_effects : Context, Amendment, U8 -> Amendment
	drop_exited_effects = |before, a, seat| {
		who = Player(seat)
		owned = |id| before.horses.any(|h| h.id == id and h.owner == who)
		sicken = a.sicken.keep_if(|id| !owned(id))
		titles = a.titles.keep_if(|t| t.owner != who and !owned(t.id))
		if before.drawer == seat {
			return { ..a, titles, sicken, tip: NoTip, duration: Immediate, continuation: Done }
		}
		{ ..a, titles, sicken }
	}

	close_tip : Context, U8, Color, [Winner(Color, I64), Cancelled] -> Try(List(Transfer), [InvalidContext, OutOfRange])
	close_tip = |c, seat, color, result| {
		if seat >= 3 or c.players.len() != 3 {
			return Err(InvalidContext)
		}
		if !active(c, seat) {
			return Ok(transfer(TipEscrow(seat), Bank, 1000))
		}
		settle_tip(seat, color, result)
	}

	# Printed gross odds already include the returned winning stake. A
	# cancellation refunds the held stake. Escrow closes in every branch.
	settle_tip : U8, Color, [Winner(Color, I64), Cancelled] -> Try(List(Transfer), [InvalidContext, OutOfRange])
	settle_tip = |seat, color, result| {
		if seat > 2 {
			return Err(InvalidContext)
		}
		escrow = TipEscrow(seat)
		winner = Player(seat)
		match result {
			Cancelled => Ok(transfer(escrow, winner, 1000))
			Winner(won, gross) => {
				if color != won {
					return Ok(transfer(escrow, Bank, 1000))
				}
				if gross < 0 or gross > Toto.money_limit // 1000 {
					return Err(OutOfRange)
				}
				if gross > 0 {
					Ok(transfer(escrow, winner, 1000).concat(transfer(Bank, winner, 1000 * (gross - 1))))
				}
				else {
					Ok(transfer(escrow, Bank, 1000))
				}
			}
		}
	}

	# Slot indices are supplied by the persistent game's inventory. Only horse
	# slots may be restricted here, even if another asset has the same numeric ID.
	# A racing or sick horse stays unavailable in either trade direction.
	card_phase : Economy.Phase, List(U64) -> Economy.Phase
	card_phase = |phase, locked_slots| {
		assets = phase.assets.map_with_index(
			|a, i| {
				if a.kind == Horse and locked_slots.contains(i) {
					{ ..a, purchasable: False, sellable: False }
				} else {
					a
				}
			},
		)
		{ ..phase, assets, used: [] }
	}

	special_actions : Amendment, Economy.Phase, List(U64) -> List(Economy.Action)
	special_actions = |amend, phase, locked_slots| {
		if amend.continuation == Done {
			return []
		}
		Economy.legal(card_phase(phase, locked_slots)).keep_if(
			|a| {
				match amend.continuation {
					ManageOne => True
					BorrowOne => a == Borrow and phase.debt < 80000
					SellOne => Economy.category(a) == Selling
					Done => False
				}
			},
		)
	}

	special_apply : Amendment, Economy.Phase, List(U64), Economy.Action -> Try(Economy.Phase, Economy.Error)
	special_apply = |amend, phase, locked_slots, act| {
		if !special_actions(amend, phase, locked_slots).contains(act) {
			return Err(IllegalAction)
		}
		# Locks filter legality; apply to the original inventory so temporary
		# restrictions do not persist after the race.
		after = Economy.apply({ ..phase, used: [] }, act)?
		Ok({ ..after, used: phase.used })
	}
	Settlement : {
		state : Context,
		bank_delta : I64,
		escrow_delta : { p0 : I64, p1 : I64, p2 : I64 },
		ledger : List(Transfer),
	}
	SettlementError : [InvalidTransfer, InvalidContext, InvalidAmount, InvalidDebt, InsufficientSyndicate, LiquidationRequired(U8, I64), OutOfRange, BadHorse]
	# One atomic posting. Credit raised to meet a mandatory payment is included
	# in the returned ledger. A shortfall returns a decision to the outer game;
	# the input is untouched and the unpaid event can be retried after liquidation.
	post : Settlement, Transfer -> Try(Settlement, SettlementError)
	post = |s, invoice| {
		# A prepared escrow return may outlive its recipient. The funded private
		# stake is forfeited to the bank; any later prize credit is suppressed.
		t = match (invoice.payer, invoice.payee) {
			(TipEscrow(p), Player(q)) if p == q and exited(s.state, Player(q)) => { ..invoice, payee: Bank }
			_ => invoice
		}
		if t.amount <= 0 or t.amount > Toto.money_limit or t.payer == t.payee {
			return Err(InvalidTransfer)
		}
		valid = |account| match account {
			Player(p) | TipEscrow(p) => p < 3
			_ => True
		}
		if !valid(t.payer) or !valid(t.payee) {
			return Err(InvalidTransfer)
		}
		# Both sides of a stale invoice are omitted. Credits are never diverted.
		if exited(s.state, t.payer) or exited(s.state, t.payee) {
			return Ok(s)
		}
		var $c = s.state
		var $bank = s.bank_delta
		var $esc = s.escrow_delta
		var $ledger = s.ledger
		match t.payer {
			Player(p) => {
				player = $c.players.get(p.to_u64()) ?? return Err(InvalidContext)
				funding = Economy.fund_due(player.cash, player.debt, t.amount, $c.companies.lender == Player(p))?
				match funding {
					RequiresLiquidation(due) => return Err(LiquidationRequired(p, due))
					Funded(f) => {
						$c = { ..$c, players: $c.players.set(p.to_u64(), { ..player, cash: f.cash, debt: f.debt }).ok_or($c.players) }
						if f.borrowed > 0 {
							$bank = $bank - f.borrowed
							$ledger = $ledger.concat(transfer(Bank, Player(p), f.borrowed))
						}
					}
				}
			}
			Bank => {
				$bank = $bank - t.amount
			}
			Syndicate => {
				if $c.pot < t.amount {
					return Err(InsufficientSyndicate)
				}
				$c = { ..$c, pot: $c.pot - t.amount }
			}
			TipEscrow(p) => {
				match p {
					0 => {
						$esc = { ..$esc, p0: $esc.p0 - t.amount }
					}
					1 => {
						$esc = { ..$esc, p1: $esc.p1 - t.amount }
					}
					2 => {
						$esc = { ..$esc, p2: $esc.p2 - t.amount }
					}
					_ => return Err(InvalidTransfer)
				}
			}
		}
		match t.payee {
			Player(p) => {
				a = $c.players.get(p.to_u64()) ?? return Err(InvalidContext)
				if a.cash > Toto.money_limit - t.amount {
					return Err(OutOfRange)
				}
				$c = { ..$c, players: $c.players.set(p.to_u64(), { ..a, cash: a.cash + t.amount }).ok_or($c.players) }
			}
			Bank => {
				$bank = $bank + t.amount
			}
			Syndicate => {
				if $c.pot > Toto.money_limit - t.amount {
					return Err(OutOfRange)
				}
				$c = { ..$c, pot: $c.pot + t.amount }
			}
			TipEscrow(p) => {
				match p {
					0 => {
						$esc = { ..$esc, p0: $esc.p0 + t.amount }
					}
					1 => {
						$esc = { ..$esc, p1: $esc.p1 + t.amount }
					}
					2 => {
						$esc = { ..$esc, p2: $esc.p2 + t.amount }
					}
					_ => return Err(InvalidTransfer)
				}
			}
		}
		Ok({ state: $c, bank_delta: $bank, escrow_delta: $esc, ledger: $ledger.append(t) })
	}

	Stage : [Posted(Settlement), Short(Settlement, U8, I64, Amendment)]
	stage : Context, Amendment -> Try(Stage, SettlementError)
	stage = |c, a| {
		if !validate(c) {
			return Err(InvalidContext)
		}
		if !a.sicken.all(|id| c.horses.any(|h| h.id == id)) {
			return Err(BadHorse)
		}
		if !a.titles.all(|t| valid_owner(t.owner) and c.horses.any(|h| h.id == t.id)) {
			return Err(BadHorse)
		}
		start : Settlement
		start = { state: c, bank_delta: 0, escrow_delta: { p0: 0, p1: 0, p2: 0 }, ledger: [] }
		var $settled = start
		for (i, t) in a.transfers.iter().with_index() {
			match post($settled, t) {
				Ok(next) => {
					$settled = next
				}
				Err(LiquidationRequired(p, due)) => return Ok(Short($settled, p, due, { ..a, transfers: a.transfers.drop_first(i) }))
				Err(e) => return Err(e)
			}
		}
		s = $settled
		if a.titles.is_empty() and a.sicken.is_empty() {
			return Ok(Posted(s))
		}
		horses = s.state.horses.map(
			|h| {
				owner = match a.titles.find_first(|t| t.id == h.id) {
					Ok(t) if !exited(c, t.owner) and !exited(c, h.owner) => t.owner
					Ok(_) => h.owner
					Err(_) => h.owner
				}
				{ ..h, owner, sick: h.sick or (!exited(c, h.owner) and a.sicken.contains(h.id)) }
			},
		)
		Ok(Posted({ ..s, state: { ..s.state, horses } }))
	}
	# Atomic view retained for callers that retry the complete amendment.
	settle : Context, Amendment -> Try(Settlement, SettlementError)
	settle = |c, a| match stage(c, a)? {
		Posted(s) => Ok(s)
		Short(_, p, due, _) => Err(LiquidationRequired(p, due))
	}

	# Fixture with an entered three-year-old, two idle four-year-olds (one
	# already ill), five participating colors and two bank horses.
	example_rules : Rules
	example_rules = { global_invoices: AbsoluteSeats, claim_payer: BankOnCard, agency_tie: DrawerChoice }
	horse = |id, owner, age, color, value, in_race, sick| { id, owner, age, color, value, buy_price: value, in_race, sick }
	example : Context
	example = {
		race: 1,
		drawer: 0,
		pot: 10500,
		players: [
			{ eliminated: False, cash: 9100, debt: 4000, insured: True, shares: 2 },
			{ eliminated: False, cash: 40000, debt: 0, insured: False, shares: 1 },
			{ eliminated: False, cash: 1000, debt: 0, insured: False, shares: 0 },
		],
		horses: [
			horse(0, Player(0), 3, Blue, 4000, True, False),
			horse(1, Player(0), 4, Yellow, 5000, False, False),
			horse(2, Player(0), 4, Black, 10000, False, True),
			horse(3, Player(1), 3, White, 3000, True, False),
			horse(4, Player(1), 3, Yellow, 3000, True, False),
			horse(5, Player(2), 3, Red, 3000, True, False),
			horse(6, Player(2), 2, Black, 2000, True, False),
			horse(7, Bank, 3, Blue, 3000, False, False),
			horse(8, Bank, 5, Blue, 15000, False, False),
		],
		companies: { agency: Player(1), insurer: Player(1), stable: Player(0), trainer: Bank, jockey: Player(0), lender: Bank },
	}
	# Fail the expectation if resolving or selecting a validated fixture fails.
	resolution = |n, c| match resolve(n, c, example_rules) {
		Ok(v) => v
		Err(_) => crash "invalid card fixture"
	}
	amendment = |n, c, a| match apply(n, c, example_rules, a) {
		Ok(v) => v
		Err(_) => crash "illegal fixture action"
	}
	allpay = |to, amount| seats.join_map(|p| transfer(Player(p), to, amount))

	expect Deck.outcomes(fresh_deck({})).len() == 26
	expect Deck.outcomes(fresh_deck({})).map(|b| b.weight).sum() == 30
	expect resolution(1, example).transfers == allpay(Bank, 2000)
	expect validate(example) and !validate({ ..example, horses: example.horses.concat(example.horses.take_first(1)) })
	expect {
		h = example.horses.first() ?? crash "fixture"
		distinct_ids([{ ..h, id: 200 }, { ..h, id: 72 }]) and !distinct_ids([{ ..h, id: 200 }, { ..h, id: 72 }, { ..h, id: 200 }])
	}
	expect resolution(1, { ..example, race: 7 }).transfers == allpay(Bank, 10000)
	expect resolution(2, example).transfers == transfer(Player(0), Bank, 4000).concat(transfer(Player(1), Bank, 20000))
	expect resolution(3, example).transfers == transfer(Player(0), Bank, 20000)
	expect resolution(4, example).transfers == transfer(Player(0), Bank, 1000).concat(transfer(Player(1), Bank, 2000)).concat(transfer(Player(2), Bank, 1000))
	expect resolution(4, { ..example, race: 6 }).transfers == transfer(Player(0), Bank, 4000)
	expect resolution(4, { ..example, race: 8 }).transfers == []
	expect resolution(5, example).choices == [Pass, AcquireHorse(7, 1500), AcquireHorse(8, 7500)]
	expect resolution(6, example).transfers == transfer(Bank, Player(0), 20000)
	expect {
		r = resolution(7, example)
		r.sicken == [1, 2] and r.duration == UntilNextRaceStart and r.transfers == transfer(Bank, Player(0), 4000)
	}
	expect resolution(8, example).transfers == [] and resolution(8, { ..example, race: 9 }).transfers == transfer(Player(0), Bank, 20000)
	expect resolution(9, example).transfers == transfer(Player(0), Player(1), 6000).concat(transfer(Player(2), Player(1), 4000))
	expect resolution(10, example).choices == [Pass, OneTradeOrLoan]
	expect resolution(11, example).choices == [Pass, OneTradeOrLoan]
	expect resolution(12, example).choices == [Pass, OneTradeOrLoan]
	expect resolution(13, example).choices == [AcquireHorse(7, 3000)]
	expect resolution(14, example).choices == [AcquireHorse(7, 0)]
	expect resolution(14, { ..example, horses: example.horses.keep_if(|h| h.owner != Bank) }).transfers == transfer(Bank, Player(0), 3000)
	expect resolution(15, example).transfers == transfer(Bank, Player(0), 9100).concat(transfer(Bank, Player(1), 25000)).concat(transfer(Bank, Player(2), 1000))
	expect resolution(16, example).transfers == transfer(Bank, Player(0), 5000)
	expect resolution(17, example).choices == [Pass, SellHorse(1, Bank, 5000)]
	expect resolution(18, example).choices == [SellHorse(1, Player(1), 10000)]
	expect resolution(18, { ..example, drawer: 1 }).choices == []
	expect {
		r = resolution(19, example)
		r.force_loan_if_short and r.transfers == transfer(Player(1), Player(0), 4000).concat(transfer(Player(2), Player(0), 4000))
	}
	expect resolution(20, example).choices == [Pass, PlaceTip(Blue)]
	expect resolution(21, example).choices == [Pass, PlaceTip(Black)]
	expect resolution(22, example).choices == [Pass, PlaceTip(White)]
	expect resolution(23, example).choices == [Pass, PlaceTip(Yellow)]
	expect resolution(24, example).choices == [Pass, PlaceTip(Red)]
	expect resolution(24, { ..example, horses: example.horses.keep_if(|h| h.color != Red) }).choices == []
	expect resolution(25, example).choices == [Pass, OneLoan]
	expect resolution(25, { ..example, players: example.players.map(|p| { ..p, debt: 80000 }) }).choices == []
	expect resolution(26, example).transfers == transfer(Syndicate, Player(0), 2100).concat(transfer(Syndicate, Player(1), 1000))
	expect resolution(27, example).transfers == transfer(Syndicate, Player(0), 2100).concat(transfer(Syndicate, Player(1), 1000))
	expect resolution(27, { ..example, pot: 9999 }).transfers == []
	expect resolution(28, example).transfers == transfer(Player(0), Bank, 9000).concat(transfer(Player(1), Bank, 6000)).concat(transfer(Player(2), Bank, 6000))
	expect resolution(29, example).choices == [Pass, OneOrdinarySale]
	expect resolution(30, example).choices == [Pass, OneOrdinarySale]
	expect apply(14, example, example_rules, Chosen(Pass)) == Err(IllegalChoice)
	expect resolve(31, example, example_rules) == Err(InvalidCard)
	expect resolve(1, { ..example, drawer: 3 }, example_rules) == Err(InvalidContext)
	expect amendment(20, example, Chosen(PlaceTip(Blue))).duration == ThroughRace
	expect amendment(20, example, Chosen(Pass)).duration == Immediate
	expect settle_tip(0, Blue, Winner(Blue, 4)) == Ok(transfer(TipEscrow(0), Player(0), 1000).concat(transfer(Bank, Player(0), 3000)))
	expect settle_tip(0, Blue, Winner(Red, 0)) == Ok(transfer(TipEscrow(0), Bank, 1000))
	expect settle_tip(0, Blue, Winner(Blue, 0)) == Ok(transfer(TipEscrow(0), Bank, 1000))
	expect settle_tip(0, Blue, Cancelled) == Ok(transfer(TipEscrow(0), Player(0), 1000))
	expect {
		amendment_ = amendment(18, example, Chosen(SellHorse(1, Player(1), 10000)))
		after = settle(example, amendment_) ?? crash "unexpected fixture error"
		(after.state.horses.get(1) ?? crash "fixture horse missing").owner == Player(1) and
			after.state.players.map(|p| p.cash) == [19100, 30000, 1000]
	}
	expect {
		result = settle(example, amendment(19, example, Automatic)) ?? crash "unexpected fixture error"
		result.state.players.map(|p| p.cash) == [17100, 36000, 1000] and result.bank_delta == -4000 and result.state.players.map(|p| p.debt) == [4000, 0, 4000]
	}
	expect {
		c = { ..example, players: example.players.map(|p| { ..p, cash: 0, debt: 100000 }) }
		settle(c, amendment(19, c, Automatic)) == Err(LiquidationRequired(1, 4000))
	}
	expect {
		s = { ..Economy.example, used: [Buying, Selling] }
		a = amendment(11, example, Chosen(OneTradeOrLoan))
		special_actions(a, s, []) == [Borrow, Sell(1)] and
			(special_apply(a, s, [], Borrow) ?? crash "unexpected fixture error").used == s.used
	}
	expect {
		a = amendment(29, example, Chosen(OneOrdinarySale))
		s = { ..Economy.example, assets: [Economy.example_asset(Horse, Owned, 3000)] }
		special_actions(a, s, []) == [Sell(0)] and special_actions(a, s, [0]) == []
	}
}

# Prefix includes a real emergency loan. After the second payer exhausts
# credit and liquidatable assets, the failed transfer pays zero; an
# independent subsequent charge still posts and the escrow closes once.
grouped_exit_check = || {
	c = Chance.example
	p1 = c.players.get(1) ?? return False
	people = c.players.set(1, { ..p1, cash: 400, debt: 100000 }) ?? return False
	start = { ..c, players: people }
	prefix_pay = Chance.transfer(Player(0), Player(2), 12000)
	failed_pay = Chance.transfer(Player(1), Player(0), 600)
	refund = Chance.settle_tip(1, Blue, Winner(Blue, 3)) ?? return False
	transfers = prefix_pay.concat(failed_pay).concat(Chance.transfer(Bank, Player(1), 10000)).concat(Chance.transfer(Player(2), Bank, 700)).concat(Chance.transfer(Player(2), Player(1), 5000)).concat(Chance.transfer(Player(1), Syndicate, 25)).concat(refund)
	template = Chance.amendment(16, start, Automatic)
	bill = { ..template, transfers, sicken: [1] }
	(prefix, remaining) = match Chance.stage(start, bill) ?? return False {
		Short(s, 1, 200, r) => (s, r)
		_ => return False
	}
	if prefix.state.players.map(|p| p.cash) != [1100, 400, 13000] or prefix.state.players.map(|p| p.debt) != [8000, 100000, 0] or prefix.bank_delta != -4000 or prefix.ledger != Chance.transfer(Bank, Player(0), 4000).concat(prefix_pay) or prefix.state.horses.any(|h| h.id == 1 and h.sick) {
		return False
	}
	if remaining.transfers != transfers.drop_first(1) or Chance.settle(start, bill) != Err(LiquidationRequired(1, 200)) {
		return False
	}
	out = Chance.eliminate(prefix.state, 1) ?? return False
	suffix = Chance.drop_exited_effects(prefix.state, remaining, 1)
	end = match Chance.stage(out, suffix) ?? return False {
		Posted(v) => v
		_ => return False
	}
	surviving_pay = Chance.transfer(Player(2), Bank, 700)
	forfeited = Chance.transfer(TipEscrow(1), Bank, 1000)
	end.state.players.map(|p| p.cash) == [1100, 400, 12300] and end.state.pot == c.pot and end.bank_delta == 1700 and
		end.ledger == surviving_pay.concat(forfeited) and end.escrow_delta == { p0: 0, p1: -1000, p2: 0 } and
			end.state.horses.any(|h| h.id == 1 and h.sick) and
				Chance.close_tip(out, 1, Blue, Cancelled) == Ok(forfeited) and Chance.close_tip(out, 1, Blue, Winner(Blue, 20)) == Ok(forfeited)
}
expect grouped_exit_check()

effect_exit_check = || {
	c = Chance.example
	base = Chance.amendment(16, c, Automatic)
	request = { ..base, titles: [{ id: 1, owner: Player(1) }, { id: 3, owner: Bank }, { id: 0, owner: Player(2) }], sicken: [3, 0] }
	clean = Chance.drop_exited_effects(c, request, 1)
	out = Chance.eliminate(c, 1) ?? return False
	who = Chance.eliminate(c, 0) ?? return False
	unfunded = Chance.drop_exited_effects(c, { ..base, tip: Staked(Blue), duration: ThroughRace }, 0)
	offer = Chance.drop_exited_effects(c, { ..base, continuation: ManageOne }, 0)
	clean.titles == [{ id: 0, owner: Player(2) }] and clean.sicken == [0] and
		Chance.validate(who) and Chance.resolve(16, who, Chance.example_rules) == Err(InvalidContext) and
			(Chance.resolve(1, out, Chance.example_rules) ?? return False).transfers.all(|t| t.payer != Player(1)) and
				unfunded.duration == Immediate and unfunded.tip == NoTip and offer.continuation == Done and
					Chance.eliminate(out, 1) == Ok(out) and Chance.eliminate(c, 3) == Err(InvalidContext)
}
expect effect_exit_check()
