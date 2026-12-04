app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst" }

import pf.OsStr
import pf.Path
import pf.Stdout
import Betting
import BuyChallenger
import Chance
import FinancialRaceEnd
import Game
import GameInput
import HorseData
import LiveTable
import Matchups
import Race
import TournamentSettlement
import TrainingPlay
import TrainingView

# Only the regular purchase preference changes. All other decisions retain the
# protect-lead defaults, including the cancellation and near-finish certificates.
Arm : [CompanyShares, CompanyNoBets, SplitMarkers, Buying(BuyChallenger.Strategy), Existing(GameInput.Policy)]

arm : Str -> Try(Arm, Str)
arm = |name| match name {
	"split-markers" => Ok(SplitMarkers)
	"trial-three" => Ok(Buying(Three))
	"trial-four" => Ok(Buying(Four))
	"trial-both" => Ok(Buying(Both))
	"star-early" => Ok(Buying(Star))
	"fund-share" => Ok(Buying(FundShare))
	"company-shares" => Ok(CompanyShares)
	"company-no-bets" => Ok(CompanyNoBets)
	_ => Ok(Existing(GameInput.policy(name)?))
}

base = |a| match a {
	Existing(p) => p
	SplitMarkers | Buying(_) => Shares
	_ => ProtectLead
}

# Only look at public quotes and legal menu entries. Keep enough cash to enter
# the next scheduled contest with one horse. Choose at most one of these two
# companies; resume the ordinary share-priority policy after buying it.
company_move : TrainingPlay.State, TrainingPlay.Menu -> Try([Use(U64), Normal], Str)
company_move = |s, m| {
	c = s.f.world.context
	if s.spec.number > 5 or c.companies.stable == Player(m.seat) or c.companies.trainer == Player(m.seat) {
		return Ok(Normal)
	}
	person = c.players.get(m.seat.to_u64()) ?? return Err("Missing stable")
	for target in [Trainer, Stable] {
		for (i, a) in m.actions.iter().with_index() {
			match a {
				ManageAsset(Buy(slot)) => {
					lot = s.f.world.lots.get(slot) ?? return Err("Missing asset")
					if lot.asset.kind == Company(target) and person.cash - lot.asset.buy_price >= s.spec.fee {
						return Ok(Use(i))
					}
				}
				_ => {}
			}
		}
	}
	Ok(Normal)
}

# A person can rank these colors at the table before the first programmed move.
priority_colors : List(Race.Runner) -> List(Chance.Color)
priority_colors = |runners| {
	front = runners.first() ?? return []
	plain = runners.all(|r| r.horse.lane == Two and r.pos == front.pos and !r.star and !r.skip)
	leading = if plain {
		runners.keep_if(|r| r.horse.name == "Figaro").map(|r| r.horse.color)
	} else {
		[]
	}
	runners.fold(
		leading,
		|colors, r| if colors.contains(r.horse.color) {
			colors
		} else {
			colors.append(r.horse.color)
		},
	)
}

marker_destinations : I64, I64, I64 -> List(I64)
marker_destinations = |budget, first, second| {
	var $left = budget
	var $next = first
	var $chips = [-1.I64, -1, -1, -1]
	for (i, k) in [1000.I64, 500, 200, 100].iter().with_index() {
		if k <= $left {
			$chips = $chips.set(3 - i, $next) ?? crash "missing marker"
			$next = second
			$left = $left - k
		}
	}
	$chips
}

