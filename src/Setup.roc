import Board
import HorseData
import Programme

Setup := {}.{
	# Horse IDs are indices in HorseData.all. A position in the deal is a seat.
	Deal : { horses : List(U64), first : U64 }
	opening : () -> List(Deal)
	opening = || {
		yearlings = HorseData.all.map_with_index(|h, i| { lane: h.lane, i }).keep_if(|h| h.lane == Two)
		var $deals = []
		for a in yearlings {
			for b in yearlings {
				for c in yearlings {
					if a.i != b.i and b.i != c.i and a.i != c.i {
						for first in [0, 1, 2] {
							$deals = $deals.append({ horses: [a.i, b.i, c.i], first })
						}
					}
				}
			}
		}
		$deals
	}

	starter : Deal, I64 -> Try(U64, [InvalidState])
	starter = |deal, race| {
		if deal.first > 2 or race < 1 or race > 10 {
			return Err(InvalidState)
		}
		Ok((deal.first + (race - 1).to_u64_try().ok_or(0)) % 3)
	}

	Entry : { id : U64, lane : Board.Lane, wins : I64, sick : Bool }
	age : Board.Lane -> I64
	age = |lane| match lane {
		Two => 2
		Three => 3
		Four => 4
		Five => 5
	}

	# One owner's unordered selections. Movement order of two entries is a later choice.
	entries : Programme.RaceSpec, List(Entry) -> Try(List(List(U64)), [InvalidStable])
	entries = |spec, stable| {
		var $seen = []
		var $eligible = []
		for h in stable {
			card = HorseData.all.get(h.id) ?? return Err(InvalidStable)
			if card.lane != h.lane or $seen.contains(h.id) or h.wins < 0 {
				return Err(InvalidStable)
			}
			$seen = $seen.append(h.id)
			if Programme.eligible(spec, age(h.lane), h.wins, h.sick) {
				$eligible = $eligible.append(h.id)
			}
		}
		var $choices = [[]]
		for a in $eligible.sort() {
			$choices = $choices.append([a])
			for b in $eligible.sort() {
				if a < b {
					$choices = $choices.append([a, b])
				}
			}
		}
		Ok($choices)
	}
}
expect Setup.opening().len() == 180
expect Setup.opening().all(|d| d.horses.len() == 3 and d.horses.first() != d.horses.last())
expect Setup.opening().count_if(|d| d.first == 2 and d.horses.first() == Ok(0)) == 12
expect Setup.starter({ horses: [0, 1, 2], first: 2 }, 10) == Ok(2)
expect match Programme.race_spec(10) {
	Err(_) => False
	Ok(spec) => {
		a = { id: 0, lane: Two, wins: 1, sick: False }
		b = { id: 1, lane: Two, wins: 2, sick: False }
		c = { id: 2, lane: Two, wins: 0, sick: False }
		Setup.entries(spec, [a, b, c]) == Ok([[], [0], [0, 1], [1]]) and Setup.entries(spec, [a, a]) == Err(InvalidStable)
	}
}
