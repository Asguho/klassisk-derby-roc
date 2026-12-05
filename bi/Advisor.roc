import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Market
import engine.Matchups
import engine.Plans
import engine.Programme
import engine.TournamentSettlement
import StateFeatures
import ValueModel

# The backward-induction model at play time. A cell "rR_mM" is the state of
# race R with M seats still to manage this race (M = 0 is the state after the
# last manager, before entries and the race). Each cell has a fitted model of
# every seat's chance of winning the game; a seat manages by picking the
# successor whose next-cell value is best for itself.
Advisor := {}.{
	load : Str -> Try(Models, Str)
	load = |bundle| ValueModel.parse_bundle(bundle)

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
		for s in Plans.canonical(world, seat, [])? {
			$out = $out.append({ actions: s.actions, world: s.world, value: value(models, s.world, order, rest)? })
		}
		Ok($out.map_with_index(|r, i| (r, i)).sort_with(|(a, i), (b, j)| if own(a.value, seat) > own(b.value, seat) { Before } else if own(a.value, seat) < own(b.value, seat) { After } else if i < j { Before } else if i > j { After } else { Same }).map(|(r, _)| r))
	}

	best : Models, Market.World, List(U8), List(U8) -> Try(Ranked, Str)
	best = |models, world, order, remaining| {
		seat = remaining.first() ?? return Err("No seat to manage")
		rest = remaining.drop_first(1)
		var $top = Err("No plan")
		for s in Plans.canonical(world, seat, [])? {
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

}
