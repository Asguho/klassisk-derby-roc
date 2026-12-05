import Economy
import Features
import FinancialRaceEnd
import Game
import GameInput
import HorseData
import Macros
import ManagementAdvice
import ManagementSamples
import Market
import Matchups
import Programme
import SolverRules

# `solve-management`: rollout values of every distinct management plan at a
# state, for an advice file or for each turn of self-played games.
ManagementSolver := {}.{
	Schedule : { n_a : U64, r_keep : U64, n_r : U64, b_top : U64, n_b : U64, n_c : U64, sub_den : U64, reseed : Bool }
	Successor : { actions : List(Economy.Action), key : Economy.Phase, world : Market.World }
	Observation : ManagementSamples.Observation
	# Sums over trials: utility sixths (a frontier counts 0), their squares, wealth sixths and frontiers.
	Stat : { u : I64, sq : I64, w : I128, f : U64 }
	Block : [A, R, B, C]
	Online : { shortlist : List(U64), in_sample : U64, best : U64, b : List((U64, Observation)), c : List((U64, Observation)) }
	Selfplay : { first : U64, count : U64, focal_only : Bool, rotate : Bool, explore : U64, lo : U64, hi : U64 }
	Turn : { frame : Game.Frame, order : List(U8), index : U64, seat : U8, race : I64 }
	Choice : [Policy, Play(Market.World)]
	End : [Done(Game.Outcome), Failed({ race : I64, seat : [Seat(U8), Between], reason : Str })]

	pass_id : U64
	pass_id = 0

	apply_actions : Market.World, U8, List(Economy.Category), List(Economy.Action) -> Try({ world : Market.World, used : List(Economy.Category) }, Str)
	apply_actions = |world, seat, used, actions| {
		var $step = { world, used }
		for a in actions {
			$step = Market.act($step.world, seat, $step.used, a) ?? return Err("Rejected management action")
		}
		Ok($step)
	}

	## The distinct end-of-turn successors, share and jockey slot copies
	## collapsed; pass comes first.
	canonical : Market.World, U8, List(Economy.Category) -> Try(List(Successor), Str)
	canonical = |world, seat, used| {
		phase = Market.phase(world, seat, used) ?? return Err("Invalid management inventory")
		var $out = []
		for plan in Economy.unique(phase, True) {
			after = apply_actions(world, seat, used, plan.actions)?
			$out = $out.append({ actions: plan.actions, key: { ..plan.result, used: [] }, world: after.world })
		}
		Ok($out)
	}

	successor_id : List(Successor), Market.World, U8 -> Try(U64, Str)
	successor_id = |succ, world, seat| {
		key = Market.phase(world, seat, []) ?? return Err("Invalid management inventory")
		succ.find_first_index(|s| s.key == key).map_err(|_| "No successor matches the plan")
	}

	## The seat's own policy plan, chosen stage by stage from this world.
	policy_plan : Market.World, U8, U64, List(Economy.Category), GameInput.Policy, List(Successor) -> Try({ id : U64, world : Market.World }, Str)
	policy_plan = |world, seat, order_pos, used, policy, succ| {
		var $step = { world, used }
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
		Ok({ id: successor_id(succ, $step.world, seat)?, world: $step.world })
	}

	block_seed : U64, Block -> U64
	block_seed = |pseed, block| {
		tag = match block {
			A => 0x5EED00000000000A
			R => 0x5EED00000000000B
			B => 0x5EED00000000000C
			C => 0x5EED00000000000D
		}
		Matchups.mix(pseed.bitwise_xor(tag))
	}

	position_seed : U64, U64, U64, U8 -> U64
	position_seed = |analysis, game_seed, race, seat| Matchups.mix(analysis.bitwise_xor(Matchups.mix(game_seed)).plus_wrap(16 * race).plus_wrap(seat.to_u64()))

	stat : Observation -> Stat
	stat = |o| {
		known = o.utils.map(|u| u.to_i64().max(0))
		{ u: known.sum(), sq: known.map(|u| u * u).sum(), w: o.wealth, f: o.frontier }
	}

	add : Stat, Stat -> Stat
	add = |x, y| { u: x.u + y.u, sq: x.sq + y.sq, w: x.w + y.w, f: x.f + y.f }

	# More utility, then more wealth, then fewer frontiers, then the lower id.
	better : (U64, Stat), (U64, Stat) -> [Before, Same, After]
	better = |(i, x), (j, y)| {
		if x.u != y.u {
			if x.u > y.u { Before } else { After }
		} else if x.w != y.w {
			if x.w > y.w { Before } else { After }
		} else if x.f != y.f {
			if x.f < y.f { Before } else { After }
		} else if i < j {
			Before
		} else if i > j {
			After
		} else {
			Same
		}
	}

	## Plans whose A mean is within 2.5 unpaired standard errors of the best,
	## padded to at least 8 by A rank and capped at `r_keep`.
	shortlist : List(Stat), U64, U64 -> List(U64)
	shortlist = |a, n, r_keep| {
		ranked = a.map_with_index(|s, id| (id, s)).sort_with(better)
		(_, top) = ranked.first() ?? return []
		trials = n.to_f64()
		mean = |s| s.u.to_f64() / trials
		variance = |s| {
			v = s.sq.to_f64() / trials - mean(s) * mean(s)
			if v < 0 { 0.F64 } else { v }
		}
		near = |(_, s)| mean(s) >= mean(top) - 2.5.F64 * F64.sqrt((variance(top) + variance(s)) / trials)
		inside = ranked.keep_if(near)
		outside = ranked.keep_if(|r| !near(r))
		keep = inside.len().max(8).min(r_keep).min(ranked.len())
		inside.concat(outside).take_first(keep).map(|(id, _)| id)
	}

	distinct : List(U64) -> List(U64)
	distinct = |ids| {
		var $out = []
		for id in ids {
			if !$out.contains(id) {
				$out = $out.append(id)
			}
		}
		$out
	}

	## Rank the shortlist on A+R, choose `best` on B alone, and estimate
	## {best, policy, checklist, pass} on C; `checklist` holds the checklist
	## macro's successor when the turn has one. `sample(block, id, n)` plays
	## n fresh trials.
	online : List(Observation), Schedule, U64, List(U64), (Block, U64, U64 -> Try(Observation, Str)) -> Try(Online, Str)
	online = |a, schedule, policy, checklist, sample| {
		var $joint = []
		for id in shortlist(a.map(stat), schedule.n_a, schedule.r_keep) {
			own = a.get(id) ?? return Err("Missing screening row")
			extended = sample(R, id, schedule.n_r)?
			$joint = $joint.append((id, add(stat(own), stat(extended))))
		}
		ranked = $joint.sort_with(better).map(|(id, _)| id)
		in_sample = ranked.first() ?? return Err("Empty shortlist")
		var $b = []
		var $best = Err(Empty)
		for id in distinct(ranked.take_first(schedule.b_top).concat([policy, pass_id])) {
			o = sample(B, id, schedule.n_b)?
			s = stat(o)
			$best = match $best {
				Ok((_, top)) if s.u < top.u or (s.u == top.u and s.w <= top.w) => $best
				_ => Ok((id, s))
			}
			$b = $b.append((id, o))
		}
		(best, _) = $best ?? return Err("Empty selection block")
		var $c = []
		for id in distinct([best, policy].concat(checklist).append(pass_id)) {
			$c = $c.append((id, sample(C, id, schedule.n_c)?))
		}
		Ok({ shortlist: ranked, in_sample, best, b: $b, c: $c })
	}

	vector : List(I8) -> Str
	vector = |utils| Str.join_with(
		utils.map(
			|u| match u {
				0 => "0"
				1 => "1"
				2 => "2"
				3 => "3"
				4 => "4"
				5 => "5"
				6 => "6"
				_ => "x"
			},
		),
		"",
	)

	lot_code : Market.World, U64 -> Try(Str, Str)
	lot_code = |world, slot| {
		lot = world.lots.get(slot) ?? return Err("Missing lot")
		match (lot.asset.kind, lot.horse) {
			(Horse, HorseId(id)) => {
				horse = world.context.horses.find_first(|h| h.id == id) ?? return Err("Missing horse")
				name = HorseData.all.get(id.to_u64()).map_ok(|h| h.name) ?? return Err("Missing horse data")
				Ok("H:${name}:${horse.age.to_str()}:${Features.wins(world, id).to_str()}")
			}
			(Company(k), _) => Ok("C:${Str.inspect(k)}")
			(Bond, _) => Ok("Bond:${lot.asset.sale_price.to_str()}")
			(Share, _) => Ok("S")
			(Jockey, _) => Ok("J")
			(Horse, None) => Err("Horse lot without a horse")
		}
	}

	move_code : Market.World, Economy.Action -> Try(Str, Str)
	move_code = |world, a| match a {
		Buy(slot) => Ok("B:${lot_code(world, slot)?}")
		Sell(slot) => Ok("S:${lot_code(world, slot)?}")
		Borrow => Ok("L")
		RepayTo(row) => Ok("R:${row.to_str()}")
	}

	## Moves joined by "|"; pass is the empty string.
	plan_code : Market.World, List(Economy.Action) -> Try(Str, Str)
	plan_code = |world, actions| {
		var $codes = []
		for a in actions {
			$codes = $codes.append(move_code(world, a)?)
		}
		Ok(Str.join_with($codes, "|"))
	}

	bool : Bool -> Str
	bool = |b| if b { "true" } else { "false" }

	vectors_json : List((U64, Observation)) -> Str
	vectors_json = |rows| Str.join_with(rows.map(|(id, o)| "\"${id.to_str()}\":\"${vector(o.utils)}\""), ",")

	## One JSON line for the turn starting at `p`. `head` holds the leading
	## source fields; advice input always runs the online stage.
	solve : { head : Str, position : ManagementSamples.Position, game_seed : U64, explored : Bool, advice : Bool }, Schedule, U64 -> Try(Str, Str)
	solve = |case, schedule, analysis| {
		p = case.position
		world = p.frame.world
		seat = p.order.first() ?? return Err("No acting seat")
		race = world.context.race.to_u64()
		order_pos = Game.turn_order(p.frame).len() - p.order.len()
		pseed = position_seed(analysis, case.game_seed, race, seat)
		policy = p.config.policies.get(seat.to_u64()) ?? return Err("Missing policy")
		succ = canonical(world, seat, p.used)?
		chosen = policy_plan(world, seat, order_pos, p.used, policy, succ)?
		rollout = |w, block, n| ManagementSamples.observe(p, seat, w, { seed: block_seed(pseed, block), from: 0, to: n, reseed: schedule.reseed })
		var $a = []
		var $rows = []
		for (id, s) in succ.iter().with_index() {
			o = rollout(s.world, A, schedule.n_a)?
			code = plan_code(world, s.actions)?
			$a = $a.append(o)
			$rows = $rows.append("{\"id\":${id.to_str()},\"code\":\"${code}\",\"a\":\"${vector(o.utils)}\",\"w\":\"${o.wealth.to_str()}\",\"w2\":\"${o.wealth2.to_str()}\"}")
		}
		first_utils = $a.first().map_ok(|o| o.utils) ?? []
		decided = $a.all(|o| o.utils == first_utils)
		var $macros = []
		var $checklist = []
		var $horse_buys = []
		if p.used.is_empty() {
			phase = Market.phase(world, seat, []) ?? return Err("Invalid management inventory")
			for plan in Macros.plans(world, seat, phase, SolverRules.horse_order)? {
				after = apply_actions(world, seat, [], plan.actions)?
				id = successor_id(succ, after.world, seat)?
				if plan.name == "checklist" {
					$checklist = [id]
				}
				$macros = $macros.append("\"${plan.name}\":${id.to_str()}")
			}
			# Each horse purchase followed by S, so a fit can re-order the horse macros exactly.
			for a in Economy.legal(phase) {
				match a {
					Buy(slot) => match world.lots.get(slot).map_ok(|l| l.horse) {
						Ok(HorseId(h)) => {
							horse = world.context.horses.find_first(|x| x.id == h) ?? return Err("Missing horse")
							after = apply_actions(world, seat, [], Macros.complete(world, seat, phase, SolverRules.horse_order, a)?)?
							$horse_buys = $horse_buys.append("{\"horse\":${h.to_str()},\"age\":${horse.age.to_str()},\"wins\":${Features.wins(world, h).to_str()},\"cash_after\":${Macros.cash_after(phase, a).to_str()},\"succ\":${successor_id(succ, after.world, seat)?.to_str()}}")
						}
						_ => {}
					}
					_ => {}
				}
			}
		}
		features = Features.of(world, seat, order_pos)?.map(|(name, v)| "\"${name}\":${v.to_str()}")
		selected = case.advice or (schedule.sub_den > 0 and Matchups.mix(pseed) % schedule.sub_den == 0)
		stage = if selected {
			sample = |block, id, n| {
				s = succ.get(id) ?? return Err("Missing successor")
				rollout(s.world, block, n)
			}
			o = online($a, schedule, chosen.id, $checklist, sample)?
			"{\"shortlist\":[${Str.join_with(o.shortlist.map(U64.to_str), ",")}],\"diag_in_sample_best\":${o.in_sample.to_str()},\"best\":${o.best.to_str()},\"b\":{\"n\":${schedule.n_b.to_str()},\"vec\":{${vectors_json(o.b)}}},\"c\":{\"n\":${schedule.n_c.to_str()},\"vec\":{${vectors_json(o.c)}}}}"
		} else {
			"null"
		}
		Ok("{${case.head},\"race\":${race.to_str()},\"seat\":${seat.to_str()},\"order_pos\":${order_pos.to_str()},\"pseed\":${pseed.to_str()},\"explored\":${bool(case.explored)},\"decided\":${bool(decided)},\"features\":{${Str.join_with(features, ",")}},\"succ\":[${Str.join_with($rows, ",")}],\"pass\":${pass_id.to_str()},\"policy\":${chosen.id.to_str()},\"macros\":{${Str.join_with($macros, ",")}},\"horse_buys\":[${Str.join_with($horse_buys, ",")}],\"online\":${stage}}")
	}

	error_line : Str, I64, Str, Str -> Str
	error_line = |g, race, seat, reason| "{\"g\":${g},\"race\":${race.to_str()},\"seat\":${seat},\"error\":${Str.inspect(reason)}}"

	## Play one game like Game.outcome, calling `visit` at the start of every
	## management turn; `visit` may replace the policy's plan by a successor world.
	walk : GameInput.Config, s, (s, Turn -> Try((s, Choice), Str)) -> { state : s, end : End }
	walk = |cfg, init, visit| {
		r = walk_recorded(cfg, False, init, visit)
		{ state: r.state, end: r.end }
	}

	## Like walk; with `record` the result also carries the game's event log.
	walk_recorded : GameInput.Config, Bool, s, (s, Turn -> Try((s, Choice), Str)) -> { state : s, end : End, log : List(Str) }
	walk_recorded = |cfg, record, init, visit| {
		var $s = init
		var $f = match Game.initial_frame(cfg, record) {
			Ok(f) => f
			Err(reason) => return { state: $s, end: Failed({ race: 1, seat: Between, reason }), log: [] }
		}
		for spec in Programme.schedule {
			race = spec.number
			stop = |reason, seat| if reason == "No surviving stable" or reason.starts_with("Payment frontier") {
				Done(Frontier({ race: race.to_u8_wrap(), reason }))
			} else {
				Failed({ race, seat, reason })
			}
			order = if race == 1 {
				Game.turn_order($f)
			} else {
				world = match FinancialRaceEnd.next_race($f.world) {
					Ok(w) => w
					Err(e) => return { state: $s, end: stop(Str.inspect(e), Between), log: $f.log }
				}
				$f = { ..$f, world }
				managers = Game.turn_order($f)
				for (index, seat) in managers.iter().with_index() {
					(next, choice) = match visit($s, { frame: $f, order: managers, index, seat, race }) {
						Ok(v) => v
						Err(reason) => return { state: $s, end: Failed({ race, seat: Seat(seat), reason }), log: $f.log }
					}
					$s = next
					$f = match choice {
						Play(w) => { ..$f, world: w }
						Policy => {
							policy = cfg.policies.get(seat.to_u64()) ?? return { state: $s, end: Failed({ race, seat: Seat(seat), reason: "Missing policy" }), log: $f.log }
							match Game.managed($f, cfg, seat, policy) {
								Ok(managed) => managed
								Err(reason) => return { state: $s, end: stop(reason, Seat(seat)), log: $f.log }
							}
						}
					}
				}
				managers
			}
			match Game.after_plan($f, cfg, spec, order, []) {
				Err(reason) => return { state: $s, end: stop(reason, Between), log: $f.log }
				Ok(next) => {
					$f = next
					if Game.turn_order(next).is_empty() {
						return { state: $s, end: Done(Frontier({ race: race.to_u8_wrap(), reason: "No surviving stable for final valuation" })), log: $f.log }
					}
					if !next.frontier.is_empty() {
						return { state: $s, end: Done(Frontier({ race: race.to_u8_wrap(), reason: next.frontier })), log: $f.log }
					}
				}
			}
		}
		if $f.used.len() != cfg.overrides.len() {
			return { state: $s, end: Failed({ race: 10, seat: Between, reason: "An action override targets a phase which was never reached" }), log: $f.log }
		}
		match FinancialRaceEnd.score($f.world) {
			Ok(scored) => { state: $s, end: Done(Terminal({ wealth_sixths: scored.wealth_sixths, utility_sixths: scored.utility_sixths, toto: $f.world.context.pot })), log: $f.log }
			Err(e) => { state: $s, end: Failed({ race: 10, seat: Between, reason: Str.inspect(e) }), log: $f.log }
		}
	}

	## Game g of a self-play run: seed mix(g), with policies[0] at seat g % 3 under `rotate`.
	game_config : GameInput.Config, Bool, U64 -> { cfg : GameInput.Config, focal : U8 }
	game_config = |base, rotate, g| {
		focal = if rotate { (g % 3).to_u8_wrap() } else { 0 }
		policies = match (base.policies, focal) {
			([a, b, c], 1) => [c, a, b]
			([a, b, c], 2) => [b, c, a]
			_ => base.policies
		}
		{ cfg: { ..base, seed: Matchups.mix(g), policies }, focal }
	}

	selfplay_game : GameInput.Config, Selfplay, Schedule, U64, U64 -> List(Str)
	selfplay_game = |base, sp, schedule, analysis, g| {
		game = game_config(base, sp.rotate, g)
		cfg = game.cfg
		focal = game.focal
		(_, deal) = Matchups.index(cfg.seed, 180)
		head = "\"g\":${g.to_str()},\"game_seed\":${cfg.seed.to_str()},\"deal\":${deal.to_str()},\"perm\":${(deal // 3).to_str()}"
		explore_race = if sp.explore > 0 and cfg.seed % sp.explore == 0 {
			(2 + Matchups.mix(g.bitwise_xor(1)) % 8).to_i64_wrap()
		} else {
			0
		}
		visit = |acc, turn| {
			race = turn.race.to_u64_wrap()
			position = { frame: turn.frame, config: cfg, order: turn.order.drop_first(turn.index), used: [], trials: schedule.n_a, cap: 0 }
			lines = if (!sp.focal_only or turn.seat == focal) and race >= sp.lo and race <= sp.hi {
				acc.lines.append(solve({ head, position, game_seed: cfg.seed, explored: acc.explored, advice: False }, schedule, analysis)?)
			} else {
				acc.lines
			}
			if turn.seat == focal and turn.race == explore_race {
				succ = canonical(turn.frame.world, turn.seat, [])?
				drawn = succ.get(Matchups.mix(g.bitwise_xor(2)) % succ.len()) ?? return Err("No successor to explore")
				Ok(({ lines, explored: True }, Play(drawn.world)))
			} else {
				Ok(({ ..acc, lines }, Policy))
			}
		}
		result = walk(cfg, { lines: [], explored: False }, visit)
		match result.end {
			Failed(f) => {
				seat = match f.seat {
					Seat(s) => s.to_str()
					Between => "null"
				}
				result.state.lines.append(error_line(g.to_str(), f.race, seat, f.reason))
			}
			Done(_) => result.state.lines
		}
	}

	parse_schedule : List(Str) -> Try(Schedule, Str)
	parse_schedule = |words| {
		usage = "Expected schedule N_A R_KEEP N_R B_TOP N_B N_C SUB_DEN reseed|carry"
		match words {
			["schedule", na, rk, nr, bt, nb, nc, sd, mode] => {
				n = |w| U64.from_str(w).map_err(|_| usage)
				reseed = match mode {
					"reseed" => True
					"carry" => False
					_ => return Err(usage)
				}
				schedule = { n_a: n(na)?, r_keep: n(rk)?, n_r: n(nr)?, b_top: n(bt)?, n_b: n(nb)?, n_c: n(nc)?, sub_den: n(sd)?, reseed }
				if schedule.n_a == 0 {
					return Err("N_A must be positive")
				}
				Ok(schedule)
			}
			_ => Err(usage)
		}
	}

	parse_selfplay : List(Str) -> Try(Selfplay, Str)
	parse_selfplay = |words| {
		usage = "Expected selfplay FIRST COUNT all|focal [rotate] [explore DEN] [races LO-HI]"
		(first, count, focal_only, options) = match words {
			["selfplay", f, c, filter, .. as rest] => (
				U64.from_str(f) ?? return Err(usage),
				U64.from_str(c) ?? return Err(usage),
				match filter {
					"all" => False
					"focal" => True
					_ => return Err(usage)
				},
				rest,
			)
			_ => return Err(usage)
		}
		var $sp = { first, count, focal_only, rotate: False, explore: 0, lo: 2, hi: 10 }
		var $i = 0
		while $i < options.len() {
			word = options.get($i) ?? return Err(usage)
			value = options.get($i + 1) ?? ""
			if word == "rotate" {
				$sp = { ..$sp, rotate: True }
				$i = $i + 1
			} else if word == "explore" {
				explore = U64.from_str(value) ?? return Err(usage)
				if explore == 0 {
					return Err("Exploration needs a positive DEN")
				}
				$sp = { ..$sp, explore }
				$i = $i + 2
			} else if word == "races" {
				(lo, hi) = match value.split_on("-") {
					[l, h] => (U64.from_str(l) ?? return Err(usage), U64.from_str(h) ?? return Err(usage))
					_ => return Err(usage)
				}
				if lo < 2 or lo > hi or hi > 10 {
					return Err("Races must satisfy 2 <= LO <= HI <= 10")
				}
				$sp = { ..$sp, lo, hi }
				$i = $i + 2
			} else {
				return Err(usage)
			}
		}
		if first > 18446744073709551615.U64 - count {
			return Err("Invalid game range")
		}
		Ok($sp)
	}

	## The line for an advice position; a failed solve becomes an error line.
	advice_line : ManagementSamples.Position, Schedule, U64 -> Str
	advice_line = |p, schedule, analysis| {
		case = { head: "\"g\":null,\"game_seed\":${p.config.seed.to_str()},\"deal\":null,\"perm\":null", position: p, game_seed: p.config.seed, explored: False, advice: True }
		match solve(case, schedule, analysis) {
			Ok(line) => line
			Err(reason) => error_line("null", p.frame.world.context.race.to_i64(), p.order.first().map_ok(U8.to_str) ?? "null", reason)
		}
	}

	run : Str -> Try(Str, Str)
	run = |text| {
		lines = text.replace_each("\r\n", "\n").split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		words = |line| line.split_on(" ").keep_if(|w| !w.is_empty())
		keyword = |line| words(line).first() ?? ""
		row = |name| lines.find_first(|l| keyword(l) == name).map_ok(words).map_err(|_| "Missing ${name} line")
		schedule = parse_schedule(row("schedule")?)?
		analysis = match row("analysis")? {
			["analysis", s] => U64.from_str(s) ?? return Err("Invalid analysis seed")
			_ => return Err("Expected analysis ANALYSIS_SEED")
		}
		rest = lines.keep_if(|l| !["schedule", "analysis", "selfplay"].contains(keyword(l)))
		if rest.any(|l| keyword(l) == "advice") {
			return Ok(advice_line(ManagementAdvice.parse(Str.join_with(rest, "\n"))?, schedule, analysis))
		}
		sp = parse_selfplay(row("selfplay")?)?
		base = GameInput.parse(Str.join_with(rest, "\n"))?
		var $out = []
		for g in sp.first.until(sp.first + sp.count) {
			$out = $out.concat(selfplay_game(base, sp, schedule, analysis, g))
		}
		Ok(Str.join_with($out, "\n"))
	}
}

