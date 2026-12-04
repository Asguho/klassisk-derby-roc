import Betting
import Chance
import Economy
import FinancialRaceEnd
import FinancialReplay
import FinishPolicy
import Game
import GameInput
import Ledger
import Market
import Matchups
import Programme
import Race
import RaceFinance
import TournamentSettlement

# A suspended decision retains the actual public state and current deck posterior.
# The gameplay seed is used only while revealing the played prefix.
TrainingPlay := {}.{
	Action : [PassManagement, ManageAsset(Economy.Action), Register(List(U64)), AssignStar(U64), Wager(Betting.Bet), Insurance(Bool), RaceAction(RaceFinance.Action), ForcedSale(U64)]
	Menu : { seat : U8, phase : Str, actions : List(Action) }
	Phase : [Management(U64, List(Economy.Category)), Entries(U64), ChargeEntries(U64), Jockey(U64), Bets(U64), Cover(U64), Running, Payments(FinancialRaceEnd.Progress), Boundary]
	Finish : [Played(Str, U64, I64), Cancelled, Abandoned(U64)]
	RaceResult : { race : U8, result : Finish, toto : I64 }
	History : [Unrecorded, Recaps(List(RaceResult))]
	State : { history : History, f : Game.Frame, spec : Programme.RaceSpec, order : List(U8), entries : List(List(U64)), runners : List(Race.Runner), bets : List(FinancialRaceEnd.Bet), live : [NoLive, Live(RaceFinance.State)], phase : Phase, card_number : U64, sale_number : U64, steps : U64 }
	Event : [Decision(State, Menu), Ended(State, Game.Outcome)]
	Transition : [Choose(Menu), Continue(State), End(Game.Outcome)]
	open : Game.Frame -> Try(State, Str)
	open = |f| {
		spec = Programme.race_spec(f.world.context.race.to_i64()) ?? return Err("Missing programme")
		Ok({
			f,
			history: Recaps([]),
			spec,
			order: Game.turn_order(f),
			entries: [],
			runners: [],
			bets: [],
			live: NoLive,
			phase: if spec.number == 1 {
				Entries(0)
			} else {
				Management(0, [])
			},
			card_number: 0,
			sale_number: 0,
			steps: 0,
		})
	}
	start : GameInput.Config -> Try(State, Str)
	start = |cfg| open(Game.initial_frame(cfg, False)?)
	colors : State -> List(Chance.Color)
	colors = |s| [Blue, Black, White, Yellow, Red].keep_if(|c| s.runners.any(|r| r.horse.color == c))
	seat_at = |s, i| s.order.get(i).map_err(|_| "Missing acting stable")
	entries_at = |s, i| s.entries.get(i).map_err(|_| "Missing registered stable")
	with_live = |s, r| { ..s, f: { ..s.f, world: r.world, deck: r.deck, held: r.held }, live: Live(r), runners: r.race.runners }
	menu = |seat, phase, actions| Ok(Choose({ seat, phase, actions }))
	change_world = |s, w| { ..s, f: { ..s.f, world: w } }
	frontier = |s, reason| End(Frontier({ race: s.f.world.context.race, reason }))

	# Append only after every payment and forced sale for this race is settled.
	# A final price of zero is a real losing payout; an abandoned or cancelled
	# race has no winner or winner price.
	settled_history : State, I64, GameInput.Config -> Try(History, Str)
	settled_history = |s, pot, cfg| {
		rows = match s.history {
			Unrecorded => return Ok(Unrecorded)
			Recaps(r) => r
		}
		result = match s.live {
			NoLive => Cancelled
			Live(r) => match r.race.phase {
				Won => {
					first = Race.placing(r.race).first() ?? return Err("Settled race has no winner")
					quote = TournamentSettlement.quote(r.race, cfg.outside)?
					Played(first.horse.name, r.race.round + 1, quote.odds)
				}
				Abandoned => Abandoned(r.race.round + 1)
				_ => return Err("Settled race is still running")
			}
		}
		Ok(Recaps(rows.append({ race: s.f.world.context.race, result, toto: pot })))
	}

	transition : State, GameInput.Config -> Try(Transition, Str)
	transition = |s, cfg| {
		f = s.f
		match s.phase {
			Management(i, used) => {
				if i >= s.order.len() {
					return Ok(Continue({ ..s, phase: Entries(0) }))
				}
				p = seat_at(s, i)?
				ph = Market.phase(f.world, p, used) ?? return Err("Invalid market")
				menu(
					p,
					if used.is_empty() {
						"manage1"
					} else {
						"manage2"
					},
					Economy.legal(ph).map(|a| ManageAsset(a)).prepend(PassManagement),
				)
			}
			Entries(i) => {
				if i == s.order.len() {
					if s.entries.join_map(|xs| xs).len() < 2 {
						cleared = Game.clear_cancelled(f)?
						pay = FinancialRaceEnd.cancel(cleared.world, cfg.cancel_income).map_err(|e| Str.inspect(e))?
						return Ok(Continue({ ..s, f: cleared, phase: Payments(pay) }))
					}
					return Ok(Continue({ ..s, phase: ChargeEntries(0) }))
				}
				p = seat_at(s, i)?
				menu(p, "entry", Game.entry_options(f, p, s.spec)?.map(|xs| Register(xs)))
			}
			ChargeEntries(i) => {
				if i == s.order.len() {
					return Ok(Continue({ ..s, phase: Bets(0) }))
				}
				p = seat_at(s, i)?
				ids = entries_at(s, i)?
				match Game.entry_charge(f.world, s.spec, p, ids.len()) {
					Ok(w) => Ok(Continue({ ..change_world(s, w), phase: Jockey(i) }))
					Err(reason) => Ok(frontier(s, reason))
				}
			}
			Jockey(i) => {
				p = seat_at(s, i)?
				ids = entries_at(s, i)?
				n = if f.world.lots.any(|l| l.asset.kind == Jockey and l.owner == Player(p)) {
					ids.len() + 1
				} else {
					1
				}
				menu(p, "jockey", (0.U64).until(n).map(|k| AssignStar(k)).collect())
			}
			Bets(i) => {
				if i == s.order.len() {
					return Ok(Continue({ ..s, phase: Cover(0) }))
				}
				p = seat_at(s, i)?
				actor = f.world.context.players.get(p.to_u64()) ?? return Err("Missing bettor")
				menu(p, "bet", Betting.legal(colors(s).len().to_i64_wrap(), actor.cash).map(|b| Wager(b)))
			}
			Cover(i) => {
				if i == s.order.len() {
					race = Race.start(s.runners) ?? return Err("Invalid starting lineup")
					r = RaceFinance.start(race, f.world, f.deck, f.held, Game.configured_rules(cfg)).map_err(|e| Str.inspect(e))?
					return Ok(Continue({ ..with_live(s, r), phase: Running }))
				}
				p = seat_at(s, i)?
				person = f.world.context.players.get(p.to_u64()) ?? return Err("Missing insured seat")
				options = if person.cash >= 500 or f.world.context.companies.insurer == Player(p) {
					[Insurance(False), Insurance(True)]
				} else {
					[Insurance(False)]
				}
				menu(p, "insurance", options)
			}
			Running => {
				r = match s.live {
					Live(v) => v
					NoLive => return Err("Missing active race")
				}
				if r.pending == Idle and (r.race.phase == Won or r.race.phase == Abandoned) {
					(_, pay) = Game.race_payments(r, s.bets, cfg)?
					return Ok(Continue({ ..s, phase: Payments(pay) }))
				}
				if s.steps >= 10000 {
					return Ok(frontier(s, "Race sampling limit of 10000 events reached"))
				}
				if r.pending == Idle and r.race.phase == Turn {
					return Ok(Continue({ ..with_live(s, RaceFinance.step(r)), steps: s.steps + 1 }))
				}
				outcomes = RaceFinance.outcomes(r)
				if !outcomes.is_empty() {
					deck = if r.race.phase == Red {
						r.deck
					} else {
						r.race.galop
					}
					(seed, card) = Matchups.pick(deck, f.seed)
					after = RaceFinance.apply_card(r, card).map_err(|e| Str.inspect(e))?
					advanced = with_live(s, after)
					return Ok(Continue({ ..advanced, f: { ..advanced.f, seed }, steps: s.steps + 1 }))
				}
				if r.pending == Idle and r.race.phase != DecideFall(Stretch) and r.race.phase != DecideFall(Field) {
					return Ok(frontier(s, "Deck has no available card"))
				}
				p = RaceFinance.actor(r).map_err(|e| Str.inspect(e))?
				phase = if r.pending == ChooseOrder(p) {
					"order-${(r.race.round + 1).to_str()}"
				} else {
					"card-${(s.card_number + 1).to_str()}"
				}
				menu(p, phase, RaceFinance.choices(r).map_err(|e| Str.inspect(e))?.map(|act| RaceAction(act)))
			}
			Payments(progress) => match progress {
				NeedSale(p, _, pending) => {
					if s.f.world != pending.world {
						return Ok(Continue(change_world(s, pending.world)))
					}
					slots = Market.forced_sales(pending.world, p).map_err(|e| Str.inspect(e))?
					menu(p, "sale-${(s.sale_number + 1).to_str()}", slots.map(|slot| ForcedSale(slot)))
				}
				Complete(w) => {
					var $f = { ..f, world: w }
					match s.live {
						NoLive => {}
						Live(r) => {
							done = RaceFinance.complete({ ..r, world: w }, Ledger.amendment([]), FinishTips).map_err(|e| Str.inspect(e))?
							deck = RaceFinance.next_race_deck(done).map_err(|e| Str.inspect(e))?
							$f = { ..$f, deck, held: done.held }
						}
					}
					first = s.order.first() ?? return Err("Missing rotating stable")
					history = settled_history(s, w.context.pot, cfg)?
					Ok(Continue({ ..s, history, f: { ..$f, next_seat: (first.to_u64() + 1) % 3 }, phase: Boundary, live: NoLive }))
				}
			}
			Boundary => {
				if Game.turn_order(f).is_empty() {
					return Ok(frontier(s, "No surviving stable for final valuation"))
				}
				if f.world.last_settled == 10 {
					v = FinancialRaceEnd.score(f.world).map_err(|e| Str.inspect(e))?
					return Ok(End(Terminal({ wealth_sixths: v.wealth_sixths, utility_sixths: v.utility_sixths, toto: f.world.context.pot })))
				}
				w = FinancialRaceEnd.next_race(f.world).map_err(|e| Str.inspect(e))?
				opened = open({ ..f, world: w })?
				Ok(Continue({ ..opened, history: s.history }))
			}
		}
	}

	apply : State, Menu, U64 -> Try(State, Str)
	apply = |s, m, index| {
		act = m.actions.get(index) ?? return Err("Action ${index.to_str()} is outside the ${m.actions.len().to_str()} legal actions at ${m.phase}")
		f = s.f
		p = m.seat
		match (s.phase, act) {
			(Management(i, _), PassManagement) => Ok({ ..s, phase: Management(i + 1, []) })
			(Management(i, used), ManageAsset(a)) => {
				done = Market.act(f.world, p, used, a).map_err(|e| Str.inspect(e))?
				phase = if done.used.len() == 2 {
					Management(i + 1, [])
				} else {
					Management(i, done.used)
				}
				Ok({ ..change_world(s, done.world), phase })
			}
			(Entries(i), Register(ids)) => Ok({ ..s, entries: s.entries.append(ids), phase: Entries(i + 1) })
			(Jockey(i), AssignStar(index_)) => {
				rs = Game.runners(f, entries_at(s, i)?, s.spec)?
				Ok({ ..s, runners: s.runners.concat(rs.map_with_index(|r, k| { ..r, star: k + 1 == index_ })), phase: ChargeEntries(i + 1) })
			}
			(Bets(i), Wager(b)) => {
				c = colors(s)
				w = Game.charge(f.world, Chance.transfer(Player(p), Bank, b.total))?
				var $bets = s.bets
				for (k, dest) in b.chips.iter().with_index() {
					if dest >= 0 {
						color = c.get(dest.to_u64_wrap()) ?? return Err("Invalid horse color")
						amount = [100.I64, 200, 500, 1000].get(k) ?? return Err("Invalid marker")
						$bets = $bets.append({ seat: p, color, amount })
					}
				}
				Ok({ ..change_world(s, w), bets: $bets, phase: Bets(i + 1) })
			}
			(Cover(i), Insurance(take)) => {
				if !take {
					return Ok({ ..s, phase: Cover(i + 1) })
				}
				fee = Ledger.premium(p, f.world.context.companies.insurer).map_err(|e| Str.inspect(e))?
				w = Game.charge(f.world, fee)?
				person = w.context.players.get(p.to_u64()) ?? return Err("Missing seat")
				ps = w.context.players.set(p.to_u64(), { ..person, insured: True }) ?? return Err("Missing seat")
				Ok({ ..change_world(s, { ..w, context: { ..w.context, players: ps } }), phase: Cover(i + 1) })
			}
			(Running, RaceAction(a)) => {
				r = match s.live {
					Live(v) => v
					NoLive => return Err("Missing race")
				}
				done = RaceFinance.apply_choice(r, a).map_err(|e| Str.inspect(e))?
				count = if r.pending == ChooseOrder(p) {
					s.card_number
				} else {
					s.card_number + 1
				}
				Ok({ ..with_live(s, done), steps: s.steps + 1, card_number: count })
			}
			(Payments(prog), ForcedSale(slot)) => {
				progress = FinancialRaceEnd.sell(prog, slot).map_err(|e| Str.inspect(e))?
				Ok({ ..s, phase: Payments(progress), sale_number: s.sale_number + 1 })
			}
			_ => Err("The action does not match the current phase")
		}
	}

	policy_id : State, Menu, GameInput.Config -> Try(U64, Str)
	policy_id = |s, m, cfg| {
		if m.actions.len() == 1 {
			return Ok(0)
		}
		p = m.seat
		policy = cfg.policies.get(p.to_u64()) ?? return Err("Missing policy")
		match s.phase {
			Management(i, used) => {
				ph = Market.phase(s.f.world, p, used) ?? return Err("Invalid market")
				Game.management_choice(s.f.world, p, i, ph, policy, Economy.legal(ph))
			}
			Entries(i) => {
				prior = s.entries.fold(0.U64, |n, x| n + x.len())
				choice = Game.select_entries(s.f, cfg, p, s.spec, prior, s.order.drop_first(i + 1))?
				m.actions.find_first_index(|a| a == Register(choice.ids)).map_err(|_| "Missing policy registration")
			}
			Jockey(i) => {
				own = Game.runners(s.f, entries_at(s, i)?, s.spec)?
				var $after = []
				var $owners = []
				for (j, q) in s.order.iter().with_index() {
					ids = entries_at(s, j)?
					$owners = $owners.concat(List.repeat(q, ids.len()))
					if j > i {
						$after = $after.concat(Game.runners(s.f, ids, s.spec)?)
					}
				}
				Game.best_star(s.runners, own, $after, $owners, Matchups.mix(s.f.seed.bitwise_xor(0x57A2_0000_0000_0000 + s.spec.number.to_u64_wrap())))
			}
			Bets(_) => Game.bet_default(s.f, cfg, p, s.spec, s.runners, colors(s), s.bets)
			Cover(i) => Ok(Game.insure_default(s.f.world, p, !(entries_at(s, i)?).is_empty()))
			Payments(_) => Ok(0)
			Running => {
				r = match s.live {
					Live(v) => v
					NoLive => return Err("Missing race")
				}
				moves = RaceFinance.choices(r).map_err(|e| Str.inspect(e))?
				base = FinancialReplay.choose(Game.financial_policies(cfg).get(p.to_u64()) ?? return Err("Missing policy"), r, p, moves)?
				chosen = if s.spec.number == 10 and (policy == FinishAware or policy == ProtectLead) {
					row = Game.row_for(10)?
					FinishPolicy.choose(r, moves, base, |end| TournamentSettlement.payoff(end, s.bets, row, cfg)).action
				} else {
					base
				}
				m.actions.find_first_index(|a| a == RaceAction(chosen)).map_err(|_| "Missing policy action")
			}
			_ => Err("No policy at a forced transition")
		}
	}

	next : State, GameInput.Config -> Try(Event, Str)
	next = |s, cfg| {
		var $s = s
		while True {
			match transition($s, cfg)? {
				Continue(a) => {
					$s = a
				}
				End(v) => return Ok(Ended($s, v))
				Choose(m) => {
					if m.actions.is_empty() {
						return Err("No action at ${m.phase}")
					}
					override = cfg.overrides.find_first(|o| o.seat == m.seat and o.phase == m.phase and o.race == $s.f.world.context.race)
					match override {
						Ok(o) => {
							f = $s.f
							$s = apply({ ..$s, f: { ..f, used: f.used.append(o) } }, m, o.index)?
						}
						Err(_) if m.actions.len() == 1 => {
							$s = apply($s, m, 0)?
						}
						Err(_) => return Ok(Decision($s, m))
					}
				}
			}
		}
	}

	continuation : State, Menu, U64, U64, GameInput.Config -> Try(Game.Outcome, Str)
	continuation = |s, m, index, seed, profile| {
		cfg = { ..profile, seed, overrides: [] }
		var $state = apply({ ..s, history: Unrecorded, f: { ..s.f, seed, used: [], log: [], record: False } }, m, index)?
		while True {
			if $state.phase == Boundary and $state.f.world.last_settled < 10 and !Game.turn_order($state.f).is_empty() {
				return Game.finish_schedule($state.f, cfg, WholeCycle, Carry).map_ok(|v| v.result)
			}
			match transition($state, cfg)? {
				Continue(after) => {
					$state = after
				}
				End(v) => return Ok(v)
				Choose(menu_) => {
					$state = apply($state, menu_, policy_id($state, menu_, cfg)?)?
				}
			}
		}
	}
}
