import Cancelled
import Chance
import Economy
import Game
import GameInput
import Market
import Matchups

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
		var $eval = { actions: plan.actions, after, sum: 0.I64, wealth: 0.I128, frontier: 0.U64, reasons: Dict.empty() }
		var $pairs = zero
		var $pass = []
		for i in (0.U64).until(p.trials) {
			stream = Matchups.race_seed(p.config.seed, i)
			result = Game.resume_management({ ..p.frame, world: $w, seed: stream }, p.config, p.order.drop_first(1))?
			observed = match result {
				Terminal(t) => {
					utility = Cancelled.own(t.utility_sixths, seat)
					$eval = { ..$eval, sum: $eval.sum + utility, wealth: $eval.wealth + Cancelled.own(t.wealth_sixths, seat).to_i128() }
					utility
				}
				Frontier(f) => {
					key = "race ${f.race.to_str()} ${f.reason}"
					$eval = { ..$eval, frontier: $eval.frontier + 1, reasons: $eval.reasons.insert(key, ($eval.reasons.get(key) ?? 0) + 1) }
					-1
				}
			}
			match mode {
				RecordPass => {
					$pass = $pass.append(observed)
				}
				Compare(refs) => {
					ref = refs.get(i) ?? return Err("missing paired pass rollout")
					$pairs = pair($pairs, observed, ref)
				}
				Marginal => {}
			}
		}
		Ok({ evaluation: $eval, paired: $pairs, pass: $pass })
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
}
