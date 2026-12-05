import EconomicBounds
import FinancialFile
import engine.Race
import engine.RaceFinance
import Weight

EconomicFirstCards := {}.{
	# The two singleton purchase cards (5 and 13) are excluded everywhere
	# from the original subset bound. They may have no affordable eligible
	# purchase at an early red landing. Verify the full financial transition.
	silent : FinancialFile.Position, List(U8) -> Bool
	silent = |p, prefix| {
		var $s = p.state
		for id in prefix {
			at = RaceFinance.advance($s)
			if at.pending != Idle or at.race.phase != Red {
				return False
			}
			expected = Race.end_chance(at.race) ?? return False
			actual = RaceFinance.apply_card(at, id) ?? return False
			normalized = { ..actual.world, context: { ..actual.world.context, drawer: at.world.context.drawer } }
			if actual.pending != Idle or actual.held != at.held or actual.race != expected or normalized != at.world {
				return False
			}
			$s = actual
		}
		True
	}
	report = |p, groups| {
		EconomicBounds.validate(p)?
		candidates : List(List(U8))
		candidates = [[], [5], [13], [5, 13], [13, 5]]
		verified = candidates.keep_if(|prefix| silent(p, prefix))
		states = [EconomicBounds.ranges(p, 0)?, EconomicBounds.ranges(p, 1)?, EconomicBounds.ranges(p, 2)?]
		total = Weight.factorial_times(Weight.factorial_times(Weight.one, 20), 30)
		var $wins = [Weight.zero, Weight.zero, Weight.zero]
		var $losses = [Weight.zero, Weight.zero, Weight.zero]
		var $cache = Dict.empty()
		for ((r, order), m) in groups.to_list() {
			if r > 18 {
				return Err("Invalid red count")
			}
			for prefix in verified {
				k = prefix.len()
				if k <= r {
					key = (r - k, order)
					t = match $cache.get(key) {
						Ok(x) => x
						Err(_) => {
							x = EconomicBounds.tallies(p, states, r - k, order, 2048)?
							$cache = $cache.insert(key, x)
							x
						}
					}
					# Remaining admitted red subsets contain neither 5 nor 13.
					# The order of the first k cards is fixed. Each admitted
					# subset yields (r-k)! possible drawn suffixes and
					# (30-r)! orders of the undrawn deck.
					red = Weight.factorial_times(Weight.factorial_times(Weight.one, (r - k).to_u32_wrap()), (30 - r).to_u32_wrap())
					mass = Weight.times64(red, m)
					$wins = $wins.map_with_index(|old, i| Weight.plus(old, Weight.times(mass, EconomicBounds.at(t.wins, i).to_u32_wrap())))
					$losses = $losses.map_with_index(|old, i| Weight.plus(old, Weight.times(mass, EconomicBounds.at(t.losses, i).to_u32_wrap())))
				}
			}
		}
		upper = $losses.map(|n| Weight.minus(total, n) ?? crash "Disjoint losses exceed available deals")
		Ok("{\"status\":\"certified-all-policy-financial-envelope\",\"denominator\":\"${Weight.decimal(total)}\",\"verified_prefixes\":${Json.to_str(verified)},\"win_lower_numerators\":${Json.to_str($wins.map(Weight.decimal))},\"win_upper_numerators\":${Json.to_str(upper.map(Weight.decimal))}}")
	}
}
