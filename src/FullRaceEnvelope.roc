import engine.Board
import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.Galop
import engine.Game
import engine.GameInput
import engine.HorseData
import engine.Market
import engine.Programme
import engine.Scoring
import engine.Setup

FullRaceEnvelope := {}.{
	# A post-registration family. Age-two entrants Figaro and Rigoletto are
	# distinct prior winners, owned by seats 0 and 1 respectively.
	Family : { cash0 : I64, cash1 : I64, cash2 : I64, pot : I64, cap : U64 }
	modest : Family
	modest = { cash0: 170000, cash1: 170000, cash2: 120000, pot: 400000, cap: 20 }
	cash_only : Family
	cash_only = { cash0: 340000, cash1: 340000, cash2: 480000, pot: 400000, cap: 20 }
	all_cli_odds : Family
	all_cli_odds = { ..modest, cash2: 570000, cap: 100 }
	prior : List(U8)
	prior = [2, 1, 3, 7, 0, 6, 5, 13, 12]

	world : Family -> Try(Market.World, Str)
	world = |x| {
		if ![x.cash0, x.cash1, x.cash2, x.pot].all(|n| n >= 0 and n <= 10000000) {
			return Err("Outside tested arithmetic domain")
		}
		w = Market.opening({ horses: [2, 3, 0], first: 0 }, x.pot) ?? return Err("Invalid deal")
		wins = w.wins.map(
			|v| {
				..v,
				wins: if prior.contains(v.id) {
					1
				} else {
					0
				},
			},
		)
		var $horses = []
		for h in w.context.horses {
			tally = wins.get(h.id.to_u64()) ?? return Err("Missing record")
			card = HorseData.all.get(h.id.to_u64()) ?? return Err("Missing horse")
			quote = (HorseData.value(card, tally.wins) ?? return Err("Missing printed quote")).to_i64_wrap()
			owner = if h.id == 2 {
				Player(0)
			} else if h.id == 3 {
				Player(1)
			} else {
				Bank
			}
			$horses = $horses.append({ ..h, owner, value: quote, buy_price: quote })
		}
		owner = Player(2)
		companies = { agency: owner, insurer: owner, stable: owner, trainer: owner, jockey: owner, lender: owner }
		players = [x.cash0, x.cash1, x.cash2].map_with_index(
			|cash, i| {
				cash,
				debt: 0,
				eliminated: False,
				insured: False,
				shares: if i == 2 {
					10
				} else {
					0
				},
			},
		)
		c = { ..w.context, race: 10, horses: $horses, players, companies }
		Market.from_context(c, wins, [owner, owner], [Player(0), Player(1), Bank, Bank, Bank]).map_err(|_| "Invalid market")
	}

	Bounds : { credit_floor : I64, passive_cash_floor : I64, racer_upper : I64, passive_lower : I64, margin : I64, no_emergency : Bool, certified : Bool }
	# An unmarked multiplier may vary from finish to finish within 0..cap.
	# The maximum printed value 20 must still be included for marked fields.
	bounds : Family -> Try(Bounds, Str)
	bounds = |x| {
		if x.cap > 100 {
			return Err("Unmarked ceiling exceeds CLI range")
		}
		gross = x.cap.max(20).to_i64_wrap()
		w = world(x)?
		c = w.context
		spec = Programme.race_spec(10) ?? return Err("Missing race")
		top = c.horses.map(|h| h.value).max() ?? return Err("No quotes")
		three = c.horses.keep_if(|h| h.age == 3).map(|h| h.value).max() ?? return Err("No three-year-olds")
		ordinary = Chance.cards.count_if(|k| k == 10).to_i64_wrap()
		max_stable = 1 + ordinary + 3 # initial, ordinary purchases, cards 5/13/14
		max_tip_stake = 2 * 1000
		maximum_interest = Economy.rents.max() ?? return Err("No interest ladder")
		spending = spec.fee + 1800 + 500 + ordinary * top + top // 2 + top + 10000 + 20000 + max_stable * 7000 + max_tip_stake + maximum_interest
		# Prior to the half-cash event, positive cash-minus-debt precludes
		# emergency funding. At most four printed one-step loans can occur.
		optional_debt = Economy.debts.get((ordinary + 1).to_u64_wrap()) ?? return Err("Missing debt step")
		small = x.cash0.min(x.cash1)
		if small < spending {
			return Err("Pre-tax liquidity certificate unavailable")
		}
		credit_floor = small // 2 - spending - optional_debt // 2
		debt_cap = Economy.debts.max() ?? return Err("No credit ladder")
		# Each racer's potential cash receipts, valued net of changes in
		# ownership. The jockey can be sold even though scoring omits it.
		existing = 4000 + 5000
		appreciation = 2000
		red_gains = top // 2 + three.max(3000) + 10000 + 25000 + 5000
		claims = 2000 * max_stable + 10000
		race_gains = Programme.prize(10, 1) + 1800 * gross + 1000 * gross
		racer_upper = x.cash0.max(x.cash1) + existing + appreciation + red_gains + claims + race_gains
		# The passive insurer may have to reimburse the bank; the agency
		# may buy one horse. Leaving the acquired horse unvalued is safe.
		pay = 10000 + 1800 + 10000 + 2 * 2000 + (2000 * max_stable) // 5
		passive_cash_floor = x.cash2 // 2 - pay
		titles = Market.companies.map(Economy.company_price).sum() + 75000
		passive_lower = (x.cash2 + x.pot) // 2 - pay + titles + 7500
		margin = passive_lower - racer_upper
		certified = credit_floor >= -debt_cap and passive_cash_floor >= 0 and margin > 0
		Ok({ credit_floor, passive_cash_floor, racer_upper, passive_lower, margin, no_emergency: credit_floor >= 0, certified })
	}

	primary_sixths : Family -> Try(Scoring.Seats, Str)
	primary_sixths = |x| {
		b = bounds(x)?
		if b.certified {
			Ok({ p0: 0, p1: 0, p2: 6 })
		} else {
			Err("Wealth intervals do not certify seat 2")
		}
	}

	# Model consistency checks use the ordinary race and financial engine
	# from registration onwards; bounds above quantify over every action.
	play : Family, U64, U64, Bool -> Try(Scoring.Score, Str)
	play = |x, seed, odds, opting_in| {
		if odds > x.cap or x.cap > 100 {
			return Err("Outside multiplier profile")
		}
		options = if opting_in {
			"\nchoose 10 bet 0 80\nchoose 10 bet 1 80\nchoose 10 bet 2 80\nchoose 10 insurance 0 1\nchoose 10 insurance 1 1\nchoose 10 insurance 2 1\nchoose 10 jockey 0 1\nchoose 10 jockey 1 1"
		} else {
			"\nchoose 10 jockey 0 0\nchoose 10 jockey 1 0"
		}
		cfg = GameInput.parse("game ${seed.to_str()} ${x.pot.to_str()} ${odds.to_str()}\npolicies cash cash cash${options}")?
		frame = Game.initial_frame(cfg, False)?
		w = world(x)?
		spec = Programme.race_spec(10) ?? return Err("Missing final race")
		f = Game.play_race({ ..frame, world: w, seed }, cfg, [0, 1, 2], [[2], [3], []], spec)?
		if !f.frontier.is_empty() {
			return Err(f.frontier)
		}
		FinancialRaceEnd.score(f.world).map_err(|_| "Missing score")
	}

	data_check = || {
		w = world(modest) ?? return False
		red_bound = 2 * Board.chances(Two).len()
		n = Chance.fresh_deck({}).unknown.len()
		if red_bound != 12 or n != 30 or Galop.cards.len() != 20 or Galop.cards.count_if(|c| c == 17) != 1 {
			return False
		}
		for (i, h) in prior.iter().with_index() {
			card = HorseData.all.get(h.to_u64()) ?? return False
			spec = Programme.race_spec((i + 1).to_i64_wrap()) ?? return False
			if !Programme.eligible(spec, Setup.age(card.lane), 0, False) {
				return False
			}
		}
		w.context.horses.count_if(|h| h.owner != Bank) == 2 and w.last_settled == 9 and w.wins.map(|v| v.wins).sum() == 9
	}
	expect primary_sixths(modest) == Ok({ p0: 0, p1: 0, p2: 6 })
	expect Game.row_for(10) == Ok([Blue, Black, White, Yellow, Red])
	expect bounds(all_cli_odds).map_ok(|b| (b.racer_upper, b.passive_lower, b.margin)) == Ok((638500, 641900, 3400))
	all_odds_check = || {
		for m in (0.U64).until(101) {
			if primary_sixths({ ..all_cli_odds, cap: m }) != Ok({ p0: 0, p1: 0, p2: 6 }) {
				return False
			}
		}
		True
	}
	expect all_odds_check()
	expect bounds({ ..all_cli_odds, cash2: 563201 }).map_ok(|b| b.certified) == Ok(False)
	expect bounds({ ..all_cli_odds, cash2: 563202 }).map_ok(|b| b.margin) == Ok(1)
	expect bounds({ ..all_cli_odds, cap: 101 }).is_err()
	expect data_check()
	expect match bounds(modest) {
		Ok(b) => b.certified and !b.no_emergency and b.margin == 2400 and b.credit_floor == -84800
		Err(_) => False
	}
	expect match bounds(cash_only) {
		Ok(b) => b.certified and b.no_emergency and b.credit_floor == 200
		Err(_) => False
	}
	expect bounds({ ..modest, cash2: 115200 }).map_ok(|b| b.certified) == Ok(False)
	expect bounds({ ..modest, cash0: 10000 }).is_err()
	expect play(all_cli_odds, 2023, 100, True).map_ok(|v| v.utility_sixths) == Ok({ p0: 0, p1: 0, p2: 6 })
	expect play(modest, 2023, 20, True).map_ok(|v| v.utility_sixths) == Ok({ p0: 0, p1: 0, p2: 6 })
}
