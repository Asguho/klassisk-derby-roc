import AdaptiveBet
import FinishPolicy
import Scoring
import Betting
import TournamentSettlement
import Chance
import Checklist
import Deck
import Economy
import FinancialRaceEnd
import FinancialReplay
import GameInput
import HorseData
import Ledger
import Macros
import Market
import Matchups
import Programme
import Race
import RaceFinance
import RaceTable
import Setup
import SolverPolicy
import SolverRules

Game := {}.{
	Frame : { world : Market.World, deck : Deck, held : List(RaceFinance.Held), seed : U64, deal : Setup.Deal, next_seat : U64, log : List(Str), frontier : Str, record : Bool, used : List(GameInput.Override) }
	Policy : GameInput.Policy
	race_rules : RaceFinance.Rules
	race_rules = { chance: { global_invoices: AbsoluteSeats, claim_payer: HistoricalReinsurance, agency_tie: DrawerChoice }, lameness: HistoricalReinsurance }
	configured_rules : GameInput.Config -> RaceFinance.Rules
	configured_rules = |cfg| { ..race_rules, chance: { ..race_rules.chance, global_invoices: cfg.invoice_order } }
	financial_policies : GameInput.Config -> List(FinancialReplay.Policy)
	financial_policies = |cfg| cfg.policies.map(
		|p| if p == Shares or GameInput.adaptive(p) or GameInput.checklist_like(p) {
			SeekShares
		} else {
			PreserveCash
		},
	)
	# Toto strip colours by race: race 1 bets Blue and Black, race 10 all five colours.
	chart : List(List(Chance.Color))
	chart = [[Blue, Black], [White, Yellow], [Yellow, Red], [Red, Blue], [Black, White], [Blue, Black, Yellow], [Black, White, Red], [Blue, White, Yellow, Red], [Black, White, Yellow, Red], [Blue, Black, White, Yellow, Red]]
	row_for : I64 -> Try(List(Chance.Color), Str)
	row_for = |number| {
		if number < 1 or number > 10 {
			return Err("Missing Toto row")
		}
		chart.get((number - 1).to_u64_try().ok_or(10)).map_err(|_| "Missing Toto row")
	}

	rotation : U64 -> List(U8)
	rotation = |i| [i.to_u8_wrap(), ((i + 1) % 3).to_u8_wrap(), ((i + 2) % 3).to_u8_wrap()]
	turn_order : Frame -> List(U8)
	turn_order = |frame| rotation(frame.next_seat).keep_if(|seat| Chance.active(frame.world.context, seat))

	log_event : Frame, Str -> Frame
	log_event = |f, json| if f.record {
		{ ..f, log: f.log.append(json) }
	} else {
		f
	}

	pick : Frame, GameInput.Config, U8, Str, U64, U64 -> Try({ f : Frame, i : U64 }, Str)
	pick = |f, cfg, p, stage, count, default| {
		override = cfg.overrides.find_first(|o| o.race == f.world.context.race and o.phase == stage and o.seat == p)
		i = override.map_ok(|o| o.index).ok_or(default)
		if i >= count {
			return Err("Illegal choice index ${i.to_str()} of ${count.to_str()} in race ${f.world.context.race.to_str()} at ${stage} for seat ${p.to_str()}")
		}
		used = match override {
			Ok(o) => f.used.append(o)
			Err(_) => f.used
		}
		if !f.record {
			return Ok({ f: { ..f, used }, i })
		}
		log = "{\"phase\":\"${stage}\",\"race\":${f.world.context.race.to_str()},\"seat\":${p.to_str()},\"choice\":${i.to_str()},\"count\":${count.to_str()}}"
		Ok({ f: log_event({ ..f, used }, log), i })
	}

	charge : Market.World, List(Chance.Transfer) -> Try(Market.World, Str)
	charge = |w, transfers| {
		s = Chance.settle(w.context, Ledger.amendment(transfers)).map_err(|e| "Payment frontier ${Str.inspect(e)}")?
		Ok({ ..w, context: s.state, bank_delta: w.bank_delta + s.bank_delta })
	}

	entry_charge : Market.World, Programme.RaceSpec, U8, U64 -> Try(Market.World, Str)
	entry_charge = |world, spec, seat, count| {
		fees = Ledger.entries(spec.number, seat, count.to_i64_wrap()) ?? return Err("Invalid entry fee")
		charge(world, fees).map_err(
			|why| if why.starts_with("Payment frontier LiquidationRequired") {
				"${why} during entry fees. Pre-start forced sales and the fate of already registered horses require a ruling."
			} else {
				why
			},
		)
	}

	# Select a deterministic legal management action. Index 0 passes.
	management_default : Economy.Phase, Policy, List(Economy.Action) -> Try(U64, Str)
	management_default = |phase, policy, legal| {
		var $index = 0.U64
		if policy != Cash {
			for (i, a) in legal.iter().with_index() {
				match a {
					Buy(slot) => {
						item = phase.assets.get(slot) ?? return Err("Missing lot")
						if ((policy == Shares or GameInput.adaptive(policy)) and item.kind == Share) or (policy == Horses and item.kind == Horse) {
							$index = i + 1
							break
						}
					}
					_ => {}
				}
			}
		}
		if $index == 0 {
			for (i, a) in legal.iter().with_index() {
				match a {
					RepayTo(row) if phase.cash - (phase.debt - row) >= 2000 => {
						$index = i + 1
						break
					}
					_ => {}
				}
			}
		}
		Ok($index)
	}
	# `order_pos` counts the seats that managed before `p` this race.
	management_choice : Market.World, U8, U64, Economy.Phase, Policy, List(Economy.Action) -> Try(U64, Str)
	management_choice = |world, p, order_pos, phase, policy, legal| match policy {
		Solver => SolverPolicy.manage(world, p, order_pos, phase, legal)
		Checklist => match Checklist.manage(world, p, phase, legal)? {
			Use(i) => Ok(i)
			Default => management_default(phase, Shares, legal)
		}
		_ => management_default(phase, policy, legal)
	}
	managed : Frame, GameInput.Config, U8, Policy -> Try(Frame, Str)
	managed = |frame, cfg, p, policy| {
		var $f = frame
		var $used = []
		order_pos = turn_order(frame).find_first_index(|s| s == p) ?? return Err("Manager outside the turn order")
		for stage in ["manage1", "manage2"] {
			phase = Market.phase($f.world, p, $used) ?? return Err("Invalid management inventory")
			legal = Economy.legal(phase)
			index = management_choice($f.world, p, order_pos, phase, policy, legal)?
			if $f.record {
				$f = log_event($f, "{\"menu\":\"${stage}\",\"seat\":${p.to_str()},\"pass_index\":0,\"actions_from_index_1\":\"${Str.inspect(legal)}\"}")
			}
			selected = pick($f, cfg, p, stage, legal.len() + 1, index)?
			$f = selected.f
			if selected.i == 0 {
				break
			}
			a = legal.get(selected.i - 1) ?? return Err("Invalid action")
			result = Market.act($f.world, p, $used, a) ?? return Err("Rejected regular trade")
			$used = result.used
			$f = log_event({ ..$f, world: result.world }, "{\"action\":\"${Str.inspect(a)}\"}")
		}
		Ok($f)
	}

	entry_options : Frame, U8, Programme.RaceSpec -> Try(List(List(U64)), Str)
	entry_options = |f, p, spec| {
		var $stable = []
		for h in f.world.context.horses.keep_if(|h| h.owner == Player(p)) {
			card = HorseData.all.get(h.id.to_u64()) ?? return Err("Missing horse")
			record = f.world.wins.find_first(|v| v.id == h.id) ?? return Err("Missing win record")
			$stable = $stable.append({ id: h.id.to_u64(), lane: card.lane, wins: record.wins.to_i64_wrap(), sick: h.sick })
		}
		Setup.entries(spec, $stable).map_err(|_| "Invalid entries")
	}
	# If even the largest subsequent registration menus can supply at most
	# one other horse, the acting seat can unilaterally force cancellation.
	# Resolve only a unique win with every scheduled bill paid immediately.
	entry_win : Frame, U8, Programme.RaceSpec, U64, List(U8), U64, GameInput.CancelIncome -> Try(Bool, Str)
	entry_win = |f, seat, spec, already_entered, later, intended, income| {
		if spec.number != 10 or already_entered >= 2 or intended == 0 {
			return Ok(False)
		}
		var $others = already_entered
		for p in later {
			choices = entry_options(f, p, spec)?
			$others = $others + (choices.map(|ids| ids.len()).max() ?? 0)
		}
		if $others >= 2 or $others + intended < 2 {
			return Ok(False)
		}
		Ok(cancellation_score(f, income).map_ok(|payoff| TournamentSettlement.value_at(payoff.utility_sixths, seat) == 6).ok_or(False))
	}
	cancellation_score : Frame, [InterestAndCoupons, NoScheduledIncome] -> Try(Scoring.Score, Str)
	cancellation_score = |f, rule| {
		cleared = clear_cancelled(f)?
		progress = FinancialRaceEnd.cancel(cleared.world, rule) ?? return Err("Cancellation settlement failed")
		match progress {
			Complete(settled) => FinancialRaceEnd.score(settled).map_err(|_| "Final scoring")
			_ => Err("Cancellation requires a financial continuation")
		}
	}

	choose_entries : Frame, GameInput.Config, U8, Programme.RaceSpec -> Try({ f : Frame, ids : List(U64) }, Str)
	choose_entries = |f, cfg, p, spec| select_entries(f, cfg, p, spec, 2, [])

	select_entries : Frame, GameInput.Config, U8, Programme.RaceSpec, U64, List(U8) -> Try({ f : Frame, ids : List(U64) }, Str)
	select_entries = |f, cfg, p, spec, already_entered, later| {
		all = entry_options(f, p, spec)?
		player = f.world.context.players.get(p.to_u64()) ?? return Err("Missing stable")
		var $max = 0.U64
		var $default = 0.U64
		for (i, ids) in all.iter().with_index() {
			if ids.len() > $max and ids.len().to_i64_wrap() * spec.fee <= player.cash {
				$max = ids.len()
				$default = i
			}
		}
		policy = cfg.policies.get(p.to_u64()) ?? return Err("Missing entrant")
		consider = (policy == ProtectLead or GameInput.checklist_like(policy)) and !cfg.overrides.any(|o| o.race == 10 and o.phase == "entry" and o.seat == p)
		certified = consider and entry_win(f, p, spec, already_entered, later, $max, cfg.cancel_income)?
		var $listed = f
		if f.record {
			$listed = log_event(f, "{\"menu\":\"entry\",\"seat\":${p.to_str()},\"options\":${Str.inspect(all)}}")
		}
		if certified {
			$default = all.find_first_index(|ids| ids.is_empty()) ?? return Err("Missing withdrawal option")
			$listed = log_event($listed, "{\"certified_cancellation\":true,\"seat\":${p.to_str()},\"earlier_entries\":${already_entered.to_str()},\"later_seats\":${Str.inspect(later)},\"win_utility\":1}")
		}
		selected = pick($listed, cfg, p, "entry", all.len(), $default)?
		ids = all.get(selected.i) ?? return Err("Invalid selection")
		Ok({ f: selected.f, ids })
	}

	runners : Frame, List(U64), Programme.RaceSpec -> Try(List(Race.Runner), Str)
	runners = |f, ids, spec| {
		var $runners = []
		for id in ids {
			h = HorseData.all.get(id) ?? return Err("Invalid runner")
			mark = f.world.wins.find_first(|v| v.id.to_u64() == id) ?? return Err("Missing win tally")
			pos = Programme.start_field(spec, mark.wins.to_i64_wrap()).to_u64_try().ok_or(0)
			skip = !Programme.can_move(spec, Setup.age(h.lane), 1)
			$runners = $runners.append({ ..Race.runner(h), pos, skip })
		}
		Ok($runners)
	}

	# No starts or one entry cancel before charges in this profile.
	clear_cancelled : Frame -> Try(Frame, Str)
	clear_cancelled = |f| {
		var $deck = f.deck
		var $ids = []
		for retained in f.held {
			match retained {
				Illness(n, ids) => {
					$deck = Deck.release($deck, n) ?? return Err("Missing illness card")
					$ids = $ids.concat(ids)
				}
				_ => return Err("Unsettled tips at cancellation")
			}
		}
		c = f.world.context
		world = {
			..f.world,
			context: {
				..c,
				horses: c.horses.map(
					|h| if $ids.contains(h.id) {
						{ ..h, sick: False }
					} else {
						h
					},
				),
			},
		}
		Ok({ ..f, deck: Deck.shuffle_available($deck), held: [], world })
	}

	finish_payments : Frame, GameInput.Config, FinancialRaceEnd.Progress -> Try(Frame, Str)
	finish_payments = |frame, cfg, progress| {
		var $f = frame
		var $number = 0.U64
		var $state = progress
		while True {
			match $state {
				Complete(w) => return Ok({ ..$f, world: w })
				NeedSale(seat, _, pending) => {
					slots = Market.forced_sales(pending.world, seat) ?? return Err("Invalid liquidation inventory")
					options = slots.map(|slot| Sell(slot))
					$number = $number + 1
					stage = "sale-${$number.to_str()}"
					$f = { ..$f, world: pending.world }
					if $f.record {
						$f = log_event($f, "{\"menu\":\"${stage}\",\"seat\":${seat.to_str()},\"options\":\"${Str.inspect(options)}\"}")
					}
					selected = pick($f, cfg, seat, stage, options.len(), 0)?
					$f = selected.f
					action = options.get(selected.i) ?? return Err("Unable to liquidate")
					match action {
						Sell(i) => {
							$state = FinancialRaceEnd.sell($state, i).map_err(|e| Str.inspect(e))?
						}
						_ => return Err("Invalid liquidation action")
					}
				}
			}
		}
	}

	# Every seat insures whenever it has a runner (or owns the insurer, which makes it free); insurance cannot pay a stable without a runner.
	can_insure : Market.World, U8 -> Bool
	can_insure = |w, p| match w.context.players.get(p.to_u64()) {
		Ok(player) => player.cash >= 500 or w.context.companies.insurer == Player(p)
		Err(_) => False
	}
	insure_default : Market.World, U8, Bool -> U64
	insure_default = |w, p, has_runner| if can_insure(w, p) and (has_runner or w.context.companies.insurer == Player(p)) {
		1
	} else {
		0
	}

	star_trials : U64
	star_trials = 256

	# Jockey index (0 = no star, k = the seat's k-th runner) that maximises the
	# chance that one of the seat's horses wins this race. Rivals' later stars are
	# not known yet and are left off; every option sees the same race streams.
	best_star : List(Race.Runner), List(Race.Runner), List(Race.Runner), List(U8), U64 -> Try(U64, Str)
	best_star = |before, own, after, owners, seed| {
		if own.len() <= 1 {
			return Ok(own.len())
		}
		names = own.map(|r| r.horse.name)
		var $best = 1.U64
		var $best_wins = 0.U64
		for k in (1.U64).until(own.len() + 1) {
			field = before.concat(own.map_with_index(|r, j| { ..r, star: j + 1 == k })).concat(after)
			initial = Race.start(field) ?? return Err("Invalid star lineup")
			var $wins = 0.U64
			for t in (0.U64).until(star_trials) {
				end = RaceTable.one(initial, owners, Matchups.race_seed(seed, t)).end
				if end.phase == Won {
					match Race.placing(end) {
						[first, ..] if names.contains(first.horse.name) => {
							$wins = $wins + 1
						}
						_ => {}
					}
				}
			}
			if $wins > $best_wins {
				$best = k
				$best_wins = $wins
			}
		}
		Ok($best)
	}

	bet_default : Frame, GameInput.Config, U8, Programme.RaceSpec, List(Race.Runner), List(Chance.Color), List(FinancialRaceEnd.Bet) -> Try(U64, Str)
	bet_default = |f, cfg, p, spec, rs, colors, bets| {
		policy = cfg.policies.get(p.to_u64()) ?? return Err("Unknown betting seat")
		if cfg.overrides.any(|o| o.race == spec.number.to_u8_wrap() and o.seat == p and o.phase == "bet") {
			Ok(0)
		} else if GameInput.adaptive(policy) {
			track = Race.start(rs) ?? return Err("Invalid forecast lineup")
			projected = RaceFinance.start(track, f.world, f.deck, f.held, configured_rules(cfg)).map_err(|e| Str.inspect(e))?
			row = row_for(spec.number)?
			AdaptiveBet.pick(projected, p, colors, bets, row, cfg.outside, financial_policies(cfg))
		} else if GameInput.checklist_like(policy) {
			Checklist.bet(f.world, p, spec.number, rs, colors)
		} else {
			Ok(0)
		}
	}
	preparer : Frame, GameInput.Config, List(U8), List(List(U64)), Programme.RaceSpec -> Try({ f : Frame, rs : List(Race.Runner), bets : List(FinancialRaceEnd.Bet) }, Str)
	preparer = |frame, cfg, order, stables, spec| {
		var $f = frame
		var $rs = []
		for (i, ids) in stables.iter().with_index() {
			p = order.get(i) ?? return Err("Missing seat")
			$f = { ..$f, world: entry_charge($f.world, spec, p, ids.len())? }
			current = runners($f, ids, spec)?
			owner_has_star = $f.world.lots.any(|l| l.asset.kind == Jockey and l.owner == Player(p))
			n = if owner_has_star {
				ids.len() + 1
			} else {
				1
			}
			default_star = if n > 2 {
				var $after = []
				var $owners = []
				for (j, other) in stables.iter().with_index() {
					q = order.get(j) ?? return Err("Missing seat")
					$owners = $owners.concat(List.repeat(q, other.len()))
					if j > i {
						$after = $after.concat(runners($f, other, spec)?)
					}
				}
				best_star($rs, current, $after, $owners, Matchups.mix($f.seed.bitwise_xor(0x57A2_0000_0000_0000 + spec.number.to_u64_wrap())))?
			} else {
				n - 1
			}
			pick_star = pick($f, cfg, p, "jockey", n, default_star)?
			$f = pick_star.f
			$rs = $rs.concat(current.map_with_index(|r, k| { ..r, star: k + 1 == pick_star.i }))
		}
		colors = [Blue, Black, White, Yellow, Red].keep_if(|c| $rs.any(|r| r.horse.color == c))
		var $bets = []
		for p in order {
			cash = ($f.world.context.players.get(p.to_u64()) ?? return Err("Missing bettor")).cash
			default = bet_default($f, cfg, p, spec, $rs, colors, $bets)?
			selected = pick($f, cfg, p, "bet", Betting.count(colors.len().to_i64_wrap(), cash), default)?
			$f = selected.f
			bet = Betting.nth(colors.len().to_i64_wrap(), cash, selected.i) ?? return Err("Invalid wager")
			$f = { ..$f, world: charge($f.world, Chance.transfer(Player(p), Bank, bet.total))? }
			if $f.record {
				$f = log_event($f, "{\"bet_colors\":\"${Str.inspect(colors)}\",\"seat\":${p.to_str()},\"destinations\":${Betting.describe(bet)},\"stake\":${bet.total.to_str()}}")
			}
			for (i, dest) in bet.chips.iter().with_index() {
				if dest >= 0 {
					color = colors.get(dest.to_u64_try().ok_or(6)) ?? return Err("Invalid betting color")
					amount = [100.I64, 200, 500, 1000].get(i) ?? return Err("Invalid chip")
					$bets = $bets.append({ seat: p, color, amount })
				}
			}
		}
		# Danish printed between-race checklist places all bets before optional insurance.
		for (i, p) in order.iter().with_index() {
			w = $f.world
			has_runner = !(stables.get(i) ?? []).is_empty()
			cover = pick(
				$f,
				cfg,
				p,
				"insurance",
				if can_insure(w, p) {
					2
				} else {
					1
				},
				insure_default(w, p, has_runner),
			)?
			$f = cover.f
			if cover.i == 1 {
				fee = Ledger.premium(p, w.context.companies.insurer) ?? return Err("Invalid premium")
				paid = charge(w, fee)?
				insured = paid.context.players.get(p.to_u64()) ?? return Err("Missing insured player")
				players = paid.context.players.set(p.to_u64(), { ..insured, insured: True }) ?? return Err("Missing insured player")
				$f = { ..$f, world: { ..paid, context: { ..paid.context, players } } }
			}
		}
		Ok({ f: $f, rs: $rs, bets: $bets })
	}

	ActiveStart : { f : Frame, state : RaceFinance.State, bets : List(FinancialRaceEnd.Bet) }
	active_start : Frame, GameInput.Config, List(U8), List(List(U64)), Programme.RaceSpec -> Try(ActiveStart, Str)
	active_start = |frame, cfg, order, entries, spec| {
		setup = preparer(frame, cfg, order, entries, spec)?
		start = Race.start(setup.rs) ?? return Err("Invalid race lineup")
		state = RaceFinance.start(start, setup.f.world, frame.deck, frame.held, configured_rules(cfg)).map_err(|e| Str.inspect(e))?
		Ok({ f: setup.f, state, bets: setup.bets })
	}

	play_financial : RaceFinance.State, U64, U64, GameInput.Config, List(FinancialRaceEnd.Bet), Bool, List(FinancialReplay.Order), List(FinancialReplay.CardChoice) -> Try(FinancialReplay.Sample, Str)
	play_financial = |s, seed, budget, cfg, bets, record, orders, cards| {
		profiles = Policies(financial_policies(cfg))
		if s.world.context.race != 10 or !cfg.policies.any(|p| p == FinishAware or p == ProtectLead) {
			return FinancialReplay.play_choices(s, seed, budget, profiles, record, orders, cards)
		}
		row = row_for(10)?
		chooser = |observed, seat, menu, default| {
			if cfg.policies.get(seat.to_u64()) == Ok(FinishAware) or cfg.policies.get(seat.to_u64()) == Ok(ProtectLead) {
				FinishPolicy.choose(observed, menu, default, |leaf| TournamentSettlement.payoff(leaf, bets, row, cfg))
			} else {
				FinancialReplay.baseline(default)
			}
		}
		FinancialReplay.play_with(s, seed, budget, profiles, record, orders, cards, chooser)
	}

	race_payments : RaceFinance.State, List(FinancialRaceEnd.Bet), GameInput.Config -> Try((TournamentSettlement.Quote, FinancialRaceEnd.Progress), Str)
	race_payments = |s, bets, cfg| {
		var $tips = []
		for h in s.held {
			match h {
				Tip(_, seat, color) => {
					$tips = $tips.append({ seat, color })
				}
				_ => {}
			}
		}
		colors = row_for(s.world.context.race.to_i64())?
		q = TournamentSettlement.quote(s.race, cfg.outside)?
		terms = { odds: q.odds, bets: bets, toto_colors: colors, tips: $tips, jockey_rule: ServiceDeductedFromPrize, abandoned: InterestAndCoupons }
		pending = FinancialRaceEnd.prepare_in(s.world, s.race, terms, cfg.outside).map_err(|e| Str.inspect(e))?
		progress = FinancialRaceEnd.resume(pending).map_err(|e| Str.inspect(e))?
		Ok((q, progress))
	}
	play_race : Frame, GameInput.Config, List(U8), List(List(U64)), Programme.RaceSpec -> Try(Frame, Str)
	play_race = |frame, cfg, order, entries, spec| {
		ids = entries.join_map(|v| v)
		if ids.len() < 2 {
			cleared = clear_cancelled(frame)?
			progress = FinancialRaceEnd.cancel(cleared.world, cfg.cancel_income).map_err(|e| Str.inspect(e))?
			settled = finish_payments(cleared, cfg, progress)?
			if !settled.frontier.is_empty() {
				return Ok(settled)
			}
			return Ok(log_event(settled, "{\"race\":${spec.number.to_str()},\"result\":\"cancelled\",\"entries\":${Str.inspect(ids)}}"))
		}
		setup = active_start(frame, cfg, order, entries, spec)?
		rf = setup.state
		custom = cfg.overrides.keep_if(|o| o.race == spec.number.to_u8_wrap() and o.phase.starts_with("order-"))
		var $orders = []
		for o in custom {
			label = o.phase.split_on("-").get(1) ?? return Err("Invalid owner-order round")
			nr = U64.from_str(label) ?? return Err("Invalid owner-order round")
			$orders = $orders.append({ round: nr, seat: o.seat, swap: o.index == 1 })
		}
		card_rows = cfg.overrides.keep_if(|o| o.race == spec.number.to_u8_wrap() and o.phase.starts_with("card-"))
		var $card_choices = []
		for row in card_rows {
			label = row.phase.split_on("-").get(1) ?? return Err("Missing in-race decision number")
			number = U64.from_str(label) ?? return Err("Invalid in-race decision number")
			$card_choices = $card_choices.append({ number, seat: row.seat, index: row.index })
		}
		sample = play_financial(rf, frame.seed, 10000, cfg, setup.bets, frame.record, $orders, $card_choices)?
		started = if frame.record and spec.number == 10 and cfg.policies.any(|p| p == FinishAware or p == ProtectLead) {
			log_event(setup.f, "{\"finish_searches\":${sample.searches.to_str()},\"certified\":${sample.certified.to_str()},\"changed\":${sample.changed.to_str()},\"nodes\":${sample.nodes.to_str()}}")
		} else {
			setup.f
		}
		detail = |why| {
			st = sample.state
			partial = { ..started, world: st.world, seed: sample.seed, held: st.held, deck: st.deck, frontier: why }
			if !partial.record {
				partial
			} else {
				positions = st.race.runners.map(|r| "{\"name\":\"${r.horse.name}\",\"position\":${r.pos.to_str()},\"status\":\"${Str.inspect(r.status)}\"}")
				observed = "{\"race\":${spec.number.to_str()},\"result\":\"frontier\",\"round\":${(st.race.round + 1).to_str()},\"positions\":[${Str.join_with(positions, ",")}],\"events\":\"${Str.inspect(sample.trace)}\"}"
				log_event(partial, observed)
			}
		}
		match sample.status {
			Budget => return Ok(detail("Race sampling limit of 10000 events reached"))
			NoCard => return Ok(detail("Deck has no available card"))
			_ => {}
		}
		s = sample.state
		places = Race.placing(s.race)
		winner = if sample.status == RaceWon {
			(places.first() ?? return Err("Missing winner")).horse.name
		} else {
			""
		}
		(q, progress) = race_payments(s, setup.bets, cfg)?
		sampled = { ..started, world: s.world, deck: s.deck, held: s.held, seed: sample.seed, used: setup.f.used.concat(custom).concat(card_rows) }
		settled = finish_payments(sampled, cfg, progress)?
		if !settled.frontier.is_empty() {
			return Ok(settled)
		}
		# Tips were just posted with the other result-dependent payments. Release only.
		end = RaceFinance.complete({ ..s, world: settled.world }, Ledger.amendment([]), FinishTips).map_err(|e| Str.inspect(e))?
		deck = RaceFinance.next_race_deck(end).map_err(|e| Str.inspect(e))?
		f = { ..settled, world: end.world, deck, held: end.held }
		flag = if q.assumed {
			"true"
		} else {
			"false"
		}
		completed = if sample.status == RaceWon {
			"finished"
		} else {
			"all-out"
		}
		if !f.record {
			return Ok(f)
		}
		reported_odds = if q.irrelevant {
			"null"
		} else {
			q.odds.to_str()
		}
		result = "{\"race\":${spec.number.to_str()},\"result\":\"${completed}\",\"entries\":${Str.inspect(ids)},\"winner\":\"${winner}\",\"round\":${(s.race.round + 1).to_str()},\"odds\":${reported_odds},\"odds_assumed\":${flag},\"toto\":${end.world.context.pot.to_str()},\"events\":\"${Str.inspect(sample.trace)}\"}"
		Ok(log_event(f, result))
	}

	cycle : Frame, GameInput.Config, Programme.RaceSpec -> Try(Frame, Str)
	cycle = |frame, cfg, spec| {
		order = turn_order(frame)
		if spec.number == 1 {
			after_plan(frame, cfg, spec, order, [])
		} else {
			world = FinancialRaceEnd.next_race(frame.world).map_err(|e| Str.inspect(e))?
			after_plan({ ..frame, world }, cfg, spec, order, order)
		}
	}

	after_plan : Frame, GameInput.Config, Programme.RaceSpec, List(U8), List(U8) -> Try(Frame, Str)
	after_plan = |frame, cfg, spec, order, remaining| {
		v = register(frame, cfg, spec, order, remaining)?
		next = play_race(v.f, cfg, order, v.entries, spec)?
		first = order.first() ?? return Err("No surviving stable")
		var $end = { ..next, next_seat: (first.to_u64() + 1) % 3 }
		if next.record {
			for seat in order {
				if !Chance.active(next.world.context, seat) {
					$end = log_event($end, "{\"race\":${spec.number.to_str()},\"bankrupt_seat\":${seat.to_str()}}")
				}
			}
		}
		Ok($end)
	}

	final_open : GameInput.Config, Bool -> Try(Frame, Str)
	final_open = |cfg, record| {
		var $f = initial_frame(cfg, record)?
		for race in Programme.schedule.take_first(9) {
			$f = cycle($f, cfg, race)?
			if !$f.frontier.is_empty() {
				return Err($f.frontier)
			}
		}
		world = FinancialRaceEnd.next_race($f.world) ?? return Err("Unsettled race nine")
		Ok({ ..$f, world })
	}

	manage_remaining : Frame, GameInput.Config, List(U8) -> Try(Frame, Str)
	manage_remaining = |frame, cfg, remaining| {
		var $f = frame
		for p in remaining {
			policy = cfg.policies.get(p.to_u64()) ?? return Err("Missing policy")
			$f = managed($f, cfg, p, policy)?
		}
		Ok($f)
	}

	register : Frame, GameInput.Config, Programme.RaceSpec, List(U8), List(U8) -> Try({ f : Frame, entries : List(List(U64)) }, Str)
	register = |frame, cfg, spec, order, remaining| {
		var $f = manage_remaining(frame, cfg, remaining)?
		var $entries = []
		for (i, p) in order.iter().with_index() {
			chosen = select_entries($f, cfg, p, spec, $entries.fold(0.U64, |n, ids| n + ids.len()), order.drop_first(i + 1))?
			$f = chosen.f
			$entries = $entries.append(chosen.ids)
		}
		Ok({ f: $f, entries: $entries })
	}

	assumptions = "bank-only trades, clockwise public management and entries, personal betting before insurance, public per-round owner order with keep-current default, racing evidence profile, illness expires at next scheduled start or cancellation, selected global red invoice priority (2023 priority unverified), Toto strip with all colours in race 10 and historical paid stakes, reinsured claims, star service deducted from prizes, selected pre-start cancellation income rule, no fees before cancellation, net debt and historical Toto liquidation, clockwise rotation among survivors, failed installments unpaid, residual restricted assets returned to the bank, only surviving seats eligible, tied winners split"
	TerminalData : { wealth_sixths : Scoring.Seats, utility_sixths : Scoring.Seats, toto : I64 }
	Outcome : [Terminal(TerminalData), Frontier({ race : U8, reason : Str })]
	Report : { f : Frame, result : Outcome }
	initial_frame : GameInput.Config, Bool -> Try(Frame, Str)
	initial_frame = |cfg, record| {
		if cfg.policies.len() != 3 {
			return Err("Three policies required")
		}
		(seed, i) = Matchups.index(cfg.seed, 180)
		deal = Setup.opening().get(i) ?? return Err("Invalid deal")
		world = Market.opening(deal, cfg.pot) ?? return Err("Invalid opening")
		initial = { world, seed, deal, next_seat: deal.first, deck: Chance.fresh_deck({}), held: [], log: [], used: [], frontier: "", record }
		Ok(initial)
	}

	simulate : GameInput.Config, Bool -> Try(Report, Str)
	simulate = |cfg, record| finish_schedule(initial_frame(cfg, record)?, cfg, WholeCycle, Carry)

	finish_schedule : Frame, GameInput.Config, [WholeCycle, Remaining(List(U8))], [Carry, PerRace(U64)] -> Try(Report, Str)
	finish_schedule = |frame, cfg, phase, seeding| {
		var $f = frame
		for spec in Programme.schedule.keep_if(|r| r.number > frame.world.last_settled.to_i64()) {
			match seeding {
				PerRace(base) => {
					$f = { ..$f, seed: Matchups.race_seed(base, spec.number.to_u64_wrap()) }
				}
				Carry => {}
			}
			result = match phase {
				Remaining(seats) if spec.number == frame.world.context.race.to_i64() => {
					order = turn_order($f)
					if seats.len() > order.len() or order.drop_first(order.len() - seats.len()) != seats {
						return Err("Remaining managers must be a suffix of the current order")
					}
					after_plan($f, cfg, spec, order, seats)
				}
				_ => cycle($f, cfg, spec)
			}
			match result {
				Err(reason) => {
					if reason == "No surviving stable" or reason.starts_with("Payment frontier") {
						return Ok({ f: $f, result: Frontier({ race: spec.number.to_u8_wrap(), reason }) })
					}
					return Err(reason)
				}
				Ok(next) => {
					$f = next
					if turn_order(next).is_empty() {
						return Ok({ f: next, result: Frontier({ race: spec.number.to_u8_wrap(), reason: "No surviving stable for final valuation" }) })
					}
					if !next.frontier.is_empty() {
						return Ok({ f: next, result: Frontier({ race: spec.number.to_u8_wrap(), reason: next.frontier }) })
					}
				}
			}
		}
		if $f.used.len() != cfg.overrides.len() {
			return Err("An action override targets a phase which was never reached")
		}
		scored = FinancialRaceEnd.score($f.world).map_err(|e| Str.inspect(e))?
		Ok({ f: $f, result: Terminal({ wealth_sixths: scored.wealth_sixths, utility_sixths: scored.utility_sixths, toto: $f.world.context.pot }) })
	}

	resume_management : Frame, GameInput.Config, List(U8) -> Try(Outcome, Str)
	resume_management = |f, cfg, remaining| resume_management_seeded(f, cfg, remaining, Carry)

	resume_management_seeded : Frame, GameInput.Config, List(U8), [Carry, PerRace(U64)] -> Try(Outcome, Str)
	resume_management_seeded = |f, cfg, remaining, seeding| {
		if cfg.policies.len() != 3 or f.world.context.race == 0 or f.world.context.race > 10 or f.world.last_settled + 1 != f.world.context.race {
			return Err("Invalid partial management state")
		}
		if f.world.context.race == 1 and !remaining.is_empty() {
			return Err("Opening has no regular management")
		}
		finish_schedule(f, cfg, Remaining(remaining), seeding).map_ok(|v| v.result)
	}

	outcome : GameInput.Config -> Try(Outcome, Str)
	outcome = |cfg| simulate(cfg, False).map_ok(|v| v.result)

	run : Str -> Try(Str, Str)
	run = |text| {
		cfg = GameInput.parse(text)?
		report = simulate(cfg, True)?
		f = report.f
		deal = f.deal
		outside = match cfg.outside {
			Strict => "0"
			Multiplier(n) => n.to_str()
		}

		ps = Str.join_with(cfg.policies.map(GameInput.policy_name), ",")
		header = "\"cancel_income\":\"${GameInput.cancel_name(cfg.cancel_income)}\",\"invoice_order\":\"${GameInput.invoice_name(cfg.invoice_order)}\",\"toto_strip\":\"race-10-all\",\"model\":\"conditional-three-seat-fixed-policy\",\"assumptions\":\"${assumptions}\",\"initial_toto\":${cfg.pot.to_str()},\"unmarked_odds\":${outside},\"policies\":\"${ps}\",\"seed\":${cfg.seed.to_str()},\"opening_deal\":${Str.inspect(deal.horses)},\"first\":${deal.first.to_str()}"
		history = Str.join_with(f.log, ",")
		eliminated = Chance.seats.keep_if(|seat| !Chance.active(f.world.context, seat))
		match report.result {
			Frontier(v) => Ok("{${header},\"status\":\"frontier\",\"race\":${v.race.to_str()},\"reason\":\"${v.reason}\",\"completed_races\":${f.world.last_settled.to_str()},\"history\":[${history}]}")
			Terminal(v) => {
				u = v.utility_sixths
				w = v.wealth_sixths
				Ok("{${header},\"status\":\"sampled-terminal\",\"completed_races\":10,\"eliminated_seats\":${Str.inspect(eliminated)},\"final_toto\":${v.toto.to_str()},\"wealth_sixths\":[${w.p0.to_str()},${w.p1.to_str()},${w.p2.to_str()}],\"utility_sixths\":[${u.p0.to_str()},${u.p1.to_str()},${u.p2.to_str()}],\"history\":[${history}]}")
			}
		}
	}

	expect row_for(1) == Ok([Blue, Black]) and row_for(10) == Ok([Blue, Black, White, Yellow, Red])
	expect rotation(2) == [2, 0, 1]
	expect GameInput.parse("game 0 0 strict\npolicies cash xyz horses").is_err()
	expect GameInput.parse("game 0 0 2\npolicies cash shares horses\nchoose 2 bet 2 0").is_ok()

	check_replay = || {
		cfg = GameInput.parse("game 2023 0 2\npolicies cash shares horses") ?? return False
		visible = simulate(cfg, True) ?? return False
		plain = simulate(cfg, False) ?? return False
		match visible.result {
			Terminal(t) => {
				plain.result == visible.result and plain.f.log.is_empty() and !visible.f.log.is_empty()
					and visible.f.world.last_settled == 10 and visible.f.world == plain.f.world
					and t.utility_sixths.p0 + t.utility_sixths.p1 + t.utility_sixths.p2 == 6
			}
			_ => False
		}
	}
	expect check_replay()
	check_cancelled = || {
		cfg = GameInput.parse("game 17 0 2\npolicies cash cash cash\nchoose 1 entry 0 0\nchoose 1 entry 1 0") ?? return False
		world = Market.opening({ horses: [0, 1, 2], first: 1 }, 0) ?? return False
		frame = { world, seed: 17.U64, deal: { horses: [0, 1, 2], first: 1 }, next_seat: 1, deck: Chance.fresh_deck({}), held: [], log: [], used: [], frontier: "", record: True }
		done = cycle(frame, cfg, Programme.schedule.first() ?? return False) ?? return False
		done.world.wins.all(|w| w.wins == 0) and done.world.last_settled == 1 and done.world.context.players.all(|p| p.cash == 1800) and done.used.len() == 2
	}
	expect check_cancelled()

	check_card_override = || {
		cfg = GameInput.parse("game 2023 0 2\npolicies cash shares horses") ?? return False
		o = { race: 1.U8, phase: "card-2", seat: 1.U8, index: 0.U64 }
		replayed = simulate({ ..cfg, overrides: [o] }, False) ?? return False
		alternative = simulate({ ..cfg, overrides: [{ ..o, index: 1 }] }, False) ?? return False
		replayed.result == (outcome(cfg) ?? return False) and replayed.f.used == [o] and
			alternative.f.used == [{ ..o, index: 1 }] and
				simulate({ ..cfg, overrides: [{ ..o, index: 2 }] }, False).is_err() and
					simulate({ ..cfg, overrides: [{ ..o, seat: 2 }] }, False).is_err()
	}
	expect check_card_override()
	check_sale_override = || {
		cfg = GameInput.parse("game 3 0 2\npolicies cash cash cash\nchoose 1 sale-1 1 1") ?? return False
		f = initial_frame(cfg, False) ?? return False
		c = f.world.context
		players = c.players.map_with_index(
			|p, i| if i == 1 {
				{ ..p, cash: 0, debt: 100000 }
			} else {
				p
			},
		)
		world = { ..f.world, context: { ..c, players, companies: { ..c.companies, trainer: Player(1) } } }
		pending = { world, winner: None, remaining: [{ payer: Player(1), payee: Bank, amount: 2000 }] }
		progress = FinancialRaceEnd.resume(pending) ?? return False
		chosen = finish_payments({ ..f, world }, cfg, progress) ?? return False
		natural = finish_payments({ ..f, world }, { ..cfg, overrides: [] }, progress) ?? return False
		chosen.world.context.companies.trainer == Bank and natural.world.context.companies.trainer == Player(1)
			and chosen.used == cfg.overrides and chosen.frontier.is_empty() and natural.frontier.is_empty()
	}
	expect check_sale_override()

	check_premium_order = || {
		cfg = GameInput.parse("game 0 0 2\npolicies cash cash cash\nchoose 1 bet 0 255\nchoose 1 insurance 0 1") ?? return False
		deal = { horses: [0, 1, 2], first: 0 }
		w = Market.opening(deal, 0) ?? return False
		f = { world: w, seed: 0.U64, deal, next_seat: deal.first, deck: Chance.fresh_deck({}), held: [], log: [], used: [], frontier: "", record: False }
		spec = Programme.schedule.first() ?? return False
		match preparer(f, cfg, [0, 1, 2], [[0], [1], [2]], spec) {
			Err(s) => s.starts_with("Illegal choice index 1 of 1")
			Ok(_) => False
		}
	}
	expect check_premium_order()

	check_resume = || {
		cfg = GameInput.parse("game 2023 0 2\npolicies cash shares horses") ?? return False
		(rng, idx) = Matchups.index(cfg.seed, 180)
		deal = Setup.opening().get(idx) ?? return False
		w = Market.opening(deal, 0) ?? return False
		f = { world: w, seed: rng, deal, next_seat: deal.first, deck: Chance.fresh_deck({}), held: [], log: [], used: [], frontier: "", record: False }
		one = cycle(f, cfg, Programme.schedule.first() ?? return False) ?? return False
		two = FinancialRaceEnd.next_race(one.world) ?? return False
		current = { ..one, world: two }
		order = rotation(Setup.starter(deal, 2) ?? return False)
		resume_management(current, cfg, order) == outcome(cfg)
	}
	expect check_resume()

	cash_is_balanced = |seed| {
		cfg = GameInput.parse("game 0 0 2\npolicies cash shares horses") ?? return False
		(rng, idx) = Matchups.index(seed, 180)
		deal = Setup.opening().get(idx) ?? return False
		w = Market.opening(deal, 0) ?? return False
		var $f = { world: w, seed: rng, deal, next_seat: deal.first, deck: Chance.fresh_deck({}), held: [], log: [], used: [], frontier: "", record: False }
		for spec in Programme.schedule {
			next = cycle($f, cfg, spec) ?? return False
			if !next.frontier.is_empty() {
				return True
			}
			c = next.world.context
			if next.world.bank_delta + c.players.map(|p| p.cash).sum() + c.pot != 6000 {
				return False
			}
			$f = next
		}
		True
	}
	expect [0.U64, 1, 2, 3, 4, 5, 2023].all(cash_is_balanced)

}