synthetic : Str -> ManagementSolver.Observation
synthetic = |digits| {
	utils = digits.to_utf8().map(|c| if c == 'x' { -1.I8 } else { (c - '0').to_i8_wrap() })
	{ utils, wealth: 0, wealth2: 0, frontier: utils.count_if(|u| u < 0), reasons: Dict.empty() }
}

# A+R favour plan 1 and B favours plan 2: `best` is chosen on B alone, and
# C holds exactly the C block's vectors for {best, policy, checklist, pass}.
expect {
	a = ["000000", "666600", "666000"].map(synthetic)
	schedule = { n_a: 6, r_keep: 16, n_r: 6, b_top: 2, n_b: 6, n_c: 6, sub_den: 1, reseed: True }
	sample = |block, id, _| Ok(
		synthetic(
			match (block, id) {
				(R, 1) => "666666"
				(B, 2) => "666666"
				(C, 0) => "100000"
				(C, 1) => "200000"
				(C, 2) => "300000"
				_ => "000000"
			},
		),
	)
	c_ids = |policy, checklist| ManagementSolver.online(a, schedule, policy, checklist, sample).map_ok(|o| o.c.map(|(id, _)| id))
	match ManagementSolver.online(a, schedule, 1, [], sample) {
		Ok(o) => o.in_sample == 1 and o.best == 2 and o.shortlist == [1, 2, 0] and o.b.map(|(id, _)| id) == [1, 2, 0]
			and o.c.map(|(id, v)| (id, v.utils)) == [(2, synthetic("300000").utils), (1, synthetic("200000").utils), (0, synthetic("100000").utils)]
			and c_ids(0, [1]) == Ok([2, 0, 1])
		Err(_) => False
	}
}

