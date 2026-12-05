app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import engine.Chance
import DecisionRollouts
import engine.Deck
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.HorseData
import LiveTable
import engine.Market
import engine.Matchups
import engine.Race
import engine.RaceFinance
import engine.TrainingPlay
import pf.Path
import pf.Stdout
import pf.Stderr

# Manually reconstructed *after stakes and fees*. Unknown terms can be varied.
reconstruct = |cfg, variant| {
	if !["base", "held7", "blue1800", "rotation", "horse-policy"].contains(variant) {
		return Err("Unknown reconstruction")
	}
	frame = Game.initial_frame(cfg, False)?
	origin = frame.world
	base = origin.context
	owners = [Player(0), Player(2), Player(2), Player(2), Player(1), Player(2), Bank, Bank, Bank, Player(0)]
	records = origin.wins.map(
		|w| {
			..w,
			wins: if w.id == 2 or w.id == 4 {
				1
			} else {
				0
			},
		},
	)
	horses = base.horses.map_with_index(
		|h, i| {
			card = HorseData.all.get(i) ?? crash "missing horse"
			nr = (records.get(i) ?? crash "missing wins").wins
			value = (HorseData.value(card, nr) ?? crash "missing value").to_i64_wrap()
			{ ..h, owner: owners.get(i).ok_or(Bank), value, buy_price: value, sick: variant == "held7" and h.id == 9 }
		},
	)
	cash = [3800.I64, 2700, 1600]
	debt = [12000.I64, 0, 8000]
	players = base.players.map_with_index(
		|p, i| {
			..p,
			cash: cash.get(i) ?? crash "cash",
			debt: debt.get(i) ?? crash "debt",
			shares: if i == 1 {
				1
			} else {
				0
			},
		},
	)
	ctx = { ..base, race: 3, horses, players, companies: { ..base.companies, jockey: Player(0) }, pot: 40000 }
	w = Market.from_context(ctx, records, [Bank, Bank], [Bank, Bank, Bank, Bank, Bank]).map_err(|e| Str.inspect(e))?
	deck = if variant == "held7" {
		Deck.draw(frame.deck, 7).map_err(|e| Str.inspect(e))?
	} else {
		frame.deck
	}
	held : List(RaceFinance.Held)
	held = if variant == "held7" {
		[Illness(7, [9])]
	} else {
		[]
	}
	first = if variant == "rotation" {
		1.U64
	} else {
		2.U64
	}
	f = { ..frame, world: w, next_seat: first, deck, held }
	start = TrainingPlay.open(f)?
	own_index = start.order.find_first_index(|p| p == 0) ?? crash "no seat"
	enter : List(List(U64))
	enter = start.order.map(
		|p| match p {
			0 => [0]
			1 => []
			_ => [1, 3]
		},
	)
	runners = [1.U64, 3, 0].map(|i| Race.runner(HorseData.all.get(i) ?? crash "no runner"))
	bets : List(FinancialRaceEnd.Bet)
	bets = if variant == "blue1800" {
		[100.I64, 200, 500, 1000].map(|amount| { seat: 0.U8, color: Blue, amount })
	} else {
		[]
	}
	s = { ..start, history: Unrecorded, phase: Cover(own_index), entries: enter, runners, bets }
	m = { seat: 0.U8, phase: "insurance", actions: [Insurance(False), Insurance(True)] }
	Ok((s, m))
}

# Sample the premium arm's first race using the regular transition dispatcher.
# Inspect just the two claim triggers immediately before the same draw is applied.
claims = |state, m, seed, profile| {
	cfg = { ..profile, seed, overrides: [] }
	var $s = TrainingPlay.apply({ ..state, history: Unrecorded, f: { ..state.f, seed, used: [], log: [], record: False } }, m, 1)?
	var $lameness = 0.U64
	var $sick_horses = 0.U64
	var $sick_cards = 0.U64
	while $s.phase != Boundary {
		match $s.live {
			Live(r) if $s.phase == Running and r.pending == Idle and (
				r.race.phase == Red or (
					match r.race.phase {
						Blue(_) => True
						_ => False
					}
				)
			) => {
				blue = r.race.phase != Red
				deck = if blue {
					r.race.galop
				} else {
					r.deck
				}
				if !(deck.unknown.is_empty() and deck.bottom.is_empty()) and RaceFinance.owner(r) == Ok(m.seat) {
					(_, card) = Matchups.pick(deck, $s.f.seed)
					if blue and card == 20 {
						$lameness = $lameness + 1
					}
					if !blue and card == 7 {
						$sick_cards = $sick_cards + 1
						$sick_horses = $sick_horses + r.world.context.horses.count_if(|h| h.owner == Player(m.seat) and !h.in_race)
					}
				}
			}
			_ => {}
		}
		match TrainingPlay.transition($s, cfg)? {
			Continue(after) => {
				$s = after
			}
			Choose(menu) => {
				$s = TrainingPlay.apply($s, menu, TrainingPlay.policy_id($s, menu, cfg)?)?
			}
			End(_) => break
		}
	}
	Ok({ lameness: $lameness, sick_horses: $sick_horses, sick_cards: $sick_cards })
}