# A first registrant can also control cancellation. Seats 1 and 2 can
# supply at most one additional previous winner between them.
expect {
	cfg = GameInput.parse("game 3 0 strict\npolicies protect-lead cash horses") ?? crash "invalid config"
	base = Game.initial_frame(cfg, True) ?? crash "opening"
	w = Market.opening({ horses: [2, 1, 0], first: 0 }, 0) ?? crash "market"
	c = w.context
	wins = w.wins.map(
		|h| {
			..h,
			wins: if [1.U8, 2].contains(h.id) {
				1
			} else {
				0
			},
		},
	)
	ps = c.players.map_with_index(
		|p, i| {
			..p,
			debt: 0,
			cash: if i == 0 {
				150000
			} else {
				10000
			},
		},
	)
	f = { ..base, world: { ..w, context: { ..c, players: ps, race: 10 }, wins, last_settled: 9 } }
	spec = Programme.race_spec(10) ?? crash "programme"
	protect = Game.select_entries(f, cfg, 0, spec, 0, [1, 2]) ?? crash "registration"
	precommitted = { ..cfg, overrides: [{ race: 10, phase: "entry", seat: 0, index: 1 }] }
	override = Game.select_entries(f, precommitted, 0, spec, 0, [1, 2]) ?? crash "override"
	rich_rivals = ps.map_with_index(
		|p, i| {
			..p,
			cash: if i == 0 {
				10000
			} else {
				160000
			},
		},
	)
	behind = { ..f, world: { ..f.world, context: { ..f.world.context, players: rich_rivals } } }
	other_winner = { ..f, world: { ..f.world, wins: wins.map(|h| { ..h, wins: 1 }) } }
	protect.ids.is_empty() and override.ids == [2] and protect.f.log.any(|e| e.contains("certified_cancellation")) and
		Game.entry_win(behind, 0, spec, 0, [1, 2], 1, InterestAndCoupons) == Ok(False) and
			Game.entry_win(other_winner, 0, spec, 0, [1, 2], 1, InterestAndCoupons) == Ok(False) and
				Game.entry_win(f, 0, spec, 2, [], 1, InterestAndCoupons) == Ok(False)
}

