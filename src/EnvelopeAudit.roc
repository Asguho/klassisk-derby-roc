app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.Stdout
import engine.Deck
import engine.Economy
import engine.FinancialRaceEnd
import FullRaceEnvelope
import engine.Game
import engine.GameInput
import engine.HorseData
import engine.Market
import engine.Programme
import engine.Race
import engine.Setup
import engine.RaceFinance

# Enumerate relative positions rather than rely on random draws to produce
# simultaneous fall/follower waits. The ordinary engine still applies each card.
geometry : () -> Try(U64, Str)
geometry = || {
	base = Race.start([Race.runner(HorseData.find("Figaro") ?? crash "horse"), Race.runner(HorseData.find("Rigoletto") ?? crash "horse")]) ?? crash "lineup"
	var $checked = 0.U64
	for x in (0.U64).until(32) {
		for y in (0.U64).until(32) {
			for cursor in [0.U64, 1] {
				for existing in [0.U8, 15, 19] {
					actor_pos = if cursor == 0 {
						x
					} else {
						y
					}
					other_pos = if cursor == 0 {
						y
					} else {
						x
					}
					# In a valid state the other horse can already be waiting
					# only if our actor is strictly behind it.
					if existing == 0 or other_pos > actor_pos {
						for ctx in [Field, Stretch] {
							for card in [1.U8, 6, 7, 8, 9, 10, 11, 12, 15, 16, 17, 18, 19, 20] {
								if card != existing {
									runners = base.runners.map_with_index(
										|r, i| {
											wait = if i == cursor or existing == 0 {
												Free
											} else if existing == 15 {
												Fallen
											} else {
												Following(1)
											}
											pos = if i == cursor {
												actor_pos
											} else {
												other_pos
											}
											{ ..r, pos, last_move: 1, waiting: wait }
										},
									)
									deck = if existing == 0 {
										base.galop
									} else {
										Deck.draw(base.galop, existing) ?? crash "held"
									}
									s = { ..base, cursor, runners, phase: Blue(ctx), galop: deck }
									n = Race.apply_galop(s, card) ?? crash "unavailable"
									if !Race.active(n).is_empty() and Race.active(n).all(|r| r.waiting != Free) {
										return Err("All runners waiting")
									}
									latest = n.runners.get(cursor) ?? crash "cursor"
									if n.phase == Red and latest.pos <= actor_pos {
										return Err("Red draw with no advance")
									}
									minimum = match card {
										1 => 2.U64
										6 => 4
										7 => 5
										17 => 1
										_ => 0
									}
									if minimum > 0 and (latest.pos < (actor_pos + minimum).min(32) or n.galop.held.contains(card) or !n.galop.bottom.contains(card)) {
										return Err("A positive card failed to advance and return")
									}
									if card == 15 {
										starred = s.runners.map_with_index(|r, i| { ..r, star: i == cursor })
										offered = Race.apply_galop({ ..s, runners: starred }, 15) ?? return Err("No star fall")
										for ignore in [False, True] {
											after = Race.decide_fall(offered, ignore) ?? return Err("Missing star decision")
											if Race.active(after).all(|r| r.waiting != Free) {
												return Err("Star choice deadlocks live horses")
											}
											$checked = $checked + 1
										}
									}
									$checked = $checked + 1
								}
							}
						}
					}
				}
			}
		}
	}
	Ok($checked)
}

grid = || {
	cfg = GameInput.parse("game 1 400000 100\npolicies cash cash cash\nchoose 10 bet 0 80\nchoose 10 bet 1 80\nchoose 10 bet 2 80\nchoose 10 insurance 0 1\nchoose 10 insurance 1 1\nchoose 10 insurance 2 1\nchoose 10 jockey 0 0\nchoose 10 jockey 1 0")?
	f = Game.initial_frame(cfg, False)?
	w = FullRaceEnvelope.world(FullRaceEnvelope.all_cli_odds)?
	spec = Programme.race_spec(10) ?? return Err("race")
	st = Game.active_start({ ..f, world: w }, cfg, [0, 1, 2], [[2], [3], []], spec)?
	Ok(st.state)
}

red = |s, card| {
	forced = { ..s, race: { ..s.race, phase: Red, cursor: 0 } }
	RaceFinance.apply_card(forced, card).map_err(|e| Str.inspect(e))
}