checklist_bet : TrainingPlay.State, TrainingPlay.Menu -> Try(U64, Str)
checklist_bet = |s, m| {
	colors = TrainingPlay.colors(s)
	c = s.f.world.context
	me = c.players.get(m.seat.to_u64()) ?? return Err("Missing bettor")
	cash = me.cash - (
		if s.spec.number < 10 {
			200
		} else {
			0
		}
	)
	var $pass = colors.len() < 2 or cash < 100
	if !$pass and s.spec.number == 10 {
		mark = FinancialRaceEnd.marked(s.f.world, ExcludeJockeys).map_err(|e| Str.inspect(e))?
		my_wealth = TournamentSettlement.value_at(mark.wealth_sixths, m.seat)
		$pass = Chance.seats.keep_if(|p| p != m.seat and Chance.active(c, p)).all(|p| my_wealth - TournamentSettlement.value_at(mark.wealth_sixths, p) > 6 * 34200)
	}
	chips = if $pass {
		[-1.I64, -1, -1, -1]
	} else {
		priority = priority_colors(s.runners)
		one = priority.get(0) ?? return Err("Missing first racing color")
		two = priority.get(1) ?? return Err("Missing second racing color")
		i = colors.find_first_index(|col| col == one) ?? return Err("Leading color unavailable")
		j = colors.find_first_index(|col| col == two) ?? return Err("Second color unavailable")
		marker_destinations(cash, i.to_i64_wrap(), j.to_i64_wrap())
	}
	m.actions.find_first_index(
		|action| match action {
			Wager(b) => b.chips == chips
			_ => False
		},
	).map_err(|_| "Checklist produced an illegal wager")
}

choose : TrainingPlay.State, TrainingPlay.Menu, GameInput.Config, Arm -> Try(U64, Str)
choose = |s, m, cfg, a| {
	hand = match a {
		SplitMarkers => True
		Buying(strategy) => {
			match BuyChallenger.move(s, m, strategy)? {
				Some(i) => return Ok(i)
				None => True
			}
		}
		_ => False
	}
	if hand {
		if m.phase == "bet" {
			return checklist_bet(s, m)
		}
		if m.phase == "entry" and s.spec.number == 10 {
			ps = cfg.policies.set(m.seat.to_u64(), ProtectLead) ?? return Err("Missing entrant")
			return TrainingPlay.policy_id(s, m, { ..cfg, policies: ps })
		}
	}
	if a == CompanyNoBets and m.phase == "bet" {
		return m.actions.find_first_index(
			|act| match act {
				Wager(b) => b.total == 0
				_ => False
			},
		).map_err(|_| "Missing no-bet allocation")
	}
	if (a == CompanyShares or a == CompanyNoBets) and (m.phase == "manage1" or m.phase == "manage2") {
		match company_move(s, m)? {
			Use(i) => return Ok(i)
			Normal => {}
		}
	}
	TrainingPlay.policy_id(s, m, cfg)
}

outcome : GameInput.Config, U8, Arm -> Try(Game.Outcome, Str)
outcome = |cfg, seat, a| {
	match a {
		Existing(_) => return Game.outcome(cfg)
		_ => {}
	}
	initial = TrainingPlay.start(cfg)?
	var $s = { ..initial, history: Unrecorded }
	while True {
		match TrainingPlay.next($s, cfg)? {
			Ended(_, score) => return Ok(score)
			Decision(s, m) => {
				i = if m.seat == seat {
					choose(s, m, cfg, a)?
				} else {
					TrainingPlay.policy_id(s, m, cfg)?
				}
				$s = TrainingPlay.apply(s, m, i)?
			}
		}
	}
}

profile = |a, b, c, seat, seed| {
	order = [base(a), b, c]
	ps = [0.U64, 1, 2].map(|i| order.get((i + 3 - seat.to_u64()) % 3) ?? crash "rotation")
	{ seed, pot: 0, outside: Strict, policies: ps, strip: AsLaid, cancel_income: InterestAndCoupons, invoice_order: AbsoluteSeats, overrides: [] }
}

scan : Arm, GameInput.Policy, GameInput.Policy, U64, U64, GameInput.Strip -> Try(Str, Str)
scan = |a, b, c, start, n, strip| {
	if n == 0 or n > 10000 or start > 18446744073709551615.U64 - n {
		return Err("Invalid seed block")
	}
	var $rows = []
	for i in start.until(start + n) {
		seed = Matchups.mix(i)
		seat = (i % 3).to_u8_wrap()
		cfg = { ..profile(a, b, c, seat, seed), strip }
		result = outcome(cfg, seat, a)?
		tail = match result {
			Terminal(t) => {
				u = TournamentSettlement.value_at(t.utility_sixths, seat)
				w = TournamentSettlement.value_at(t.wealth_sixths, seat)
				"${u.to_str()},${w.to_str()},${t.toto.to_str()},0"
			}
			Frontier(f) => ",,,${f.race.to_str()}"
		}
		$rows = $rows.append("${i.to_str()},${seed.to_str()},${seat.to_str()},${tail}")
	}
	Ok(Str.join_with($rows, "\n"))
}