# Seat 2 cannot pay interest after race eight. The next two races exercise
# surviving managers, rotation, final registration and paid racing in turn.
after_bankruptcy = || {
	cfg = GameInput.parse("game 2023 0 strict\npolicies cash cash cash") ?? return False
	frame = Game.initial_frame(cfg, True) ?? return False
	w = Market.opening({ horses: [0, 1, 2], first: 2 }, 0) ?? return False
	sold = Market.act(w, 2, [], Sell(2)) ?? return False
	base = sold.world
	c = base.context
	players = c.players.map_with_index(
		|p, i| if i == 2 {
			{ ..p, cash: 0, debt: 100000 }
		} else {
			{ ..p, cash: 60000, debt: 0 }
		},
	)
	# Both survivor horses are earlier winners. Neither can enter races 8 or 9.
	wins = base.wins.map(
		|v| if v.id < 2 {
			{ ..v, wins: 1 }
		} else {
			v
		},
	)
	horses = c.horses.map(
		|h| if h.id < 2 {
			{ ..h, value: 4000 }
		} else {
			h
		},
	)
	f = { ..frame, next_seat: 2, world: { ..base, context: { ..c, players, horses, race: 7 }, last_settled: 7, wins } }
	eight = Game.cycle(f, cfg, Programme.race_spec(8) ?? return False) ?? return False
	if Game.turn_order(eight) != [0, 1] {
		return False
	}
	nine = Game.cycle(eight, cfg, Programme.race_spec(9) ?? return False) ?? return False
	if Game.turn_order(nine) != [1, 0] {
		return False
	}
	ten = Game.cycle(nine, cfg, Programme.race_spec(10) ?? return False) ?? return False
	scored = FinancialRaceEnd.score(ten.world) ?? return False
	later = ten.log.drop_first(eight.log.len())
	scored.utility_sixths.p2 == 0 and scored.utility_sixths.p0 + scored.utility_sixths.p1 == 6 and
		!later.any(|row| row.contains("\"seat\":2")) and later.any(|row| row.contains("\"result\":\"finished\""))
}
expect after_bankruptcy()

