import Deck
import Race
import Scoring

# Backward induction within a final-race continuation. Each stable has one
# runner, in public slot order. A star jockey can accept or ignore a fall.
FinalSearch := {}.{
	Vec : { p0 : I128, p1 : I128, p2 : I128 }
	Bounds : { lo : Vec, hi : Vec, wealth : Vec, exact : Bool }
	Result : { bounds : Bounds, slots : U64, visited : U64, decisions : U64, excluded : U64, root_action : Str, alternatives : Str }
	Payoff : Race.State -> Try(Scoring.Score, Str)

	same = |x| { p0: x, p1: x, p2: x }
	add : Vec, Vec -> Vec
	add = |a, b| { p0: a.p0 + b.p0, p1: a.p1 + b.p1, p2: a.p2 + b.p2 }
	component : Vec, U64 -> I128
	component = |v, i| match i {
		0 => v.p0
		1 => v.p1
		_ => v.p2
	}
	low = |a, b| { p0: a.p0.min(b.p0), p1: a.p1.min(b.p1), p2: a.p2.min(b.p2) }
	high = |a, b| { p0: a.p0.max(b.p0), p1: a.p1.max(b.p1), p2: a.p2.max(b.p2) }
	times : Scoring.Seats, I128 -> Vec
	times = |a, m| { p0: a.p0.to_i128() * m, p1: a.p1.to_i128() * m, p2: a.p2.to_i128() * m }
	unknown : I128 -> Bounds
	unknown = |mass| { lo: same(0), hi: same(6 * mass), wealth: same(0), exact: False }

	choose : Bounds, Bounds, U64 -> { bounds : Bounds, choice : Str, excluded : U64 }
	choose = |a, b, i| {
		al = component(a.lo, i)
		bl = component(b.lo, i)
		if al > component(b.hi, i) {
			return { bounds: a, choice: "accept-fall", excluded: 1 }
		}
		if bl > component(a.hi, i) {
			return { bounds: b, choice: "ignore-fall", excluded: 1 }
		}
		if a.exact and b.exact {
			# Both utility intervals are points and overlapping implies exact tie.
			if component(a.wealth, i) >= component(b.wealth, i) {
				return { bounds: a, choice: "accept-fall", excluded: 0 }
			}
			return { bounds: b, choice: "ignore-fall", excluded: 0 }
		}
		lo = low(a.lo, b.lo)
		actor_low = al.max(bl)
		own_best = match i {
			0 => { ..lo, p0: actor_low }
			1 => { ..lo, p1: actor_low }
			_ => { ..lo, p2: actor_low }
		}
		{ bounds: { lo: own_best, hi: high(a.hi, b.hi), wealth: same(0), exact: False }, choice: "unresolved", excluded: 0 }
	}

	visit : Race.State, U64, U64, I128, Payoff -> Result
	visit = |s, depth, budget, mass, payoff| {
		out : Result
		out = { bounds: unknown(mass), slots: budget, visited: 0, decisions: 0, excluded: 0, root_action: "none", alternatives: "[]" }
		if budget == 0 {
			return out
		}
		r = { ..out, slots: budget - 1, visited: 1 }
		if s.phase == Turn {
			active = Race.active(s)
			if !active.is_empty() and active.all(|runner| runner.waiting != Free) {
				return r
			}
		}
		event = Race.advance(s)
		match event.phase {
			Won | Abandoned => match payoff(event) {
				Err(_) => r
				Ok(v) => {
					u = times(v.utility_sixths, mass)
					{ ..r, bounds: { lo: u, hi: u, wealth: times(v.wealth_sixths, mass), exact: True } }
				}
			}
			Blue(_) => {
				if depth == 0 {
					return r
				}
				branches = Deck.outcomes(event.galop)
				if branches.is_empty() {
					return r
				}
				var $res = { ..r, bounds: { lo: same(0), hi: same(0), wealth: same(0), exact: True } }
				for branch in branches {
					if mass % branch.total.to_i128() != 0 {
						return r
					}
					child = Race.apply_galop(event, branch.card) ?? return r
					below = visit(child, depth - 1, $res.slots, (mass // branch.total.to_i128()) * branch.weight.to_i128(), payoff)
					left = $res.bounds
					right = below.bounds
					sum = { lo: add(left.lo, right.lo), hi: add(left.hi, right.hi), wealth: add(left.wealth, right.wealth), exact: left.exact and right.exact }
					$res = { ..$res, bounds: sum, visited: $res.visited + below.visited, slots: below.slots, decisions: $res.decisions + below.decisions, excluded: $res.excluded + below.excluded }
				}
				$res
			}
			DecideFall(_) => {
				a = Race.decide_fall(event, False) ?? return r
				b = Race.decide_fall(event, True) ?? return r
				ra = visit(a, depth, r.slots, mass, payoff)
				rb = visit(b, depth, ra.slots, mass, payoff)
				choice = choose(ra.bounds, rb.bounds, event.cursor)
				{ bounds: choice.bounds, slots: rb.slots, visited: 1 + ra.visited + rb.visited, decisions: 1 + ra.decisions + rb.decisions, excluded: choice.excluded + ra.excluded + rb.excluded, root_action: choice.choice, alternatives: "[${alternative("accept-fall", ra.bounds)},${alternative("ignore-fall", rb.bounds)}]" }
			}
			Red | Turn => r
		}
	}

	denominator : Race.State -> I128
	denominator = |s| {
		var $n = 1.I128
		for i in (1.U64).until(s.galop.unknown.len() + 1) {
			$n = $n * i.to_i128()
		}
		$n
	}

	json_vec : Vec -> Str
	json_vec = |v| "[\"${v.p0.to_str()}\",\"${v.p1.to_str()}\",\"${v.p2.to_str()}\"]"
	alternative : Str, Bounds -> Str
	alternative = |label, b| {
		wealth = if b.exact {
			json_vec(b.wealth)
		} else {
			"null"
		}
		"{\"action\":\"${label}\",\"win_lower_numerators\":${json_vec(b.lo)},\"win_upper_numerators\":${json_vec(b.hi)},\"expected_wealth_kr_numerators\":${wealth}}"
	}
	report : Race.State, U64, U64, Payoff -> Str
	report = |s, depth, budget, payoff| {
		unit = denominator(s)
		solved = visit(s, depth, budget, unit, payoff)
		b = solved.bounds
		status = if b.exact {
			"exact-conditional"
		} else {
			"bounded-conditional"
		}
		wealth = if b.exact {
			json_vec(b.wealth)
		} else {
			"null"
		}
		"{\"scope\":\"three-seat-final-race-continuation\",\"status\":\"${status}\",\"denominator\":\"${(6 * unit).to_str()}\",\"win_lower_numerators\":${json_vec(b.lo)},\"win_upper_numerators\":${json_vec(b.hi)},\"expected_wealth_kr_numerators\":${wealth},\"root_action\":\"${solved.root_action}\",\"alternatives\":${solved.alternatives},\"visited\":${solved.visited.to_str()},\"decisions\":${solved.decisions.to_str()},\"strict_comparisons\":${solved.excluded.to_str()}}"
	}
}
expect {
	a = { lo: FinalSearch.same(1), hi: FinalSearch.same(4), wealth: FinalSearch.same(0), exact: False }
	b = { lo: { p0: 0, p1: 3, p2: 0 }, hi: { p0: 7, p1: 5, p2: 6 }, wealth: FinalSearch.same(0), exact: False }
	c = FinalSearch.choose(a, b, 1)
	c.bounds.lo == { p0: 0, p1: 3, p2: 0 } and c.bounds.hi == { p0: 7, p1: 5, p2: 6 } and c.choice == "unresolved"
}
