import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.FinanceSearch
import engine.Galop
import engine.HorseData
import engine.Market
import engine.Race
import engine.RaceFinance

InvestmentStudy := {}.{
	Scenario : { pot : I64, own : I64, rival : I64, cash : I64, other_cash : I64 }
	Row : { answer : FinanceSearch.Answer, action : Str, aliases : U64 }
	Study : { best : Row, pass : Row, share : Row, alternatives : List(Row), raw : U64 }
	# Controlled final-race state. Caruso (seat 0) has just drawn card 10 on
	# field 29. The other stables' horses have one finish move available;
	# the unknown Galop prefix consists of +2 and stretch disqualification.
	state : Scenario -> Try(RaceFinance.State, Str)
	state = |q| {
		s = RaceFinance.example({})
		w = s.world
		c = w.context
		players = [
			{ eliminated: False, cash: q.cash, debt: 0, shares: q.own, insured: False },
			{ eliminated: False, cash: q.other_cash, debt: 0, shares: q.rival, insured: False },
			{ eliminated: False, cash: 0, debt: 0, shares: 0, insured: False },
		]
		wins = w.wins.map(
			|v| {
				..v,
				wins: if v.id < 3 {
					1
				} else {
					0
				},
			},
		)
		horses = c.horses.map(
			|h| if h.id < 3 {
				{ ..h, value: 4000, buy_price: 4000, in_race: True }
			} else {
				h
			},
		)
		world = Market.from_context({ ..c, race: 10, pot: q.pot, players, horses }, wins, [Bank, Bank], [Bank, Bank, Bank, Bank, Bank]).map_err(|_| "invalid market")?
		before = Galop.cards
		i = before.find_first_index(|n| n == 1) ?? return Err("missing bonus")
		after = before.drop_at(i)
		j = after.find_first_index(|n| n == 18) ?? return Err("missing disqualification")
		queue = after.drop_at(j)
		race = {
			..s.race,
			round: 12,
			cursor: 0,
			phase: Red,
			runners: s.race.runners.map_with_index(
				|r, k| {
					..r,
					pos: if k == 0 {
						29
					} else {
						31
					},
				},
			),
			galop: { unknown: [1, 18], held: [], bottom: queue },
		}
		RaceFinance.apply_card({ ..s, world, race }, 10).map_err(|_| "cannot draw card 10")
	}
	payoff : RaceFinance.State -> Try(Scoring.Score, Str)
	payoff = |s| {
		places = Race.placing(s.race)
		odd = Race.finish_odds(places) ?? return Err("missing odds")
		terms : FinancialRaceEnd.Terms
		terms = { odds: odd.to_i64_wrap(), bets: [], toto_colors: [Blue, Black, White, Yellow, Red], tips: [], jockey_rule: ServicePaidByBank, abandoned: InterestAndCoupons }
		result = FinancialRaceEnd.settle(s.world, s.race, terms).map_err(|_| "unsettled finance")?
		FinancialRaceEnd.score(result).map_err(|_| "missing score")
	}

	evaluate : RaceFinance.State, RaceFinance.Action, Str, U64 -> Try(Row, Str)
	evaluate = |s, a, action, aliases| {
		branch = RaceFinance.apply_choice(s, a).map_err(|_| "illegal decision")?
		answer = FinanceSearch.search(branch, 12, 1000, payoff)
		if !answer.v.known or answer.v.lo != answer.v.hi or answer.v.wlo != answer.v.whi {
			return Err("uncertified branch")
		}
		Ok({ answer, action, aliases })
	}

	rank : Row, Row -> [Before, Same, After]
	rank = |a, b| {
		if a.answer.v.lo.p0 > b.answer.v.lo.p0 {
			Before
		}
		else if a.answer.v.lo.p0 < b.answer.v.lo.p0 {
			After
		}
		else if a.answer.v.wlo.p0 > b.answer.v.wlo.p0 {
			Before
		}
		else if a.answer.v.wlo.p0 < b.answer.v.wlo.p0 {
			After
		}
		else {
			Same
		}
	}

	study : Scenario, Bool -> Try(Study, Str)
	study = |q, collapse| {
		s = state(q)?
		pass = evaluate(s, RedChoice(Pass), "pass", 1)?
		trade = RaceFinance.apply_choice(s, RedChoice(OneTradeOrLoan)).map_err(|_| "no transaction available")?
		choices = RaceFinance.choices(trade).map_err(|_| "unknown actions")?
		ph = Market.phase(trade.world, 0, []).map_err(|_| "invalid market profile")?
		var $raw = []
		for act in choices {
			match act {
				Trade(a) => {
					$raw = $raw.append(a)
				}
				_ => return Err("wrong phase")
			}
		}
		reps = if collapse {
			Economy.representatives(ph, $raw)
		} else {
			$raw
		}
		var $rows = [pass]
		for a in reps {
			label = match a {
				Buy(i) | Sell(i) => {
					item = ph.assets.get(i) ?? return Err("bad lot")
					word = if Economy.category(a) == Buying {
						"buy"
					} else {
						"sell"
					}
					name = match item.kind {
						Horse => HorseData.all.get(i).map_ok(|h| h.name).ok_or("unidentified horse")
						Company(k) => Str.inspect(k)
						Share => "Toto"
						Bond => "bond ${item.buy_price.to_str()}"
						Jockey => "star jockey"
					}
					"${word} ${name}"
				}
				_ => Str.inspect(a)
			}
			equivalent = if collapse {
				match a {
					Buy(i) | Sell(i) => {
						it = ph.assets.get(i) ?? return Err("bad lot")
						if it.kind == Share or it.kind == Jockey {
							ph.assets.count_if(|other| other == it)
						} else {
							1
						}
					}
					_ => 1
				}
			} else {
				1
			}
			$rows = $rows.append(evaluate(trade, Trade(a), label, equivalent)?)
		}
		sorted = $rows.sort_with(rank)
		best = sorted.first() ?? return Err("no branches")
		share = sorted.find_first(|r| r.action == "buy Toto") ?? return Err("cannot buy share")
		Ok({ best, pass, share, alternatives: sorted, raw: $raw.len() + 1 })
	}

	management_metrics : I64 -> Try(Str, Str)
	management_metrics = |extra_cash| {
		opening = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? return Err("bad fixture")
		var $lines = ["scenario,cash,debt,raw_first_actions,representative_first_actions,raw_plans,retired_exact_slots,representative_plans,retired_representatives"]
		for i in [0.U64, 1, 2] {
			w = if i < 2 {
				opening
			} else {
				co = { ..opening.context.companies, trainer: Player(0), stable: Player(0) }
				c = {
					..opening.context,
					companies: co,
					players: opening.context.players.map_with_index(
						|p, k| if k == 0 {
							{ ..p, shares: 3 }
						} else {
							p
						},
					),
				}
				Market.from_context(c, opening.wins, [Player(0), Bank], [Player(0), Bank, Bank, Bank, Bank]) ?? return Err("bad holdings")
			}
			p = Market.phase(w, 0, []) ?? return Err("bad phase")
			s = {
				..p,
				cash: extra_cash + (
					if i == 0 {
						2000
					} else if i == 1 {
						6000
					} else {
						100000
					}
				),
				debt: if i == 0 {
					2000
				} else if i == 1 {
					8000
				} else {
					30000
				},
			}
			raw = Economy.legal(s)
			reps = Economy.representatives(s, raw)
			name = ["opening", "intermediate", "capitalized"].get(i).ok_or("bad scenario")
			line = "${name},${s.cash.to_str()},${s.debt.to_str()},${raw.len().to_str()},${reps.len().to_str()},${Economy.plans(s).len().to_str()},${Economy.unique(s, False).len().to_str()},${Economy.generate_plans(s, True).len().to_str()},${Economy.unique(s, True).len().to_str()}"
			$lines = $lines.append(line)
		}
		Ok(Str.join_with($lines, "\n"))
	}

	gcd : I128, I128 -> I128
	gcd = |a, b| if b == 0 {
		a
	} else {
		gcd(b, a % b)
	}
	fraction : I128, I128 -> Str
	fraction = |n, d| {
		factor = gcd(
			if n < 0 {
				-n
			} else {
				n
			},
			d,
		)
		if factor == d {
			(n // d).to_str()
		} else {
			"${(n // factor).to_str()}/${(d // factor).to_str()}"
		}
	}

	benchmark : I64 -> Try(Str, Str)
	benchmark = |pot_offset| {
		var $lines = ["pot,own,rival,cash,rival_cash,raw_actions,representatives,best,joint_best,best_win,best_mean_kr,pass_win,pass_mean_kr,share_win,share_mean_kr"]
		for (cash, other_cash) in [(50000.I64, 20000.I64), (115000, 5000)] {
			for (own, rival) in [(0.I64, 1.I64), (1, 1), (2, 1), (0, 3)] {
				for base in [0.I64, 10000, 100000, 400000] {
					pot = base + pot_offset
					v = study({ cash, other_cash, pot, own, rival }, True)?
					den = FinanceSearch.grid
					numbers = |r| "${fraction(r.answer.v.lo.p0, den)},${fraction(r.answer.v.wlo.p0, den)}"
					tied = v.alternatives.keep_if(|a| rank(a, v.best) == Same).map(|a| a.action)
					names = Str.join_with(tied, " / ")
					$lines = $lines.append("${pot.to_str()},${own.to_str()},${rival.to_str()},${cash.to_str()},${other_cash.to_str()},${v.raw.to_str()},${v.alternatives.len().to_str()},${v.best.action},${names},${numbers(v.best)},${numbers(v.pass)},${numbers(v.share)}")
				}
			}
		}
		Ok(Str.join_with($lines, "\n"))
	}
}
import engine.Scoring

expect {
	q = { pot: 100000, own: 0, rival: 1, cash: 115000, other_cash: 5000 }
	raw = InvestmentStudy.study(q, False) ?? crash "research fixture failed"
	reduced = InvestmentStudy.study(q, True) ?? crash "research fixture failed"
	reduced.best.answer.v == raw.best.answer.v and reduced.share.answer.v == raw.share.answer.v and raw.alternatives.len() == reduced.alternatives.map(|r| r.aliases).sum() and reduced.raw > reduced.alternatives.len()
}