# Checklist seats without a classic-horse purchase follow the Shares rule.
# Seat 1 buys after seat 0 already owns the first two share lots.
checklist_shares = || {
	opening = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? return False
	c = opening.context
	players = c.players.map(|p| { ..p, cash: 20000, debt: 0 })
	buy = |world, seat| {
		ph = Market.phase(world, seat, []) ?? return Err("phase")
		legal = Economy.legal(ph)
		i = Game.management_choice(world, seat, 0, ph, Checklist, legal)?
		action = legal.get(i - 1) ?? return Err("pass")
		match action {
			Buy(slot) if (ph.assets.get(slot) ?? return Err("slot")).kind == Share => Market.act(world, seat, [], action).map_ok(|r| r.world).map_err(|_| "act")
			_ => Err("not a share")
		}
	}
	once = buy({ ..opening, context: { ..c, players, race: 9 } }, 0) ?? return False
	twice = buy(once, 0) ?? return False
	after = buy(twice, 1) ?? return False
	after.context.players.map(|p| p.shares) == [2, 1, 0]
}
expect checklist_shares()

ManagementTurn : { world : Market.World, seat : U8, order_pos : U64 }

# Every management turn of one self-played game, at the start of the turn.
management_turns : Str -> Try(List(ManagementTurn), Str)
management_turns = |profile| {
	cfg = GameInput.parse(profile)?
	var $f = Game.initial_frame(cfg, False)?
	var $turns = []
	for spec in Programme.schedule {
		order = Game.turn_order($f)
		if spec.number > 1 {
			world = FinancialRaceEnd.next_race($f.world).map_err(|e| Str.inspect(e))?
			$f = { ..$f, world }
			for (i, p) in order.iter().with_index() {
				$turns = $turns.append({ world: $f.world, seat: p, order_pos: i })
				$f = Game.managed($f, cfg, p, cfg.policies.get(p.to_u64()) ?? return Err("Missing policy"))?
			}
		}
		match Game.after_plan($f, cfg, spec, order, []) {
			Ok(next) => {
				$f = next
			}
			Err(reason) => return if reason == "No surviving stable" or reason.starts_with("Payment frontier") {
				Ok($turns)
			} else {
				Err(reason)
			}
		}
		if !$f.frontier.is_empty() or Game.turn_order($f).is_empty() {
			return Ok($turns)
		}
	}
	Ok($turns)
}

