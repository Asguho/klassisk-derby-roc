app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import engine.Economy
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Market
import engine.Matchups
import engine.Programme

access : Economy.Phase, U64 -> Try(Economy.Plan, Str)
access = |p, i| {
	match Economy.apply(p, Buy(i)) {
		Ok(result) => Ok({ actions: [Buy(i)], result })
		Err(_) => {
			borrowed = Economy.apply(p, Borrow) ?? return Err("no bridge")
			result = Economy.apply(borrowed, Buy(i)) ?? return Err("unavailable")
			Ok({ actions: [Borrow, Buy(i)], result })
		}
	}
}

# All arithmetic for the two-standard-error gate uses integer utility sixths.
Samples : { name : Str, utilities : List(I64) }

Selection : { n : U64, point : Str, cautious : Str }

select_samples : List(Samples) -> Try(List(Selection), Str)
select_samples = |rows| {
	ref = rows.first() ?? return Err("missing pass")
	if ref.name != "Pass" or rows.any(|r| r.utilities.len() != ref.utilities.len()) {
		return Err("unmatched trial vectors")
	}
	if rows.any(|r| r.utilities.any(|v| ![0, 2, 3, 6].contains(v))) {
		return Ok([])
	}
	var $choices = []
	for count in [16.U64, 64, 256, 1024] {
		if count > ref.utilities.len() {
			break
		}
		var $best = { gain: 0.I64, name: "Pass" }
		var $safe = $best
		n = count.to_i64_wrap()
		for row in rows.drop_first(1) {
			var $gain = 0.I64
			var $squares = 0.I64
			for i in (0.U64).until(count) {
				d = (row.utilities.get(i) ?? return Err("sample")) - (ref.utilities.get(i) ?? return Err("reference"))
				$gain = $gain + d
				$squares = $squares + d * d
			}
			if $gain > $best.gain {
				$best = { gain: $gain, name: row.name }
			}
			if $gain > $safe.gain and (n - 1) * $gain * $gain > 4 * (n * $squares - $gain * $gain) {
				$safe = { gain: $gain, name: row.name }
			}
		}
		$choices = $choices.append({ n: count, point: $best.name, cautious: $safe.name })
	}
	Ok($choices)
}