pick = |s, a| RaceFinance.apply_choice(s, a).map_err(|e| Str.inspect(e))

high_buy = |s| {
	acts = RaceFinance.choices(s).map_err(|e| Str.inspect(e))?
	var $best = -1.I64
	var $choice = acts.first() ?? return Err("No purchase")
	for a in acts {
		score = match a {
			RedChoice(AcquireHorse(id, _)) => (s.world.context.horses.get(id.to_u64()) ?? return Err("horse id")).value
			Trade(Buy(slot)) => {
				lot = s.world.lots.get(slot) ?? return Err("lot")
				if lot.asset.kind == Horse {
					lot.asset.buy_price
				} else {
					-1
				}
			}
			_ => -1
		}
		if score > $best {
			$best = score
			$choice = a
		}
	}
	if $best < 0 {
		return Err("No eligible purchase")
	}
	pick(s, $choice)
}

forced_actions = || {
	initial = grid()?
	if initial.world.context.players.map(|p| p.cash) != [165700, 165700, 569200] {
		return Err("Invalid pre-race charges")
	}
	if initial.race.runners.len() != 2 or initial.race.runners.any(|r| r.pos != 0) {
		return Err("Wrong starting grid")
	}
	for i in [0.U8, 1] {
		ph = Market.phase(initial.world, i, []).map_err(|e| Str.inspect(e))?
		if Economy.legal(ph).any(
			|a| match a {
				Buy(k) => {
					kind = (ph.assets.get(k) ?? crash "slot").kind
					kind != Horse and kind != Jockey
				}
				_ => False
			},
		) {
			return Err("Player can buy an owned certificate")
		}
	}
	banker = Market.phase(initial.world, 2, []).map_err(|e| Str.inspect(e))?
	if Economy.legal(banker).contains(Borrow) {
		return Err("Bank owner can borrow")
	}
	var $loans = initial
	for n in [10.U8, 11, 12, 25] {
		draw = red($loans, n)?
		accepted = pick(
			draw,
			RedChoice(
				if n == 25 {
					OneLoan
				} else {
					OneTradeOrLoan
				},
			),
		)?
		$loans = pick(accepted, Trade(Borrow))?
	}
	if ($loans.world.context.players.get(0) ?? crash "seat").debt != 12000 {
		return Err("Four loans are not 12000")
	}
	taxed = red($loans, 2)?
	debtor = taxed.world.context.players.get(0) ?? crash "seat"
	if debtor.cash != 89700 or debtor.debt != 12000 {
		return Err("Pre-tax credit cross-check")
	}

	var $buys = initial
	for n in [10.U8, 11, 12, 5, 13, 14] {
		offered = red($buys, n)?
		s = if n >= 10 and n <= 12 {
			pick(offered, RedChoice(OneTradeOrLoan))?
		} else {
			offered
		}
		$buys = high_buy(s)?
	}
	if $buys.world.context.horses.count_if(|h| h.owner == Player(0)) != 7 {
		return Err("Seven-horse stress case")
	}
	pre = $buys.world.context.players
	reserves = $buys.world.context.horses.count_if(|h| h.owner == Player(0) and !h.in_race)
	if reserves != 6 {
		return Err("Six reserves expected")
	}
	ill = red($buys, 7)?
	change = |next, seat| (next.world.context.players.get(seat) ?? crash "seat").cash - (pre.get(seat) ?? crash "seat").cash
	if change(ill, 0) != 12000 or change(ill, 2) != -2400 {
		return Err("Six-horse sickness claim")
	}
	sale = red($buys, 18)?
	actions = RaceFinance.choices(sale).map_err(|e| Str.inspect(e))?
	transferred = pick(sale, actions.first() ?? return Err("Agency purchase missing"))?
	if change(transferred, 0) != 10000 or change(transferred, 2) != -10000 or transferred.world.context.horses.count_if(|h| h.owner == Player(2)) != 1 {
		return Err("Mandatory agency purchase")
	}

	for n in [1.U8, 2, 8, 9, 19, 28] {
		$buys = red($buys, n)?
	}
	stressed = $buys.world.context.players.get(0) ?? crash "seat"
	if $buys.pending != Idle or stressed.cash - stressed.debt < -84800 {
		return Err("Twelve-card stress exceeds bound")
	}

	# Extract the whole pot ahead of the half-cash tax and charge the owner.
	payout = red(initial, 26)?
	drained = payout.world.context.players.get(2) ?? crash "seat"
	if payout.world.context.pot != 0 or drained.cash != 969200 {
		return Err("Dividend stress")
	}
	tax = red(payout, 2)?
	principal = tax.world.context.players.get(2) ?? crash "seat"
	if principal.cash != 485200 or principal.debt != 0 {
		return Err("Bank-owner cash stress")
	}
	# A separate all-out suffix checks coupons, returned ordinary stakes,
	# reinsurance and final private-bank/sole-syndicate holdings together.
	start = initial.race
	near = { ..start, runners: start.runners.map(|r| { ..r, pos: 31 }), cursor: 0, phase: Blue(Stretch) }
	lame = RaceFinance.apply_card({ ..initial, race: near }, 20).map_err(|e| Str.inspect(e))?
	protest = RaceFinance.apply_card({ ..lame, race: { ..lame.race, cursor: 1, phase: Blue(Stretch) } }, 18).map_err(|e| Str.inspect(e))?
	ended = RaceFinance.finish_tips(protest, Cancelled).map_err(|e| Str.inspect(e))?
	if ended.race.phase != Abandoned {
		return Err("Expected both horses out")
	}
	bets = [0.U8, 1, 2].join_map(|seat| [100.I64, 200, 500, 1000].map(|amount| { seat, amount, color: Yellow }))
	terms = { odds: 0, bets, toto_colors: [Blue, Black, White, Yellow, Red], tips: [], jockey_rule: ServiceDeductedFromPrize, abandoned: InterestAndCoupons }
	closed = FinancialRaceEnd.settle(ended.world, ended.race, terms).map_err(|e| Str.inspect(e))?
	scored = FinancialRaceEnd.score(closed).map_err(|e| Str.inspect(e))?
	if scored.wealth_sixths != { p0: 6 * 177500, p1: 6 * 171500, p2: 6 * 1154500 } {
		return Err("All-out terminal ledger")
	}
	Ok((debtor.cash - debtor.debt, stressed.cash - stressed.debt, principal.cash))
}

