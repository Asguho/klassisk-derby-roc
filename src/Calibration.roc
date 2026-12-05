import engine.Chance
import engine.Deck
import engine.FinanceSearch
import engine.FinancialRaceEnd
import engine.FinancialReplay
import FinalFile
import engine.Galop
import engine.HorseData
import engine.Market
import engine.Matchups
import engine.Race
import engine.RaceFinance
import engine.Scoring
import engine.Toto

Calibration := {}.{
	# A state is generated before any candidate plan is scored or sampled.
	Case : { state : RaceFinance.State, terms : FinancialRaceEnd.Terms, kind : Str, unknown : List(U8), margin1 : I64, margin2 : I64, pot : I64, tip : Chance.Color }
	Leaf : { u : I64, w : I64 }
	Total : { u : I64, w : I64, leaves : U64 }
	Exact : { pass : Total, stake : Total, mass : I64, search_visits : U64 }
	base_seed : U64
	base_seed = 0x613B6DAA2CE1
	budgets : List(U64)
	budgets = [1, 4, 8, 32, 128]
	at = |xs, i| xs.get(i) ?? crash "generated index"
	hue = |col| match col {
		Blue => "blue"
		Black => "black"
		White => "white"
		Yellow => "yellow"
		Red => "red"
	}
	card_for = |col| match col {
		Blue => 20.U8
		Black => 21
		White => 22
		Yellow => 23
		Red => 24
	}

	case_for : U64 -> Case
	case_for = |id| {
		stream = Matchups.race_seed(base_seed, id)
		r = |offset, bound| Matchups.index(Matchups.race_seed(stream, offset), bound).1
		# Draw a labelled ordered triple of distinct age-two horse cards.
		var $pool = [0.U64, 1, 2, 3, 4]
		var $ids = []
		for j in (0.U64).until(3) {
			i = r(j, $pool.len())
			$ids = $ids.append(at($pool, i))
			$pool = $pool.drop_at(i)
		}
		cards = $ids.map(|i| at(HorseData.all, i))
		target = 1 + r(3, 2)
		tip = (at(cards, target)).color
		share_list = [r(4, 4).to_i64_wrap(), r(5, 4).to_i64_wrap(), r(6, 4).to_i64_wrap()]
		shares = { p0: at(share_list, 0), p1: at(share_list, 1), p2: at(share_list, 2) }
		pot = 1000 * r(7, 71).to_i64_wrap()
		toto_colors = [Blue, Black, White, Yellow, Red]
		# One previously paid 200 marker, visible to all players, can add 4,000.
		observation : FinancialRaceEnd.Bet
		observation = { seat: r(8, 3).to_u8_wrap(), color: (at(cards, r(9, 3))).color, amount: 200 }
		cohort = id % 4
		kind = match cohort {
			0 | 1 => "crossing"
			2 => "broad"
			_ => "tie"
		}
		margin = |j| {
			if cohort <= 1 {
				if j == target {
					1000 + 100 * r(12 + j, 160).to_i64_wrap()
				}
				else {
					-100 * (1 + r(12 + j, 9).to_i64_wrap())
				}
			} else if cohort == 2 {
				1000 * (r(12 + j, 61).to_i64_wrap() - 30)
			}
			else {
				if j == target {
					19000
				} else {
					-1000
				}
			}
		}
		# Financial stratification is deliberate. Calculate cash so that if j
		# wins immediately with a 20x runner-up, j's lead over seat 0 is margin.
		# A later outcome can have different placements as seat 0 advances.
		wealth0 = 600000.I64
		cash_for = |j| {
			winner = (at(cards, j)).color
			newpot = pot + (
				if toto_colors.contains(winner) {
					200000
				} else {
					0
				}
			)
			cash_sixths = (Toto.liquidate(newpot, shares) ?? crash "generated cap table").cash_sixths
			own_liq = if j == 1 {
				cash_sixths.p1
			} else {
				cash_sixths.p2
			}
			bet0 = if observation.seat == 0 and observation.color == winner {
				4000
			} else {
				0
			}
			betj = if observation.seat.to_u64() == j and observation.color == winner {
				4000
			} else {
				0
			}
			# First prize minus third is 90,000. Winning increases 4,000 to 6,000.
			wealth0 - 92000 + (cash_sixths.p0 - own_liq) // 6 + bet0 - betj + margin(j)
		}
		cash = [wealth0, cash_for(1), cash_for(2)]
		w = Market.opening({ horses: $ids, first: 0 }, pot) ?? crash "fixture deal"
		players = w.context.players.map_with_index(|p, i| { ..p, cash: at(cash, i), debt: 0, shares: at(share_list, i) })
		horses = w.context.horses.map(
			|h| if h.owner != Bank {
				{ ..h, value: 4000, buy_price: 4000 }
			} else {
				h
			},
		)
		wins = w.wins.map(
			|v| {
				..v,
				wins: if $ids.contains(v.id.to_u64()) {
					1
				} else {
					0
				},
			},
		)
		context = { ..w.context, race: 10, players, horses }
		world = Market.from_context(context, wins, [Bank, Bank], [Bank, Bank, Bank, Bank, Bank]) ?? crash "generated world"
		race = Race.start(cards.map(Race.runner)) ?? crash "generated lineup"
		initial = RaceFinance.start(race, { ..world, last_settled: 9 }, Chance.fresh_deck({}), [], { chance: Chance.example_rules, lameness: BankPaysClaim }) ?? crash "generated race"
		finish_n = 1 + r(17, 5)
		wait_n = 1 + r(18, 4)
		stops : List(U8)
		stops = [11, 12, 12, 12]
		unknown = List.repeat(1.U8, finish_n).concat(stops.take_first(wait_n)).sort()
		var $bottom = Galop.cards
		for n in unknown {
			i = $bottom.find_first_index(|a| a == n) ?? crash "pool conservation"
			$bottom = $bottom.drop_at(i)
		}
		# Leave a guaranteed finishing card at the head of the known queue.
		b = $bottom.find_first_index(|x| x == 10) ?? crash "known finisher"
		deck : Deck
		deck = { unknown, bottom: $bottom.drop_at(b).prepend(10), held: [] }
		placed = race.runners.map_with_index(
			|runner, i| {
				..runner,
				pos: if i == 0 {
					29
				} else {
					31
				},
			},
		)
		pending = { ..initial, race: { ..race, phase: Red, runners: placed, round: 8 + r(19, 4), galop: deck } }
		state = RaceFinance.apply_card(pending, card_for(tip)) ?? crash "tip draw"
		terms : FinancialRaceEnd.Terms
		terms = { odds: 20, bets: [observation], tips: [], toto_colors, jockey_rule: ServiceDeductedFromPrize, abandoned: InterestAndCoupons }
		{ state, terms, kind, unknown, margin1: margin(1), margin2: margin(2), pot, tip }
	}

	close : Case, RaceFinance.State -> Try(Scoring.Score, Str)
	close = |c, s| {
		if s.race.phase != Won {
			return Err("unexpected abandoned race")
		}
		placements = Race.placing(s.race)
		first = placements.first() ?? return Err("no winner")
		odds = (Race.finish_odds(placements) ?? return Err("unpriced result")).to_i64_wrap()
		done = RaceFinance.finish_tips(s, Winner(first.horse.color, odds)) ?? return Err("failed tip cash-out")
		FinalFile.finish_world(done.world, c.terms, done.race)
	}

	# A separate integer exhaustive enumerator checks the production DP's
	# utility and wealth intervals. Only the two initial actions are decisions.
	visit : Case, RaceFinance.State, I64 -> Try(Total, Str)
	visit = |c, s, mass| {
		e = RaceFinance.advance(s)
		if e.race.phase == Won {
			end = close(c, e)?
			return Ok({ u: end.utility_sixths.p0 * mass, w: end.wealth_sixths.p0 * mass, leaves: 1 })
		}
		branches = RaceFinance.outcomes(e)
		if branches.is_empty() {
			return Err("unexpected nonterminal decision")
		}
		var $total = { u: 0.I64, w: 0.I64, leaves: 0.U64 }
		for branch in branches {
			div = branch.total.to_i64_wrap()
			if mass % div != 0 {
				return Err("factorial mass not divisible by remaining copies")
			}
			next = RaceFinance.apply_card(e, branch.card) ?? return Err("invalid chance transition")
			below = visit(c, next, mass // div * branch.weight.to_i64_wrap())?
			$total = { u: $total.u + below.u, w: $total.w + below.w, leaves: $total.leaves + below.leaves }
		}
		Ok($total)
	}

	children : Case -> List(RaceFinance.State)
	children = |c| [Pass, PlaceTip(c.tip)].map(|a| RaceFinance.apply_choice(c.state, RedChoice(a)) ?? crash "invalid generated action")

	reference : Case, List(RaceFinance.State) -> Try(Exact, Str)
	reference = |c, cs| {
		if Deck.inventory(c.state.race.galop) != Galop.cards or Deck.inventory(c.state.deck) != Chance.cards {
			return Err("invalid deck inventory")
		}
		mass = (1.U64).to(c.unknown.len()).fold(1.I64, |m, n| m * n.to_i64_wrap())
		var $rows = []
		var $nodes = 0.U64
		for child in cs {
			v = visit(c, child, mass)?
			oracle = FinanceSearch.search(child, 18, 100000, |end| FinalFile.finish_world(end.world, c.terms, end.race))
			den = (6 * mass).to_i128()
			u = v.u.to_i128() * FinanceSearch.grid
			w = v.w.to_i128() * FinanceSearch.grid
			if !oracle.v.known or oracle.v.lo.p0 * den > u or oracle.v.hi.p0 * den < u or oracle.v.wlo.p0 * den > w or oracle.v.whi.p0 * den < w {
				return Err("DP/reference disagreement or unresolved branch")
			}
			$nodes = $nodes + oracle.stats.visited
			$rows = $rows.append(v)
		}
		Ok({ pass: at($rows, 0), stake: at($rows, 1), mass, search_visits: $nodes })
	}

	rollout : Case, RaceFinance.State, U64 -> Try(Leaf, Str)
	rollout = |c, child, seed| {
		sample = FinancialReplay.run_unlogged(child, seed, 500, [PreserveCash, PreserveCash, PreserveCash])?
		if sample.status != RaceWon {
			return Err("unexpected rollout frontier")
		}
		score = close(c, sample.state)?
		Ok({ u: score.utility_sixths.p0, w: score.wealth_sixths.p0 })
	}

	# A random permutation of the physical copies determines each block's
	# first draws. Every completed block covers their exact multiplicities.
	block : List(U8), U64 -> List(U8)
	block = |cards, stream| {
		var $left = cards
		var $out = []
		var $rng = stream
		while !$left.is_empty() {
			(nr, i) = Matchups.index($rng, $left.len())
			$rng = nr
			$out = $out.append(at($left, i))
			$left = $left.drop_at(i)
		}
		$out
	}

	# Both expected utility and wealth have the same positive sample-mass
	# denominator between choices. Passing resolves an exact secondary tie.
	choose_stake : I64, I64, I64, I64 -> Bool
	choose_stake = |up, ub, wp, wb| ub > up or (ub == up and wb > wp)

	data : U64, U64 -> Try(Str, Str)
	data = |cases, repeats| {
		if cases < 1 or cases > 1000 or repeats < 1 or repeats > 32 {
			return Err("case or replicate count out of range")
		}
		var $lines = ["id,replicate,cohort,horse0,horse1,horse2,target,round,unknown_finishes,unknown_waits,pot,margin1,margin2,exact_den,pass_u,bet_u,pass_w,bet_w,leaves,dp_nodes,n,sample_pass_u,sample_bet_u,sample_pass_w,sample_bet_w,strat_pass_u,strat_bet_u,strat_pass_w,strat_bet_w,shares0,shares1,shares2,cash0,cash1,cash2,prior_seat,prior_color,ordinary_choice,stratified_choice,exact_choice"]
		for id in (0.U64).until(cases) {
			c = case_for(id)
			children_ = children(c)
			exact = reference(c, children_)?
			names = Str.join_with(c.state.race.runners.map(|h| h.horse.name), ",")
			stem = "${c.kind},${names},${hue(c.tip)},${(c.state.race.round + 1).to_str()},${c.unknown.count_if(|n| n == 1).to_str()},${c.unknown.count_if(|n| n != 1).to_str()},${c.pot.to_str()},${c.margin1.to_str()},${c.margin2.to_str()},${(6 * exact.mass).to_str()},${exact.pass.u.to_str()},${exact.stake.u.to_str()},${exact.pass.w.to_str()},${exact.stake.w.to_str()},${(exact.pass.leaves + exact.stake.leaves).to_str()},${exact.search_visits.to_str()}"
			public_data = c.state.world.context.players
			shares = Str.join_with(public_data.map(|p| p.shares.to_str()), ",")
			cash = Str.join_with(public_data.map(|p| p.cash.to_str()), ",")
			prior = at(c.terms.bets, 0)
			audit = "${shares},${cash},${prior.seat.to_str()},${hue(prior.color)}"
			prepared = children_.map(RaceFinance.advance)
			for repeat in (0.U64).until(repeats) {
				independent = Matchups.race_seed(0x6B186247, 32 * id + repeat)
				var $up = 0.I64
				var $ub = 0.I64
				var $wp = 0.I64
				var $wb = 0.I64
				var $su0 = 0.I64
				var $su1 = 0.I64
				var $sw0 = 0.I64
				var $sw1 = 0.I64
				var $block = []
				for i in (0.U64).until(128) {
					stream = Matchups.race_seed(independent, i)
					a = rollout(c, at(children_, 0), stream)?
					b = rollout(c, at(children_, 1), stream)?
					$up = $up + a.u
					$ub = $ub + b.u
					$wp = $wp + a.w
					$wb = $wb + b.w
					j = i % c.unknown.len()
					if j == 0 {
						$block = block(c.unknown, Matchups.race_seed(independent.bitwise_xor(0x1E32057D), i))
					}
					card = at($block, j)
					sp = RaceFinance.apply_card(at(prepared, 0), card) ?? return Err("pass stratum")
					sb = RaceFinance.apply_card(at(prepared, 1), card) ?? return Err("stake stratum")
					paired_seed = Matchups.mix(stream.bitwise_xor(0x72863ADD))
					pa = rollout(c, sp, paired_seed)?
					pb = rollout(c, sb, paired_seed)?
					$su0 = $su0 + pa.u
					$su1 = $su1 + pb.u
					$sw0 = $sw0 + pa.w
					$sw1 = $sw1 + pb.w
					if budgets.contains(i + 1) {
						flag = |chosen| if chosen {
							"1"
						} else {
							"0"
						}
						ordinary = flag(choose_stake($up, $ub, $wp, $wb))
						stratified = flag(choose_stake($su0, $su1, $sw0, $sw1))
						optimal = flag(choose_stake(exact.pass.u, exact.stake.u, exact.pass.w, exact.stake.w))
						$lines = $lines.append("${id.to_str()},${repeat.to_str()},${stem},${(i + 1).to_str()},${$up.to_str()},${$ub.to_str()},${$wp.to_str()},${$wb.to_str()},${$su0.to_str()},${$su1.to_str()},${$sw0.to_str()},${$sw1.to_str()},${audit},${ordinary},${stratified},${optimal}")
					}
				}
			}
		}
		Ok(Str.join_with($lines, "\n"))
	}
}

expect {
	p = Calibration.case_for(0)
	ref = Calibration.reference(p, Calibration.children(p)) ?? crash "both certificates required"
	ref.mass == 24 and ref.pass.u == 108 and ref.stake.u == 72 and ref.search_visits > 0
}
expect {
	p = Calibration.case_for(1)
	Calibration.block(p.unknown, 123).sort() == p.unknown and Deck.inventory(p.state.deck) == Chance.cards
}
