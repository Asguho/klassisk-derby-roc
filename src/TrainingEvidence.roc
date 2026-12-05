import engine.Chance
import engine.FinancialRaceEnd
import engine.Ledger
import engine.Market
import engine.RaceFinance
import engine.Game
import engine.GameInput
import LiveTable
import engine.TrainingPlay

TrainingEvidence := {}.{
	# Playing policy_action_id at every strategic menu must reproduce the
	# ordinary full game, including random consumption and every financial lot.
	parity : Str -> Bool
	parity = |text| {
		cfg = GameInput.parse(text) ?? return False
		report = Game.simulate(cfg, False) ?? return False
		var $s = TrainingPlay.start(cfg) ?? return False
		var $answers = []
		var $verified = []
		while True {
			match TrainingPlay.next($s, cfg) ?? return False {
				Decision(s, m) => {
					if m.actions.len() <= 1 {
						return False
					}
					i = TrainingPlay.policy_id(s, m, cfg) ?? return False
					kind = m.phase.split_on("-").first() ?? return False
					if !$verified.contains(kind) and cfg.overrides.is_empty() {
						if TrainingPlay.continuation(s, m, i, s.f.seed, cfg) != Ok(report.result) {
							return False
						}
						$verified = $verified.append(kind)
					}
					$answers = $answers.append(i)
					$s = TrainingPlay.apply(s, m, i) ?? return False
				}
				Ended(end, score) => {
					if score != report.result or end.f.world != report.f.world or end.f.seed != report.f.seed or end.f.deck != report.f.deck or end.f.held != report.f.held {
						return False
					}
					r = LiveTable.reach({ cfg, answers: $answers, analysis_seed: 15, trials: 1 }) ?? return False
					return r == Ended(end, score)
				}
			}
		}
	}
	expect parity("game 2023 0 strict\npolicies cash shares horses")
	expect [2.U64, 3, 24, 30, 42, 57, 77, 100].all(|v| parity("game ${v.to_str()} 0 strict\npolicies cash shares horses"))
	expect parity("game 3700 0 strict\npolicies horses horses horses\ncancel-income none\nchoose 10 entry 0 0\nchoose 10 entry 1 1\nchoose 10 entry 2 0")
	expect parity("game 14 0 strict\npolicies horses horses horses\ninvoice-order drawer")
	expect parity("game 17 0 strict\npolicies cash shares cash\nchoose 1 entry 0 0\nchoose 1 entry 1 0")
	expect {
		cfg = GameInput.parse("game 2023 0 strict\npolicies cash shares horses") ?? crash "profile"
		first = TrainingPlay.start(cfg) ?? crash "setup"
		match TrainingPlay.next(first, cfg) ?? crash "menu" {
			Ended(_, _) => False
			Decision(s, m) => {
				q = { ..s, f: { ..s.f, seed: s.f.seed + 1 } }
				m.phase == "entry" and m.actions.len() == 2 and TrainingPlay.continuation(s, m, 1, 72, cfg) == TrainingPlay.continuation(q, m, 1, 72, { ..cfg, seed: 3000000 })
			}
		}
	}
	expect {
		base = "training 1 74\ngame 2023 0 strict\npolicies cash shares horses"
		LiveTable.menu("${base}\nanswer 99").is_err() and LiveTable.menu("${base}\nanswer 1\nanswer 1\nanswer 1").map_ok(|text| text.contains("\"phase\":\"bet\"") and text.contains("\"legal_action_count\":256")) == Ok(True)
	}
	# The assigned jockey is visible on the chosen runner, then the owner can
	# choose a different first mover in the live race. Empty registrations,
	# previous bets and pre-race financing have already been decided here.
	jockey_and_order = || {
		cfg = GameInput.parse("game 3 0 strict\npolicies cash cash cash") ?? return False
		s = TrainingPlay.start(cfg) ?? return False
		w = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? return False
		c = w.context
		hs = c.horses.map(
			|h| if h.id == 1 {
				{ ..h, owner: Player(0) }
			} else {
				h
			},
		)
		slot = w.lots.find_first_index(|l| l.asset.kind == Jockey) ?? return False
		lots = w.lots.map_with_index(
			|l, i| if i == slot {
				{ ..l, owner: Player(0) }
			} else {
				l
			},
		)
		world = { ..w, lots, context: { ..c, horses: hs } }
		base = { ..s, f: { ..s.f, world }, phase: Jockey(0), entries: [[0, 1], [], [2]], order: [0, 1, 2] }
		(s1, m1) = match TrainingPlay.next(base, cfg) ?? return False {
			Decision(v, m) => (v, m)
			_ => return False
		}
		if m1.actions != [AssignStar(0), AssignStar(1), AssignStar(2)] {
			return False
		}
		chosen = TrainingPlay.apply(s1, m1, 2) ?? return False
		var $walk = chosen
		while True {
			match TrainingPlay.next($walk, cfg) ?? return False {
				Decision(v, m) => {
					if m.phase == "order-1" {
						if m.actions != [RaceAction(HorseOrder(False)), RaceAction(HorseOrder(True))] {
							return False
						}
						after = TrainingPlay.apply(v, m, 1) ?? return False
						r = match after.live {
							Live(a) => a
							_ => return False
						}
						lead = r.race.runners.first() ?? return False
						return lead.horse.name == "Tristan" and lead.star
					}
					$walk = TrainingPlay.apply(v, m, 0) ?? return False
				}
				_ => return False
			}
		}
	}
	expect jockey_and_order()
	sale_menus = || {
		cfg = GameInput.parse("game 3 0 strict\npolicies cash cash cash") ?? return False
		s = TrainingPlay.start(cfg) ?? return False
		r = RaceFinance.example({})
		w = r.world
		c = w.context
		ps = c.players.map_with_index(
			|p, i| if i == 0 {
				{ ..p, cash: 0, debt: 100000 }
			} else {
				p
			},
		)
		c_ = { ..c, players: ps, companies: { ..c.companies, stable: Player(0), trainer: Player(0) } }
		world = { ..w, context: c_ }
		payment = Chance.transfer(Player(0), Bank, 12000)
		inrace = RaceFinance.post({ ..r, world }, { amendment: Ledger.amendment(payment), resume: ResumeBlue }) ?? return False
		live = { ..s, phase: Running, live: Live(inrace), f: { ..s.f, world: inrace.world } }
		ml = match TrainingPlay.next(live, cfg) ?? return False {
			Decision(_, m) => m
			_ => return False
		}
		if ml.phase != "card-1" or ml.seat != 0 or ml.actions.len() != 2 {
			return False
		}
		st = w.lots.find_first_index(|l| l.asset.kind == Company(Stable)) ?? return False
		tr = w.lots.find_first_index(|l| l.asset.kind == Company(Trainer)) ?? return False
		if ml.actions != [RaceAction(SellForDebt(Sell(st))), RaceAction(SellForDebt(Sell(tr)))] {
			return False
		}
		pend = FinancialRaceEnd.resume({ world, remaining: payment, winner: None }) ?? return False
		ms = match TrainingPlay.next({ ..s, phase: Payments(pend) }, cfg) ?? return False {
			Decision(_, m) => m
			_ => return False
		}
		# Once racing ends the horse is sellable too.
		ms.phase == "sale-1" and ms.seat == 0 and ms.actions == [ForcedSale(0), ForcedSale(st), ForcedSale(tr)]
	}
	expect sale_menus()

	# Three registered entrants, one debtor at the limit, one unencumbered
	# company whose sale could pay the fee. Preserve the pre-start rule gap.
	expect {
		cfg = GameInput.parse("game 0 0 strict\npolicies cash cash cash") ?? crash "profile"
		s = TrainingPlay.start(cfg) ?? crash "deal"
		w = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? crash "world"
		c = w.context
		ps = c.players.map_with_index(
			|p, i| if i == 0 {
				{ ..p, cash: 0, debt: 100000 }
			} else {
				p
			},
		)
		world = { ..w, context: { ..c, players: ps, companies: { ..c.companies, stable: Player(0) } } }
		fixture = { ..s, f: { ..s.f, world }, phase: ChargeEntries(0), order: [0, 1, 2], entries: [[0], [1], [2]] }
		match TrainingPlay.next(fixture, cfg) ?? crash "transition" {
			Ended(_, Frontier(v)) => v.reason.contains("during entry fees") and Game.preparer(fixture.f, cfg, fixture.order, fixture.entries, fixture.spec) == Err(v.reason)
			_ => False
		}
	}

}
