import ExactActionTable
import Cancelled
import engine.Chance
import engine.Economy
import FinalFile
import engine.HorseData
import engine.Market
import SuffixFile
import WinReachability

CancelledFile :: [].{
	Config : { world : Market.World, order : List(U8), used : List(Economy.Category), terms : Cancelled.Terms, budget : U64 }
	parse_holdings : Str, U8 -> Try(Config, Str)
	parse_holdings = |source,race| {
        if race < 1 or race > 10 {return Err("Invalid race number")}
		lines = source.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		initial = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? return Err("missing market data")
		var $w = initial
		var $c = { ..initial.context, race, horses: initial.context.horses.map(|h| { ..h, owner: Bank }) }
		var $seen = []
		var $ids = []
		var $players = []
		var $exits = []
		var $bonds = []
		var $jockeys = []
		var $order = []
		var $used = []
		var $budget = 0
		var $terms = { income: NoScheduledIncome, jockeys: ExcludeJockeys, grouped: True }
		for line in lines {
			words = SuffixFile.words(line)
			label = words.first() ?? return Err("empty data row")
			if label != "seat" and label != "horse" {
				if $seen.contains(label) {
					return Err("duplicate ${label} row")
				}
				$seen = $seen.append(label)
			}
			match words {
				["management", budget, mode, income, jockeys] => {
					$budget = U64.from_str(budget) ?? return Err("invalid node budget")
					grouped = match mode {
						"grouped" => True
						"raw" => False
						_ => return Err("expected grouped or raw")
					}
					payments = match income {
						"scheduled" => InterestAndCoupons
						"none" => NoScheduledIncome
						_ => return Err("expected scheduled or none")
					}
					valuation = match jockeys {
						"count-jockeys" => CountJockeys
						"exclude-jockeys" => ExcludeJockeys
						_ => return Err("expected count-jockeys or exclude-jockeys")
					}
					$terms = { income: payments, jockeys: valuation, grouped }
				}
				["exited", .. as exits] => {
					for token in exits {
						seat = U8.from_str(token) ?? return Err("invalid exited seat")
						if seat > 2 or $exits.contains(seat) { return Err("expected distinct exited seats in 0..2") }
						$exits = $exits.append(seat)
					}
				}
				["order", .. as seats] => {
					for s in seats {
						$order = $order.append(U8.from_str(s) ?? return Err("invalid manager seat"))
					}
				}
				["used", .. as cats] => {
					for c in cats {
						cat = match c {
							"buy" => Buying
							"sell" => Selling
							"borrow" => Borrowing
							"repay" => Repaying
							_ => return Err("unknown action category")
						}
						$used = $used.append(cat)
					}
				}
				["toto", pot] => {
					$c = { ..$c, pot: FinalFile.integer(pot)? }
				}
				["seat", cash, debt, shares] => {
					$players = $players.append({ eliminated: False, cash: FinalFile.integer(cash)?, debt: FinalFile.integer(debt)?, shares: FinalFile.integer(shares)?, insured: False })
				}
				["companies", .. as tokens] => {
					who = FinalFile.owners(tokens)?
					match who {
						[jockey, stable, insurer, trainer, lender, agency] => {
							$c = { ..$c, companies: { jockey, stable, insurer, trainer, lender, agency } }
						}
						_ => return Err("expected six company owners")
					}
				}
				["bonds", a, b] => {
					$bonds = FinalFile.owners([a, b])?
				}
				["jockeys", a, b, c, d, e] => {
					$jockeys = FinalFile.owners([a, b, c, d, e])?
				}
				["horse", id_text, owner_text, wins_text, sick_text] => {
					id = U64.from_str(id_text) ?? return Err("invalid horse id, expected 0..19")
					if $ids.contains(id) {
						return Err("duplicate horse id")
					}
					$ids = $ids.append(id)
					card = HorseData.all.get(id) ?? return Err("unknown horse id")
					owner = (FinalFile.owners([owner_text])?).first() ?? return Err("unknown horse owner")
					wins = U64.from_str(wins_text) ?? return Err("invalid horse wins")
					before = $c.horses.get(id) ?? return Err("missing horse in market")
					possible = WinReachability.layers(before.age.to_i64()).get(race.to_u64()-1) ?? return Err("invalid horse age")
					if wins >= race.to_u64() or !possible.contains(wins.to_i64_wrap()) {
						return Err("unreachable individual win count before this race")
					}
					value = HorseData.value(card, wins) ?? return Err("horse value unavailable")
					sick = match sick_text {
						"0" => False
						"1" => True
						_ => return Err("expected sickness 0 or 1")
					}
					horse = { ..before, owner, sick, value: value.to_i64_wrap(), buy_price: value.to_i64_wrap() }
					$c = { ..$c, horses: $c.horses.set(id, horse) ?? return Err("missing horse") }
					$w = { ..$w, wins: $w.wins.set(id, { id: id.to_u8_wrap(), wins }) ?? return Err("missing win record") }
				}
				_ => return Err("invalid management line ${label}")
			}
		}
		seen = $seen
		if !["management", "order", "used", "toto", "companies", "bonds", "jockeys"].all(|key| seen.contains(key)) or $players.len() != 3 {
			return Err("missing management settings, inventory or three player rows")
		}
		$c = { ..$c, players: $players.map_with_index(|p, i| { ..p, eliminated: $exits.contains(i.to_u8_wrap()) }) }
		for seat in $exits {
			owner = Player(seat)
			p = $c.players.get(seat.to_u64()) ?? return Err("invalid exited seat")
			if $order.contains(seat) or p.shares != 0 or Chance.company_list($c.companies).contains(owner) or $bonds.contains(owner) or $jockeys.contains(owner) or $c.horses.any(|h| h.owner == owner) {
				return Err("an exited seat cannot own assets or act")
			}
		}
		match $c.companies.lender {
			Player(s) => if Cancelled.get($players, s.to_u64()).debt != 0 {
				return Err("private-bank owner must be debt-free")
			}
			_ => {}
		}
		if $players.any(|p| p.cash > 1_000_000_000) or $c.pot > 1_000_000_000 {
			return Err("cash and pot limit is 1000000000")
		}
		w = Market.from_context($c, $w.wins, $bonds, $jockeys) ?? return Err("invalid holdings or inventory")
		Ok({ world: w, order: $order, used: $used, terms: $terms, budget: $budget })
	}
    parse : Str -> Try(Config,Str)
    parse = |source| {
        c = parse_holdings(source,10)?
        Cancelled.check(c.world,c.order,c.used)?
        Ok(c)
    }

	action_table : Str -> Try(Str, Str)
	action_table = |text| {
		c = parse(text)?
		seat = c.order.first() ?? return Ok(ExactActionTable.no_decision("cancelled-final-management", "no remaining manager", 10))
		phase = Market.phase(c.world, seat, c.used) ?? return Err("Invalid market")
		plans = Economy.plans(phase)
		var $rows = []
		var $total = 0.U64
		for (i, plan) in plans.iter().with_index() {
			world = Market.install(c.world, seat, phase, plan.result) ?? return Err("Market rejected legal plan")
			share = c.budget // plans.len() + (if i < c.budget % plans.len() { 1 } else { 0 })
			v = Cancelled.visit(world, c.order.drop_first(1), [], c.terms, {remaining: share, nodes: 0, leaves: 0, branches: 0, merged: 0, stranded: 0})?
			$total = $total + v.stats.nodes
			value = v.value
			actions = plan.actions.map(|act| Cancelled.action_text(c.world, act))
			label = if actions.is_empty() { "Pass" } else { Str.join_with(actions, " then ") }
			money = Cancelled.own(value.wealth, seat).to_i128()
			$rows = $rows.append({ id: i, label, raw: Str.inspect(plan.actions), lo: Cancelled.own(value.low, seat).to_i128(), hi: Cancelled.own(value.high, seat).to_i128(), money_known: value.exact, money_lo: money, money_hi: money })
		}
		ref = plans.find_first_index(|plan| plan.actions.is_empty()) ?? return Err("Missing pass")
		ExactActionTable.json({phase: "management", race: 10, seat: seat.to_u64(), reference: ref, den: 6, money_den: 6, work: $total, scope: "cancelled-final-management", model: "Sequential management; race ten necessarily cancels under the specified rules" }, $rows)
	}

	run : Str -> Try(Str, Str)
	run = |source| {
		c = parse(source)?
		Cancelled.report(c.world, c.order, c.used, c.terms, c.budget)
	}
}

