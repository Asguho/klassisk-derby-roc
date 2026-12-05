app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.OsStr
import pf.Stdout
import Cancelled
import engine.Deck
import engine.GameInput
import PublicCancelled
import engine.Scoring
import engine.TrainingPlay

# Build legal public histories from the opening. All stables sit out from
# race 2 onward in the pulse fixture, or from race 1 in the withdrawal fixture.
reach : GameInput.Config, U64, Str -> Try(TrainingPlay.State, Str)
reach = |cfg, left, mode| {
	var $s = TrainingPlay.start(cfg)?
	while True {
		match $s.phase {
			Management(i, _) if mode != "entry" and $s.spec.number == 10 and i + left == $s.order.len() => return Ok($s)
			Entries(i) if mode == "entry" and $s.spec.number == 10 and i + left == $s.order.len() => return Ok($s)
			_ => {}
		}
		match TrainingPlay.transition($s, cfg)? {
			End(_) => return Err("did not reach management")
			Continue(next) => {
				$s = next
			}
			Choose(m) => {
				id = match $s.phase {
					Entries(_) if (mode == "entry" and $s.spec.number == 10) or (mode == "pulse" and $s.spec.number > 1) or (mode == "illness" or mode == "withdraw") => m.actions.find_first_index(|a| a == Register([])) ?? return Err("missing withdrawal")
					Management(_, _) if mode != "entry" and mode != "ordinary" => 0
					_ => TrainingPlay.policy_id($s, m, cfg)?
				}
				$s = TrainingPlay.apply($s, m, id)?
			}
		}
	}
}

Point : { u : Scoring.Seats, w : Scoring.Seats, first : U64, leaves : U64, choices : U64 }

# Fully independent traversal and preference comparison. Includes every
# entry menu, both regular action menus and every forced sale.
oracle : TrainingPlay.State, GameInput.Config -> Try(Point, Str)
oracle = |s, cfg| match TrainingPlay.transition(s, cfg)? {
	Continue(next) => oracle(next, cfg)
	End(Terminal(v)) => Ok({ u: v.utility_sixths, w: v.wealth_sixths, first: 0, leaves: 1, choices: 0 })
	End(Frontier(a)) => Err(a.reason)
	Choose(m) => {
		st = s
		if m.actions.len() == 1 {
			child = oracle(TrainingPlay.apply(st, m, 0)?, cfg)?
			return Ok({ ..child, first: 0 })
		}
		var $best = oracle(TrainingPlay.apply(st, m, 0)?, cfg)?
		var $leaves = $best.leaves
		var $choices = $best.choices + 1
		var $first = 0
		for i in (1.U64).until(m.actions.len()) {
			n = oracle(TrainingPlay.apply(st, m, i)?, cfg)?
			$leaves = $leaves + n.leaves
			$choices = $choices + n.choices
			a = Cancelled.own(n.u, m.seat)
			b = Cancelled.own($best.u, m.seat)
			if a > b or (a == b and Cancelled.own(n.w, m.seat) > Cancelled.own($best.w, m.seat)) {
				$best = n
				$first = i
			}
		}
		Ok({ ..$best, leaves: $leaves, choices: $choices, first: $first })
	}
}

# Controlled stress fixture based on the reached withdrawal boundary.
# A distressed nonacting stable holds a sick 15,000 kr. horse which must
# recover before the final mandatory sale. This modification is synthetic.
illness_case : TrainingPlay.State -> Try(TrainingPlay.State, Str)
illness_case = |s| {
	f = s.f
	w = f.world
	c = w.context
	seat = s.order.first() ?? return Err("missing stable")
	horse = c.horses.find_first(|h| h.value == 15000) ?? return Err("missing horse")
	hs = c.horses.map(
		|h| if h.id == horse.id {
			{ ..h, sick: True, owner: Player(seat) }
		} else {
			h
		},
	)
	ps = c.players.update(seat.to_u64(), |p| { ..p, cash: 0, debt: 100000 }) ?? return Err("missing debtor")
	d = Deck.draw(f.deck, 7) ?? return Err("missing illness card")
	Ok({ ..s, f: { ..f, world: { ..w, context: { ..c, horses: hs, players: ps } }, held: [Illness(7, [horse.id])], deck: d } })
}

run : Str, U64, U64, U64, Bool, Bool -> Try(Str, Str)
run = |mode, seed, left, budget, verify, grouped| {
	cfg = GameInput.parse("game ${seed.to_str()} 0 0\npolicies cash cash cash")?
	original = reach(cfg, left, mode)?
	s = if mode == "illness" {
		illness_case(original)?
	} else {
		original
	}
	n = match PublicCancelled.solve_mode(s, budget, grouped, cfg.cancel_income) {
		Skip => return Err("special boundary not applicable")
		Evaluated(v) => v
	}
	stats = n.stats
	extra = if verify {
		o = oracle(s, cfg)?
		m = match TrainingPlay.transition(s, cfg)? {
			Choose(v) => v
			_ => return Err("expected manager")
		}
		act = m.actions.get(o.first) ?? return Err("unknown oracle action")
		desc = match act {
			PassManagement => "pass"
			Register(ids) => "register ${Str.inspect(ids)}"
			ManageAsset(a) => Cancelled.action_text(s.f.world, a)
			_ => return Err("unexpected oracle action")
		}
		action = "seat-${m.seat.to_str()} ${desc}"
		if !n.value.exact or n.value.low != o.u or n.value.high != o.u or n.value.wealth != o.w or (n.value.primary != action and !n.value.primary.starts_with("${action} then ")) {
			return Err("oracle disagrees: ${Str.inspect(o)}, ${Str.inspect(n.value)}")
		}
		",\"oracle_leaves\":${o.leaves.to_str()},\"oracle_choices\":${o.choices.to_str()},\"oracle_first_index\":${o.first.to_str()}"
	} else {
		""
	}
	Ok(
		"{\"fixture\":\"${mode}\",\"seed\":${seed.to_str()},\"managers\":${left.to_str()},\"exact\":${
			if n.value.exact {
				"true"
			} else {
				"false"
			}
		},\"lower_sixths\":${Cancelled.triple(n.value.low)},\"upper_sixths\":${Cancelled.triple(n.value.high)},\"wealth_sixths\":${
			if n.value.exact {
				Cancelled.triple(n.value.wealth)
			} else {
				"null"
			}
		},\"first_plan\":\"${n.value.primary}\",\"nodes\":${stats.nodes.to_str()},\"leaves\":${stats.leaves.to_str()},\"merged\":${stats.merged.to_str()}${extra}}",
	)
}

main! : List(OsStr) => Try({}, _)
main! = |args| match args.map(OsStr.display) {
	[mode, seed_text, left_text, budget_text, cmp] => {
		seed = U64.from_str(seed_text) ?? return Err(InvalidSeed)
		left = U64.from_str(left_text) ?? return Err(InvalidManagers)
		budget = U64.from_str(budget_text) ?? return Err(InvalidBudget)
		if left < 1 or left > 3 or (mode != "withdraw" and mode != "pulse" and mode != "illness" and mode != "entry" and mode != "ordinary") or (cmp != "verify" and cmp != "search" and cmp != "physical") {
			return Err(InvalidArguments)
		}
		match run(mode, seed, left, budget, cmp == "verify", cmp != "physical") {
			Ok(result) => Stdout.line!(result)
			Err(msg) => {
				Stdout.line!(msg)?
				Err(Failed)
			}
		}
	}
	_ => Err(ExpectedFixtureSeedManagersBudgetVerify)
}
