import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Market
import engine.Matchups
import engine.Plans
import engine.TournamentSettlement
import engine.TrainingPlay
import bi.Advisor
import LiveTable
import TrainingView

# One game for a person at seat 0 against two computer seats. The computer
# seats manage with the backward-induction models and follow the checklist
# everywhere else (the setting the models were trained in). Every decision of
# seat 0 is scored with BI win chances before it is taken, and the scores are
# kept so the game can be reviewed afterwards.
PlaySession := {}.{
	human : U8
	human = 0

	## Seat 0's win chance for every option at a decision, from one estimator.
	## `refined` lists the options re-scored on fresh streams (empty when every option has full samples).
	Advice : { values : List(F64), method : Str, samples : U64, best : U64, checklist : U64, refined : List(U64) }
	Review : { race : U8, phase : Str, labels : List(Str), chosen : U64, advice : Advice }
	Logged : { race : U8, seat : U8, phase : Str, label : Str }
	Now : [Waiting(TrainingPlay.Menu, Advice), Over(Game.Outcome)]
	Session : { seed : U64, cfg : GameInput.Config, choices : List(U64), state : TrainingPlay.State, now : Now, reviews : List(Review), log : List(Logged) }

	## Simulated races shared by all options of a non-management decision.
	rollout_budget : U64
	rollout_budget = 3072

	argmax : List(F64) -> U64
	argmax = |values| {
		var $best = 0.U64
		for (i, v) in values.iter().with_index() {
			if v > (values.get($best) ?? v) {
				$best = i
			}
		}
		$best
	}

	own : List(F64), U8 -> F64
	own = |v, seat| v.get(seat.to_u64()) ?? 0

	managers_after : TrainingPlay.State, U64 -> List(U8)
	managers_after = |s, i| s.order.drop_first(i + 1)

	# The best end-of-turn value for `seat` among every way to finish the turn from `world`.
	finish_turn : Advisor.Models, TrainingPlay.State, U64, Market.World, U8, List(Economy.Category) -> Try(F64, Str)
	finish_turn = |models, s, i, world, seat, used| {
		rest = managers_after(s, i)
		var $top = 0.F64
		for plan in Plans.canonical(world, seat, used)? {
			$top = $top.max(own(Advisor.value(models, plan.world, s.order, rest)?, seat))
		}
		Ok($top)
	}

	## Model values of every menu option of a management decision, for `seat`.
	management_values : Advisor.Models, TrainingPlay.State, TrainingPlay.Menu -> Try(List(F64), Str)
	management_values = |models, s, m| {
		(i, used) = match s.phase {
			Management(k, u) => (k, u)
			_ => return Err("Not a management decision")
		}
		seat = m.seat
		var $out = []
		for option in m.actions {
			v = match option {
				PassManagement => own(Advisor.value(models, s.f.world, s.order, managers_after(s, i))?, seat)
				ManageAsset(a) => {
					done = Market.act(s.f.world, seat, used, a).map_err(|e| Str.inspect(e))?
					if done.used.len() == 2 {
						own(Advisor.value(models, done.world, s.order, managers_after(s, i))?, seat)
					} else {
						finish_turn(models, s, i, done.world, seat, done.used)?
					}
				}
				_ => return Err("Not a management action")
			}
			$out = $out.append(v)
		}
		Ok($out)
	}

	# Play the rest of the race with the default rules, then read `seat`'s win
	# chance at the start of the next race (or the final result after race 10).
	finish_race : Advisor.Models, GameInput.Config, TrainingPlay.State, U8 -> Try(F64, Str)
	finish_race = |models, cfg, start, seat| {
		var $s = start
		while True {
			match TrainingPlay.transition($s, cfg)? {
				Continue(after) => {
					if $s.phase == Boundary {
						return Ok(own(Advisor.value(models, after.f.world, after.order, after.order)?, seat))
					}
					$s = after
				}
				End(Terminal(t)) => return Ok(TournamentSettlement.value_at(t.utility_sixths, seat).to_f64() / 6)
				End(Frontier(_)) => return Ok(0)
				Choose(m) => {
					$s = TrainingPlay.apply($s, m, TrainingPlay.policy_id($s, m, cfg)?)?
				}
			}
		}
	}

	## The options `ids` replayed over the same `samples` race streams; `salt` picks the streams.
	rollout_values : Advisor.Models, GameInput.Config, TrainingPlay.State, TrainingPlay.Menu, List(U64), U64, U64 -> Try(List(F64), Str)
	rollout_values = |models, cfg, s, m, ids, samples, salt| {
		quiet = { ..s, history: Unrecorded, f: { ..s.f, used: [], log: [], record: False } }
		base = Matchups.mix(s.f.seed.bitwise_xor(0xAD71_CE00 + s.steps + salt * 0x1_0000_0000))
		var $sums = List.repeat(0.F64, ids.len())
		for k in (0.U64).until(samples) {
			stream = Matchups.race_seed(base, k)
			for (slot, j) in ids.iter().with_index() {
				after = TrainingPlay.apply({ ..quiet, f: { ..quiet.f, seed: stream } }, m, j)?
				v = finish_race(models, cfg, after, m.seat)?
				$sums = $sums.update(slot, |x| x + v) ?? $sums
			}
		}
		Ok($sums.map(|x| x / samples.to_f64()))
	}

	# Race-10 races cost about ten times more (star placement and final scoring).
	budget_for : TrainingPlay.State, U64 -> U64
	budget_for = |s, amount| if s.f.world.context.race == 10 { amount // 4 } else { amount }

	## Samples for re-scoring a shortlist on fresh streams.
	refine_samples : TrainingPlay.State -> U64
	refine_samples = |s| refine_samples_at(s.f.world.context.race)

	refine_samples_at : U8 -> U64
	refine_samples_at = |race| if race == 10 { 64 } else { 256 }

	shortlist_size : U64
	shortlist_size = 8

	# Overwrite `ids` in `values` with their re-scored values on the refining streams.
	refine : Advisor.Models, GameInput.Config, TrainingPlay.State, TrainingPlay.Menu, List(F64), List(U64) -> Try(List(F64), Str)
	refine = |models, cfg, s, m, values, ids| {
		fresh = rollout_values(models, cfg, s, m, ids, refine_samples(s), 1)?
		var $out = values
		for (slot, id) in ids.iter().with_index() {
			$out = $out.set(id, fresh.get(slot) ?? 0) ?? $out
		}
		Ok($out)
	}

	advise : Advisor.Models, GameInput.Config, TrainingPlay.State, TrainingPlay.Menu -> Try(Advice, Str)
	advise = |models, cfg, s, m| {
		checklist = TrainingPlay.policy_id(s, m, cfg)?
		match s.phase {
			Management(_, _) => {
				values = management_values(models, s, m)?
				Ok({ values, method: "model", samples: 0, best: argmax(values), checklist, refined: [] })
			}
			_ => {
				all = (0.U64).until(m.actions.len()).collect()
				n = (budget_for(s, rollout_budget) // m.actions.len()).max(4).min(256)
				screened = rollout_values(models, cfg, s, m, all, n, 0)?
				if n >= refine_samples(s) {
					return Ok({ values: screened, method: "races", samples: n, best: argmax(screened), checklist, refined: [] })
				}
				# With few samples per option the top of a long list is mostly luck, so the
				# best few and the checklist pick are re-scored on fresh streams and the
				# best is chosen among them only.
				top = all.sort_with(|a, b| if (screened.get(a) ?? 0) > (screened.get(b) ?? 0) { Before } else if (screened.get(a) ?? 0) < (screened.get(b) ?? 0) { After } else { Same }).take_first(shortlist_size)
				ids = if top.contains(checklist) { top } else { top.append(checklist) }
				values = refine(models, cfg, s, m, screened, ids)?
				best = ids.fold(checklist, |b, id| if (values.get(id) ?? 0) > (values.get(b) ?? 0) { id } else { b })
				Ok({ values, method: "races", samples: n, best, checklist, refined: ids })
			}
		}
	}

	## A computer seat's choice: BI for management, the checklist otherwise.
	bot_choice : Advisor.Models, GameInput.Config, TrainingPlay.State, TrainingPlay.Menu -> Try(U64, Str)
	bot_choice = |models, cfg, s, m| match s.phase {
		Management(_, _) => Ok(argmax(management_values(models, s, m)?))
		_ => TrainingPlay.policy_id(s, m, cfg)
	}

	logged : TrainingPlay.State, TrainingPlay.Menu, U64 -> Logged
	logged = |s, m, index| {
		label = TrainingView.labels(s, m).get(index) ?? "?"
		{ race: s.f.world.context.race, seat: m.seat, phase: m.phase, label }
	}

	# Run the computer seats until seat 0 must decide or the game ends.
	# `advice` is False while replaying, where the old reviews are kept.
	advance : Advisor.Models, Session, Bool -> Try(Session, Str)
	advance = |models, session, advice| {
		var $state = session.state
		var $log = session.log
		while True {
			match TrainingPlay.next($state, session.cfg)? {
				Ended(s, outcome) => return Ok({ ..session, state: s, log: $log, now: Over(outcome) })
				Decision(s, m) => {
					if m.seat == human {
						a = if advice {
							advise(models, session.cfg, s, m)?
						} else {
							{ values: [], method: "replay", samples: 0, best: 0, checklist: 0, refined: [] }
						}
						return Ok({ ..session, state: s, log: $log, now: Waiting(m, a) })
					}
					index = bot_choice(models, session.cfg, s, m)?
					$log = $log.append(logged(s, m, index))
					$state = TrainingPlay.apply(s, m, index)?
				}
			}
		}
	}

	new : Advisor.Models, U64 -> Try(Session, Str)
	new = |models, seed| {
		cfg = Advisor.config(Matchups.mix(seed))
		state = TrainingPlay.start(cfg)?
		advance(models, { seed, cfg, choices: [], state, now: Over(Frontier({ race: 0, reason: "Not started" })), reviews: [], log: [] }, True)
	}

	## Take seat 0's decision `index`; the review keeps the advice shown for it.
	act : Advisor.Models, Session, U64 -> Try(Session, Str)
	act = |models, session, index| {
		(m, advice) = match session.now {
			Waiting(menu, a) => (menu, a)
			Over(_) => return Err("The game is over")
		}
		if index >= m.actions.len() {
			return Err("No action ${index.to_str()} in this menu")
		}
		s = session.state
		# Compare the choice with the best on the same fresh streams.
		scored = if advice.refined.is_empty() or advice.refined.contains(index) {
			advice
		} else {
			{ ..advice, values: refine(models, session.cfg, s, m, advice.values, [index])?, refined: advice.refined.append(index) }
		}
		review = { race: s.f.world.context.race, phase: m.phase, labels: TrainingView.labels(s, m), chosen: index, advice: scored }
		next = TrainingPlay.apply(s, m, index)?
		advance(models, { ..session, state: next, choices: session.choices.append(index), reviews: session.reviews.append(review), log: session.log.append(logged(s, m, index)) }, True)
	}

	## Take back seat 0's last decision by replaying the game without it.
	undo : Advisor.Models, Session -> Try(Session, Str)
	undo = |models, session| {
		if session.choices.is_empty() {
			return Ok(session)
		}
		keep = session.choices.drop_last(1)
		var $s = advance(models, { ..session, choices: [], state: TrainingPlay.start(session.cfg)?, reviews: [], log: [] }, keep.is_empty())?
		for (k, index) in keep.iter().with_index() {
			m = match $s.now {
				Waiting(menu, _) => menu
				Over(_) => return Err("Replay ended early")
			}
			st = $s.state
			next = TrainingPlay.apply(st, m, index)?
			last = k + 1 == keep.len()
			$s = advance(models, { ..$s, state: next, choices: $s.choices.append(index), log: $s.log.append(logged(st, m, index)) }, last)?
		}
		Ok({ ..$s, reviews: session.reviews.drop_last(1) })
	}

	## JSON of everything the page shows.
	fmt : F64 -> Str
	fmt = |x| {
		scaled = (x.max(0) * 10000 + 0.5).to_i64_wrap()
		frac = (scaled % 10000).to_str()
		"${(scaled // 10000).to_str()}.${Str.repeat("0", 4 - frac.count_utf8_bytes())}${frac}"
	}

	numbers : List(F64) -> Str
	numbers = |xs| "[${Str.join_with(xs.map(fmt), ",")}]"

	advice_json : Advice -> Str
	advice_json = |a| "{\"values\":${numbers(a.values)},\"method\":${Json.to_str(a.method)},\"samples\":${a.samples.to_str()},\"best\":${a.best.to_str()},\"checklist\":${a.checklist.to_str()},\"refined\":${Json.to_str(a.refined)}}"

	# A review keeps the chosen, best and checklist options plus the five best;
	# bet menus have up to 1,296 options, so the full list stays on the server.
	option_json : Review, U64 -> Str
	option_json = |r, id| {
		label = r.labels.get(id) ?? "?"
		value = r.advice.values.get(id) ?? 0
		"{\"id\":${id.to_str()},\"label\":${Json.to_str(label)},\"value\":${fmt(value)}}"
	}

	review_json : Review -> Str
	review_json = |r| {
		# Screening values of options that were not re-scored are too noisy to rank.
		pool = r.advice.values.map_with_index(|v, i| (i, v)).keep_if(|(i, _)| r.advice.refined.is_empty() or r.advice.refined.contains(i))
		ranked = pool.sort_with(|(_, a), (_, b)| if a > b { Before } else if a < b { After } else { Same })
		top = ranked.take_first(5).map(|(i, _)| option_json(r, i))
		"{\"race\":${r.race.to_str()},\"phase\":${Json.to_str(r.phase)},\"count\":${r.labels.len().to_str()},\"method\":${Json.to_str(r.advice.method)},\"samples\":${r.advice.samples.to_str()},\"refined_samples\":${(if r.advice.refined.is_empty() { 0 } else { refine_samples_at(r.race) }).to_str()},\"chosen\":${option_json(r, r.chosen)},\"best\":${option_json(r, r.advice.best)},\"checklist\":${option_json(r, r.advice.checklist)},\"top\":[${Str.join_with(top, ",")}]}"
	}

	owner_name : Chance.Account -> Str
	owner_name = |o| match o {
		Player(p) => "seat ${p.to_str()}"
		_ => "bank"
	}

	to_json : Session -> Str
	to_json = |session| {
		s = session.state
		c = s.f.world.context
		co = c.companies
		companies = Json.to_str({ jockey_service: owner_name(co.jockey), stable: owner_name(co.stable), insurer: owner_name(co.insurer), trainer: owner_name(co.trainer), private_bank: owner_name(co.lender), horse_agency: owner_name(co.agency) })
		log = "[${Str.join_with(session.log.map(|l| Json.to_str(l)), ",")}]"
		reviews = "[${Str.join_with(session.reviews.map(review_json), ",")}]"
		common = "\"race\":${c.race.to_str()},\"companies\":${companies},\"race_results\":${LiveTable.race_results(s.history)},\"log\":${log},\"reviews\":${reviews}"
		match session.now {
			Waiting(m, a) => {
				labels = TrainingView.labels(s, m)
				"{\"status\":\"decision\",${common},\"phase\":${Json.to_str(m.phase)},\"seat\":${m.seat.to_str()},\"labels\":${Json.to_str(labels)},\"advice\":${advice_json(a)},\"state\":${TrainingView.state(s, m)}}"
			}
			Over(Terminal(t)) => {
				final = TrainingView.state(s, { seat: human, phase: "over", actions: [] })
				u = t.utility_sixths
				w = t.wealth_sixths
				"{\"status\":\"over\",${common},\"utility_sixths\":${Json.to_str([u.p0, u.p1, u.p2])},\"wealth\":${Json.to_str([w.p0 // 6, w.p1 // 6, w.p2 // 6])},\"toto\":${t.toto.to_str()},\"seed\":${session.seed.to_str()},\"state\":${final}}"
			}
			Over(Frontier(f)) => "{\"status\":\"frontier\",${common},\"reason\":${Json.to_str(f.reason)}}"
		}
	}
}
