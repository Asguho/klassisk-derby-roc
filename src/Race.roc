import Board
import HorseData
import Galop
import Deck

Race := {}.{
	Rules : {
		geometry : Board.Geometry,
		level_placement : [StartingOrder, NextScheduled],
		repeat_move : [MostRecent, RoundProgram],
		catch_up : [AnyFollowing, NamedFollowing],
		bonus_finish : [Direct, DrawAtLine],
		stretch_test : [Effective, Printed, Either],
		bonus_encounters : Bool,
		hold_skip : Bool,
		stretch_skip : [ThisRound, ThisAndNext],
	}
	# Evidence profile. See research/RACE.md for options and scope.
	rules : Rules
	rules = { geometry: PhotoAnchors, level_placement: StartingOrder, repeat_move: MostRecent, catch_up: AnyFollowing, bonus_finish: Direct, stretch_test: Either, stretch_skip: ThisRound, bonus_encounters: True, hold_skip: True }

	Wait : [Free, Fallen, Following(U64), Specific(Str)]
	Runner : {
		horse : HorseData.Horse,
		pos : U64,
		last_move : U64,
		steady : Bool,
		skip : Bool,
		skip_card : U8,
		waiting : Wait,
		status : [Running, Disqualified, Lame, Withdrawn],
		star : Bool,
	}
	Phase : [Turn, Blue(Galop.Context), Red, DecideFall(Galop.Context), Won, Abandoned]
	State : { runners : List(Runner), round : U64, cursor : U64, pending_move : U64, phase : Phase, galop : Deck, rules : Rules }

	runner : HorseData.Horse -> Runner
	runner = |horse| { horse, pos: 0, last_move: 0, steady: False, skip: False, skip_card: 0, waiting: Free, status: Running, star: False }

	start : List(Runner) -> Try(State, [InvalidLineup])
	start = |runners| {
		valid = runners.all(
			|r| r.status == Running and r.waiting == Free and !r.steady and r.skip_card == 0 and r.pos < Board.goal(r.horse.lane)
				and HorseData.find(r.horse.name) == Ok(r.horse) and r.last_move <= r.pos
				and runners.count_if(|other| r.horse.name == other.horse.name) == 1,
		)
		if runners.len() < 2 or runners.len() > 6 or !valid {
			Err(InvalidLineup)
		}
		else {
			Ok({ runners, round: 0, cursor: 0, pending_move: 0, phase: Turn, galop: Deck.shuffled(Galop.cards), rules })
		}
	}

	current : State -> Runner
	current = |s| match s.runners.get(s.cursor) {
		Ok(r) => r
		Err(_) => crash "Invalid race cursor"
	}

	put : State, U64, Runner -> State
	put = |s, i, r| match s.runners.set(i, r) {
		Ok(runners) => { ..s, runners }
		Err(_) => crash "Invalid race cursor"
	}

	active : State -> List(Runner)
	active = |s| s.runners.keep_if(|r| r.status == Running)

	edge : Runner -> U64
	edge = |r| Board.progress(r.horse.lane, r.pos)

	edge_in : State, Runner -> U64
	edge_in = |s, r| Board.progress_in(s.rules.geometry, r.horse.lane, r.pos)

	# Explicit slot tie-break avoids relying on sort stability.
	rank : State, Bool -> List(Runner)
	rank = |s, scoring| {
		first_slot = if scoring and s.phase == Won and s.rules.level_placement == NextScheduled {
			(s.cursor + 1) % s.runners.len()
		} else {
			0
		}
		indexed = s.runners.map_with_index(
			|r, i| {
				r,
				i: if first_slot == 0 {
					i
				} else {
					(i + s.runners.len() - first_slot) % s.runners.len()
				},
			},
		)
		indexed.keep_if(|e| e.r.status == Running).sort_with(
			|a, b| {
				a_fell = scoring and a.r.waiting == Fallen
				b_fell = scoring and b.r.waiting == Fallen
				if a_fell != b_fell {
					if b_fell {
						Before
					} else {
						After
					}
				}
				else if edge_in(s, a.r) > edge_in(s, b.r) {
					Before
				}
				else if edge_in(s, a.r) < edge_in(s, b.r) {
					After
				}
				else if a.i < b.i {
					Before
				}
				else if a.i > b.i {
					After
				}
				else {
					Same
				}
			},
		).map(|e| e.r)
	}

	placing : State -> List(Runner)
	placing = |s| rank(s, True)

	# Apply to final placings after a horse has crossed. Abandonment is settled separately.
	finish_odds : List(Runner) -> Try(U64, [NoWinner, OutsideLane])
	finish_odds = |places| finish_odds_in(places, Strict)

	finish_odds_in : List(Runner), [Strict, Multiplier(I64)] -> Try(U64, [NoWinner, OutsideLane])
	finish_odds_in = |places, profile| match places {
		[] => Err(NoWinner)
		[_] => Ok(0)
		[_, second, ..] => {
			outside = match profile {
				Strict => 0
				Multiplier(n) => n.to_u64_try() ?? return Err(OutsideLane)
			}
			Board.odds_in(second.horse.lane, second.pos, outside)
		}
	}

	physical_leader : State -> Runner
	physical_leader = |s| match rank(s, False).first() {
		Ok(r) => r
		Err(_) => crash "No active runner"
	}

	release : State, U8 -> State
	release = |s, card| match Deck.release(s.galop, card) {
		Ok(galop) => { ..s, galop }
		Err(_) => crash "Race retained-card inventory inconsistent"
	}

	behind_count : State, Runner -> U64
	behind_count = |s, r| active(s).count_if(|other| edge_in(s, other) < edge_in(s, r))

	is_released : State, Runner -> Bool
	is_released = |s, r| match r.waiting {
		Free => False
		Fallen => behind_count(s, r) == 0
		Following(n) => behind_count(s, r) < n or n == 0
		Specific(name) => !active(s).any(|other| other.horse.name == name and edge_in(s, other) < edge_in(s, r))
	}

	# Evaluate on every landing/elimination so a released card reaches the bottom
	# before the next draw. If both waits expire together this profile uses slot order.
	refresh : State -> State
	refresh = |s| {
		if s.runners.all(|r| r.waiting == Free) {
			return s
		}
		s.runners.map_with_index(|r, i| { r, i }).fold(
			s,
			|acc, e| {
				if is_released(s, e.r) {
					card = if e.r.waiting == Fallen {
						15
					} else {
						19
					}
					put(release(acc, card), e.i, { ..e.r, waiting: Free })
				} else {
					acc
				}
			},
		)
	}

	next : State -> State
	next = |s| {
		if active(s).is_empty() {
			{ ..s, phase: Abandoned }
		}
		else {
			i = s.cursor + 1
			if i == s.runners.len() {
				{ ..s, phase: Turn, pending_move: 0, cursor: 0, round: s.round + 1 }
			}
			else {
				{ ..s, phase: Turn, pending_move: 0, cursor: i }
			}
		}
	}

	land : State, U64 -> State
	land = |s, distance| landing(s, distance, True)

	landing : State, U64, Bool -> State
	landing = |s, distance, encounters| {
		r = current(s)
		pos = (r.pos + distance).min(Board.goal(r.horse.lane))
		updated = refresh(put(s, s.cursor, { ..r, pos, last_move: pos - r.pos }))
		match Board.field(r.horse.lane, pos) {
			Ok(Finish) => { ..updated, phase: Won }
			Ok(Chance) if encounters => { ..updated, phase: Red }
			Ok(Galop) if encounters and !r.steady => { ..updated, phase: Blue(Field) }
			_ => next(updated)
		}
	}

	normal_move : State -> U64
	normal_move = |s| {
		r = current(s)
		if s.pending_move > 0 {
			s.pending_move
		} else if r.steady {
			4
		} else {
			HorseData.movement(r.horse, s.round)
		}
	}

	step : State -> State
	step = |s| {
		if s.phase != Turn {
			s
		} else {
			r = current(s)
			if r.status != Running or r.waiting != Free {
				next(s)
			}
			else if r.skip {
				freed = if r.skip_card != 0 {
					release(s, r.skip_card)
				} else {
					s
				}
				next(put(freed, s.cursor, { ..r, skip: False, skip_card: 0 }))
			}
			else {
				moves = normal_move(s)
				check = match s.rules.stretch_test {
					Printed => HorseData.movement(r.horse, s.round)
					Effective => moves
					Either => moves.max(HorseData.movement(r.horse, s.round))
				}
				if r.pos + check >= Board.goal(r.horse.lane) {
					{ ..s, pending_move: moves, phase: Blue(Stretch) }
				}
				else {
					land(s, moves)
				}
			}
		}
	}

	advance : State -> State
	advance = |s| {
		var $state = s
		while $state.phase == Turn {
			$state = step($state)
		}
		$state
	}

	follow : State -> Wait
	follow = |s| {
		r = current(s)
		followers = rank(s, False).keep_if(|h| edge_in(s, h) < edge_in(s, r))
		match followers {
			[] => Free
			[closest, ..] => match s.rules.catch_up {
				AnyFollowing => Following(followers.len())
				NamedFollowing => Specific(closest.horse.name)
			}
		}
	}

	ordinary : State, Galop.Context -> State
	ordinary = |s, context| if context == Stretch {
		land(s, normal_move(s))
	} else {
		next(s)
	}

	bonus : State, Galop.Context, U64 -> State
	bonus = |s, context, n| {
		r = current(s)
		if context == Stretch {
			land(s, normal_move(s) + n)
		}
		else if s.rules.bonus_finish == DrawAtLine and r.pos + n >= Board.goal(r.horse.lane) {
			{ ..s, pending_move: n, phase: Blue(Stretch) }
		}
		else {
			landing(s, n, s.rules.bonus_encounters)
		}
	}

	fall : State, Galop.Context -> State
	fall = |s, context| {
		r = current(s)
		if behind_count(s, r) == 0 {
			ordinary(release(s, 15), context)
		}
		else {
			next(put(s, s.cursor, { ..r, waiting: Fallen }))
		}
	}

	resolve : State, Galop.Context, U8, Galop.Effect -> State
	resolve = |drawn, context, card, effect| {
		r = current(drawn)
		# Held cards re-enter the deck only when their effect expires.
		will_skip = context == Field or drawn.rules.stretch_skip == ThisAndNext
		hold = (effect == Skip and will_skip and drawn.rules.hold_skip) or effect == Steady or effect == Fall or effect == DecideFall or effect == WaitFollowing or (card == 9 and context == Stretch)
		s = if hold {
			drawn
		} else {
			release(drawn, card)
		}
		match effect {
			OrdinaryTurn => ordinary(s, context)
			Move(n) => bonus(s, context, n)
			Cap(n) => {
				updated = if card == 9 {
					put(s, s.cursor, { ..r, steady: True })
				} else {
					s
				}
				distance = if card == 9 {
					HorseData.movement(r.horse, s.round)
				} else {
					normal_move(s)
				}
				land(updated, distance.min(n))
			}
			Steady => next(put(s, s.cursor, { ..r, steady: True }))
			Repeat => {
				n = match s.rules.repeat_move {
					RoundProgram => HorseData.movement(r.horse, s.round)
					MostRecent => r.last_move
				}
				bonus(s, context, n)
			}
			Finish => land(s, Board.goal(r.horse.lane) - r.pos)
			Skip => next(
				put(
					s,
					s.cursor,
					{
						..r,
						skip: will_skip,
						skip_card: if hold {
							card
						} else {
							0
						},
					},
				),
			)
			Pause => next(s)
			Fall => fall(s, context)
			DecideFall => { ..s, phase: DecideFall(context) }
			AdvanceBehind => {
				target = Board.behind_in(s.rules.geometry, r.horse.lane, edge_in(s, physical_leader(s)))
				if target <= r.pos {
					next(s)
				} else {
					landing(s, target - r.pos, s.rules.bonus_encounters)
				}
			}
			WaitFollowing => {
				waiting = follow(s)
				if waiting == Free {
					next(release(s, 19))
				}
				else {
					next(put(s, s.cursor, { ..r, waiting }))
				}
			}
			Protest => eliminate(s, False)
			Lame => eliminate(s, True)
		}
	}

	eliminate : State, Bool -> State
	eliminate = |s, lame| {
		r = current(s)
		released = if r.steady {
			release(s, 9)
		} else {
			s
		}
		next(
			refresh(
				put(
					released,
					s.cursor,
					{
						..r,
						steady: False,
						status: if lame {
							Lame
						} else {
							Disqualified
						},
					},
				),
			),
		)
	}

	# Economic withdrawal keeps the vacated slots so the shared programme and
	# next mover stay intact. For simultaneous releases use slot, then card ID.
	withdraw : State, List(Str) -> State
	withdraw = |s, names| {
		var $race = s
		for (i, r) in s.runners.iter().with_index() {
			if r.status == Running and names.contains(r.horse.name) {
				if r.steady {
					$race = release($race, 9)
				}
				if r.skip_card != 0 {
					$race = release($race, r.skip_card)
				}
				match r.waiting {
					Fallen => {
						$race = release($race, 15)
					}
					Following(_) | Specific(_) => {
						$race = release($race, 19)
					}
					Free => {}
				}
				$race = put($race, i, { ..r, status: Withdrawn, steady: False, waiting: Free, skip: False, skip_card: 0 })
			}
		}
		updated = refresh($race)
		# A drawn red card still needs to complete even when its drawer leaves.
		if updated.phase == Turn and active(updated).is_empty() {
			{ ..updated, phase: Abandoned }
		} else {
			updated
		}
	}

	apply_galop : State, U8 -> Try(State, [WrongPhase, Unavailable, InvalidCard])
	apply_galop = |s, card| match s.phase {
		Blue(context) => {
			r = current(s)
			needs_lead = card == 10 or card == 16 or card == 19
			leader = needs_lead and physical_leader(s).horse.name == r.horse.name
			effect = Galop.effect(card, context, leader, r.star)?
			galop = Deck.draw(s.galop, card)?
			Ok(resolve({ ..s, galop }, context, card, effect))
		}
		_ => Err(WrongPhase)
	}

	decide_fall : State, Bool -> Try(State, [WrongPhase])
	decide_fall = |s, ignore| match s.phase {
		DecideFall(context) => Ok(
			if ignore {
				ordinary(release(s, 15), context)
			} else {
				fall(s, context)
			},
		)
		_ => Err(WrongPhase)
	}

	end_chance : State -> Try(State, [WrongPhase])
	end_chance = |s| if s.phase == Red {
		Ok(next(s))
	} else {
		Err(WrongPhase)
	}

	# Owners are arranged in current seat order. Each may occupy one contiguous
	# pair. The caller performs one step immediately after resolving this choice.
	# Horse identity/held effects travel with the runner; seat priority is fixed.
	order_options : State, List(U8) -> Try(List(State), [InvalidOrder])
	order_options = |s, owners| {
		if s.phase != Turn or s.cursor >= owners.len() or owners.len() != s.runners.len() {
			return Err(InvalidOrder)
		}
		if !owners.all(|p| p <= 2 and owners.count_if(|q| q == p) <= 2) {
			return Err(InvalidOrder)
		}
		for (p, i) in owners.map_with_index(|p, i| (p, i)) {
			if owners.drop_first(i + 2).contains(p) {
				return Err(InvalidOrder)
			}
		}
		p = owners.get(s.cursor) ?? return Err(InvalidOrder)
		j = s.cursor + 1
		if owners.get(j) != Ok(p) {
			return Ok([s])
		}
		Ok(pair_options(s))
	}

	pair_options : State -> List(State)
	pair_options = |s| {
		if s.phase != Turn or s.cursor >= s.runners.len() or current(s).status != Running {
			return [s]
		}
		j = s.cursor + 1
		following = s.runners.get(j) ?? return [s]
		if following.status != Running {
			return [s]
		}
		swapped = s.runners.swap(s.cursor, j) ?? return [s]
		[s, { ..s, runners: swapped }]
	}
}