fixture = "management 50000 grouped none exclude-jockeys\norder 2\nused\ntoto 400000\nseat 0 0 1\nseat 0 0 1\nseat 6000 0 1\ncompanies - - - - - -\nbonds - -\njockeys - - - - -\nhorse 0 - 1 0"
expect {
	cfg = CancelledFile.parse(fixture) ?? crash "valid management fixture"
	st = { nodes: 0.U64, leaves: 0.U64, branches: 0.U64, merged: 0.U64, stranded: 0.U64, remaining: 50000.U64 }
	compressed = Cancelled.visit(cfg.world, cfg.order, cfg.used, cfg.terms, st) ?? crash "grouped search"
	raw = Cancelled.visit(cfg.world, cfg.order, cfg.used, { ..cfg.terms, grouped: False }, st) ?? crash "raw search"
	compressed.value == raw.value and compressed.value.exact and compressed.value.low == { p0: 0, p1: 0, p2: 6 } and compressed.value.wealth == { p0: 240000, p1: 240000, p2: 1920000 } and compressed.stats.merged > 0 and compressed.stats.leaves < raw.stats.leaves
}
expect CancelledFile.parse(fixture.concat("\nhorse 1 - 1 0")).is_ok()
expect CancelledFile.parse(fixture.concat("\nhorse 1 0 1 0")).is_err()
expect {
	cfg = CancelledFile.parse(fixture.concat("\nhorse 1 - 1 0")) ?? crash "one remaining buyer"
	Cancelled.check(cfg.world, [0, 2], []).is_err() and Cancelled.check(cfg.world, [0, 2], [Buying]).is_ok()
}
expect CancelledFile.parse(fixture.concat("\nhorse 1 - 1 1")).is_ok()
expect CancelledFile.parse(fixture.concat("\nhorse 0 2 0 0")).is_err()
expect {
	cfg = CancelledFile.parse(fixture) ?? crash "valid management fixture"
	st = { nodes: 0.U64, leaves: 0.U64, branches: 0.U64, merged: 0.U64, stranded: 0.U64, remaining: 1.U64 }
	limited = Cancelled.visit(cfg.world, cfg.order, cfg.used, cfg.terms, st) ?? crash "bounded search"
	!limited.value.exact and limited.value.low == { p0: 0, p1: 0, p2: 0 } and limited.value.high == { p0: 6, p1: 6, p2: 6 }
}


expect {
	exit_input = fixture.replace_each("seat 0 0 1", "seat 0 100000 0").concat("\nexited 0")
	match CancelledFile.parse(exit_input) {
		Ok(cfg) => !Chance.active(cfg.world.context, 0) and Chance.active(cfg.world.context, 1)
			and CancelledFile.parse(exit_input.replace_each("order 2", "order 0")).is_err()
			and CancelledFile.parse(exit_input.replace_each("exited 0", "exited 0 0")).is_err()
		Err(_) => False
	}
}
