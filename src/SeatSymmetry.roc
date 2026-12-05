import engine.Chance
import engine.Market
import engine.Programme
import engine.Scoring
import engine.Setup

# Coordinate changes only. Quotienting a continuation by these maps requires
# equivariance of its payment priorities, policies, and information sets.
SeatSymmetry := {}.{
	Turn : [Identity, Once, Twice]
	offset : Turn -> U64
	offset = |r| match r {
		Identity => 0
		Once => 1
		Twice => 2
	}
	from_index : U64 -> Turn
	from_index = |n| match n % 3 {
		0 => Identity
		1 => Once
		_ => Twice
	}
	inverse : Turn -> Turn
	inverse = |r| from_index(3 - offset(r))
	seat : U8, Turn -> U8
	seat = |i, r| ((i.to_u64() + offset(r)) % 3).to_u8_wrap()
	by_seat : List(a), Turn -> Try(List(a), [InvalidSeats])
	by_seat = |xs, r| match xs {
		[a, b, c] => Ok(
			match r {
				Identity => [a, b, c]
				Once => [c, a, b]
				Twice => [b, c, a]
			},
		)
		_ => Err(InvalidSeats)
	}
	seats : Scoring.Seats, Turn -> Scoring.Seats
	seats = |x, r| match r {
		Identity => x
		Once => { p0: x.p2, p1: x.p0, p2: x.p1 }
		Twice => { p0: x.p1, p1: x.p2, p2: x.p0 }
	}
	deal : Setup.Deal, Turn -> Try(Setup.Deal, [InvalidSeats])
	deal = |d, r| {
		if d.first > 2 or d.horses.any(|id| id >= 5 or d.horses.count_if(|k| k == id) != 1) {
			return Err(InvalidSeats)
		}
		Ok({ horses: by_seat(d.horses, r)?, first: (d.first + offset(r)) % 3 })
	}
	Opening : { starter_first : Setup.Deal, restore : Turn }
	canonical_opening : Setup.Deal -> Try(Opening, [InvalidSeats])
	canonical_opening = |d| {
		restore = from_index(d.first)
		Ok({ starter_first: deal(d, inverse(restore))?, restore })
	}
	# At setup each seat has one fresh two-year-old. Output entries are in
	# the public moving order. Owners of absent horses remain in the deal.
	opening_lineups : Setup.Deal -> Try(List(List(U64)), [InvalidSeats])
	opening_lineups = |d| {
		c = canonical_opening(d)?
		race = Programme.race_spec(1) ?? return Err(InvalidSeats)
		var $lineups = [[]]
		for id in c.starter_first.horses {
			choices = Setup.entries(race, [{ id, lane: Two, wins: 0, sick: False }]) ?? return Err(InvalidSeats)
			$lineups = $lineups.join_map(|prefix| choices.map(|entry| prefix.concat(entry)))
		}
		Ok($lineups)
	}
	account : Chance.Account, Turn -> Chance.Account
	account = |a, r| match a {
		Player(p) => Player(seat(p, r))
		TipEscrow(p) => TipEscrow(seat(p, r))
		Bank => Bank
		Syndicate => Syndicate
	}
	world : Market.World, Turn -> Try(Market.World, [InvalidSeats])
	world = |w, r| {
		c = w.context
		k = c.companies
		f = |a| account(a, r)
		companies = { agency: f(k.agency), insurer: f(k.insurer), stable: f(k.stable), trainer: f(k.trainer), jockey: f(k.jockey), lender: f(k.lender) }
		context = { ..c, drawer: seat(c.drawer, r), players: by_seat(c.players, r)?, companies, horses: c.horses.map(|h| { ..h, owner: f(h.owner) }) }
		Ok({ ..w, context, lots: w.lots.map(|l| { ..l, owner: f(l.owner) }) })
	}
}
expect {
	check = |_| {
		var $keys = Dict.empty()
		for d in Setup.opening() {
			c = SeatSymmetry.canonical_opening(d) ?? return False
			if c.starter_first.first != 0 or SeatSymmetry.deal(c.starter_first, c.restore) != Ok(d) {
				return False
			}
			$keys = $keys.insert(c.starter_first.horses, ($keys.get(c.starter_first.horses) ?? 0.U64) + 1)
			w = Market.opening(d, 0) ?? return False
			k = Market.opening(c.starter_first, 0) ?? return False
			if SeatSymmetry.opening_lineups(d) != SeatSymmetry.opening_lineups(c.starter_first) or SeatSymmetry.opening_lineups(d).map_ok(List.len) != Ok(8) {
				return False
			}
			if SeatSymmetry.world(k, c.restore) != Ok(w) {
				return False
			}
			for who in Chance.seats {
				if Market.phase(k, who, []) != Market.phase(w, SeatSymmetry.seat(who, c.restore), []) {
					return False
				}
			}
		}
		$keys.len() == 60 and $keys.values().all(|n| n == 3)
	}
	check({})
}
expect {
	run = |_| {
		for p in [-1.I64, 0, 1] {
			for q in [-1.I64, 0, 1] {
				for t in [-1.I64, 0, 1] {
					v = { p0: p, p1: q, p2: t }
					for r in [Identity, Once, Twice] {
						if SeatSymmetry.seats(Scoring.utility(v), r) != Scoring.utility(SeatSymmetry.seats(v, r)) {
							return False
						}
					}
				}
			}
		}
		True
	}
	run({})
}