# With at most 8 plans every plan is shortlisted; ties fall to wealth, then frontiers.
expect {
	stat = |u, w, f| { u, sq: u * u, w, f }
	few = [stat(0, 0, 0), stat(60, 0, 0), stat(6, 0, 0), stat(30, 0, 0), stat(12, 0, 0)]
	ties = [stat(6, 1, 2), stat(6, 3, 0), stat(6, 1, 1), stat(6, 2, 0)]
	ManagementSolver.shortlist(few, 10, 16) == [1, 3, 4, 2, 0] and ManagementSolver.shortlist(ties, 1, 16) == [1, 3, 2, 0]
}

# A clear winner is padded to 8 by A rank, and R_KEEP caps a wide shortlist.
expect {
	clear = List.repeat({ u: 0, sq: 0, w: 0, f: 0 }, 19).prepend({ u: 60, sq: 360, w: 0, f: 0 })
	even = List.repeat({ u: 30, sq: 180, w: 0, f: 0 }, 20)
	ManagementSolver.shortlist(clear, 10, 16) == [0, 1, 2, 3, 4, 5, 6, 7] and ManagementSolver.shortlist(even, 10, 16).len() == 16
}

# Physical share-slot copies of a purchase reach identical rollouts and
# collapse to one successor; different horses stay distinct.
expect {
	check = |_| {
		s = ManagementSamples.race_two({}) ?? return False
		w = s.position.frame.world
		phase = Market.phase(w, s.seat, []) ?? return False
		kind = |a| match a {
			Buy(slot) => phase.assets.get(slot).map_ok(|x| x.kind) ?? Bond
			_ => Bond
		}
		shares = Economy.legal(phase).keep_if(|a| kind(a) == Share)
		roll = |a| {
			after = Market.act(w, s.seat, [], a) ?? return Err("rejected")
			ManagementSamples.observe(s.position, s.seat, after.world, { seed: 9, from: 0, to: 4, reseed: True }).map_ok(|o| (o.utils, o.wealth))
		}
		succ = ManagementSolver.canonical(w, s.seat, []) ?? return False
		single = succ.keep_if(|x| x.actions.len() == 1).map(|x| x.actions)
		horses = single.keep_if(|acts| acts.any(|a| kind(a) == Horse))
		match shares {
			[first, second, ..] => roll(first).is_ok() and roll(first) == roll(second) and single.count_if(|acts| acts.any(|a| kind(a) == Share)) == 1 and horses.len() >= 2
			_ => False
		}
	}
	check({})
}