run = |input| {
	lines = input.trim().split_on("\n")
	parts = Matchups.words(lines.first() ?? return Err("Missing input"))
	(s, m, cfg, n, seed) = match parts {
		["reconstruct", n_, seed_, variant] => {
			profile = GameInput.parse(
				if variant == "horse-policy" {
					"game 0 0 strict\npolicies horses shares horses"
				} else {
					"game 0 0 strict\npolicies cash shares horses"
				},
			)?
			(start, offered) = reconstruct(profile, variant)?
			(start, offered, profile, U64.from_str(n_) ?? return Err("Bad trials"), U64.from_str(seed_) ?? return Err("Bad seed"))
		}
		_ => {
			req = LiveTable.parse(input)?
			match LiveTable.reach(req)? {
				Ended(_, _) => return Err("Terminal position")
				Decision(start, offered) => (start, offered, req.cfg, req.trials, req.analysis_seed)
			}
		}
	}
	if m.actions != [Insurance(False), Insurance(True)] or n < 1 or n > 1000000 {
		return Err("Expected two insurance choices and 1..1000000 paired trials")
	}
	var $lame = 0.U64
	var $sick = 0.U64
	var $sick_cards = 0.U64
	var $hist = List.repeat(0.U64, 13)
	var $covered_u = 0.I64
	var $uncovered_u = 0.I64
	var $covered_w = 0.I64
	var $uncovered_w = 0.I64
	var $unresolved = 0.U64
	for t in (0.U64).until(n) {
		future = DecisionRollouts.trial_seed(seed, t)
		events = claims(s, m, future, cfg)?
		$lame = $lame + events.lameness
		$sick = $sick + events.sick_horses
		$sick_cards = $sick_cards + events.sick_cards
		decline = TrainingPlay.continuation(s, m, 0, future, cfg)?
		insure = TrainingPlay.continuation(s, m, 1, future, cfg)?
		match (decline, insure) {
			(Terminal(d), Terminal(i)) => {
				du = DecisionRollouts.seat_value(d.utility_sixths, m.seat)
				iu = DecisionRollouts.seat_value(i.utility_sixths, m.seat)
				index = (iu - du + 6).to_u64_wrap()
				$hist = $hist.set(index, ($hist.get(index) ?? crash "utility out of bounds") + 1) ?? crash "histogram"
				$uncovered_u = $uncovered_u + du
				$covered_u = $covered_u + iu
				$uncovered_w = $uncovered_w + DecisionRollouts.seat_value(d.wealth_sixths, m.seat)
				$covered_w = $covered_w + DecisionRollouts.seat_value(i.wealth_sixths, m.seat)
			}
			_ => {
				$unresolved = $unresolved + 1
			}
		}
	}
	Ok(Json.to_str({ trials: n, analysis_seed: seed.to_str(), race: s.spec.number, seat: m.seat, utility_delta_sixths_histogram: $hist, unresolved_pairs: $unresolved, lame_claims: $lame, sick_horse_claims: $sick, sick_cards: $sick_cards, covered_utility_sixths: $covered_u, declined_utility_sixths: $uncovered_u, covered_wealth_sixths: $covered_w, declined_wealth_sixths: $uncovered_w }))
}

main! = |args| match args {
	[p] => {
		input = Path.from_os_str(p).read_utf8!()?
		match run(input) {
			Ok(o) => Stdout.line!(o)
			Err(e) => {
				Stderr.line!(e)?
				Err(StudyInputError)
			}
		}
	}
	_ => Err(NeedStudyInput)
}
