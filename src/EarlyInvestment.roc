import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.HorseData
import engine.Market
import engine.Matchups
import engine.Programme
import engine.Setup

EarlyInvestment := {}.{
	Arm : [Pass, Stable, Trainer, Insurer, Share, ThreeYearOld, JockeyService]
	arms : List(Arm)
	arms = [Pass, Stable, Trainer, Insurer, Share, ThreeYearOld, JockeyService]

	policy : U64 -> GameInput.Config
	policy = |seed| { seed, pot: 0, cancel_income: InterestAndCoupons, invoice_order: AbsoluteSeats, outside: Multiplier(2), policies: [Cash, Cash, Cash], overrides: [] }
	before : U64 -> Try(Game.Frame, Str)
	before = |seed| {
		cfg = policy(seed)
		(rng, i) = Matchups.index(seed, 180)
		deal = Setup.opening().get(i) ?? return Err("deal")
		if Setup.starter(deal, 2) != Ok(0) {
			return Err("different first manager")
		}
		w = Market.opening(deal, 0) ?? return Err("opening")
		f : Game.Frame
		f = { world: w, seed: rng, deal, next_seat: deal.first, deck: Chance.fresh_deck({}), held: [], log: [], used: [], frontier: "", record: False }
		done = Game.cycle(f, cfg, Programme.schedule.first() ?? return Err("programme"))?
		if !done.frontier.is_empty() {
			return Err("incomplete first race")
		}
		Ok(done)
	}

	# Only conditioning variables known before the intervention may select a
	# matched state. No future path or experiment payoff is consulted.
	find : U64, U64 -> Try(Str, Str)
	find = |start, n| {
		var $found = []
		for seed in start.until(start + n) {
			match before(seed) {
				Err(_) => {}
				Ok(f) => {
					w = FinancialRaceEnd.next_race(f.world) ?? return Err("race cycle")
					p = Market.phase(w, 0, []) ?? return Err("first manager")
					r = Market.phase(w, 1, []) ?? return Err("second manager")
					credit = Economy.emergency_loan(p.debt, 1).ok_or(p.debt) - p.debt
					rival_credit = Economy.emergency_loan(r.debt, 1).ok_or(r.debt) - r.debt
					possible = p.cash >= 6000 and p.cash + credit >= 10000 and r.cash + rival_credit >= 6000 and p.cash <= 22000 and w.context.companies.stable == Bank and w.context.companies.trainer == Bank and w.context.companies.insurer == Bank and w.context.players.all(|a| a.shares == 0)
					if possible {
						$found = $found.append("${seed.to_str()},${p.cash.to_str()},${p.debt.to_str()},${r.cash.to_str()},${r.debt.to_str()},${w.context.pot.to_str()},${Str.inspect(f.deal.horses)}")
						if $found.len() == 10 {
							break
						}
					}
				}
			}
		}
		Ok(Str.join_with($found, "\n"))
	}

	slot : Market.World, Arm -> Try(U64, Str)
	slot = |w, arm| {
		match arm {
			Pass => Err("pass has no lot")
			ThreeYearOld => w.lots.find_first_index(
				|l| {
					match l.horse {
						HorseId(i) => w.context.horses.any(|h| h.id == i and h.age == 3 and h.owner == Bank and !h.sick)
						_ => False
					}
				},
			).map_err(|_| "no three-year-old")
			_ => {
				kind = match arm {
					Stable => Company(Stable)
					Trainer => Company(Trainer)
					Insurer => Company(Insurer)
					Share => Share
					_ => Company(JockeyService)
				}
				w.lots.find_first_index(|l| l.asset.kind == kind and Market.effective_owner(w, l) == Ok(Bank)).map_err(|_| "asset unavailable")
			}
		}
	}
	Menu : { w : Market.World, overrides : List(GameInput.Override), borrowed : I64 }
	# Focal policy buys the specified physical asset directly when it has
	# funding, otherwise it borrows exactly the next row then buys. Stop after
	# that transaction. Passing spends neither a purchase nor a loan.
	force : Market.World, U8, Arm -> Try(Menu, Str)
	force = |w, seat, arm| {
		base : GameInput.Override
		base = { race: 2, seat, phase: "manage1", index: 0 }
		if arm == Pass {
			return Ok({ w, overrides: [base], borrowed: 0 })
		}
		target = slot(w, arm)?
		p = Market.phase(w, seat, []) ?? return Err("market")
		first = Economy.legal(p)
		buying = Buy(target)
		match first.find_first_index(|a| a == buying) {
			Ok(i) => {
				purchased = Market.act(w, seat, [], buying) ?? return Err("purchase")
				Ok({ w: purchased.world, overrides: [{ ..base, index: i + 1 }, { ..base, phase: "manage2" }], borrowed: 0 })
			}
			Err(_) => {
				step = first.find_first_index(|a| a == Borrow) ?? return Err("unaffordable")
				borrowed = Market.act(w, seat, [], Borrow) ?? return Err("loan")
				after = Market.phase(borrowed.world, seat, borrowed.used) ?? return Err("second menu")
				second = Economy.legal(after).find_first_index(|a| a == buying) ?? return Err("unaffordable")
				purchased = Market.act(borrowed.world, seat, borrowed.used, buying) ?? return Err("financed purchase")
				Ok({ w: purchased.world, overrides: [{ ..base, index: step + 1 }, { ..base, phase: "manage2", index: second + 1 }], borrowed: after.debt - p.debt })
			}
		}
	}

	profile : Game.Frame, Arm, Bool -> Try({ cfg : GameInput.Config, cash : I64, borrowed : I64, rival_bought : Bool }, Str)
	profile = |f, arm, contest| {
		w = FinancialRaceEnd.next_race(f.world) ?? return Err("boundary")
		focal = force(w, 0, arm)?
		# These two fixed rivals have identical later policies. Only their
		# response to the first opportunity to acquire the stable changes.
		rival = if contest {
			force(focal.w, 1, Stable)
		} else {
			Err("baseline")
		}
		(events, rival_bought) = match rival {
			Ok(r) => (r.overrides, True)
			Err(_) => ([], False)
		}
		cfg = policy(f.seed)
		cash = focal.w.context.players.first().map_ok(|p| p.cash) ?? return Err("no actor")
		Ok({ cfg: { ..cfg, overrides: focal.overrides.concat(events), policies: [Shares, Horses, Cash] }, cash, borrowed: focal.borrowed, rival_bought })
	}

	Observation : [Resolved(I64, I64), Frontier(U8)]
	continuation : Game.Frame, GameInput.Config, U64 -> Try(Observation, Str)
	continuation = |f, cfg, seed| {
		var $frame = { ..f, seed }
		for race in Programme.schedule.drop_first(1) {
			match Game.cycle($frame, cfg, race) {
				Ok(next) => {
					if !next.frontier.is_empty() {
						return Ok(Frontier(race.number.to_u8_wrap()))
					}
					$frame = next
				}
				Err(reason) => {
					if reason.starts_with("Bankruptcy continuation") or reason.starts_with("Payment frontier") {
						return Ok(Frontier(race.number.to_u8_wrap()))
					}
					return Err(reason)
				}
			}
		}
		score = FinancialRaceEnd.score($frame.world) ?? return Err("unsettled score")
		Ok(Resolved(score.utility_sixths.p0, score.wealth_sixths.p0))
	}

	run : U64, U64, U64, Bool, Bool -> Try(Str, Str)
	run = |opening_seed, offset, n, contest, strict| {
		f = before(opening_seed)?
		var $rows = ["trial,arm,seat0_cash_after_action,extra_debt,rival_gets_stable,win_sixths,wealth_sixths,frontier_race"]
		for a in arms {
			menu = profile(f, a, contest)?
			cfg = {
				..menu.cfg,
				outside: if strict {
					Strict
				} else {
					Multiplier(2)
				},
			}
			for i in offset.until(offset + n) {
				# Exactly the same seed for every arm in the matched trial;
				# the shared PRNG stream diverges if choices alter draw counts.
				y = continuation(f, cfg, Matchups.mix(i))?
				data = match y {
					Resolved(u, m) => "${u.to_str()},${m.to_str()},0"
					Frontier(k) => ",,${k.to_str()}"
				}
				rival = if menu.rival_bought {
					"1"
				} else {
					"0"
				}
				$rows = $rows.append("${i.to_str()},${Str.inspect(a)},${menu.cash.to_str()},${menu.borrowed.to_str()},${rival},${data}")
			}
		}
		Ok(Str.join_with($rows, "\n"))
	}
}

check_funding = || {
	first = EarlyInvestment.before(79) ?? return False
	stable = EarlyInvestment.profile(first, Stable, True) ?? return False
	trainer = EarlyInvestment.profile(first, Trainer, True) ?? return False
	second = EarlyInvestment.before(194) ?? return False
	trainer2 = EarlyInvestment.profile(second, Trainer, True) ?? return False
	first.world.last_settled == 1 and first.world.context.pot == 5000
		and second.world.last_settled == 1 and second.world.context.pot == 0
		and stable.cash == 1100 and stable.borrowed == 0 and !stable.rival_bought
		and trainer.cash == 1100 and trainer.borrowed == 4000 and trainer.rival_bought
		and trainer2.cash == 1000 and trainer2.borrowed == 2000 and !trainer2.rival_bought
}
expect check_funding()
