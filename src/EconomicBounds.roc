import engine.Board
import engine.Chance
import engine.Economy
import FinancialFile
import engine.Galop
import engine.HorseData
import engine.Market
import engine.Matchups
import engine.Programme
import engine.Race
import engine.Toto
import TrackDP
import Weight

EconomicBounds := {}.{
	active_cards : List(U8)
	active_cards = [1, 2, 8, 9, 15, 16, 19, 28]
	# Cards with zero financial or strategic effect while every horse remains active.
	neutral_cards : List(U8)
	neutral_cards = [3, 4, 6, 7, 17, 18, 23, 24, 26, 27, 29, 30]
	State : (I64, I64)
	CashRange : { lo : I64, hi : I64 }
	Sample : { trace : List(U8), mass : U64, red : U64, order : List(U64) }
	at = |xs, i| xs.get(i) ?? crash "economic bound index"
	validate : FinancialFile.Position -> Try({}, Str)
	validate = |p| {
		s = p.state
		c = s.world.context
		if c.race != 10 or s.world.last_settled >= 10 or s.pending != Idle or !s.held.is_empty() or !p.book.terms.tips.is_empty() {
			return Err("Expected race ten with no pending financial event or outstanding tip.")
		}
		# Leave headroom for printed prizes, syndicate and marker wins, tips,
		# horse revaluation and other credits in the integer settlement ledger.
		if c.pot > Toto.money_limit - 1000000 {
			return Err("Syndicate near the ledger's numeric limit")
		}
		if s.race.phase != Turn or !s.race.galop.bottom.is_empty() or !s.race.galop.held.is_empty() or s.race.galop.unknown != Galop.cards.sort() or s.deck != Chance.fresh_deck({}) {
			return Err("Expected newly shuffled full decks.")
		}
		rs = s.race.runners
		if rs.len() != 3 or rs.any(|r| r.star or r.status != Running or r.waiting != Free) or ![Blue, White, Black].all(|col| rs.any(|r| r.horse.color == col)) {
			return Err("Expected three active runners, one blue, white and black, without star jockeys.")
		}
		for (i, r) in rs.iter().with_index() {
			h = c.horses.find_first(|x| x.owner == Player(i.to_u8_wrap())) ?? return Err("No horse for seat")
			if !h.in_race or (at(HorseData.all, h.id.to_u64())).name != r.horse.name or c.horses.count_if(|x| x.owner == h.owner) != 1 {
				return Err("Each seat must own only its racing horse, in seat order.")
			}
		}
		for lot in s.world.lots {
			owner = Market.effective_owner(s.world, lot) ?? return Err("Invalid title")
			if lot.asset.kind != Horse and lot.asset.kind != Share and owner != Bank {
				return Err("Unsupported nonhorse holding.")
			}
		}
		if c.players.any(|a| a.eliminated or a.debt != 0 or a.cash > 100000) {
			return Err("Expected three active debt-free stables with cash at most 100000.")
		}
		Ok({})
	}
	# All eight active cards use the existing Chance and credit ledger. A
	# local account evolves independently of other balances on this event.
	# d=drawn means the player drew card 8 or 16; otherwise another seat did.
	step : FinancialFile.Position, U8, State, U8, Bool -> Try(State, Str)
	step = |p, seat, state, n, drawn| {
		c = p.state.world.context
		(cash, debt) = state
		h = at(c.players, seat.to_u64())
		people = c.players.set(seat.to_u64(), { ..h, cash, debt }) ?? return Err("Invalid seat")
		updated = {
			..c,
			players: people,
			drawer: if drawn {
				seat
			} else {
				(seat + 1) % 3
			},
		}
		change = Chance.apply(n, updated, p.state.rules.chance, Automatic) ?? return Err("Unexpected decision on an active finance card")
		result = Chance.settle(updated, change) ?? return Err("Transfer needs a ruling or liquidation")
		x = at(result.state.players, seat.to_u64())
		Ok((x.cash, x.debt))
	}
	dividend_schedule : FinancialFile.Position -> Try(List(Toto.Dividend), Str)
	dividend_schedule = |p| {
		c = p.state.world.context
		counts = c.players.map(|a| a.shares)
		initial : Toto.Dividend
		initial = { balance: c.pot, cash: Toto.zero }
		if counts.sum() == 0 {
			return Ok([initial])
		}
		shares = { p0: at(counts, 0), p1: at(counts, 1), p2: at(counts, 2) }
		first = Toto.ordinary(c.pot, shares) ?? return Err("Unsupported first payout")
		second = Toto.ordinary(first.balance, shares) ?? return Err("Unsupported second payout")
		Ok([initial, first, second])
	}
	# Dynamic program over unordered subsets. It builds ALL local accounts
	# for every ordering and, for targeted effects, both drawer assignments.
	ranges : FinancialFile.Position, U8 -> Try(List(CashRange), Str)
	ranges = |p, seat| {
		start = at(p.state.world.context.players, seat.to_u64())
		var $sets = [[(start.cash, start.debt)]]
		var $ranges = [{ lo: start.cash, hi: start.cash }]
		var $cache = Dict.empty()
		schedule = dividend_schedule(p)?
		for row in (1.U64).until(2048 * schedule.len()) {
			mask = row % 256
			tips = (row // 256) % 4
			var $set = Set.empty()
			for (j, n) in active_cards.iter().with_index() {
				bit = (1.U64).shl_wrap(j.to_u8_wrap())
				if mask.bitwise_and(bit) != 0 {
					for x in at($sets, row - bit) {
						recipients = if n == 8 or n == 16 {
							[False, True]
						} else {
							[True]
						}
						for target in recipients {
							key = (x, n, target)
							y = match $cache.get(key) {
								Ok(previous) => previous
								Err(_) => {
									value = step(p, seat, x, n, target)?
									$cache = $cache.insert(key, value)
									value
								}
							}
							$set = $set.insert(y)
						}
					}
				}
			}
			if tips > 0 {
				# Each of the up to three differently colored Tip cards can be
				# passed or can escrow 1,000 from a solvent drawer. Its return
				# is bounded separately after the winning color is known.
				for (cash, debt) in at($sets, row - 256) {
					$set = $set.insert((cash, debt))
					if cash >= 1000 {
						$set = $set.insert((cash - 1000, debt))
					}
				}
			}
			if (row // 1024) % 2 == 1 {
				# Card 25. It is optional, may be another seat's draw, and
				# increases principal by precisely one rung if taken.
				for (cash, debt) in at($sets, row - 1024) {
					$set = $set.insert((cash, debt))
					if debt < 80000 {
						raised = Economy.emergency_loan(debt, 1) ?? return Err("Invalid optional loan")
						$set = $set.insert((cash + raised - debt, raised))
					}
				}
			}
			if row >= 2048 {
				paid = at(schedule, row // 2048).cash
				credit = at([paid.p0, paid.p1, paid.p2], seat.to_u64())
				for (cash, debt) in at($sets, row - 2048) {
					$set = $set.insert((cash + credit, debt))
				}
			}
			states = $set.to_list()
			var $lo = 9223372036854775807.I64
			var $hi = -9223372036854775807.I64
			for (cash, debt) in states {
				interest = Economy.interest(debt) ?? return Err("Invalid final debt")
				if interest > 10000 {
					return Err("Third prize insufficient for interest")
				}
				net = cash - debt - interest
				$lo = $lo.min(net)
				$hi = $hi.max(net)
			}
			$sets = $sets.append(states)
			$ranges = $ranges.append({ lo: $lo, hi: $hi })
		}
		Ok($ranges)
	}
	# Sample only the blue word, then count broad red events exactly. The
	# discovery frequency never enters the probability bound.
	word : FinancialFile.Position, U64 -> Try(Sample, [Excluded])
	word = |p, seed| {
		var $s = p.state.race
		var $seed = seed
		var $mass = TrackDP.factorial(20)
		var $trace = []
		var $red = 0.U64
		for _ in (0.U64).until(200) {
			if $s.phase == Turn and Race.active($s).all(|r| r.waiting != Free) {
				return Err(Excluded)
			}
			$s = Race.advance($s)
			match $s.phase {
				Red => {
					$red = $red + 1
					$s = Race.end_chance($s) ?? return Err(Excluded)
				}
				Blue(_) => {
					d = $s.galop
					(next, n) = Matchups.pick(d, $seed)
					$seed = next
					if !d.unknown.is_empty() {
						total = d.unknown.len()
						weight = d.unknown.count_if(|c| c == n)
						if $mass % total != 0 {
							crash "physical permutation divisibility"
						}
						$mass = ($mass // total) * weight
					}
					$trace = $trace.append(n)
					$s = Race.apply_galop($s, n) ?? return Err(Excluded)
					if Race.active($s).len() != 3 {
						return Err(Excluded)
					}
				}
				Won => {
					rs = Race.placing($s)
					winner = at(rs, 0)
					second = at(rs, 1)
					if odds_needed(p, winner.horse.color) and Board.odds(second.horse.lane, second.pos).is_err() {
						return Err(Excluded)
					}
					order = rs.map(|r| $s.runners.find_first_index(|other| other.horse.name == r.horse.name) ?? crash "missing entrant")
					odds = Board.odds(second.horse.lane, second.pos).ok_or(0).to_u64()
					return Ok({ trace: $trace, mass: $mass, red: $red, order: order.append(odds) })
				}
				_ => return Err(Excluded)
			}
		}
		Err(Excluded)
	}
	choose : U64, U64 -> U64
	choose = |n, k| {
		if k > n {
			return 0
		}
		var $v = 1.U64
		for i in (1.U64).until(k + 1) {
			$v = $v * (n - i + 1) // i
		}
		$v
	}
	odds_needed : FinancialFile.Position, Chance.Color -> Bool
	odds_needed = |p, color| p.book.terms.toto_colors.contains(color) or p.book.terms.bets.any(|b| b.color == color)
	tallies : FinancialFile.Position, List(List(CashRange)), U64, List(U64), U64 -> Try({ wins : List(U64), losses : List(U64) }, Str)
	tallies = |p, sets, r, order, rows| {
		if r > 18 or order.len() != 4 or order.take_first(3).sort() != [0, 1, 2] or ![0, 2, 3, 4, 5, 10, 20].contains(order.get(3).ok_or(0)) {
			return Err("Invalid red count, finishing order, or board odds")
		}
		if ![256, 1024, 2048].contains(rows) {
			return Err("Unknown economic comparison mode")
		}
		var $base = [0.I64, 0, 0]
		odds = at(order, 3).to_i64_wrap()
		win_color = (at(p.state.race.runners, at(order, 0))).horse.color
		ctx = p.state.world.context
		counts = ctx.players.map(|player| player.shares)
		shares = { p0: at(counts, 0), p1: at(counts, 1), p2: at(counts, 2) }
		# When shares exist, 26/27 have their own category; 29/30 are
		# excluded because a shareholder could choose a sale.
		issued = counts.sum() > 0
		neutral_count = if issued {
			neutral_cards.len() - 4
		} else {
			neutral_cards.len()
		}
		added = if p.book.terms.toto_colors.contains(win_color) {
			((Toto.stake(10) ?? crash "race ten") * odds)
		} else {
			0
		}
		schedule = dividend_schedule(p)?
		var $final_dividends = []
		for stage in schedule {
			distribution = Toto.liquidate(stage.balance + added, shares) ?? return Err("Invalid final Toto holdings")
			v = distribution.cash_sixths
			$final_dividends = $final_dividends.append([v.p0, v.p1, v.p2])
		}
		for (place, i) in order.take_first(3).iter().with_index() {
			runner = at(p.state.race.runners, i)
			h = p.state.world.context.horses.find_first(|x| x.owner == Player(i.to_u8_wrap())) ?? return Err("Incomplete ownership")
			wins = p.state.world.wins.find_first(|x| x.id == h.id) ?? return Err("Incomplete wins")
			marked = HorseData.value(
				runner.horse,
				wins.wins + (
					if place == 0 {
						1
					} else {
						0
					}
				),
			) ?? return Err("Missing horse value")
			prize = at((Programme.race_spec(10) ?? crash "programme").prizes, place)
			winning_stakes = p.book.terms.bets.keep_if(|b| b.seat == i.to_u8_wrap() and b.color == win_color).map(|b| b.amount).sum()
			$base = $base.set(i, 6 * (prize + marked.to_i64_wrap() + odds * winning_stakes)) ?? return Err("Unknown horse slot")
		}
		var $win = [0.U64, 0, 0]
		var $loss = [0.U64, 0, 0]
		for (draws, divs) in $final_dividends.iter().with_index() {
			for row in (0.U64).until(rows) {
				mask = row % 256
				tips = (row // 256) % 4
				used = mask.count_one_bits().to_u64() + tips + row // 1024 + draws
				if used <= r and r - used <= neutral_count {
					neutral_ways = choose(neutral_count, r - used) * choose(2, draws)
					points = sets.map_with_index(
						|xs, i| {
							v = at(xs, row + 2048 * draws)
							base = at($base, i) + at(divs, i)
							{ lo: 6 * v.lo + base, hi: 6 * v.hi + base }
						},
					)
					for winner_tip in [False, True] {
						choices = if winner_tip {
							if odds == 0 or tips == 0 {
								0
							} else {
								choose(2, tips - 1)
							}
						} else {
							choose(2, tips)
						}
						ways = neutral_ways * choices
						if ways > 0 {
							# At most one card can match the winning color. At most
							# one seat collects its gross return even if all tips
							# were taken. Allowing each seat this full amount in its
							# own upper bound only weakens the comparison.
							gross = if winner_tip {
								6 * odds * 1000
							} else {
								0
							}
							for i in [0.U64, 1, 2] {
								a = at(points, i)
								b = at(points, (i + 1) % 3)
								c = at(points, (i + 2) % 3)
								if a.lo > b.hi + gross and a.lo > c.hi + gross {
									$win = $win.set(i, at($win, i) + ways) ?? crash "winner seat"
								}
								if a.hi + gross < b.lo or a.hi + gross < c.lo {
									$loss = $loss.set(i, at($loss, i) + ways) ?? crash "loser seat"
								}
							}
						}
					}
				}
			}
		}
		Ok({ wins: $win, losses: $loss })
	}
	report : FinancialFile.Position, U64, U64, U64 -> Try(Str, Str)
	report = |p, seed, trials, rows| {
		validate(p)?
		var $seen = Set.empty()
		var $groups = Dict.empty()
		for i in (0.U64).until(trials) {
			match word(p, Matchups.mix(seed.plus_wrap(i))) {
				Err(_) => {}
				Ok(w) => if !$seen.contains(w.trace) {
					$seen = $seen.insert(w.trace)
					key = (w.red, w.order)
					$groups = $groups.insert(key, $groups.get(key).ok_or(0) + w.mass)
				}
			}
		}
		details = "\"distinct_blue_words\":${$seen.len().to_str()},\"proposals\":${trials.to_str()}"
		evaluate_groups(p, $groups, details, rows)
	}
	Groups : Dict((U64, List(U64)), U64)
	evaluate_groups : FinancialFile.Position, Groups, Str, U64 -> Try(Str, Str)
	evaluate_groups = |p, groups, details, rows| {
		estates = [ranges(p, 0)?, ranges(p, 1)?, ranges(p, 2)?]
		red_total = Weight.factorial_times(Weight.one, 30)
		total = Weight.times64(red_total, TrackDP.factorial(20))
		var $wins = [Weight.zero, Weight.zero, Weight.zero]
		var $losses = [Weight.zero, Weight.zero, Weight.zero]
		for ((r, order), mass) in groups.to_list() {
			if r > 18 {
				return Err("Red field count exceeds board bound")
			}
			t = tallies(p, estates, r, order, rows)?
			physical = Weight.div_exact(red_total, choose(30, r).to_u32_wrap()) ?? return Err("Nonintegral red denominator")
			unit = Weight.times64(physical, mass)
			$wins = $wins.map_with_index(|old, i| Weight.plus(old, Weight.times(unit, at(t.wins, i).to_u32_wrap())))
			$losses = $losses.map_with_index(|old, i| Weight.plus(old, Weight.times(unit, at(t.losses, i).to_u32_wrap())))
		}
		upper = $losses.map(|loss| Weight.minus(total, loss) ?? crash "overlapping certified losses")
		json = |v| "[${Str.join_with(v.map(|x| Str.inspect(Weight.decimal(x))), ",")}]"
		Ok("{\"status\":\"certified-all-policy-financial-envelope\",\"denominator\":\"${Weight.decimal(total)}\",\"win_lower_numerators\":${json($wins)},\"win_upper_numerators\":${json(upper)},${details},\"blue_mass\":\"${groups.values().sum().to_str()}\",\"blue_units\":\"${TrackDP.factorial(20).to_str()}\",\"outcome_groups\":${groups.len().to_str()}}")
	}
}

# Every credited physical red subset has exactly one structural category.
# The two unavailable-color tips are included among the neutral identities.
expect {
	[False, True].all(
		|issued| {
			neutral = if issued {
				8.U64
			} else {
				12
			}
			dividends = if issued {
				2.U64
			} else {
				0
			}
			var $ok = True
			for draws in (0.U64).until(19) {
				var $count = 0.U64
				for active in (0.U64).until(9) {
					for tips in (0.U64).until(4) {
						for loan in [0.U64, 1] {
							for d in (0.U64).until(dividends + 1) {
								used = active + tips + loan + d
								if used <= draws {
									$count = $count + EconomicBounds.choose(8, active) * EconomicBounds.choose(3, tips) * EconomicBounds.choose(dividends, d) * EconomicBounds.choose(neutral, draws - used)
								}
							}
						}
					}
				}
				$ok = $ok and $count == EconomicBounds.choose(neutral + 8 + 3 + 1 + dividends, draws)
			}
			$ok
		},
	)
}
