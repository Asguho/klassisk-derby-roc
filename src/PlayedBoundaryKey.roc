import engine.RaceFinance
import TrackDP

PlayedBoundaryKey := {}.{
	# Pricing and decisions are fixed for this experiment. At race ten, 4 has
	# no effect. PreserveCash passes every listed optional offer. No company
	# can be acquired during this continuation, so 3 and 6 are also inert.
	red : U8 -> U8
	red = |n| match n {
		3 | 4 | 5 | 6 | 10 | 17 | 20 | 21 | 22 | 23 | 24 | 25 | 29 => 4
		_ => n
	}

	# Only used for horizons of at most 19 random draws from fresh 20/30-card
	# decks. No known bottom card can be redrawn before the horizon.
	normalize : RaceFinance.State, Bool -> RaceFinance.State
	normalize = |s, pool| {
		g = { ..s.race.galop, bottom: [] }
		deck = {
			..s.deck,
			bottom: [],
			unknown: if pool {
				s.deck.unknown.map(red).sort()
			} else {
				s.deck.unknown
			},
		}
		{ ..s, race: { ..s.race, galop: g }, deck }
	}

	# A coarse bucket for speed. Accidental collisions cannot combine states:
	# the caller compares the full normalized record before accumulating mass.
	index : RaceFinance.State -> List(U64)
	index = |s| {
		base = TrackDP.key(s.race, Prefix, 1)
		ps = s.world.context.players
		base.concat(ps.map(|p| p.cash.to_u64_wrap())).append(s.world.context.pot.to_u64_wrap()).concat(s.deck.unknown.map(U8.to_u64))
	}
}
