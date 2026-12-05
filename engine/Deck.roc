## Unknown cards in uniform random order, a known bottom queue and outstanding cards.
## Card kinds may repeat. The caller records who holds a card and when it expires.
Deck := { unknown : List(U8), bottom : List(U8), held : List(U8) }.{
	is_eq : Deck, Deck -> Bool
	is_eq = |a, b| a.unknown == b.unknown and a.bottom == b.bottom and a.held == b.held

	Branch : { card : U8, weight : U64, total : U64 }

	shuffled : List(U8) -> Deck
	shuffled = |cards| { unknown: cards.sort(), bottom: [], held: [] }

	inventory : Deck -> List(U8)
	inventory = |deck| deck.unknown.concat(deck.bottom).concat(deck.held).sort()

	outcomes : Deck -> List(Branch)
	outcomes = |deck| {
		match deck.unknown {
			[] => match deck.bottom {
				[] => []
				[card, ..] => [{ card, weight: 1, total: 1 }]
			}
			_ => {
				kinds = deck.unknown.fold(
					[],
					|acc, card| if acc.contains(card) {
						acc
					} else {
						acc.append(card)
					},
				)
				kinds.map(|card| { card, weight: deck.unknown.count_if(|c| c == card), total: deck.unknown.len() })
			}
		}
	}

	draw : Deck, U8 -> Try(Deck, [Unavailable])
	draw = |deck, card| {
		held = deck.held.append(card).sort()
		match deck.unknown {
			[] => match deck.bottom {
				[next, .. as rest] if next == card => Ok({ ..deck, bottom: rest, held })
				_ => Err(Unavailable)
			}
			_ => match deck.unknown.find_first_index(|c| c == card) {
				Ok(i) => Ok({ ..deck, unknown: deck.unknown.drop_at(i), held })
				Err(_) => Err(Unavailable)
			}
		}
	}

	release : Deck, U8 -> Try(Deck, [NotHeld])
	release = |deck, card| {
		match deck.held.find_first_index(|c| c == card) {
			Ok(i) => Ok({ ..deck, held: deck.held.drop_at(i), bottom: deck.bottom.append(card) })
			Err(_) => Err(NotHeld)
		}
	}

	shuffle_available : Deck -> Deck
	shuffle_available = |deck| { ..deck, unknown: deck.unknown.concat(deck.bottom).sort(), bottom: [] }

	expect outcomes(shuffled([4, 4, 7])) == [{ card: 4, weight: 2, total: 3 }, { card: 7, weight: 1, total: 3 }]
	expect {
		d = shuffled([2, 1, 1])
		after = match draw(d, 2) {
			Ok(drawn) => release(drawn, 2)
			Err(_) => Err(NotHeld)
		}
		after == Ok({ unknown: [1, 1], bottom: [2], held: [] })
	}
	expect {
		d : Deck
		d = { unknown: [], bottom: [7, 2], held: [1] }
		outcomes(d) == [{ card: 7, weight: 1, total: 1 }] and draw(d, 2) == Err(Unavailable) and release(d, 7) == Err(NotHeld)
	}
	expect {
		d : Deck
		d = { unknown: [1], bottom: [7, 2], held: [1] }
		inventory(d) == inventory(shuffle_available(d)) and shuffle_available(d) == { unknown: [1, 2, 7], bottom: [], held: [1] }
	}
}
