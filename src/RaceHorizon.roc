import engine.Board
import engine.Deck
import engine.Galop
import engine.HorseData
import engine.Race

RaceHorizon := {}.{
	# The unique physical lame card 20 always returns immediately. Resolve
	# unknown cards by their latest possible draw, including the card itself.
	next_lameness : Deck -> Try(U64, [MissingLameness])
	next_lameness = |d| {
		if d.unknown.contains(20) {
			return Ok(d.unknown.len())
		}
		i = d.bottom.find_first_index(|c| c == 20) ?? return Err(MissingLameness)
		Ok(d.unknown.len() + i + 1)
	}

	# Valid after any transition of the mandatory-lameness rules profile.
	blue_remaining : Race.State -> Try(U64, [MissingLameness])
	blue_remaining = |s| {
		if s.phase == Won or s.phase == Abandoned {
			return Ok(0)
		}
		n = Race.active(s).len()
		if n == 0 {
			return Ok(0)
		}
		Ok(next_lameness(s.galop)? + (n - 1) * Galop.cards.len())
	}

	# From the start of a race. Count every visit, including a possible final
	# partial round. Slot count stays fixed after eliminations and withdrawals.
	Bounds : { blue : U64, red : U64, rounds : U64, ordinary_slots : U64, order_decisions : U64 }
	start : List(Race.Runner) -> Bounds
	start = |runners| {
		n = runners.len()
		blue = n * Galop.cards.len()
		red = runners.fold(0.U64, |a, r| a + Board.chances(r.horse.lane).count_if(|p| p > r.pos))
		positive = runners.fold(0.U64, |a, r| a + Board.goal(r.horse.lane) - r.pos)
		# Each individual blue card can appear once per interval ending at a
		# draw of 20. Under Race.rules stretch skips consume this turn only.
		stall_cards = Galop.cards.count_if(|c| [11.U8, 12, 13, 14, 15, 19].contains(c))
		skip_cards = Galop.cards.count_if(|c| c >= 12 and c <= 14)
		skips = runners.count_if(|r| r.skip) + skip_cards * n
		rounds = positive + stall_cards * n + n + skips + 1
		{ blue, red, rounds, ordinary_slots: n * rounds, order_decisions: (n // 2) * rounds }
	}

	expect {
		check = |_| {
			d : Deck
			d = { unknown: [1, 1, 20], held: [15], bottom: [6] }
			if next_lameness(d) != Ok(3) { return False }
			b = Deck.draw(d, 1) ?? return False
			released = Deck.release(b, 15) ?? return False
			if next_lameness(released) != Ok(2) { return False }
			e : Deck
			e = { unknown: [1, 6], held: [15], bottom: [17, 20, 18] }
			with_release = Deck.release(e, 15) ?? return False
			next_lameness(e) == Ok(4) and next_lameness(with_release) == Ok(4)
		}
		check({})
	}

	# Enumerate all blue choices at every active slot in both contexts, with
	# and without a star, at a starting-like and near-finish position. Include
	# partially known deck order, and check actual successors and not just IDs.
	expect {
		check = |_| {
			for n in (2.U64).to(6) {
				horses = HorseData.all.take_first(n)
				for late in [False, True] {
					for star in [False, True] {
						line = horses.map(|h| { ..Race.runner(h), star, pos: if late { Board.goal(h.lane) - 2 } else { 2 }, last_move: 2 })
						base = Race.start(line) ?? return False
						for c in [Field, Stretch] {
							for i in (0.U64).until(n) {
								for d in [base.galop, { unknown: Galop.cards.drop_first(3), held: [], bottom: [1, 1, 1] }, { unknown: Galop.cards.drop_last(1), bottom: [20], held: [] }] {
									s = { ..base, phase: Blue(c), cursor: i, galop: d }
									before = blue_remaining(s) ?? return False
									for b in Deck.outcomes(d) {
										next = Race.apply_galop(s, b.card) ?? return False
										if blue_remaining(next).ok_or(before) >= before { return False }
										if b.card == 20 and (Race.active(next).len() + 1 != n or !next.galop.bottom.contains(20)) { return False }
									}
								}
							}
						}
					}
				}
			}
			True
		}
		check({})
	}

	expect {
		five = HorseData.all.keep_if(|h| h.lane == Five)
		four = HorseData.all.keep_if(|h| h.lane == Four).take_first(1)
		maximum = five.concat(four).map(Race.runner)
		b = start(maximum)
		b.blue == 120 and b.red == 36 and b.rounds == 321 and b.ordinary_slots == 1926 and b.order_decisions == 963
	}
}
