import CancelledFile
import Chance
import Deck
import Economy
import FinancialRaceEnd
import Game
import Setup
import RaceTable
import Race
import HorseData
import GameInput
import ManagementSolver
import ManagementTable
import Market
import Matchups
import Programme
import StateFeatures
import TournamentSettlement
import ValueModel

# Approximate backward induction over management turns. A cell "rR_mM" is
# the state of race R with M seats still to manage this race (M = 0 is the
# state after the last manager, before entries and the race). Each cell has
# a fitted model of every seat's chance of winning the game; a seat manages
# by picking the successor whose next-cell value is best for itself.
Backward := {}.{
	Models : Dict(Str, ValueModel.Model)

	cell : I64, U64 -> Str
	cell = |race, remaining| "r${race.to_str()}_m${remaining.to_str()}"

	# Non-management decisions (entries, star, bets, insurance, in-race
	# choices) follow the checklist rules for every seat.
	config : U64 -> GameInput.Config
	config = |seed| { cancel_income: InterestAndCoupons, invoice_order: AbsoluteSeats, seed, pot: 0, outside: Strict, policies: [Checklist, Checklist, Checklist], overrides: [] }

	# Every seat's win chance with `remaining` still to manage this race.
	value : Models, Market.World, List(U8), List(U8) -> Try(List(F64), Str)
	value = |models, world, order, remaining| {
		active = Chance.seats.map(|s| Chance.active(world.context, s))
		if active.count_if(|a| a) == 1 {
			return Ok(active.map(|a| if a { 1 } else { 0 }))
		}
		name = cell(world.context.race.to_i64(), remaining.len())
		model = models.get(name) ?? return Err("Missing model ${name}")
		shared = StateFeatures.shared(world, order, remaining)?
		raw = Chance.seats.map(
			|s| if active.get(s.to_u64()) ?? False {
				ValueModel.predict(model, StateFeatures.of(shared, s)).max(0).min(1)
			} else {
				0
			},
		)
		total = raw.sum()
		Ok(
			if total > 0 {
				raw.map(|v| v / total)
			} else {
				active.map(|a| if a { 1 / active.count_if(|b| b).to_f64() } else { 0 })
			},
		)
	}

	own : List(F64), U8 -> F64
	own = |v, seat| v.get(seat.to_u64()) ?? 0

	Ranked : { actions : List(Economy.Action), world : Market.World, value : List(F64) }

	# All distinct plans of the first remaining seat, best for it first (pass wins ties).
	ranked : Models, Market.World, List(U8), List(U8) -> Try(List(Ranked), Str)
	ranked = |models, world, order, remaining| {
		seat = remaining.first() ?? return Err("No seat to manage")
		rest = remaining.drop_first(1)
		var $out = []
		for s in ManagementSolver.canonical(world, seat, [])? {
			$out = $out.append({ actions: s.actions, world: s.world, value: value(models, s.world, order, rest)? })
		}
		Ok($out.map_with_index(|r, i| (r, i)).sort_with(|(a, i), (b, j)| if own(a.value, seat) > own(b.value, seat) { Before } else if own(a.value, seat) < own(b.value, seat) { After } else if i < j { Before } else if i > j { After } else { Same }).map(|(r, _)| r))
	}

	best : Models, Market.World, List(U8), List(U8) -> Try(Ranked, Str)
	best = |models, world, order, remaining| {
		seat = remaining.first() ?? return Err("No seat to manage")
		rest = remaining.drop_first(1)
		var $top = Err("No plan")
		for s in ManagementSolver.canonical(world, seat, [])? {
			v = value(models, s.world, order, rest)?
			$top = match $top {
				Ok(t) if own(t.value, seat) >= own(v, seat) => Ok(t)
				_ => Ok({ actions: s.actions, world: s.world, value: v })
			}
		}
		$top
	}

	# Every seat in `remaining` manages in turn by the models.
	respond : Models, Game.Frame, List(U8) -> Try(Game.Frame, Str)
	respond = |models, frame, remaining| {
		order = Game.turn_order(frame)
		var $f = frame
		for (k, _) in remaining.iter().with_index() {
			$f = { ..$f, world: best(models, $f.world, order, remaining.drop_first(k))?.world }
		}
		Ok($f)
	}

	Step : [Next(Game.Frame), Ended(List(F64))]

	# Entries, race and payments of the current race, all management done.
	step : Game.Frame, GameInput.Config -> Try(Step, Str)
	step = |f, cfg| {
		race = f.world.context.race.to_i64()
		spec = Programme.race_spec(race) ?? return Err("Invalid race")
		zero = Ended([0, 0, 0])
		match Game.after_plan(f, cfg, spec, Game.turn_order(f), []) {
			Err(reason) => if reason == "No surviving stable" or reason.starts_with("Payment frontier") {
				Ok(zero)
			} else {
				Err(reason)
			}
			Ok(next) => {
				if Game.turn_order(next).is_empty() or !next.frontier.is_empty() {
					return Ok(zero)
				}
				if race == 10 {
					s = FinancialRaceEnd.score(next.world).map_err(|e| Str.inspect(e))?
					return Ok(Ended(Chance.seats.map(|seat| TournamentSettlement.value_at(s.utility_sixths, seat).to_f64() / 6)))
				}
				world = FinancialRaceEnd.next_race(next.world).map_err(|e| Str.inspect(e))?
				Ok(Next({ ..next, world }))
			}
		}
	}

	# Mean value over `sims` races from a state with no managers left.
	after_race : Models, Game.Frame, GameInput.Config, U64, U64 -> Try(List(F64), Str)
	after_race = |models, frame, cfg, sims, seed| {
		var $sum = [0.F64, 0, 0]
		for i in (0.U64).until(sims) {
			stream = Matchups.race_seed(seed, i)
			v = match step({ ..frame, seed: stream }, cfg)? {
				Ended(u) => u
				Next(f) => value(models, f.world, Game.turn_order(f), Game.turn_order(f))?
			}
			$sum = $sum.map_with_index(|x, k| x + own(v, k.to_u8_wrap()))
		}
		Ok($sum.map(|x| x / sims.to_f64()))
	}

	## Snapshots: a between-turns state on one line, in the advice holdings format.
	owner_token : Chance.Account -> Str
	owner_token = |o| match o {
		Player(p) => p.to_str()
		_ => "-"
	}

	encode : Game.Frame, List(U8) -> Try(Str, Str)
	encode = |f, remaining| {
		w = f.world
		c = w.context
		starter = Game.turn_order(f).first() ?? return Err("No surviving stable")
		seats = c.players.map(|p| "seat ${p.cash.to_str()} ${p.debt.to_str()} ${p.shares.to_str()}")
		exited = Chance.seats.keep_if(|s| !Chance.active(c, s)).map(U8.to_str)
		co = c.companies
		companies = [co.jockey, co.stable, co.insurer, co.trainer, co.lender, co.agency].map(owner_token)
		bond = |price| w.lots.find_first(|l| l.asset.kind == Bond and l.asset.sale_price == price).map_ok(|l| owner_token(l.owner)).ok_or("-")
		jockeys = w.lots.keep_if(|l| l.asset.kind == Jockey).map(|l| owner_token(l.owner))
		horses = c.horses.map(|h| "horse ${h.id.to_str()} ${owner_token(h.owner)} ${StateFeatures.wins_of(w, h.id).to_str()} ${if h.sick { "1" } else { "0" }}")
		illness = if f.held.any(|h| match h {
			Illness(_, _) => True
			_ => False
		}) {
			"held"
		} else {
			"auto"
		}
		lines = [
			"race ${c.race.to_str()}",
			"starter ${starter.to_str()}",
			"illness-card ${illness}",
			"management 1 grouped scheduled exclude-jockeys",
			"order ${Str.join_with(remaining.map(U8.to_str), " ")}",
			"used",
			"toto ${c.pot.to_str()}",
		]
			.concat(seats)
			.concat(if exited.is_empty() { [] } else { ["exited ${Str.join_with(exited, " ")}"] })
			.concat(["companies ${Str.join_with(companies, " ")}", "bonds ${bond(25000)} ${bond(50000)}", "jockeys ${Str.join_with(jockeys, " ")}"])
			.concat(horses)
		Ok(Str.join_with(lines, ";"))
	}

	Snapshot : { frame : Game.Frame, remaining : List(U8) }

	decode : Str -> Try(Snapshot, Str)
	decode = |text| {
		lines = text.split_on(";").map(Str.trim).keep_if(|l| !l.is_empty())
		var $race = 0.U8
		var $starter = 9.U8
		var $hold = False
		var $holdings = []
		for line in lines {
			match ValueModel.words(line) {
				["race", r] => {
					$race = U8.from_str(r) ?? return Err("Invalid race")
				}
				["starter", x] => {
					$starter = U8.from_str(x) ?? return Err("Invalid starter")
				}
				["illness-card", "held"] => {
					$hold = True
				}
				["illness-card", "auto"] => {}
				["illness-card", _] => return Err("Use illness-card held or auto")
				_ => {
					$holdings = $holdings.append(line)
				}
			}
		}
		race = $race
		starter = $starter
		hold = $hold
		if race < 2 or race > 10 or starter > 2 {
			return Err("Expected race 2..10 and starter 0..2")
		}
		holds = $holdings
		present = |key| holds.any(|l| l == key or l.starts_with("${key} "))
		defaults = (if present("management") { [] } else { ["management 1 grouped scheduled exclude-jockeys"] }).concat(if present("used") { [] } else { ["used"] })
		data = CancelledFile.parse_holdings(Str.join_with(defaults.concat($holdings), "\n"), race)?
		w = { ..data.world, last_settled: race - 1 }
		sick = w.context.horses.keep_if(|h| h.sick)
		held_card = hold or !sick.is_empty()
		deck = if held_card {
			Deck.draw(Chance.fresh_deck({}), 7) ?? return Err("Missing illness card")
		} else {
			Chance.fresh_deck({})
		}
		held = if held_card { [Illness(7, sick.map(|h| h.id))] } else { [] }
		first = (starter.to_u64() + 3 - (race.to_u64() - 1) % 3) % 3
		frame : Game.Frame
		frame = { world: w, deal: { first, horses: [] }, next_seat: starter.to_u64(), seed: 0, deck, held, record: False, used: [], log: [], frontier: "" }
		order = Game.turn_order(frame)
		if data.order.len() > order.len() or order.drop_first(order.len() - data.order.len()) != data.order {
			return Err("Remaining managers must be a suffix of the turn order")
		}
		Ok({ frame, remaining: data.order })
	}

	## Behaviour play for training states.
	Behaviour : [Fixed(GameInput.Policy), Uniform, Greedy, Look(U64, U64), Fees, Endgame]

	behaviour : Str -> Try(Behaviour, Str)
	behaviour = |name| match name {
		"random" => Ok(Uniform)
		"bi" => Ok(Greedy)
		"fees" => Ok(Fees)
		"end" => Ok(Endgame)
		_ if name.starts_with("look:") => match name.split_on(":") {
			[_, k, n] => Ok(Look(U64.from_str(k) ?? return Err("Invalid look width"), U64.from_str(n) ?? return Err("Invalid look samples")))
			_ => Err("Use look:WIDTH:SAMPLES")
		}
		_ => match GameInput.policy(name) {
			Ok(p) => Ok(Fixed(p))
			Err(_) => Err("Unknown behaviour ${name}")
		}
	}

	apply_policy : Market.World, U8, U64, GameInput.Policy -> Try(Market.World, Str)
	apply_policy = |world, seat, order_pos, policy| {
		var $step = { world, used: [] }
		while $step.used.len() < 2 {
			phase = Market.phase($step.world, seat, $step.used) ?? return Err("Invalid management inventory")
			legal = Economy.legal(phase)
			index = Game.management_choice($step.world, seat, order_pos, phase, policy, legal)?
			if index == 0 {
				break
			}
			a = legal.get(index - 1) ?? return Err("Invalid policy action")
			$step = Market.act($step.world, seat, $step.used, a) ?? return Err("Rejected policy action")
		}
		Ok($step.world)
	}

	uniform : Market.World, U8, U64 -> Try(Market.World, Str)
	uniform = |world, seat, draw| {
		succ = ManagementSolver.canonical(world, seat, [])?
		chosen = succ.get(draw % succ.len()) ?? return Err("No successor")
		Ok(chosen.world)
	}

	# A rule a person can follow: buy the Trainer, then the Stable, then the
	# Insurer as soon as one is for sale and cash (or one loan step) covers it;
	# otherwise play the checklist.
	fees : Market.World, U8, U64 -> Try(Market.World, Str)
	fees = |world, seat, index| {
		buys = |plan, k| plan.actions.any(
			|a| match a {
				Buy(slot) => (world.lots.get(slot) ?? return False).asset.kind == Company(k)
				_ => False
			},
		)
		succ = ManagementSolver.canonical(world, seat, [])?
		for k in [Trainer, Stable, Insurer] {
			plans = succ.keep_if(|plan| buys(plan, k) and plan.actions.all(|a| match a {
				Buy(_) | Borrow => True
				_ => False
			}))
			match plans.sort_with(|a, b| if a.actions.len() < b.actions.len() { Before } else if a.actions.len() > b.actions.len() { After } else { Same }).first() {
				Ok(plan) => return Ok(plan.world)
				Err(_) => {}
			}
		}
		apply_policy(world, seat, index, Checklist)
	}

	# The model's `width` best plans, each followed by the later managers'
	# model replies and `samples` simulated races (the same streams for every plan).
	lookahead : Models, Game.Frame, List(U8), U64, U64, U64 -> Try(Ranked, Str)
	lookahead = |models, frame, remaining, width, samples, seed| {
		seat = remaining.first() ?? return Err("No seat to manage")
		var $top = Err("No plan")
		for r in ranked(models, frame.world, Game.turn_order(frame), remaining)?.take_first(width) {
			f = respond(models, { ..frame, world: r.world }, remaining.drop_first(1))?
			v = after_race(models, f, config(0), samples, seed)?
			$top = match $top {
				Ok(t) if own(t.value, seat) >= own(v, seat) => Ok(t)
				_ => Ok({ ..r, value: v })
			}
		}
		$top
	}

	manage : Models, Behaviour, Game.Frame, List(U8), U64, U64 -> Try(Market.World, Str)
	manage = |models, how, frame, order, index, draw| {
		seat = order.get(index) ?? return Err("Missing manager")
		world = frame.world
		match how {
			Fixed(policy) => apply_policy(world, seat, index, policy)
			Uniform => uniform(world, seat, draw)
			Greedy => best(models, world, order, order.drop_first(index)).map_ok(|r| r.world)
			Fees => fees(world, seat, index)
			# Search harder where the game is decided: every plan with 64 races before race 10, the model's best 8 with 32 races before race 9.
			Endgame => {
				seed = Matchups.mix(draw.bitwise_xor(0xE4D))
				match world.context.race {
					10 => lookahead(models, frame, order.drop_first(index), 1000, 64, seed).map_ok(|r| r.world)
					9 => lookahead(models, frame, order.drop_first(index), 8, 32, seed).map_ok(|r| r.world)
					_ => best(models, world, order, order.drop_first(index)).map_ok(|r| r.world)
				}
			}
			Look(width, samples) => lookahead(models, frame, order.drop_first(index), width, samples, Matchups.mix(draw.bitwise_xor(0x100C))).map_ok(|r| r.world)
		}
	}

	# `bi-states FIRST COUNT`, `explore DEN`, `behaviours NAME...`:
	# one line `RACE REMAINING GAME SNAPSHOT` per management turn and per
	# post-management state of every game.
	states : Models, List(Str) -> Try(Str, Str)
	states = |models, lines| {
		var $first = 0.U64
		var $count = 0.U64
		var $explore = 0.U64
		var $kinds = []
		for line in lines {
			match ValueModel.words(line) {
				["bi-states", a, b] => {
					$first = U64.from_str(a) ?? return Err("Invalid first game")
					$count = U64.from_str(b) ?? return Err("Invalid count")
				}
				["explore", d] => {
					$explore = U64.from_str(d) ?? return Err("Invalid explore")
				}
				["behaviours", .. as names] => {
					for n in names {
						$kinds = $kinds.append(behaviour(n)?)
					}
				}
				_ => {}
			}
		}
		if $kinds.is_empty() {
			return Err("Expected behaviours")
		}
		kinds = $kinds
		explore = $explore
		var $out = []
		for g in $first.until($first + $count) {
			cfg = config(Matchups.mix(g))
			pick = |seat| kinds.get(Matchups.mix(g.bitwise_xor(0xB1).plus_wrap(seat.to_u64())) % kinds.len()) ?? Fixed(Checklist)
			visit = |acc, turn| {
				race = turn.race
				remaining = turn.order.drop_first(turn.index)
				snap = encode(turn.frame, remaining)?
				lines_now = acc.append("${race.to_str()} ${remaining.len().to_str()} ${g.to_str()} ${snap}")
				draw = Matchups.mix(g.bitwise_xor(0xE7).plus_wrap(16 * race.to_u64_wrap()).plus_wrap(turn.seat.to_u64()))
				how = if explore > 0 and draw % explore == 0 { Uniform } else { pick(turn.seat) }
				world = manage(models, how, turn.frame, turn.order, turn.index, draw // 7)?
				done = if turn.index + 1 == turn.order.len() {
					post = encode({ ..turn.frame, world }, [])?
					lines_now.append("${race.to_str()} 0 ${g.to_str()} ${post}")
				} else {
					lines_now
				}
				Ok((done, Play(world)))
			}
			result = ManagementSolver.walk(cfg, [], visit)
			$out = $out.concat(result.state)
		}
		Ok(Str.join_with($out, "\n"))
	}

	fmt : F64 -> Str
	fmt = |x| {
		scaled = (x * 1000000 + 0.5).to_i64_wrap()
		whole = scaled // 1000000
		frac = (scaled % 1000000).to_str()
		"${whole.to_str()}.${Str.repeat("0", 6 - frac.count_utf8_bytes())}${frac}"
	}

	# `bi-label`, `cell R M`, `sims K`, `seed S`, then `state GAME SNAPSHOT` lines:
	# rows `GAME SEAT TARGET FEATURES` for every active seat of every state.
	label : Models, List(Str) -> Try(Str, Str)
	label = |models, lines| {
		var $race = 0.I64
		var $rem = 0.U64
		var $sims = 1.U64
		var $seed = 0.U64
		var $out = ["# features ${Str.join_with(StateFeatures.names, ",")}"]
		for line in lines {
			match ValueModel.words(line) {
				["cell", r, m] => {
					$race = I64.from_str(r) ?? return Err("Invalid race")
					$rem = U64.from_str(m) ?? return Err("Invalid remaining")
				}
				["sims", k] => {
					$sims = U64.from_str(k) ?? return Err("Invalid sims")
				}
				["seed", s] => {
					$seed = U64.from_str(s) ?? return Err("Invalid seed")
				}
				["state", g, .. as rest] => {
					snap = decode(Str.join_with(rest, " "))?
					w = snap.frame.world
					if w.context.race.to_i64() != $race or snap.remaining.len() != $rem {
						return Err("State of game ${g} is not in cell ${cell($race, $rem)}")
					}
					# Every remaining manager plays the model's choice; simulated races and the
					# next race's models then score the result, so no model values its own argmax.
					game = U64.from_str(g) ?? return Err("Invalid game")
					played = respond(models, snap.frame, snap.remaining)?
					target = after_race(models, played, config(0), $sims, Matchups.mix($seed.bitwise_xor(game).plus_wrap(97 * $race.to_u64_wrap())))?
					shared = StateFeatures.shared(w, Game.turn_order(snap.frame), snap.remaining)?
					for seat in Chance.seats {
						if Chance.active(w.context, seat) {
							features = StateFeatures.of(shared, seat).map(|x| x.to_i64_wrap().to_str())
							$out = $out.append("${g}\t${seat.to_str()}\t${fmt(own(target, seat))}\t${Str.join_with(features, ",")}")
						}
					}
				}
				_ => {}
			}
		}
		Ok(Str.join_with($out, "\n"))
	}

	# `bi-play FIRST COUNT`, `seats A B C` (bi or a policy name), optional `rotate`:
	# one CSV row per game with the three seats' utility in sixths.
	play : Models, List(Str) -> Try(Str, Str)
	play = |models, lines| {
		var $first = 0.U64
		var $count = 0.U64
		var $seats = []
		var $rotate = False
		var $trace = False
		for line in lines {
			match ValueModel.words(line) {
				["trace"] => {
					$trace = True
				}
				["bi-play", a, b] => {
					$first = U64.from_str(a) ?? return Err("Invalid first game")
					$count = U64.from_str(b) ?? return Err("Invalid count")
				}
				["seats", a, b, c] => {
					$seats = [a, b, c]
				}
				["rotate"] => {
					$rotate = True
				}
				_ => {}
			}
		}
		if $seats.len() != 3 {
			return Err("Expected seats A B C")
		}
		seats = $seats
		for s in seats {
			_ = behaviour(s.drop_prefix("alt-"))?
		}
		var $alt = Dict.empty()
		for (k, m) in models.to_list() {
			if k.starts_with("alt_") {
				$alt = $alt.insert(k.drop_prefix("alt_"), m)
			}
		}
		alt = $alt
		rotate = $rotate
		trace = $trace
		var $out = ["game,focal,u0,u1,u2,frontier,toto,s0,s1,s2,w0,w1,w2"]
		for g in $first.until($first + $count) {
			focal = if rotate { g % 3 } else { 0 }
			name = |seat| seats.get((seat.to_u64() + 3 - focal) % 3) ?? "checklist"
			how = |seat| behaviour(name(seat).drop_prefix("alt-")) ?? Fixed(Checklist)
			# `alt-NAME` plays NAME with the bundle's models whose cells are prefixed "alt_".
			models_of = |seat| if name(seat).starts_with("alt-") { alt } else { models }
			visit = |acc, turn| {
				world = manage(models_of(turn.seat), how(turn.seat), turn.frame, turn.order, turn.index, Matchups.mix(g.plus_wrap(turn.race.to_u64_wrap())))?
				note = if trace {
					holdings = |w| {
						p = w.context.players.get(turn.seat.to_u64()) ?? return ""
						horses = w.context.horses.keep_if(|h| h.owner == Player(turn.seat)).map(|h| (HorseData.all.get(h.id.to_u64()) ?? return "?").name)
						companies = Market.companies.keep_if(|k| Market.owner_of_company(w.context.companies, k) == Player(turn.seat)).map(|k| Str.inspect(k))
						bonds = w.lots.count_if(|l| l.asset.kind == Bond and l.owner == Player(turn.seat))
						star = w.lots.count_if(|l| l.asset.kind == Jockey and l.owner == Player(turn.seat))
						"cash ${p.cash.to_str()} debt ${p.debt.to_str()} shares ${p.shares.to_str()} pot ${w.context.pot.to_str()} companies ${Str.join_with(companies, "/")} bonds ${bonds.to_str()} star ${star.to_str()} horses ${Str.join_with(horses, "/")}"
					}
					acc.notes.append("# race ${turn.race.to_str()} seat ${turn.seat.to_str()} ${name(turn.seat)}: ${holdings(turn.frame.world)} -> ${holdings(world)}")
				} else {
					acc.notes
				}
				Ok(({ notes: note, shares: world.context.players.map(|p| p.shares) }, Play(world)))
			}
			result = ManagementSolver.walk_recorded(config(Matchups.mix(g)), trace, { notes: [], shares: [0, 0, 0] }, visit)
			$out = $out.concat(result.state.notes).concat(result.log.map(|e| "## ${e}"))
			row = match result.end {
				Done(Terminal(t)) => "${TournamentSettlement.value_at(t.utility_sixths, 0).to_str()},${TournamentSettlement.value_at(t.utility_sixths, 1).to_str()},${TournamentSettlement.value_at(t.utility_sixths, 2).to_str()},0,${t.toto.to_str()},${Str.join_with(result.state.shares.map(I64.to_str), ",")},${(TournamentSettlement.value_at(t.wealth_sixths, 0) // 6).to_str()},${(TournamentSettlement.value_at(t.wealth_sixths, 1) // 6).to_str()},${(TournamentSettlement.value_at(t.wealth_sixths, 2) // 6).to_str()}"
				Done(Frontier(_)) => "0,0,0,1,0,0,0,0,0,0,0"
				Failed(f) => return Err("Game ${g.to_str()} failed in race ${f.race.to_str()}: ${f.reason}")
			}
			$out = $out.append("${g.to_str()},${focal.to_str()},${row}")
		}
		Ok(Str.join_with($out, "\n"))
	}

	# The rest of the game from a snapshot with every seat managing by the models.
	finish : Models, Game.Frame, List(U8), U64 -> Try(List(F64), Str)
	finish = |models, frame, remaining, stream| {
		cfg = config(0)
		var $f = frame
		var $rem = remaining
		while True {
			$f = respond(models, $f, $rem)?
			$f = { ..$f, seed: Matchups.race_seed(stream, $f.world.context.race.to_u64()) }
			match step($f, cfg)? {
				Ended(u) => return Ok(u)
				Next(next) => {
					$f = next
					$rem = Game.turn_order(next)
				}
			}
		}
	}

	# `bi-rollout`, `trials N`, `seed S`, then `state GAME SNAPSHOT` lines: per state the
	# models' prediction and the mean outcome of N games finished by the models.
	rollout : Models, List(Str) -> Try(Str, Str)
	rollout = |models, lines| {
		var $trials = 1.U64
		var $seed = 0.U64
		var $out = ["game,race,remaining,actor,pred0,pred1,pred2,mean0,mean1,mean2,trials"]
		for line in lines {
			match ValueModel.words(line) {
				["trials", n] => {
					$trials = U64.from_str(n) ?? return Err("Invalid trials")
				}
				["seed", x] => {
					$seed = U64.from_str(x) ?? return Err("Invalid seed")
				}
				["state", g, .. as rest] => {
					snap = decode(Str.join_with(rest, " "))?
					w = snap.frame.world
					pred = value(models, w, Game.turn_order(snap.frame), snap.remaining)?
					game = U64.from_str(g) ?? return Err("Invalid game")
					var $sum = [0.F64, 0, 0]
					for i in (0.U64).until($trials) {
						u = finish(models, snap.frame, snap.remaining, Matchups.race_seed(Matchups.mix($seed.bitwise_xor(game)), i))?
						$sum = $sum.map_with_index(|x, k| x + own(u, k.to_u8_wrap()))
					}
					mean = $sum.map(|x| x / $trials.to_f64())
					actor = snap.remaining.first().map_ok(|a| a.to_i64()).ok_or(-1)
					$out = $out.append("${g},${w.context.race.to_str()},${snap.remaining.len().to_str()},${actor.to_str()},${Str.join_with(pred.map(fmt), ",")},${Str.join_with(mean.map(fmt), ",")},${$trials.to_str()}")
				}
				_ => {}
			}
		}
		Ok(Str.join_with($out, "\n"))
	}

	describe : List(Economy.Action), Market.World, U8 -> Str
	describe = |actions, world, seat| {
		phase = Market.phase(world, seat, []) ?? return Str.inspect(actions)
		match ManagementTable.moves(world, phase, actions) {
			Ok(m) => m.label
			Err(_) => Str.inspect(actions)
		}
	}

	# `bi-advice`: an advice holdings file (see data/management-advice.txt) for
	# the acting seat, plus optional `lookahead N`: every plan with the model's
	# win chances, and N sampled races with the other seats replying by the model.
	advice : Models, List(Str), Str -> Try(Str, Str)
	advice = |models, lines, holdings| {
		var $look = 0.U64
		for line in lines {
			match ValueModel.words(line) {
				["lookahead", n] => {
					$look = U64.from_str(n) ?? return Err("Invalid lookahead")
				}
				_ => {}
			}
		}
		snap = decode(holdings)?
		w = snap.frame.world
		seat = snap.remaining.first() ?? return Err("No seat to manage")
		plans = ranked(models, w, Game.turn_order(snap.frame), snap.remaining)?
		var $rows = []
		for (i, r) in plans.iter().with_index() {
			sampled = if $look > 0 and i < 12 {
				f = respond(models, { ..snap.frame, world: r.world }, snap.remaining.drop_first(1))?
				v = after_race(models, f, config(0), $look, 0x5EED_AD71)?
				",\"lookahead_win\":${fmt(own(v, seat))}"
			} else {
				""
			}
			$rows = $rows.append("{\"rank\":${(i + 1).to_str()},\"plan\":${Str.inspect(describe(r.actions, w, seat))},\"win\":${fmt(own(r.value, seat))},\"all_seats\":[${Str.join_with(r.value.map(fmt), ",")}]${sampled}}")
		}
		Ok("{\"seat\":${seat.to_str()},\"race\":${w.context.race.to_str()},\"plans\":[\n${Str.join_with($rows, ",\n")}\n]}")
	}

	# `bi-race-samples RACE COUNT SEED`: random fields of horses eligible for the race,
	# each run once with the fixed in-race policy; `id:wins ... winner` per line
	# (winner is a field position, -1 when nobody finished).
	race_samples : List(Str) -> Try(Str, Str)
	race_samples = |lines| {
		(race, count, seed) = match lines.first().map_ok(ValueModel.words) {
			Ok(["bi-race-samples", r, n, x]) => (I64.from_str(r) ?? return Err("Invalid race"), U64.from_str(n) ?? return Err("Invalid count"), U64.from_str(x) ?? return Err("Invalid seed"))
			_ => return Err("Expected bi-race-samples RACE COUNT SEED")
		}
		spec = Programme.race_spec(race) ?? return Err("Invalid race")
		pool = HorseData.all.map_with_index(|h, i| (h, i)).keep_if(|(h, _)| spec.ages.contains(Setup.age(h.lane)))
		var $out = []
		var $rng = Matchups.mix(seed)
		for t in (0.U64).until(count) {
			(r1, size_draw) = Matchups.index($rng, 5)
			size = (2 + size_draw).min(pool.len())
			var $left = pool
			var $entries = []
			var $r = r1
			for k in (0.U64).until(size) {
				(r2, at) = Matchups.index($r, $left.len())
				(r3, w) = Matchups.index(r2, 3)
				$r = r3
				(h, id) = $left.get(at) ?? return Err("Empty pool")
				$left = $left.drop_at(at)
				wins = match spec.wins {
					Maiden => 0
					PreviousWinner => 1 + w
					Any => w
				}
				$entries = $entries.append({ id, entry: { horse: h, owner: (k // 2).to_u8_wrap(), star: False, wins } })
			}
			$rng = $r
			initial = RaceTable.initial_state({ seed: 0, count: 1, race, entries: $entries.map(|e| e.entry) })?
			end = RaceTable.one(initial, $entries.map(|e| e.entry.owner), Matchups.race_seed(seed, t)).end
			winner = if end.phase == Won {
				match Race.placing(end) {
					[first, ..] => $entries.find_first_index(|e| e.entry.horse.name == first.horse.name).map_ok(|i| i.to_i64_wrap()).ok_or(-1)
					_ => -1
				}
			} else {
				-1
			}
			$out = $out.append("${Str.join_with($entries.map(|e| "${e.id.to_str()}:${e.entry.wins.to_str()}"), " ")} ${winner.to_str()}")
		}
		Ok(Str.join_with($out, "\n"))
	}

	## Entry point. `bundle` is the text of the models file named on the `models` line ("" for none).
	run : Str, Str -> Try(Str, Str)
	run = |text, bundle| {
		models = if bundle.is_empty() { Dict.empty() } else { ValueModel.parse_bundle(bundle)? }
		lines = text.replace_each("\r\n", "\n").split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		head = ValueModel.words(lines.first() ?? return Err("Empty input"))
		match head {
			["bi-states", ..] => states(models, lines)
			["bi-label"] => label(models, lines)
			["bi-play", ..] => play(models, lines)
			["bi-rollout"] => rollout(models, lines)
			["bi-race-samples", ..] => race_samples(lines)
			["bi-advice"] => {
				holdings = lines.drop_first(1).keep_if(|l| !l.starts_with("models ") and !l.starts_with("lookahead "))
				advice(models, lines, Str.join_with(holdings, ";"))
			}
			_ => Err("Expected bi-states, bi-label, bi-play or bi-advice")
		}
	}
}

# A snapshot round trip keeps every value the engine reads at a turn.
expect {
	cfg = Backward.config(Matchups.mix(5))
	visit = |acc, turn| {
		remaining = turn.order.drop_first(turn.index)
		snap = Backward.encode(turn.frame, remaining)?
		back = Backward.decode(snap)?
		w = turn.frame.world
		v = back.frame.world
		same = v.context.players == w.context.players and v.context.horses == w.context.horses and v.context.companies == w.context.companies and v.context.pot == w.context.pot and v.wins == w.wins and back.remaining == remaining and Game.turn_order(back.frame) == Game.turn_order(turn.frame) and back.frame.held == turn.frame.held
		Ok((acc and same, Policy))
	}
	result = ManagementSolver.walk(cfg, True, visit)
	result.state
}