# Ordered pre-deal policy commitments. Forecasts know only the player's own
# strategy. Both other stables are modelled as share buyers regardless of
# which policies were actually committed in the experiment.
class_game : List(Arm), U64 -> Try(Game.Outcome, Str)
class_game = |players, seed| {
	cfg : GameInput.Config
	cfg = { seed, pot: 0, outside: Strict, policies: [Shares, Shares, Shares], strip: AsLaid, cancel_income: InterestAndCoupons, invoice_order: AbsoluteSeats, overrides: [] }
	beliefs = players.map_with_index(|a, i| { ..cfg, policies: cfg.policies.set(i, base(a)) ?? crash "three players" })
	init = TrainingPlay.start(cfg)?
	var $s = { ..init, history: Unrecorded }
	while True {
		match TrainingPlay.next($s, cfg)? {
			Ended(_, result) => return Ok(result)
			Decision(s, m) => {
				i = m.seat.to_u64()
				a = players.get(i) ?? return Err("Missing actor")
				information = beliefs.get(i) ?? return Err("Missing forecast profile")
				selected = choose(s, m, information, a)?
				$s = TrainingPlay.apply(s, m, selected)?
			}
		}
	}
}

class_rows : List(Arm), List(U64) -> Try(Str, Str)
class_rows = |players, indices| {
	if players.len() != 3 or indices.is_empty() or indices.len() > 2048 {
		return Err("Invalid profile or seed range")
	}
	var $rows = []
	for i in indices {
		result = class_game(players, Matchups.mix(i))?
		tail = match result {
			Terminal(t) => {
				u = t.utility_sixths
				w = t.wealth_sixths
				"${u.p0.to_str()},${u.p1.to_str()},${u.p2.to_str()},${w.p0.to_str()},${w.p1.to_str()},${w.p2.to_str()},0"
			}
			Frontier(f) => ",,,,,,${f.race.to_str()}"
		}
		$rows = $rows.append("${i.to_str()},${tail}")
	}
	Ok(Str.join_with($rows, "\n"))
}

class_scan : List(Arm), U64, U64 -> Try(Str, Str)
class_scan = |players, start, n| {
	if n == 0 or n > 2048 or start > 18446744073709551615.U64 - n {
		return Err("Invalid seed range")
	}
	var $indices = []
	for i in start.until(start + n) {
		$indices = $indices.append(i)
	}
	class_rows(players, $indices)
}

advise = |text, a| {
	request = LiveTable.parse(text)?
	match LiveTable.reach(request)? {
		Ended(_, _) => Err("Game has ended")
		Decision(s, m) => {
			ps = request.cfg.policies.set(m.seat.to_u64(), base(a)) ?? return Err("Invalid seat")
			id = choose(s, m, { ..request.cfg, policies: ps }, a)?
			act = m.actions.get(id) ?? return Err("Illegal proposed action")
			Ok(Json.to_str({ id, seat: m.seat, race: s.spec.number, phase: m.phase, label: TrainingView.label(s, m, act), status: "fixed-policy-action" }))
		}
	}
}

main! : List(OsStr) => Try({}, _)
main! = |args| {
	words = args.map(OsStr.display)
	answer = match words {
		["policy-class-indices", a, b, c, ids] => {
			var $indices = []
			for token in ids.split_on(",") {
				$indices = $indices.append(U64.from_str(token) ?? return Err(BadIndex))
			}
			class_rows([arm(a) ?? return Err(BadArm), arm(b) ?? return Err(BadArm), arm(c) ?? return Err(BadArm)], $indices)
		}
		["policy-class", a, b, c, i, n] => class_scan([arm(a) ?? return Err(BadArm), arm(b) ?? return Err(BadArm), arm(c) ?? return Err(BadArm)], U64.from_str(i) ?? return Err(BadIndex), U64.from_str(n) ?? return Err(BadCount))
		["scan", a, b, c, i, n] => scan(arm(a) ?? return Err(BadArm), GameInput.policy(b) ?? return Err(BadOpponent), GameInput.policy(c) ?? return Err(BadOpponent), U64.from_str(i) ?? return Err(BadIndex), U64.from_str(n) ?? return Err(BadCount), AsLaid)
		["scan", a, b, c, i, n, "upright"] => scan(arm(a) ?? return Err(BadArm), GameInput.policy(b) ?? return Err(BadOpponent), GameInput.policy(c) ?? return Err(BadOpponent), U64.from_str(i) ?? return Err(BadIndex), U64.from_str(n) ?? return Err(BadCount), Upright)
		["move", a, _] => {
			file = args.last() ?? return Err(MissingFile)
			text = Path.from_os_str(file).read_utf8!()?
			advise(text, arm(a) ?? return Err(BadArm))
		}
		_ => return Err(ExpectedScanOrMoveOrPolicyClass)
	}
	Stdout.line!(answer ?? return Err(StudyFailed))
}

