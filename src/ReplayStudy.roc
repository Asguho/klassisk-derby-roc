app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.Stdout
import pf.OsStr
import engine.Chance
import engine.Deck
import engine.FinanceSearch
import engine.FinancialRaceEnd
import engine.FinancialReplay
import engine.Galop
import engine.HorseData
import engine.Market
import engine.Matchups
import engine.Race
import engine.RaceFinance
import engine.Scoring

# Conditional on these mid-race observations, all uncertainty is in one
# public red draw. Tristan has a known finishing card 10 on the next turn.
initial = || {
	w = Market.opening({ horses: [0, 1, 2], first: 0 }, 20000) ?? crash "opening fixture"
	prices = [75000.I64, 2000, 94000]
	shares = [0.I64, 0, 0]
	players = w.context.players.map_with_index(|p, i| { ..p, cash: prices.get(i) ?? crash "fixture", debt: 0, shares: shares.get(i) ?? crash "fixture" })
	horses = w.context.horses.map(
		|h| if h.id < 3 {
			{ ..h, value: 4000, buy_price: 4000 }
		} else {
			h
		},
	)
	c = { ..w.context, race: 10, players, horses }
	world = Market.from_context(
		c,
		w.wins.map(
			|a| {
				..a,
				wins: if a.id < 3 {
					1
				} else {
					0
				},
			},
		),
		[Bank, Bank],
		[Bank, Bank, Bank, Bank, Bank],
	) ?? crash "world"
	runners = HorseData.all.take_first(3).map(Race.runner)
	race = Race.start(runners) ?? crash "lineup"
	s = RaceFinance.start(race, { ..world, last_settled: 9 }, Chance.fresh_deck({}), [], { chance: Chance.example_rules, lameness: BankPaysClaim }) ?? crash "race"
	moves = [29.U64, 31, 26]
	blue : Deck
	blue = { unknown: [], bottom: [10.U8].concat(Galop.cards.drop_if(|n| n == 10)), held: [] }
	{ ..s, race: { ..s.race, runners: runners.map_with_index(|r, i| { ..r, pos: moves.get(i) ?? crash "fixture" }), round: 9, phase: Red, galop: blue } }
}

score = |sample| {
	if sample.status != RaceWon {
		return Err("unexpected frontier")
	}
	s = sample.state
	# The printed odds at Caruso's runner-up square, 29/32, are five.
	closed = RaceFinance.finish_tips(s, Winner(Black, 5)) ?? return Err("tip settlement")
	terms : FinancialRaceEnd.Terms
	terms = { odds: 5, bets: [], tips: [], toto_colors: [Black, Blue], jockey_rule: ServicePaidByBank, abandoned: InterestAndCoupons }
	world = FinancialRaceEnd.settle(closed.world, closed.race, terms) ?? return Err("race settlement")
	Ok((FinancialRaceEnd.score(world) ?? return Err("terminal scoring")).utility_sixths)
}

csv3 = |v| "${v.p0.to_str()},${v.p1.to_str()},${v.p2.to_str()}"

run_study = |n| {
	s = initial()
	var $lines = ["policy,samples,exact_units0,exact_units1,exact_units2,exact_denominator,sampled_units0,sampled_units1,sampled_units2,sampled_denominator,unresolved"]
	for p in [PreserveCash, SeekShares] {
		ps = [p, PreserveCash, PreserveCash]
		var $exact = FinancialReplay.zero
		for b in RaceFinance.outcomes(s) {
			child = RaceFinance.apply_card(s, b.card) ?? return Err("branch")
			finish = FinancialReplay.run(child, 0, 100, ps)?
			value = score(finish)?
			for _ in (0.U64).until(b.weight) {
				$exact = FinancialReplay.observe($exact, Utility(value))?
			}
		}
		var $observed = FinancialReplay.zero
		for i in (0.U64).until(n) {
			finish = FinancialReplay.run(s, Matchups.race_seed(2023, i), 100, ps)?
			value = score(finish)?
			$observed = FinancialReplay.observe($observed, Utility(value))?
		}
		name = if p == PreserveCash {
			"preserve-cash"
		} else {
			"seek-shares"
		}
		$lines = $lines.append("${name},${n.to_str()},${csv3($exact.sums)},${(6 * $exact.total).to_str()},${csv3($observed.sums)},${(6 * n).to_str()},${$observed.frontier.to_str()}")
	}
	Ok(Str.join_with($lines, "\n"))
}

main! : List(OsStr) => Try({}, _)
main! = |args| {
	n = match args {
		[arg] => U64.from_str(OsStr.display(arg)) ?? return Err(InvalidCount)
		[] => 256
		_ => return Err(InvalidCount)
	}
	if n > 1000000 or n < 1 {
		return Err(InvalidCount)
	}
	text = run_study(n) ?? return Err(FailedExperiment)
	Stdout.line!(text)
}

# Both stables refer to physical colors. Seat 0 owns Caruso and Tristan,
# has already paid a 1,000 black marker, and chooses their move order now.
owner_order_value = || {
	s = initial()
	c = s.world.context
	horses = c.horses.map(
		|h| if h.id == 1 {
			{ ..h, owner: Player(0) }
		} else {
			h
		},
	)
	cash = [2000.I64, 145000, 2000]
	players = c.players.map_with_index(|p, i| { ..p, cash: cash.get(i) ?? crash "fixture" })
	world = { ..s.world, context: { ..c, horses, players, pot: 0 } }
	rs = s.race.runners.map_with_index(
		|r, i| if i < 2 {
			{ ..r, pos: 31 }
		} else {
			r
		},
	)
	start = { ..s, world, race: { ..s.race, phase: Turn, runners: rs } }
	terms : FinancialRaceEnd.Terms
	terms = { odds: 20, bets: [{ seat: 0, color: Black, amount: 1000 }], tips: [], toto_colors: [Black, Blue], jockey_rule: ServicePaidByBank, abandoned: InterestAndCoupons }
	payoff = |end| {
		w = FinancialRaceEnd.settle(end.world, end.race, terms) ?? return Err("financial settlement")
		FinancialRaceEnd.score(w).map_err(|_| "terminal score")
	}
	node = RaceFinance.advance(start)
	keep = RaceFinance.apply_choice(node, HorseOrder(False)) ?? return False
	flip = RaceFinance.apply_choice(node, HorseOrder(True)) ?? return False
	a = FinanceSearch.search(keep, 1, 50, payoff)
	b = FinanceSearch.search(flip, 1, 50, payoff)
	best = FinanceSearch.search(start, 2, 100, payoff)
	a.v.known and b.v.known and best.v.known and a.v.lo.p0 == 0 and b.v.lo.p0 == FinanceSearch.grid and best.v.lo.p0 == FinanceSearch.grid and best.stats.excluded >= 1
}
expect owner_order_value()