# The actions a management policy takes in one turn, stage by stage.
policy_actions : ManagementTurn, (Market.World, Economy.Phase, List(Economy.Action) -> Try(U64, Str)) -> Try(List(Economy.Action), Str)
policy_actions = |turn, choose| {
	var $world = turn.world
	var $used = []
	var $actions = []
	for _ in [1, 2] {
		phase = Market.phase($world, turn.seat, $used) ?? return Err("Invalid management inventory")
		legal = Economy.legal(phase)
		i = choose($world, phase, legal)?
		if i == 0 {
			break
		}
		a = legal.get(i - 1) ?? return Err("Invalid action")
		next = Market.act($world, turn.seat, $used, a) ?? return Err("Rejected trade")
		$world = next.world
		$used = next.used
		$actions = $actions.append(a)
	}
	Ok($actions)
}

checklist_actions = |turn| policy_actions(turn, |w, ph, legal| Game.management_choice(w, turn.seat, turn.order_pos, ph, Checklist, legal))

# The checklist macro is checklist's own plan, which is its first action then
# S; every macro plan is one of Economy.unique's distinct successors; no
# macro but pass and checklist (which may pass) ends where passing does; and
# company buys the Trainer or the Stable, while borrow_company borrows and then
# buys one of them, only where borrow_h does not apply.
macro_checks : Str -> Bool
macro_checks = |policies| {
	for seed in (0.U64).until(50) {
		turns = management_turns("game ${seed.to_str()} 0 strict\npolicies ${policies}") ?? return False
		for turn in turns {
			phase = Market.phase(turn.world, turn.seat, []) ?? return False
			plans = Macros.plans(turn.world, turn.seat, phase, SolverRules.horse_order) ?? return False
			expected = checklist_actions(turn) ?? return False
			if plans.find_first(|m| m.name == "checklist").map_ok(|m| m.actions) != Ok(expected) {
				return False
			}
			then_second = match expected {
				[] => True
				[a, .. as rest] => {
					next = Market.act(turn.world, turn.seat, [], a) ?? return False
					after = Market.phase(next.world, turn.seat, next.used) ?? return False
					Macros.second(next.world, turn.seat, after, SolverRules.horse_order).map_ok(|b| [b]).ok_or([]) == rest
				}
			}
			distinct = Economy.unique(phase, True).map(|q| { ..q.result, used: [] })
			ending = |m| {
				var $ph = phase
				for a in m.actions {
					$ph = Economy.apply($ph, a)?
				}
				Ok({ ..$ph, used: [] })
			}
			legal = plans.all(|m| ending(m).map_ok(|end| distinct.contains(end)) == Ok(True))
			passing = { ..phase, used: [] }
			idle = plans.any(|m| m.name != "pass" and m.name != "checklist" and ending(m) == Ok(passing))
			plan = |name| plans.find_first(|m| m.name == name).map_ok(|m| m.actions)
			buys_company = |a| match a {
				Buy(slot) => Macros.asset_is(phase, slot, |x| [Company(Trainer), Company(Stable)].contains(x.kind))
				_ => False
			}
			company = match plan("company") {
				Ok([a, ..]) => buys_company(a)
				Ok(_) => False
				Err(_) => True
			}
			borrow_company = match plan("borrow_company") {
				Ok([Borrow, b]) => buys_company(b) and plan("borrow_h").is_err()
				Ok(_) => False
				Err(_) => True
			}
			if !then_second or !legal or idle or !company or !borrow_company {
				return False
			}
		}
	}
	True
}
expect macro_checks("checklist checklist checklist")
expect macro_checks("horses horses horses")

