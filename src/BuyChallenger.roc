import engine.Economy
import engine.Market
import engine.TrainingPlay

BuyChallenger := {}.{
	Strategy : [Three, Four, Both, Star, FundShare]

	# Compare legal purchases in the current quote. A cheaper suitable horse
	# may be available after a sale or due to the agency's regular discount.
	age_purchase = |s, m, ph, age, reserve| {
		if s.f.world.context.horses.any(|h| h.owner == Player(m.seat) and h.age == age and !h.sick) {
			return Ok(None)
		}
		var $best = None
		var $least = ph.cash + 1
		for (i, action) in m.actions.iter().with_index() {
			match action {
				ManageAsset(Buy(slot)) => {
					lot = s.f.world.lots.get(slot) ?? return Err("Unknown horse lot")
					match lot.horse {
						HorseId(id) if s.f.world.context.horses.any(|h| h.id == id and h.age == age and !h.sick) => {
							paid = Economy.apply(ph, Buy(slot)) ?? return Err("Invalid legal purchase")
							cost = ph.cash - paid.cash
							if cost < $least and paid.cash >= reserve {
								$best = Some(i)
								$least = cost
							}
						}
						_ => {}
					}
				}
				_ => {}
			}
		}
		Ok($best)
	}

	move : TrainingPlay.State, TrainingPlay.Menu, Strategy -> Try([None, Some(U64)], Str)
	move = |s, m, policy| {
		if m.phase != "manage1" and m.phase != "manage2" {
			return Ok(None)
		}
		used = match s.phase {
			Management(_, categories) => categories
			_ => return Err("Expected management phase")
		}
		ph = Market.phase(s.f.world, m.seat, used) ?? return Err("Invalid management state")
		if policy == FundShare {
			if m.phase != "manage1" or ph.cash >= 6000 {
				return Ok(None)
			}
			# Borrow only when the next legal debt increment immediately funds
			# a purchasable syndicate share and leaves today's entry fee.
			debt = m.actions.find_first_index(|a| a == ManageAsset(Borrow)) ?? return Ok(None)
			borrowed = Economy.apply(ph, Borrow) ?? return Err("Invalid legal loan")
			for (j, lot) in borrowed.assets.iter().with_index() {
				if lot.kind == Share {
					match Economy.apply(borrowed, Buy(j)) {
						Ok(paid) if paid.cash >= s.spec.fee => return Ok(Some(debt))
						_ => {}
					}
				}
			}
			return Ok(None)
		}
		if policy == Star {
			if s.spec.number > 5 {
				return Ok(None)
			}
			for (i, a) in m.actions.iter().with_index() {
				match a {
					ManageAsset(Buy(slot)) => {
						lot = ph.assets.get(slot) ?? return Err("Unknown jockey lot")
						if lot.kind == Jockey {
							paid = Economy.apply(ph, Buy(slot)) ?? return Err("Invalid legal jockey")
							if paid.cash >= s.spec.fee {
								return Ok(Some(i))
							}
						}
					}
					_ => {}
				}
			}
			return Ok(None)
		}
		if (policy == Both or policy == Three) and s.spec.number <= 6 {
			match age_purchase(s, m, ph, 3, 1000)? {
				Some(i) => return Ok(Some(i))
				None => {}
			}
		}
		if (policy == Both or policy == Four) and s.spec.number <= 8 {
			return age_purchase(s, m, ph, 4, 1500)
		}
		Ok(None)
	}
}

# Exercise live quotes and legal menus, including the fee retained after a
# classic purchase or a one-step loan. All inventories come from a real deal.
purchase_checks = || {
	cfg = { seed: 1.U64, pot: 0.I64, outside: Strict, policies: [Shares, Shares, Shares], cancel_income: InterestAndCoupons, invoice_order: AbsoluteSeats, overrides: [] }
	start = TrainingPlay.start(cfg) ?? return False
	state_at = |cash, debt, race| {
		c = start.f.world.context
		actor = c.players.first() ?? crash "seat"
		players = c.players.set(0, { ..actor, cash, debt }) ?? crash "seat"
		w = { ..start.f.world, context: { ..c, players, race } }
		{ ..start, f: { ..start.f, world: w }, spec: { ..start.spec, number: race.to_i64(), fee: 200 }, phase: Management(0, []) }
	}
	result = |st, p| {
		ph = Market.phase(st.f.world, 0, []) ?? return Invalid
		actions = Economy.legal(ph).map(|a| ManageAsset(a)).prepend(PassManagement)
		menu = { seat: 0.U8, phase: "manage1", actions }
		chosen = BuyChallenger.move(st, menu, p) ?? return Invalid
		j = match chosen {
			None => return Default
			Some(i) => i
		}
		match actions.get(j) {
			Ok(ManageAsset(Buy(k))) => {
				lot = st.f.world.lots.get(k) ?? return Invalid
				match lot.horse {
					HorseId(id) => {
						h = st.f.world.context.horses.find_first(|x| x.id == id) ?? return Invalid
						Age(h.age)
					}
					_ if lot.asset.kind == Jockey => StarRider
					_ => Invalid
				}
			}
			Ok(ManageAsset(Borrow)) => TakeLoan
			_ => Invalid
		}
	}
	result(state_at(4000, 2000, 6), Both) == Age(3) and
		result(state_at(3999, 2000, 6), Three) == Default and
			result(state_at(6500, 2000, 7), Both) == Age(4) and
				result(state_at(6500, 2000, 8), Three) == Default and
					result(state_at(6500, 2000, 9), Four) == Default and
						result(state_at(5200, 2000, 5), Star) == StarRider and
							result(state_at(5200, 2000, 6), Star) == Default and
								result(state_at(2200, 4000, 3), FundShare) == TakeLoan and
									result(state_at(2199, 4000, 3), FundShare) == Default
}
expect purchase_checks()
