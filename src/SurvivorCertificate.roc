import engine.Board
import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Market
import engine.Programme
import engine.Race
import engine.RaceFinance
import engine.TournamentSettlement

SurvivorCertificate := {}.{
	Plan : [Pass, Repay, SellAndRepay]
	Witness : { seat : U8, plan : Plan, remaining : U8, wealth_sixths : I64 }
	Result : [Certified(Witness), Unknown, Inapplicable]

	# A single legal continuation earning unit utility saturates the primary
	# objective when every remaining decision belongs to the only survivor.
	prove : Game.Frame, GameInput.Config -> Try(Result, Str)
	prove = |f, cfg| {
		if !f.frontier.is_empty() or f.world.last_settled >= 10 or (f.world.last_settled > 0 and f.world.last_settled != f.world.context.race) {
			return Ok(Inapplicable)
		}
		seat = match Game.turn_order(f) {
			[p] => p
			_ => return Ok(Inapplicable)
		}
		for plan in [Pass, Repay, SellAndRepay] {
			result = run_plan(f, { ..cfg, overrides: [] }, seat, plan)?
			match result {
				Certified(_) => return Ok(result)
				_ => {}
			}
		}
		Ok(Unknown)
	}

	run_plan : Game.Frame, GameInput.Config, U8, Plan -> Try(Result, Str)
	run_plan = |frame, cfg, seat, plan| {
		var $f = { ..frame, record: False }
		for spec in Programme.schedule.keep_if(|r| r.number > frame.world.last_settled.to_i64()) {
			if spec.number > 1 {
				w = FinancialRaceEnd.next_race($f.world).map_err(|e| Str.inspect(e))?
				$f = { ..$f, world: manage(w, seat, plan)? }
			}
			menus = Game.entry_options($f, seat, spec)?
			if !menus.contains([]) {
				return Err("Withdrawal is unavailable")
			}
			$f = Game.play_race($f, cfg, [seat], [[]], spec)?
			if !$f.frontier.is_empty() or Game.turn_order($f) != [seat] {
				return Ok(Unknown)
			}
		}
		score = FinancialRaceEnd.score($f.world).map_err(|e| Str.inspect(e))?
		if TournamentSettlement.value_at(score.utility_sixths, seat) != 6 {
			return Ok(Unknown)
		}
		Ok(Certified({ seat, plan, remaining: 10 - frame.world.last_settled, wealth_sixths: TournamentSettlement.value_at(score.wealth_sixths, seat) }))
	}

	manage : Market.World, U8, Plan -> Try(Market.World, Str)
	manage = |w, seat, plan| {
		if plan == Pass {
			return Ok(w)
		}
		start = Market.phase(w, seat, []).map_err(|e| Str.inspect(e))?
		if start.debt == 0 {
			return Ok(w)
		}
		var $world = w
		var $used = []
		if plan == SellAndRepay and start.cash < start.debt {
			var $price = 0.I64
			var $slot = 0.U64
			for (i, a) in start.assets.iter().with_index() {
				if a.stock == Owned and a.sellable and a.sale_price > $price {
					$price = a.sale_price
					$slot = i
				}
			}
			if $price != 0 {
				sold = Market.act(w, seat, [], Sell($slot)).map_err(|e| Str.inspect(e))?
				$world = sold.world
				$used = sold.used
			}
		}
		p = $world.context.players.get(seat.to_u64()) ?? return Err("Missing player")
		for d in Economy.debts {
			if d < p.debt and p.debt - d <= p.cash {
				paid = Market.act($world, seat, $used, RepayTo(d)).map_err(|e| Str.inspect(e))?
				return Ok(paid.world)
			}
		}
		Ok($world)
	}

	# The final red landing and any financial choice it caused are behind all
	# live horses. Claims on the survivor's own horses have nonnegative net
	# cash under all three supported payer rules. No future entry is needed.
	racing_safe : RaceFinance.State -> Bool
	racing_safe = |s| {
		if s.pending != Idle or s.race.phase == Red { return False }
		c = s.world.context
		seat = match Chance.seats.keep_if(|v| Chance.active(c, v)) {
			[v] => v
			_ => return False
		}
		for r in Race.active(s.race) {
			id = RaceFinance.horse_id(r) ?? return False
			if !c.horses.any(|h| h.id == id and h.in_race and h.owner == Player(seat)) or Board.chances(r.horse.lane).any(|f| f > r.pos) {
				return False
			}
		}
		person = c.players.get(seat.to_u64()) ?? return False
		interest = Economy.interest(person.debt) ?? return False
		coupon = s.world.lots.keep_if(|l| l.asset.kind == Bond and l.owner == Player(seat)).map(|l| l.asset.buy_price // 10).sum()
		person.cash >= (11 - c.race.to_i64()) * (interest - coupon).max(0)
	}

	expect {
		fixture = |_| {
			cfg = GameInput.parse("game 1 0 0\npolicies cash cash cash") ?? return False
			f = Game.initial_frame(cfg, False) ?? return False
			if prove(f, cfg) != Ok(Inapplicable) {
				return False
			}
			c = f.world.context
			horses = c.horses.map(|h| { ..h, owner: Bank })
			players = c.players.map_with_index(|p, i| { ..p, debt: if i == 0 { 2000 } else { 100000 }, cash: 2000 })
			w = { ..f.world, context: { ..c, horses, players }, last_settled: 1 }
			one = Market.eliminate(w, 1) ?? return False
			two = Market.eliminate(one, 2) ?? return False
			r = RaceFinance.example({})
			late_world = { ..two, context: { ..two.context, horses: two.context.horses.map(|h| if h.id < 2 { { ..h, in_race: True, owner: Player(0) } } else { h }) } }
			late = { ..r, world: late_world, race: { ..r.race, runners: r.race.runners.take_first(2).map(|h| { ..h, pos: Board.goal(h.horse.lane) - 1 }) } }
			if !racing_safe(late) or racing_safe({ ..late, race: { ..late.race, phase: Red } }) or racing_safe({ ..late, race: r.race }) { return False }
			match prove({ ..f, world: two }, cfg) {
				Ok(Certified(v)) => v.seat == 0 and v.remaining == 9 and v.plan == Pass
				_ => False
			}
		}
		fixture({})
	}
}