fields : List(List(GameInput.Policy))
fields = [[Checklist, Checklist, Checklist], [Horses, Horses, Horses], [Shares, Cash, Horses]]

field_config : List(GameInput.Policy), U64 -> GameInput.Config
field_config = |policies, g| {
	base = { cancel_income: InterestAndCoupons, invoice_order: AbsoluteSeats, seed: 0, pot: 0, outside: Strict, policies, overrides: [] }
	ManagementSolver.game_config(base, True, g).cfg
}

# Playing the policy at every turn reproduces Game.outcome.
expect {
	same = |policies, g| {
		cfg = field_config(policies, g)
		match (ManagementSolver.walk(cfg, {}, |s, _| Ok((s, Policy))).end, Game.outcome(cfg)) {
			(Done(a), Ok(b)) => a == b
			(Failed(f), Err(reason)) => f.reason == reason
			_ => False
		}
	}
	fields.all(|policies| 1000000000.U64.until(1000000300).fold(True, |ok, g| ok and same(policies, g)))
}

# The recomputed policy plan matches a canonical successor whose world is
# the world after Game.managed.
expect {
	agrees = |policies, g| {
		cfg = field_config(policies, g)
		visit = |ok, turn| {
			policy = cfg.policies.get(turn.seat.to_u64()) ?? return Err("policy")
			succ = ManagementSolver.canonical(turn.frame.world, turn.seat, [])?
			chosen = ManagementSolver.policy_plan(turn.frame.world, turn.seat, turn.index, [], policy, succ)?
			managed = Game.managed(turn.frame, cfg, turn.seat, policy)?
			Ok((ok and chosen.world == managed.world and succ.get(chosen.id).map_ok(|x| x.world) == Ok(managed.world), Policy))
		}
		result = ManagementSolver.walk(cfg, True, visit)
		result.state and match result.end {
			Done(_) => True
			Failed(_) => False
		}
	}
	fields.all(|policies| 1000000000.U64.until(1000000003).fold(True, |ok, g| ok and agrees(policies, g)))
}

