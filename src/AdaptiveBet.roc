import Deck
import Betting
import Chance
import FinancialRaceEnd
import FinancialReplay
import Ledger
import Market
import Matchups
import Race
import RaceFinance
import Scoring

AdaptiveBet := {}.{
	Context : {
		race : RaceFinance.State,
		seat : U8,
		colors : List(Chance.Color),
		prior : List(FinancialRaceEnd.Bet),
		toto : List(Chance.Color),
		outside : [Strict, Multiplier(I64)],
		policies : List(FinancialReplay.Policy),
	}
	Snapshot : { eligible_mask : U8, wealth : Scoring.Seats, winner : I64, gross : I64 }
	Evidence : [Valued(Snapshot), Unknown]
	Score : { utility : I64, wealth : I128, unknown : U64 }
	Ranked : { index : U64, score : Score }
	Advice : { index : U64, scenarios : U64, refined : U64, score : Score }
	blank : Score
	blank = { utility: 0, wealth: 0, unknown: 0 }
	count : U64
	count = 8

	at : Scoring.Seats, U8 -> I64
	at = |v, seat| match seat {
		0 => v.p0
		1 => v.p1
		_ => v.p2
	}
	extra : Scoring.Seats, U8, I64 -> Scoring.Seats
	extra = |v, seat, delta| match seat {
		0 => { ..v, p0: v.p0 + delta }
		1 => { ..v, p1: v.p1 + delta }
		_ => { ..v, p2: v.p2 + delta }
	}

	# Every draw for a candidate uses an independent planning stream. No true
	# game seed or future hidden card enters this interface.
	seed = |race, i| Matchups.race_seed(978821257535.U64 + race.to_u64() * 9017, i)

	as_markers : Context, Betting.Bet -> List(FinancialRaceEnd.Bet)
	as_markers = |c, bet| {
		amounts = [100.I64, 200, 500, 1000]
		bet.chips.map_with_index(|dest, i| { dest, i }).keep_if(|a| a.dest >= 0).map(
			|a| {
				color = c.colors.get(a.dest.to_u64_wrap()) ?? crash "Bad legal wager color"
				{ seat: c.seat, color, amount: amounts.get(a.i) ?? crash "Bad legal wager marker" }
			},
		)
	}

	settle : FinancialRaceEnd.Pending -> Try(Market.World, Str)
	settle = |p| {
		var $progress = FinancialRaceEnd.resume(p) ?? return Err("settlement")
		while True {
			match $progress {
				Complete(w) => return Ok(w)
				NeedSale(seat, _, pending) => {
					slots = Market.forced_sales(pending.world, seat) ?? return Err("inventory")
					slot = slots.first() ?? return Err("empty forced-sale menu")
					$progress = FinancialRaceEnd.sell($progress, slot) ?? return Err("forced sale")
				}
			}
		}
	}

	sample : Context, Betting.Bet, U64 -> Evidence
	sample = |c, bet, stream| {
		w = c.race.world
		fee = Chance.transfer(Player(c.seat), Bank, bet.total)
		paid = Chance.settle(w.context, Ledger.amendment(fee)) ?? return Unknown
		initial = { ..c.race, world: { ..w, context: paid.state, bank_delta: w.bank_delta + paid.bank_delta } }
		draw = FinancialReplay.run_unlogged(initial, stream, 2000, c.policies) ?? return Unknown
		if draw.status != RaceWon and draw.status != AllOut {
			return Unknown
		}
		s = draw.state
		var $gross = 0.I64
		var $winner = -1.I64
		if draw.status == RaceWon {
			sorted = Race.placing(s.race)
			leading = sorted.first() ?? return Unknown
			$winner = (c.colors.find_first_index(|col| col == leading.horse.color) ?? return Unknown).to_i64_wrap()
			band = Race.finish_odds_in(sorted, c.outside) ?? return Unknown
			$gross = band.to_i64_wrap()
		}
		var $tips = []
		for held in s.held {
			match held {
				Tip(_, seat, color) => {
					$tips = $tips.append({ seat, color })
				}
				_ => {}
			}
		}
		terms : FinancialRaceEnd.Terms
		terms = { odds: $gross, bets: c.prior.concat(as_markers(c, bet)), tips: $tips, toto_colors: c.toto, jockey_rule: ServiceDeductedFromPrize, abandoned: InterestAndCoupons }
		pending = FinancialRaceEnd.prepare_in(s.world, s.race, terms, c.outside) ?? return Unknown
		settled = settle(pending) ?? return Unknown
		v = FinancialRaceEnd.marked(settled, ExcludeJockeys) ?? return Unknown
		Valued({ eligible_mask: v.eligible_mask, wealth: v.wealth_sixths, winner: $winner, gross: $gross })
	}

	score : U8, Evidence, Betting.Bet, Bool, Score -> Score
	score = |seat, evidence, bet, screening, prev| match evidence {
		Unknown => { ..prev, unknown: prev.unknown + 1 }
		Valued(snap) => {
			delta = if screening {
				6 * Betting.delta(bet, snap.winner, snap.gross)
			} else {
				0
			}
			w = extra(snap.wealth, seat, delta)
			utility = Scoring.utility_for(w, snap.eligible_mask) ?? return { ..prev, unknown: prev.unknown + 1 }
			{ ..prev, utility: prev.utility + at(utility, seat), wealth: prev.wealth + at(w, seat).to_i128() }
		}
	}

	better : Ranked, Ranked -> [Before, Same, After]
	better = |a, b| {
		if a.score.utility > b.score.utility {
			Before
		}
		else if a.score.utility < b.score.utility {
			After
		}
		else if a.score.unknown < b.score.unknown {
			Before
		}
		else if a.score.unknown > b.score.unknown {
			After
		}
		else if a.score.wealth > b.score.wealth {
			Before
		}
		else if a.score.wealth < b.score.wealth {
			After
		}
		else if a.index < b.index {
			Before
		}
		else if a.index > b.index {
			After
		}
		else {
			Same
		}
	}

	advise : Context -> Try(Advice, Str)
	advise = |c| {
		if !Chance.active(c.race.world.context, c.seat) or c.policies.len() != 3 or c.colors.len() < 1 or c.colors.len() > 5 {
			return Err("invalid adaptive policy inputs")
		}
		cash = (c.race.world.context.players.get(c.seat.to_u64()) ?? return Err("missing bettor")).cash
		legal = Betting.legal(c.colors.len().to_i64_wrap(), cash)
		pass = legal.first() ?? return Err("no legal bets")
		streams = (0.U64).until(count).fold([], |a, i| a.append(seed(c.race.world.context.race, i)))
		baseline = streams.map(|stream| sample(c, pass, stream))
		order = legal.map_with_index(|bet, index| { index, score: baseline.fold(blank, |sum, e| score(c.seat, e, bet, True, sum)) }).sort_with(better)
		# Keep the three most promising allocations, plus passing. Re-run
		# finalists with the stake actually paid before the race starts.
		ids = order.take_first(3).map(|o| o.index)
		finalists = if ids.contains(0) {
			ids
		} else {
			ids.append(0)
		}
		ranking = finalists.map(
			|index| {
				bet = legal.get(index) ?? crash "invalid shortlist"
				evidence = if index == 0 {
					baseline
				} else {
					streams.map(|stream| sample(c, bet, stream))
				}
				{ index, score: evidence.fold(blank, |sum, e| score(c.seat, e, bet, False, sum)) }
			},
		).sort_with(better)
		best = ranking.first() ?? return Err("empty shortlist")
		Ok({ index: best.index, scenarios: count, refined: ranking.len(), score: best.score })
	}

	pick : RaceFinance.State, U8, List(Chance.Color), List(FinancialRaceEnd.Bet), List(Chance.Color), [Strict, Multiplier(I64)], List(FinancialReplay.Policy) -> Try(U64, Str)
	pick = |race, seat, colors, prior, toto, outside, policies| {
		a = advise({ race, seat, colors, prior, toto, outside, policies })?
		Ok(a.index)
	}
}

