import engine.Race
import engine.Deck
import engine.HorseData
import engine.Board
import engine.Galop

RaceEvidence := {}.{
	make = |name, p| {
		h = HorseData.find(name) ?? crash "Unknown test horse"
		{ ..Race.runner(h), pos: p }
	}
	at = |runners| Race.start(runners) ?? crash "Bad fixture"
	blue = |s, card, context| Race.apply_galop({ ..s, phase: Blue(context) }, card) ?? crash "Bad test draw"
	first = |s| s.runners.first() ?? crash "Empty fixture"
	middle = |s| s.runners.get(1) ?? crash "Missing second runner"
	baseline = at([make("Figaro", 2), make("Caruso", 0), make("Tristan", 0)])

	# Shared programme and immediate termination on the first slot.
	expect Race.step(baseline).phase == Blue(Field)
	expect match Race.end_chance(Race.step({ ..baseline, cursor: 2 })) {
		Ok(s) => s.round == 1
		Err(_) => False
	}
	expect {
		s = at([make("Figaro", 30), make("Caruso", 31), make("Tristan", 30)])
		drawn = Race.step(s)
		done = blue(drawn, 1, Stretch)
		drawn.phase == Blue(Stretch) and done.phase == Won and Race.current(done).horse.name == "Figaro" and middle(done).pos == 31
	}
	# The middle slot wins and the other two runners are level. In the named
	# cyclic interpretation the last slot would have moved next.
	expect {
		s = at([make("Figaro", 30), make("Caruso", 31), make("Tristan", 30)])
		done = blue(Race.step({ ..s, cursor: 1 }), 1, Stretch)
		cyclic = { ..done, rules: { ..done.rules, level_placement: NextScheduled } }
		Race.placing(done).map(|r| r.horse.name) == ["Caruso", "Figaro", "Tristan"] and Race.placing(cyclic).map(|r| r.horse.name) == ["Caruso", "Tristan", "Figaro"]
	}
	# Card-induced landing triggers a red draw, conditional no-chain sensitivity.
	expect {
		chained = blue(baseline, 1, Field)
		stopped = blue({ ..baseline, rules: { ..baseline.rules, bonus_encounters: False } }, 1, Field)
		chained.phase == Red and first(chained).pos == 4 and stopped.phase == Turn and stopped.cursor == 1
	}
	expect {
		a = blue(baseline, 12, Field)
		b = Race.step({ ..a, cursor: 0, round: 1 })
		first(a).skip and a.galop.held == [12] and first(b).pos == 2 and !first(b).skip and b.galop.bottom == [12]
	}
	expect {
		a = blue(baseline, 9, Field)
		b = Race.step({ ..a, cursor: 0 })
		first(a).steady and a.galop.held == [9] and b.phase == Turn and first(b).pos == 6
	}
	expect {
		s = at([make("Figaro", 29), make("Caruso", 21)])
		a = blue(s, 9, Field)
		# Programme index 7 gives a 1, steady proposes a 4 and can finish.
		b = Race.step({ ..a, cursor: 0, round: 7 })
		c = Race.step({ ..a, cursor: 0, round: 7, rules: { ..a.rules, stretch_test: Printed } })
		b.phase == Blue(Stretch) and c.phase == Won
	}
	expect {
		s = at([make("Figaro", 8), make("Caruso", 11), make("Tristan", 5)])
		a = blue(s, 16, Field)
		first(a).pos == 10 and a.cursor == 1
	}
	expect {
		s = at([make("Figaro", 12), make("Caruso", 10), make("Tristan", 10)])
		a = blue(s, 15, Field)
		b = Race.land(a, 2)
		c = Race.land({ ..b, cursor: 2 }, 2)
		first(a).waiting == Fallen and Race.placing(a).last() == Ok(first(a)) and first(b).waiting == Fallen and first(c).waiting == Free and c.galop.bottom == [15]
	}
	expect {
		s = at([make("Figaro", 12), make("Caruso", 10), make("Tristan", 9)])
		a = blue(s, 19, Field)
		b = Race.land({ ..a, cursor: 2 }, 3)
		a.galop.held == [19] and first(b).waiting == Free and b.galop.bottom == [19]
	}
	expect {
		s = at([make("Figaro", 12), make("Caruso", 10), make("Tristan", 9)])
		a = blue({ ..s, rules: { ..s.rules, catch_up: NamedFollowing } }, 19, Field)
		b = Race.land({ ..a, cursor: 2 }, 3)
		first(b).waiting == Specific("Caruso") and b.galop.held == [19]
	}
	expect {
		s = at([{ ..make("Figaro", 12), star: True }, make("Caruso", 9)])
		a = blue(s, 15, Field)
		b = Race.decide_fall(a, True) ?? crash "Choice"
		a.phase == DecideFall(Field) and first(b).waiting == Free and b.galop.bottom == [15]
	}
	expect {
		s = at([make("Figaro", 30), make("Caruso", 22)])
		a = blue(s, 18, Stretch)
		b = blue(a, 20, Stretch)
		first(a).status == Disqualified and middle(b).status == Lame and b.phase == Abandoned and Race.placing(b).is_empty()
	}
	expect {
		s = at([make("Figaro", 29), make("Caruso", 31)])
		a = blue(s, 8, Stretch)
		first(a).pos == 31 and middle(a).pos == 31 and a.phase == Turn and Race.placing(a).first() == Ok(first(a)) and Board.odds(Two, 31) == Ok(20)
	}
	expect Race.start([make("Figaro", 0), make("Figaro", 0)]) == Err(InvalidLineup)
	expect {
		s = blue(baseline, 12, Field)
		Deck.inventory(s.galop) == Galop.cards.sort() and Race.apply_galop(s, 20) == Err(WrongPhase)
	}

	expect {
		states = Race.order_options(baseline, [0, 0, 2]) ?? crash "Owner order"
		states.map(|s| Race.current(s).horse.name) == ["Figaro", "Caruso"]
	}
	expect Race.order_options(baseline, [0, 1, 0]) == Err(InvalidOrder)
	expect Race.order_options({ ..baseline, cursor: 1 }, [0, 0, 2]) == Ok([{ ..baseline, cursor: 1 }])
}