study : U64, U64, U64, U64, Str -> Try(Str, Str)
study = |game_seed, target, base, n, rivals| {
	if target < 2 or target > 10 or n > 100000 {
		return Err("invalid race or trial count")
	}
	cfg = GameInput.parse("game ${game_seed.to_str()} 0 strict\npolicies shares ${rivals} cash")?
	var $f = Game.initial_frame(cfg, False)?
	for spec in Programme.schedule.take_first(target - 1) {
		$f = Game.cycle($f, cfg, spec)?
		if !$f.frontier.is_empty() {
			return Err("opening frontier")
		}
	}
	w = FinancialRaceEnd.next_race($f.world) ?? return Err("invalid boundary")
	$f = { ..$f, world: w }
	order = Game.turn_order($f)
	i = order.find_first_index(|x| x == 0) ?? return Err("focal exited")
	for seat in order.take_first(i) {
		$f = Game.managed($f, cfg, seat, cfg.policies.get(seat.to_u64()) ?? return Err("bad seats"))?
	}
	world = $f.world
	p = Market.phase(world, 0, []) ?? return Err("bad market")
	pass = { actions: [], result: p }
	var $plans = [{ name: "Pass", plan: pass }]
	for debt in Economy.debts {
		match Economy.apply(p, RepayTo(debt)) {
			Ok(result) if result.cash >= 2000 => {
				$plans = $plans.append({ name: "Repay", plan: { actions: [RepayTo(debt)], result } })
				break
			}
			_ => {}
		}
	}
	for (slot, item) in p.assets.iter().with_index() {
		name = match item.kind {
			Share => "Share"
			Company(Stable) => "Stable"
			Company(Trainer) => "Trainer"
			Company(Insurer) => "Insurer"
			Bond if item.buy_price == 25000 => "SmallBond"
			_ => ""
		}
		if !name.is_empty() and !$plans.any(|a| a.name == name) {
			match access(p, slot) {
				Ok(plan) => {
					$plans = $plans.append({ name, plan })
				}
				Err(_) => {}
			}
		}
	}
	shares = world.context.players.map(|pl| pl.shares)
	own = shares.get(0) ?? return Err("no focal")
	rival = (shares.get(1) ?? return Err("no rival")).max(shares.get(2) ?? return Err("no rival"))
	pot = world.context.pot
	pivot = own <= rival and own + 1 >= rival
	worthwhile = pot >= 60000 or (pot >= 12000 and pivot)
	choose = |stable_floor, stable_loan, share_floor, share_loan| {
		var $wanted = []
		if target <= 4 {
			$wanted = $wanted.append("Stable")
		}
		if worthwhile {
			$wanted = $wanted.append("Share")
		}
		for name in $wanted {
			reserve = if name == "Stable" {
				stable_floor
			} else {
				share_floor
			}
			borrow = if name == "Stable" {
				stable_loan
			} else {
				share_loan
			}
			selected = $plans.find_first(|a| a.name == name and (borrow or a.plan.actions.len() == 1) and a.plan.result.cash >= reserve)
			if selected.is_ok() {
				return name
			}
		}
		if $plans.any(|a| a.name == "Repay") {
			"Repay"
		} else {
			"Pass"
		}
	}
	cautious = choose(2000, False, 2000, False)
	aggressive = choose(0, True, 0, True)
	guarded = choose(
		1500,
		True,
		if pot >= 60000 {
			0
		} else {
			2000
		},
		False,
	)
	var $result = []
	for row in $plans {
		var $world = world
		var $used = []
		for a in row.plan.actions {
			moved = Market.act($world, 0, $used, a) ?? return Err("illegal candidate")
			$world = moved.world
			$used = moved.used
		}
		var $observed = []
		for j in (0.U64).until(n) {
			seed = Matchups.race_seed(base, j)
			out = Game.resume_management({ ..$f, world: $world, seed }, cfg, order.drop_first(i + 1))?
			u = match out {
				Terminal(t) => t.utility_sixths.p0
				Frontier(_) => -1
			}
			$observed = $observed.append(u)
		}
		$result = $result.append({ name: row.name, actions: Str.inspect(row.plan.actions), cash_after: row.plan.result.cash, debt_after: row.plan.result.debt, utilities: $observed })
	}
	planning_choices = select_samples($result.map(|r| { name: r.name, utilities: r.utilities }))?
	Ok(Json.to_str({ planning_choices, game_seed, target, base, n, rivals, cash: p.cash, debt: p.debt, pot, shares, aggressive, cautious, guarded, rows: $result }))
}

main! = |args| {
	match args.map(OsStr.display) {
		[g, r, b, n, rival] => match study(U64.from_str(g) ?? return Err(BadGame), U64.from_str(r) ?? return Err(BadRace), U64.from_str(b) ?? return Err(BadSeed), U64.from_str(n) ?? return Err(BadCount), rival) {
			Ok(out) => Stdout.line!(out)
			Err(reason) => {
				Stdout.line!(reason)?
				Err(StudyError)
			}
		}
		_ => Err(BadArguments)
	}
}

expect {
	none = (0.U64).until(16).map(|_| 0.I64).collect()
	few = none.set(0, 6).ok_or(none)
	all_gain = (0.U64).until(16).map(|_| 6.I64).collect()
	a = { name: "Pass", utilities: none }
	b = { name: "Share", utilities: few }
	c = { name: "Trainer", utilities: all_gain }
	select_samples([a, b]) == Ok([{ n: 16, point: "Share", cautious: "Pass" }]) and
		select_samples([a, b, c]) == Ok([{ n: 16, point: "Trainer", cautious: "Trainer" }])
}