# Every state of three checklist games solves at n_A = 1: the policy plan
# and every macro match a successor.
expect {
	base = field_config([Checklist, Checklist, Checklist], 0)
	schedule = { n_a: 1, r_keep: 16, n_r: 1, b_top: 2, n_b: 1, n_c: 1, sub_den: 3, reseed: True }
	sp = { first: 1000000000, count: 3, focal_only: False, rotate: True, explore: 0, lo: 2, hi: 10 }
	lines = 1000000000.U64.until(1000000003).fold([], |out, g| out.concat(ManagementSolver.selfplay_game(base, sp, schedule, 5, g)))
	lines.len() >= 60 and lines.all(|l| !l.contains("\"error\"") and l.contains("\"checklist\":"))
}

# A position that cannot be resumed yields an error line.
expect {
	fixture = "advice 10 0 3 2 0 2\npolicies cash cash cash\norder 2\nused\ntoto 12000\nseat 6500 0 1\nseat 6500 0 1\nseat 6000 0 1\ncompanies - - - - - -\nbonds - -\njockeys - - - - -"
	schedule = { n_a: 2, r_keep: 16, n_r: 2, b_top: 2, n_b: 2, n_c: 2, sub_den: 1, reseed: True }
	match ManagementAdvice.parse(fixture) {
		Ok(p) => {
			broken = { ..p, frame: { ..p.frame, world: { ..p.frame.world, last_settled: 3 } } }
			ManagementSolver.advice_line(p, schedule, 1).starts_with("{\"g\":null,\"game_seed\":3,")
				and ManagementSolver.advice_line(broken, schedule, 1) == "{\"g\":null,\"race\":10,\"seat\":2,\"error\":\"Invalid partial management state\"}"
		}
		Err(_) => False
	}
}