credit_and_schedule : List(U8) -> Try(U64, Str)
credit_and_schedule = |prior| {
	var $count = 0.U64
	for debt in Economy.debts {
		for row in Economy.debts {
			for change in [-1.I64, 0, 1] {
				short = row - debt + change
				if short >= 0 {
					for cash in [0.I64, 1, 2000, 170000] {
						for private in [False, True] {
							if !private or debt == 0 {
								found = Economy.fund_due(cash, debt, cash + short, private) ?? return Err("credit")
								should_fund = short == 0 or (!private and debt + short <= 100000)
								match found {
									Funded(x) => {
										if !should_fund or x.cash - x.debt != 0 - debt - short {
											return Err("Credit capacity or conservation")
										}
										if Economy.debts.any(|d| d >= debt + short and d < x.debt) {
											return Err("Borrowed above first sufficient rung")
										}
									}
									RequiresLiquidation(_) => if should_fund {
										return Err("Missing credit")
									}
								}
								$count = $count + 1
							}
						}
					}
				}
			}
		}
	}
	if prior.len() != 9 or Set.from_list(prior).len() != 9 {
		return Err("Prior winners must be nine different horses")
	}
	for (i, id) in prior.iter().with_index() {
		h = HorseData.all.get(id.to_u64()) ?? return Err("Unknown prior winner")
		round = i.to_i64_wrap() + 1
		spec = Programme.race_spec(round) ?? return Err("No programme")
		colors = Game.row_for(round)?
		if !colors.contains(h.color) or !Programme.eligible(spec, Setup.age(h.lane), 0, False) {
			return Err("Ineligible or wrong color")
		}
	}
	Ok($count)
}

main! = |_| {
	n = geometry().map_err(|e| AuditFailure(e))?
	credit = credit_and_schedule(FullRaceEnvelope.prior).map_err(|e| AuditFailure(e))?
	rows = forced_actions().map_err(|e| AuditFailure(e))?
	Stdout.line!("transition_checks = ${n.to_str()} credit_checks = ${credit.to_str()} loan_then_tax_seven_horse_dividend_then_tax = ${Str.inspect(rows)}")?
	Ok({})
}