# Playing any macro stage by stage through SolverPolicy reproduces its plan,
# falling back to checklist where it does not apply; the solver policy plays
# the first applicable macro that SolverRules chooses, else checklist.
solver_policy_checks = || {
	for seed in (0.U64).until(3) {
		turns = management_turns("game ${seed.to_str()} 0 strict\npolicies solver checklist horses") ?? return False
		for turn in turns {
			phase = Market.phase(turn.world, turn.seat, []) ?? return False
			plans = Macros.plans(turn.world, turn.seat, phase, SolverRules.horse_order) ?? return False
			plan = |name| plans.find_first(|m| m.name == name).map_ok(|m| m.actions)
			checklist = plan("checklist") ?? return False
			for name in Macros.names {
				played = policy_actions(turn, |w, ph, legal| SolverPolicy.follow(w, turn.seat, ph, legal, [name], SolverRules.horse_order)) ?? return False
				if played != plan(name).ok_or(checklist) {
					return False
				}
			}
			chosen = SolverRules.choose(turn.world, turn.seat, turn.order_pos) ?? return False
			expected = chosen.find_first(|name| plan(name).is_ok()).map_ok(|name| plan(name).ok_or(checklist)).ok_or(checklist)
			if policy_actions(turn, |w, ph, legal| Game.management_choice(w, turn.seat, turn.order_pos, ph, Solver, legal)) != Ok(expected) {
				return False
			}
		}
	}
	True
}
expect solver_policy_checks()
