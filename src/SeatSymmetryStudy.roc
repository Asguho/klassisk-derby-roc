import engine.Chance
import engine.Game
import engine.GameInput
import engine.Market
import engine.Matchups
import engine.RaceFinance
import SeatSymmetry
import engine.Setup

SeatSymmetryStudy := {}.{
	config : GameInput.Config, SeatSymmetry.Turn -> Try(GameInput.Config, Str)
	config = |c, r| Ok({ ..c, policies: SeatSymmetry.by_seat(c.policies, r) ?? return Err("policies"), overrides: c.overrides.map(|o| { ..o, seat: SeatSymmetry.seat(o.seat, r) }) })
	# Carry nonce independently of the fixed deal. It drives the same draw
	# positions in all three rotations, including re-use of known deck order.
	opening_frame : Setup.Deal, GameInput.Config, Bool -> Try(Game.Frame, Str)
	opening_frame = |deal, c, record| {
		world = Market.opening(deal, c.pot) ?? return Err("invalid deal")
		Ok({ world, seed: c.seed, deal, next_seat: deal.first, deck: Chance.fresh_deck({}), held: [], log: [], used: [], frontier: "", record })
	}
	play : Setup.Deal, GameInput.Config -> Try(Game.Report, Str)
	play = |d, c| Game.finish_schedule(opening_frame(d, c, False)?, c, WholeCycle, Carry)
	detail : U64, U64, Str, Str, Str -> Try(Str, Str)
	detail = |seed, sample, profile, outside, invoices| {
		c = GameInput.parse("game 0 0 ${outside}\npolicies ${profile}\ninvoice-order ${invoices}")?
		nonce = Matchups.mix(seed.plus_wrap(sample // 60))
		d = Setup.opening().keep_if(|x| x.first == 0).get(sample % 60) ?? return Err("deal")
		var $out = []
		for r in [Identity, Once, Twice] {
			rd = SeatSymmetry.deal(d, r) ?? return Err("rotation")
			rc = config({ ..c, seed: nonce }, r)?
			v = Game.finish_schedule(opening_frame(rd, rc, True)?, rc, WholeCycle, Carry)?
			w = v.f.world
			$out = $out.append({ rotation: SeatSymmetry.offset(r), horses: rd.horses, first: rd.first, result: Str.inspect(v.result), pot: w.context.pot, players: w.context.players, horse_wins: w.wins, last_events: v.f.log.rev().take_first(3).rev() })
		}
		Ok(Json.to_str({ seed, sample, nonce, profile, outside, invoices, rotations: $out }))
	}
	reason : Str, SeatSymmetry.Turn -> Str
	reason = |s, r| {
		for p in Chance.seats {
			q = SeatSymmetry.seat(p, r)
			if s == "Bankruptcy continuation requires a ruling for seat ${p.to_str()}" {
				return "Bankruptcy continuation requires a ruling for seat ${q.to_str()}"
			}
			prefix = "Payment frontier LiquidationRequired(${p.to_str()},"
			if s.starts_with(prefix) {
				return s.replace_each(prefix, "Payment frontier LiquidationRequired(${q.to_str()},")
			}
		}
		s
	}
	rotate_outcome : Game.Outcome, SeatSymmetry.Turn -> Game.Outcome
	rotate_outcome = |o, r| match o {
		Terminal(t) => Terminal({ ..t, wealth_sixths: SeatSymmetry.seats(t.wealth_sixths, r), utility_sixths: SeatSymmetry.seats(t.utility_sixths, r) })
		Frontier(f) => Frontier({ ..f, reason: reason(f.reason, r) })
	}
	held = |h, r| match h {
		Illness(card, ids) => Illness(card, ids)
		Tip(card, seat, color) => Tip(card, SeatSymmetry.seat(seat, r), color)
	}
	Tally : { pairs : U64, terminals : U64, frontiers : U64, result_mismatches : U64, utility_mismatches : U64, wealth_mismatches : U64, world_mismatches : U64, wins_mismatches : U64, stream_mismatches : U64, phase_mismatches : U64 }
	zero : Tally
	zero = { pairs: 0, terminals: 0, frontiers: 0, result_mismatches: 0, utility_mismatches: 0, wealth_mismatches: 0, world_mismatches: 0, wins_mismatches: 0, stream_mismatches: 0, phase_mismatches: 0 }
	compare : Tally, Game.Report, Game.Report, SeatSymmetry.Turn -> Try(Tally, Str)
	compare = |prev, baseline, test, r| {
		expected = rotate_outcome(baseline.result, r)
		a = baseline.f
		b = test.f
		w = SeatSymmetry.world(a.world, r) ?? return Err("coordinate change")
		count = |flag| if flag {
			1.U64
		} else {
			0
		}
		t = { ..prev, pairs: prev.pairs + 1, result_mismatches: prev.result_mismatches + count(expected != test.result), world_mismatches: prev.world_mismatches + count(w != b.world), wins_mismatches: prev.wins_mismatches + count(w.wins != b.world.wins), stream_mismatches: prev.stream_mismatches + count(a.seed != b.seed or a.deck != b.deck or a.held.map(|h| held(h, r)) != b.held) }
		match (expected, test.result) {
			(Terminal(x), Terminal(y)) => Ok({ ..t, terminals: t.terminals + 1, utility_mismatches: t.utility_mismatches + count(x.utility_sixths != y.utility_sixths), wealth_mismatches: t.wealth_mismatches + count(x.wealth_sixths != y.wealth_sixths) })
			(Frontier(_), Frontier(_)) => Ok({ ..t, frontiers: t.frontiers + 1 })
			_ => Ok({ ..t, phase_mismatches: t.phase_mismatches + 1 })
		}
	}
	batch : U64, U64, U64, Str, Str, Str -> Try(Str, Str)
	batch = |seed, start, count, profile, outside, invoices| {
		cfg = GameInput.parse("game 0 0 ${outside}\npolicies ${profile}\ninvoice-order ${invoices}")?
		if count == 0 or count > 100000 or start > 1000000000 {
			return Err("invalid sample window")
		}
		base = Setup.opening().keep_if(|d| d.first == 0)
		var $t = zero
		var $examples = []
		var $result_examples = []
		for i in start.until(start + count) {
			d = base.get(i % 60) ?? return Err("missing opening")
			nonce = Matchups.mix(seed.plus_wrap(i // 60))
			c = { ..cfg, seed: nonce }
			a = play(d, c)?
			for r in [Once, Twice] {
				rd = SeatSymmetry.deal(d, r) ?? return Err("bad rotation")
				b = play(rd, config(c, r)?)?
				next = compare($t, a, b, r)?
				if next.result_mismatches != $t.result_mismatches and $result_examples.len() < 6 {
					$result_examples = $result_examples.append({ sample: i, rotation: SeatSymmetry.offset(r), nonce, horses: d.horses, expected: Str.inspect(rotate_outcome(a.result, r)), observed: Str.inspect(b.result) })
				}
				if $examples.len() < 6 and next.world_mismatches != $t.world_mismatches {
					$examples = $examples.append({ sample: i, rotation: SeatSymmetry.offset(r), nonce, horses: d.horses, expected: Str.inspect(rotate_outcome(a.result, r)), observed: Str.inspect(b.result), mismatch_result: next.result_mismatches != $t.result_mismatches })
				}
				$t = next
			}
		}
		Ok(Json.to_str({ seed, start, count, profile, outside, invoices, counts: $t, examples: $examples, result_examples: $result_examples }))
	}
	witness : {} -> Try({ before : U8, expected_after : U8, after : U8, before_options : Str, after_options : Str, clockwise_after : U8, clockwise_options : Str }, Str)
	witness = |_| {
		s = RaceFinance.example({})
		c = s.world.context
		people = c.players.map_with_index(
			|p, i| if i == 1 {
				{ ..p, cash: 20000 }
			} else {
				{ ..p, cash: 0, debt: 100000 }
			},
		)
		lots = s.world.lots.map(
			|lot| if lot.asset.kind == Bond {
				{
					..lot,
					owner: Player(
						if lot.asset.buy_price == 25000 {
							0
						} else {
							2
						},
					),
				}
			} else {
				lot
			},
		)
		w = { ..s.world, lots, context: { ..c, players: people } }
		ask = |world, profile| {
			rules = { ..s.rules, chance: { ..s.rules.chance, global_invoices: profile } }
			drawn = RaceFinance.apply_card({ ..s, world, rules, race: { ..s.race, phase: Red } }, 1) ?? return Err("card")
			p = RaceFinance.actor(drawn) ?? return Err("actor")
			options = RaceFinance.choices(drawn) ?? return Err("menu")
			if options.is_empty() {
				return Err("no sale choice")
			}
			Ok({ p, options: Str.inspect(options) })
		}
		rotated = SeatSymmetry.world(w, Once) ?? return Err("rotation")
		a = ask(w, AbsoluteSeats)?
		b = ask(rotated, AbsoluteSeats)?
		clockwise = ask(rotated, DrawerClockwise)?
		Ok({ before: a.p, expected_after: SeatSymmetry.seat(a.p, Once), after: b.p, before_options: a.options, after_options: b.options, clockwise_after: clockwise.p, clockwise_options: clockwise.options })
	}
}
expect {
	match SeatSymmetryStudy.witness({}) {
		Ok(w) => w.before == 0 and w.expected_after == 1 and w.after == 0 and w.before_options != w.after_options and w.clockwise_after == w.expected_after and w.clockwise_options == w.before_options
		_ => False
	}
}

# Compare actual ordered transfer lists, including each payee and amount.
# Seat 1 owns the insurer, so one self-charge disappears on card 9.
expect {
	check = |_| {
		w = RaceFinance.example({}).world
		c = w.context
		ps = c.players.map_with_index(|p, i| { ..p, cash: 4000 + i.to_i64_wrap() * 6000 })
		opts = { ..Chance.example_rules, global_invoices: DrawerClockwise }
		for drawer in Chance.seats {
			ctx = { ..c, drawer, players: ps, horses: c.horses.map(|h| { ..h, age: 3 }), companies: { ..c.companies, insurer: Player(1) } }
			for r in [Once, Twice] {
				move = SeatSymmetry.world({ ..w, context: ctx }, r) ?? return False
				for n in [1.U8, 2, 4, 9, 19, 28] {
					a = Chance.resolve(n, ctx, opts) ?? return False
					b = Chance.resolve(n, move.context, opts) ?? return False
					rotated = a.transfers.map(|t| { ..t, payer: SeatSymmetry.account(t.payer, r), payee: SeatSymmetry.account(t.payee, r) })
					if rotated != b.transfers {
						return False
					}
				}
				for n in [3.U8, 7, 15, 26] {
					if Chance.resolve(n, ctx, opts) != Chance.resolve(n, ctx, Chance.example_rules) {
						return False
					}
				}
			}
		}
		True
	}
	check({})
}

# Two credit-ceiling seats owe 11,000 each. A third seat owes 9,000. Even
# with every red invoice made drawer-relative the scheduled interest records
# on a cancelled race are created in absolute seat order.
expect {
	run = |_| {
		w = Market.opening({ horses: [2, 1, 4], first: 0 }, 79000) ?? return False
		c = w.context
		players = c.players.map_with_index(
			|p, i| match i {
				0 => { ..p, cash: 1700, debt: 100000 }
				1 => { ..p, cash: 128600, debt: 80000 }
				_ => { ..p, cash: 9000, debt: 100000 }
			},
		)
		before = { ..w, last_settled: 9, context: { ..c, race: 10, players, horses: c.horses.map(|h| { ..h, owner: Bank }) } }
		for r in [Identity, Once, Twice] {
			v = SeatSymmetry.world(before, r) ?? return False
			bills = FinancialRaceEnd.scheduled(v) ?? return False
			if bills.map(|t| t.payer) != [Player(0), Player(1), Player(2)] {
				return False
			}
			match FinancialRaceEnd.cancel(v, InterestAndCoupons) {
				Ok(Complete(end)) => {
					winner = SeatSymmetry.seat(1, r)
					if Chance.seats.any(|s| Chance.active(end.context, s) != (s == winner)) {
						return False
					}
					score = FinancialRaceEnd.score(end) ?? return False
					expected = SeatSymmetry.seats({ p0: 0, p1: 6, p2: 0 }, r)
					if score.utility_sixths != expected or end.context.players.get(winner.to_u64()).map_ok(|p| p.cash) != Ok(119600) {
						return False
					}
				}
				_ => return False
			}
		}
		True
	}
	run({})
}
import engine.FinancialRaceEnd
