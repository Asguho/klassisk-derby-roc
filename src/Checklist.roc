import Betting
import Chance
import Economy
import FinancialRaceEnd
import HorseData
import Market
import Matchups
import Race
import Setup
import TournamentSettlement

# The trial-both arm of SimplePolicyStudy (BuyChallenger's Both strategy and
# checklist_bet) for the main engine. Those originals stay unchanged as the
# independent oracle, so behaviour here must match them exactly, quirks included.
Checklist := {}.{
	# The cheapest legal purchase of a sound horse of `age` that leaves `reserve`,
	# unless the stable already owns a sound horse of that age. The cost comes
	# from the quote, so the agency discount counts; on equal cost the first lot wins.
	age_purchase : Market.World, U8, Economy.Phase, List(Economy.Action), U8, I64 -> Try([Use(U64), Default], Str)
	age_purchase = |world, seat, phase, legal, age, reserve| {
		horses = world.context.horses
		if horses.any(|h| h.owner == Player(seat) and h.age == age and !h.sick) {
			return Ok(Default)
		}
		var $best = Default
		var $least = phase.cash + 1
		for (i, action) in legal.iter().with_index() {
			match action {
				Buy(slot) => {
					lot = world.lots.get(slot) ?? return Err("Unknown horse lot")
					match lot.horse {
						HorseId(id) if horses.any(|h| h.id == id and h.age == age and !h.sick) => {
							paid = Economy.apply(phase, Buy(slot)) ?? return Err("Invalid legal purchase")
							cost = phase.cash - paid.cash
							if cost < $least and paid.cash >= reserve {
								$best = Use(i + 1)
								$least = cost
							}
						}
						_ => {}
					}
				}
				_ => {}
			}
		}
		Ok($best)
	}

	## A classic-horse purchase as a management menu index (`legal[k-1]` for
	## index k), or Default when the ordinary Shares rule applies. Both stages
	## of a turn use the same rule.
	manage : Market.World, U8, Economy.Phase, List(Economy.Action) -> Try([Use(U64), Default], Str)
	manage = |world, seat, phase, legal| {
		race = world.context.race
		if race <= 6 {
			match age_purchase(world, seat, phase, legal, 3, 1000)? {
				Use(i) => return Ok(Use(i))
				Default => {}
			}
		}
		if race <= 8 {
			return age_purchase(world, seat, phase, legal, 4, 1500)
		}
		Ok(Default)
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

	## The checklist wager as an index into `Betting.legal(colors.len(), cash)`.
	bet : Market.World, U8, I64, List(Race.Runner), List(Chance.Color) -> Try(U64, Str)
	bet = |world, seat, race, runners, colors| {
		c = world.context
		me = c.players.get(seat.to_u64()) ?? return Err("Missing bettor")
		cash = me.cash - (
			if race < 10 {
				200
			} else {
				0
			}
		)
		var $pass = colors.len() < 2 or cash < 100
		if !$pass and race == 10 {
			mark = FinancialRaceEnd.marked(world, ExcludeJockeys).map_err(|e| Str.inspect(e))?
			my_wealth = TournamentSettlement.value_at(mark.wealth_sixths, seat)
			$pass = Chance.seats.keep_if(|p| p != seat and Chance.active(c, p)).all(|p| my_wealth - TournamentSettlement.value_at(mark.wealth_sixths, p) > 6 * 34200)
		}
		chips = if $pass {
			[-1.I64, -1, -1, -1]
		} else {
			priority = priority_colors(runners)
			one = priority.get(0) ?? return Err("Missing first racing color")
			two = priority.get(1) ?? return Err("Missing second racing color")
			i = colors.find_first_index(|col| col == one) ?? return Err("Leading color unavailable")
			j = colors.find_first_index(|col| col == two) ?? return Err("Second color unavailable")
			marker_destinations(cash, i.to_i64_wrap(), j.to_i64_wrap())
		}
		Betting.index(colors.len().to_i64_wrap(), me.cash, chips).map_err(|_| "Checklist produced an illegal wager")
	}
}

# The opening world that Game.initial_frame deals for `seed`.
opening : U64 -> Try(Market.World, Str)
opening = |seed| {
	(_, i) = Matchups.index(seed, 180)
	deal = Setup.opening().get(i) ?? return Err("Invalid deal")
	Market.opening(deal, 0).map_err(|_| "Invalid opening")
}

expect Checklist.marker_destinations(1800, 1, 2) == [2, 2, 2, 1] and Checklist.marker_destinations(900, 1, 2) == [2, 2, 1, -1] and Checklist.marker_destinations(1100, 1, 2) == [2, -1, -1, 1] and Checklist.marker_destinations(99, 1, 2) == [-1, -1, -1, -1]

checklist_checks = || {
	w = opening(3) ?? return False
	tristan = Race.runner(HorseData.find("Tristan") ?? return False)
	figaro = Race.runner(HorseData.find("Figaro") ?? return False)
	caruso = Race.runner(HorseData.find("Caruso") ?? return False)
	vitesse = Race.runner(HorseData.find("Vitesse") ?? return False)
	distinct = Checklist.priority_colors([tristan, caruso, figaro]) == [White, Black, Blue] and
		Checklist.priority_colors([{ ..tristan, star: True }, caruso, figaro]) == [Black, Blue, White] and
			Checklist.priority_colors([tristan, { ..caruso, pos: 1 }, figaro]) == [Black, Blue, White] and
				Checklist.priority_colors([tristan, { ..caruso, skip: True }, figaro]) == [Black, Blue, White] and
					Checklist.priority_colors([tristan, vitesse, figaro]) == [Black, White]
	c = w.context
	p = c.players.get(0) ?? return False
	runners = [tristan, figaro]
	colors = [Blue, Black, White, Yellow, Red].keep_if(|col| runners.any(|r| r.horse.color == col))
	bet = |extra| {
		ps = c.players.set(0, { ..p, cash: p.cash + extra }) ?? crash "missing seat"
		Checklist.bet({ ..w, context: { ..c, players: ps } }, 0, 10, runners, colors)
	}
	full = Betting.legal(2, 1800).find_first_index(|b| b.chips == [0, 0, 0, 1]) ?? return False
	distinct and bet(34200) == Ok(full) and bet(34201) == Ok(0)
}
expect checklist_checks()

# Live quotes and legal menus from a real deal, including the reserve kept
# after a classic purchase.
purchase_checks = || {
	start = opening(1) ?? return False
	result = |cash, debt, race| {
		c = start.context
		actor = c.players.first() ?? crash "seat"
		players = c.players.set(0, { ..actor, cash, debt }) ?? crash "seat"
		w = { ..start, context: { ..c, players, race } }
		ph = Market.phase(w, 0, []) ?? return Invalid
		legal = Economy.legal(ph)
		j = match Checklist.manage(w, 0, ph, legal) {
			Ok(Use(i)) => i
			Ok(Default) => return Default
			Err(_) => return Invalid
		}
		match legal.get(j - 1) {
			Ok(Buy(k)) => {
				lot = w.lots.get(k) ?? return Invalid
				match lot.horse {
					HorseId(id) => {
						h = w.context.horses.find_first(|x| x.id == id) ?? return Invalid
						Age(h.age)
					}
					_ => Invalid
				}
			}
			_ => Invalid
		}
	}
	result(4000, 2000, 6) == Age(3) and result(6500, 2000, 7) == Age(4) and result(6500, 2000, 9) == Default
}
expect purchase_checks()
