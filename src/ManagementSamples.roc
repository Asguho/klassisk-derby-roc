import Cancelled
import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Market
import engine.Matchups
import engine.Programme
import engine.Setup

ManagementSamples := {}.{
	Position : { frame : Game.Frame, config : GameInput.Config, order : List(U8), used : List(Economy.Category), trials : U64, cap : U64 }
	Evaluation : { actions : List(Economy.Action), after : Chance.PlayerState, sum : I64, wealth : I128, frontier : U64, reasons : Dict(Str, U64) }
	# -1 denotes an unresolved utility. Completed utilities range from 0 to 6.
	Mode : [Marginal, RecordPass, Compare(List(I64))]
	Paired : { lo_sum : I64, hi_sum : I64, sq_sum : I64, missing : U64 }
	Profile : { evaluation : Evaluation, paired : Paired, pass : List(I64) }
	zero : Paired
	zero = { lo_sum: 0, hi_sum: 0, sq_sum: 0, missing: 0 }

	pair : Paired, I64, I64 -> Paired
	pair = |t, own, pass| {
		own_l = own.max(0)
		pass_l = pass.max(0)
		own_h = if own < 0 {
			6
		} else {
			own
		}
		pass_h = if pass < 0 {
			6
		} else {
			pass
		}
		d = own - pass
		known = own >= 0 and pass >= 0
		{
			lo_sum: t.lo_sum + own_l - pass_h,
			hi_sum: t.hi_sum + own_h - pass_l,
			sq_sum: t.sq_sum + (
				if known {
					d * d
				} else {
					0
				}
			),
			missing: t.missing + (
				if known {
					0
				} else {
					1
				}
			),
		}
	}

	Observation : { utils : List(I8), wealth : I128, wealth2 : I128, frontier : U64, reasons : Dict(Str, U64) }

	# Wealth sums are in sixths of a krone.
	observe : Position, U8, Market.World, { seed : U64, from : U64, to : U64, reseed : Bool } -> Try(Observation, Str)
	observe = |p, seat, world, range| {
		var $obs = { utils: List.with_capacity(range.to - range.from), wealth: 0.I128, wealth2: 0.I128, frontier: 0.U64, reasons: Dict.empty() }
		for i in range.from.until(range.to) {
			stream = Matchups.race_seed(range.seed, i)
			seeding = if range.reseed {
				PerRace(stream)
			} else {
				Carry
			}
			result = Game.resume_management_seeded({ ..p.frame, world, seed: stream }, p.config, p.order.drop_first(1), seeding)?
			$obs = match result {
				Terminal(t) => {
					wealth = Cancelled.own(t.wealth_sixths, seat).to_i128()
					{ ..$obs, utils: $obs.utils.append(Cancelled.own(t.utility_sixths, seat).to_i8_wrap()), wealth: $obs.wealth + wealth, wealth2: $obs.wealth2 + wealth * wealth }
				}
				Frontier(f) => {
					key = "race ${f.race.to_str()} ${f.reason}"
					{ ..$obs, utils: $obs.utils.append(-1), frontier: $obs.frontier + 1, reasons: $obs.reasons.insert(key, ($obs.reasons.get(key) ?? 0) + 1) }
				}
			}
		}
		Ok($obs)
	}

	roll : Position, U8, Economy.Plan, Mode -> Try(Profile, Str)
	roll = |p, seat, plan, mode| {
		var $w = p.frame.world
		var $used = p.used
		for act in plan.actions {
			step = Market.act($w, seat, $used, act) ?? return Err("management action no longer legal")
			$w = step.world
			$used = step.used
		}
		after = $w.context.players.get(seat.to_u64()) ?? return Err("missing focal portfolio")
		obs = observe(p, seat, $w, { seed: p.config.seed, from: 0, to: p.trials, reseed: False })?
		observed = obs.utils.map(|u| u.to_i64())
		sum = observed.fold(0.I64, |total, u| total + u.max(0))
		evaluation = { actions: plan.actions, after, sum, wealth: obs.wealth, frontier: obs.frontier, reasons: obs.reasons }
		match mode {
			RecordPass => Ok({ evaluation, paired: zero, pass: observed })
			Compare(refs) => {
				var $pairs = zero
				for (i, own) in observed.iter().with_index() {
					ref = refs.get(i) ?? return Err("missing paired pass rollout")
					$pairs = pair($pairs, own, ref)
				}
				Ok({ evaluation, paired: $pairs, pass: [] })
			}
			Marginal => Ok({ evaluation, paired: zero, pass: [] })
		}
	}

	# Upward rounded ln(40*K), with K the number of simultaneous two-sided endpoints.
	radius : U64, U64 -> F64
	radius = |k, n| {
		var $power = 1.U64
		var $bits = 0.U64
		while $power < 40 * k {
			$power = $power * 2
			$bits = $bits + 1
		}
		F64.sqrt(($bits.to_f64() * 0.693148.F64) / (2.F64 * n.to_f64()))
	}

	race_two : {} -> Try({ position : Position, seat : U8 }, Str)
	race_two = |{}| {
		cfg = GameInput.parse("game 2023 0 2\npolicies cash shares horses")?
		(rng, idx) = Matchups.index(cfg.seed, 180)
		deal = Setup.opening().get(idx) ?? return Err("deal")
		opening = Market.opening(deal, 0) ?? return Err("opening")
		f = { world: opening, seed: rng, deal, next_seat: deal.first, deck: Chance.fresh_deck({}), held: [], log: [], used: [], frontier: "", record: False }
		one = Game.cycle(f, cfg, Programme.schedule.first() ?? return Err("programme"))?
		world = FinancialRaceEnd.next_race(one.world).map_err(|e| Str.inspect(e))?
		order = Game.rotation(Setup.starter(deal, 2) ?? return Err("starter"))
		seat = order.first() ?? return Err("order")
		Ok({ position: { frame: { ..one, world }, config: cfg, order, used: [], trials: 8, cap: 0 }, seat })
	}

	splits_exactly = |reseed| {
		s = race_two({}) ?? return False
		w = s.position.frame.world
		whole = observe(s.position, s.seat, w, { seed: 5, from: 0, to: 8, reseed }) ?? return False
		head = observe(s.position, s.seat, w, { seed: 5, from: 0, to: 3, reseed }) ?? return False
		tail = observe(s.position, s.seat, w, { seed: 5, from: 3, to: 8, reseed }) ?? return False
		whole.utils.len() == 8 and whole.utils == head.utils.concat(tail.utils) and whole.wealth == head.wealth + tail.wealth
			and whole.wealth2 == head.wealth2 + tail.wealth2 and whole.frontier == head.frontier + tail.frontier
	}
	expect splits_exactly(False)
	expect splits_exactly(True)

	reseeding_changes_streams = || {
		s = race_two({}) ?? return False
		w = s.position.frame.world
		carry = observe(s.position, s.seat, w, { seed: 5, from: 0, to: 8, reseed: False }) ?? return False
		reseed = observe(s.position, s.seat, w, { seed: 5, from: 0, to: 8, reseed: True }) ?? return False
		carry.wealth != reseed.wealth
	}
	expect reseeding_changes_streams()
}