# The printed payment on card 2 changes discontinuously with cash. A 1,000
# prepaid stake just below a threshold saves 1,000 tax. The final rerun must
# capture this change, which a stake adjustment to baseline net worth misses.
cash_conditioning = || {
	initial = RaceFinance.example({})
	positions = [29.U64, 31, 26]
	runners = initial.race.runners.map_with_index(|r, i| { ..r, pos: positions.get(i) ?? crash "fixture" })
	red : Deck
	red = { unknown: [], bottom: [2], held: [] }
	blue : Deck
	blue = { unknown: [], bottom: [10], held: [] }
	state = { ..initial, deck: red, race: { ..initial.race, phase: Red, runners, round: 9, galop: blue } }
	c : AdaptiveBet.Context
	c = { race: state, seat: 0, colors: [Blue, Black, White], prior: [], toto: [Black], outside: Strict, policies: [PreserveCash, PreserveCash, PreserveCash] }
	pass = { total: 0, chips: [-1, -1, -1, -1] }
	one = { total: 1000, chips: [-1, -1, -1, 1] }
	match (AdaptiveBet.sample(c, pass, 100), AdaptiveBet.sample(c, one, 100), AdaptiveBet.advise(c)) {
		(Valued(baseline), Valued(actual), Ok(advice)) => {
			estimate = baseline.wealth.p0 + 6 * Betting.delta(one, baseline.winner, baseline.gross)
			best = Betting.legal(3, 2000).get(advice.index) ?? return False
			actual.wealth.p0 - estimate == 6000 and best.total == 1800 and best.chips == [1, 1, 1, 1] and advice.score.unknown == 0
		}
		_ => False
	}
}
expect cash_conditioning()

# With identical race probabilities and positive bet EV, two leaders rank
# their options differently from players who cannot win without their bet.
expect {
	stake = { chips: [-1, -1, -1, 0], total: 1000 }
	pass = { chips: [-1, -1, -1, -1], total: 0 }
	eval = |gap, bet| [0.I64, 0, 0, 1].fold(
		AdaptiveBet.blank,
		|sum, winner| {
			e = Valued({ eligible_mask: 7, wealth: { p0: 60000 + gap, p1: 60000, p2: 0 }, winner, gross: 2 })
			AdaptiveBet.score(0, e, bet, True, sum)
		},
	)
	leading = eval(1200, stake)
	leading_pass = eval(1200, pass)
	trailing = eval(-1200, stake)
	trailing_pass = eval(-1200, pass)
	leading.utility < leading_pass.utility and leading.wealth > leading_pass.wealth and trailing.utility > trailing_pass.utility
}

# A departed competitor may have greater marked wealth than both players
# still in contention. Revaluing a screened stake must preserve eligibility.
expect {
	e = Valued({ wealth: { p0: 8000, p1: -2000, p2: -2200 }, eligible_mask: 6, winner: -1, gross: 0 })
	pass = { chips: [-1, -1, -1, -1], total: 0 }
	AdaptiveBet.score(1, e, pass, True, AdaptiveBet.blank).utility == 6 and AdaptiveBet.score(0, e, pass, False, AdaptiveBet.blank).utility == 0
}
