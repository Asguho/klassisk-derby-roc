import Cancelled
import engine.Chance
import engine.Deck
import engine.FinancialRaceEnd
import engine.Galop
import engine.HorseData
import engine.Market
import engine.Race
import engine.RaceFinance
import engine.Scoring

TwoRaceStudy := {}.{
	Branch : { world : Market.World, mass : I64 }
	Boundary : { branches : List(Branch), visits : U64, hits : U64 }
	Terms : { bets : List(FinancialRaceEnd.Bet), toto_colors : List(Chance.Color) }
	Example : { state : RaceFinance.State, terms : Terms }
	empty : Boundary
	empty = { branches: [], visits: 0, hits: 0 }

	fixture : I64 -> Try(Example, Str)
	fixture = |pot| {
		w = Market.opening({ horses: [2, 1, 0], first: 1 }, pot) ?? return Err("bad deal")
		# Round 13 of race nine. Fees and markers are paid. Each horse is a
		# maiden. The 17 known cards are in a specific returned-bottom queue.
		c = { ..w.context, race: 9, players: w.context.players.map(|p| { ..p, cash: 0, debt: 2000 }) }
		world = Market.from_context(c, w.wins, [Bank, Bank], [Bank, Bank, Bank, Bank, Bank]) ?? return Err("world")
		rs = [2.U64, 1, 0].map(|i| Race.runner(HorseData.all.get(i) ?? crash "catalog"))
		initial = Race.start(rs) ?? return Err("lineup")
		var $queue = Galop.cards
		for card in [1.U8, 6, 18] {
			index = $queue.find_first_index(|n| n == card) ?? return Err("missing blue card")
			$queue = $queue.drop_at(index)
		}
		race = {
			..initial,
			round: 12,
			runners: rs.map_with_index(
				|r, i| {
					..r,
					pos: if i < 2 {
						31
					} else {
						30
					},
				},
			),
			galop: { unknown: [1, 6, 18], bottom: $queue, held: [] },
		}
		s = RaceFinance.start(race, world, Chance.fresh_deck({}), [], { chance: Chance.example_rules, lameness: BankPaysClaim }) ?? return Err("cannot stage")
		bets = [{ seat: 2, color: White, amount: 500 }, { seat: 1, color: Black, amount: 100 }]
		Ok({ state: s, terms: { bets, toto_colors: [Black, White, Yellow, Red] } })
	}

	# Caching uses equality of the complete persistent World. Expired
	# within-race state and returned Galop order disappear at reshuffle.
	record : Boundary, Market.World, I64 -> Boundary
	record = |out, world, mass| match out.branches.find_first_index(|v| v.world == world) {
		Err(_) => { ..out, branches: out.branches.append({ world, mass }) }
		Ok(i) => { ..out, hits: out.hits + 1, branches: out.branches.update(i, |b| { ..b, mass: b.mass + mass }).ok_or(out.branches) }
	}

	close : RaceFinance.State, Terms -> Try(Market.World, Str)
	close = |s, terms| {
		places = Race.placing(s.race)
		odds = Race.finish_odds(places) ?? return Err("unmarked odds")
		t : FinancialRaceEnd.Terms
		t = { bets: terms.bets, tips: [], toto_colors: terms.toto_colors, odds: odds.to_i64_wrap(), jockey_rule: ServicePaidByBank, abandoned: InterestAndCoupons }
		end = FinancialRaceEnd.settle(s.world, s.race, t) ?? return Err("race nine settlement")
		FinancialRaceEnd.next_race(end).map_err(|_| "race boundary")
	}

	expand : RaceFinance.State, Terms, I64, Boundary, U64 -> Try(Boundary, Str)
	expand = |state, terms, weight, out, remaining| {
		if remaining == 0 {
			return Err("outside certified suffix")
		}
		s = RaceFinance.advance(state)
		seen = { ..out, visits: out.visits + 1 }
		if s.race.phase == Won {
			return Ok(record(seen, close(s, terms)?, weight))
		}
		if s.race.phase != Blue(Stretch) {
			return Err("unexpected event")
		}
		var $out = seen
		for choice in RaceFinance.outcomes(s) {
			n = weight * choice.weight.to_i64_wrap()
			d = choice.total.to_i64_wrap()
			if d <= 0 or n % d != 0 {
				return Err("nonintegral chance grid")
			}
			child = RaceFinance.apply_card(s, choice.card) ?? return Err("bad card")
			$out = expand(child, terms, n // d, $out, remaining - 1)?
		}
		Ok($out)
	}

	# Auxiliary exhaustive baseline fully reveals each of six shuffled prefixes.
	# No decision in race nine uses the revealed order in this subgame.
	permutations : Example -> Try(Boundary, Str)
	permutations = |example| {
		var $out = empty
		for a in [1.U8, 6, 18] {
			for b in [1.U8, 6, 18] {
				for c in [1.U8, 6, 18] {
					if a != b and b != c and a != c {
						s = example.state
						galop = { ..s.race.galop, unknown: [], bottom: [a, b, c].concat(s.race.galop.bottom) }
						concrete = { ..s, race: { ..s.race, galop } }
						$out = expand(concrete, example.terms, 1, $out, 8)?
					}
				}
			}
		}
		Ok($out)
	}

	Assessment : { mass : I64, world : Market.World, result : Cancelled.Node }
	Summary : { boundary : Boundary, assessments : List(Assessment), low : Scoring.Seats, high : Scoring.Seats, wealth : Scoring.Seats, exact : Bool }
	add : Scoring.Seats, Scoring.Seats, I64 -> Scoring.Seats
	add = |a, b, m| { p0: a.p0 + m * b.p0, p1: a.p1 + m * b.p1, p2: a.p2 + m * b.p2 }

	solve : Boundary, List(U8), Bool, U64 -> Try(Summary, Str)
	solve = |boundary, order, grouped, budget| {
		if boundary.branches.map(|b| b.mass).sum() != 6 {
			return Err("missing probability mass")
		}
		var $low = Cancelled.zero
		var $high = Cancelled.zero
		var $wealth = Cancelled.zero
		var $assessments = []
		var $exact = True
		for b in boundary.branches {
			Cancelled.check(b.world, order, [])?
			stats = { nodes: 0, leaves: 0, branches: 0, merged: 0, stranded: 0, remaining: budget }
			n = Cancelled.visit(b.world, order, [], { income: InterestAndCoupons, jockeys: ExcludeJockeys, grouped }, stats)?
			$assessments = $assessments.append({ mass: b.mass, world: b.world, result: n })
			$exact = $exact and n.value.exact
			$low = add($low, n.value.low, b.mass)
			$high = add($high, n.value.high, b.mass)
			$wealth = add($wealth, n.value.wealth, b.mass)
		}
		Ok({ boundary, assessments: $assessments, low: $low, high: $high, wealth: $wealth, exact: $exact })
	}

	report : I64, U64 -> Try(Str, Str)
	report = |pot, budget| report_with(pot, budget, True)
	report_with : I64, U64, Bool -> Try(Str, Str)
	report_with = |pot, budget, grouped| {
		e = fixture(pot)?
		boundary = expand(e.state, e.terms, 6, empty, 8)?
		result = solve(boundary, [1, 2, 0], grouped, budget)?
		rows = result.assessments.map(
			|a| {
				s = a.result.stats
				line = Str.join_with(a.result.value.line.map(|m| "\"${m}\""), ",")
				wealth = if a.result.value.exact {
					Cancelled.triple(a.result.value.wealth)
				} else {
					"null"
				}
				"{\"mass\":${a.mass.to_str()},\"pot_kr\":${a.world.context.pot.to_str()},\"win_low_sixths\":${Cancelled.triple(a.result.value.low)},\"win_high_sixths\":${Cancelled.triple(a.result.value.high)},\"wealth_sixths\":${wealth},\"nodes\":${s.nodes.to_str()},\"leaves\":${s.leaves.to_str()},\"plans_merged\":${s.merged.to_str()},\"stranded\":${s.stranded.to_str()},\"line\":[${line}]}"
			},
		)
		status = if result.exact {
			"exact_conditional_two_races"
		} else {
			"bounded_conditional_two_races"
		}
		wealth = if result.exact {
			Cancelled.triple(result.wealth)
		} else {
			"null"
		}
		Ok("{\"status\":\"${status}\",\"race9_nodes\":${boundary.visits.to_str()},\"cache_hits\":${boundary.hits.to_str()},\"boundary_worlds\":${boundary.branches.len().to_str()},\"mass_denominator\":6,\"value_denominator\":36,\"win_lower_numerators\":${Cancelled.triple(result.low)},\"win_upper_numerators\":${Cancelled.triple(result.high)},\"mean_wealth_numerators\":${wealth},\"branches\":[${Str.join_with(rows, ",")}]}")
	}
}

expect {
	e = TwoRaceStudy.fixture(10000) ?? crash "two-race fixture"
	compressed = TwoRaceStudy.expand(e.state, e.terms, 6, TwoRaceStudy.empty, 8) ?? crash "bad chance expansion"
	exact = TwoRaceStudy.permutations(e) ?? crash "bad exhaustive expansion"
	compressed.branches == exact.branches and compressed.branches.map(|b| b.mass) == [4, 2] and compressed.hits == 2
}
# Compare all physical plans with compressed successors in a genuine last-manager
# subgame. Full three-player expansion is run by the native benchmark.
expect {
	e = TwoRaceStudy.fixture(10000) ?? crash "two-race fixture"
	b = TwoRaceStudy.expand(e.state, e.terms, 6, TwoRaceStudy.empty, 8) ?? crash "chance expansion"
	raw = TwoRaceStudy.solve(b, [0], False, 100000) ?? crash "raw"
	fast = TwoRaceStudy.solve(b, [0], True, 100000) ?? crash "grouped"
	raw.exact and fast.exact and raw.low == fast.low and raw.wealth == fast.wealth
}