quote_check = || {
	cfg = profile(CompanyShares, Cash, Cash, 0.U8, 1.U64)
	init = TrainingPlay.start(cfg) ?? return False
	w = init.f.world
	c = w.context
	actor = c.players.get(0) ?? return False
	trainer = w.lots.find_first_index(|lot| lot.asset.kind == Company(Trainer)) ?? return False
	stable = w.lots.find_first_index(|lot| lot.asset.kind == Company(Stable)) ?? return False
	menu = { seat: 0.U8, phase: "manage1", actions: [PassManagement, ManageAsset(Buy(stable)), ManageAsset(Buy(trainer))] }
	probe = |cash, number, has_company| {
		ps = c.players.set(0, { ..actor, cash }) ?? crash "seat 0"
		companies = if has_company {
			{ ..c.companies, stable: Player(0) }
		} else {
			c.companies
		}
		world = { ..w, context: { ..c, players: ps, companies } }
		s = { ..init, f: { ..init.f, world }, spec: { ..init.spec, number, fee: 200 } }
		company_move(s, menu)
	}
	probe(10200, 5, False) == Ok(Use(2)) and probe(10199, 5, False) == Ok(Use(1)) and
		probe(6200, 2, False) == Ok(Use(1)) and probe(6199, 2, False) == Ok(Normal) and
			probe(20000, 6, False) == Ok(Normal) and probe(20000, 2, True) == Ok(Normal)
}
expect quote_check()

expect marker_destinations(1800, 1, 2) == [2, 2, 2, 1] and marker_destinations(900, 1, 2) == [2, 2, 1, -1] and marker_destinations(1100, 1, 2) == [2, -1, -1, 1] and marker_destinations(99, 1, 2) == [-1, -1, -1, -1]

checklist_checks = || {
	cfg = profile(SplitMarkers, Cash, Cash, 0.U8, 3.U64)
	init = TrainingPlay.start(cfg) ?? return False
	tristan = Race.runner(HorseData.find("Tristan") ?? return False)
	figaro = Race.runner(HorseData.find("Figaro") ?? return False)
	caruso = Race.runner(HorseData.find("Caruso") ?? return False)
	vitesse = Race.runner(HorseData.find("Vitesse") ?? return False)
	distinct = priority_colors([tristan, caruso, figaro]) == [White, Black, Blue] and
		priority_colors([{ ..tristan, star: True }, caruso, figaro]) == [Black, Blue, White] and
			priority_colors([tristan, { ..caruso, pos: 1 }, figaro]) == [Black, Blue, White] and
				priority_colors([tristan, { ..caruso, skip: True }, figaro]) == [Black, Blue, White] and
					priority_colors([tristan, vitesse, figaro]) == [Black, White]
	m = { seat: 0.U8, phase: "bet", actions: Betting.legal(2, 1800).map(|b| Wager(b)) }
	w = init.f.world
	c = w.context
	p = c.players.get(0) ?? return False
	bet = |extra| {
		ps = c.players.set(0, { ..p, cash: p.cash + extra }) ?? crash "missing seat"
		state = { ..init, spec: { ..init.spec, number: 10 }, runners: [tristan, figaro], f: { ..init.f, world: { ..w, context: { ..c, players: ps } } } }
		checklist_bet(state, m)
	}
	full = m.actions.find_first_index(
		|a| match a {
			Wager(b) => b.chips == [0, 0, 0, 1]
			_ => False
		},
	) ?? return False
	distinct and bet(34200) == Ok(full) and bet(34201) == Ok(0)
}
expect checklist_checks()
