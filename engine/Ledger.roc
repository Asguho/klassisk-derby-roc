import Chance
import Economy
import Programme
import Toto

Ledger := {}.{
	# Every event is an ordered list of payments; Chance.settle is the
	# single posting operation for these and for Chance card effects.
	Charges : List(Chance.Transfer)
	Error : [InvalidOwner, InvalidCount, InvalidRace, InvalidDebt, InvalidAmount]
	PayoutRule : [ServicePaidByBank, ServiceDeductedFromPrize]
	ClaimRule : [HistoricalReinsurance, InsurerPaysClaim, BankPaysClaim]

	valid_player = |p| Chance.valid_owner(p) and p != Bank
	actors : List(U8)
	actors = [0, 1, 2]

	entries : I64, U8, I64 -> Try(Charges, Error)
	entries = |race, seat, count| {
		if seat > 2 {
			return Err(InvalidOwner)
		}
		if count < 0 or count > 2 {
			return Err(InvalidCount)
		}
		spec = Programme.race_spec(race)?
		Ok(Chance.transfer(Player(seat), Bank, count * spec.fee))
	}

	premium : U8, Chance.Account -> Try(Charges, Error)
	premium = |seat, insurer| {
		if seat > 2 or !Chance.valid_owner(insurer) {
			return Err(InvalidOwner)
		}
		Ok(Chance.transfer(Player(seat), insurer, 500))
	}

	claim : [Sickness, Lameness], U8, Chance.Account, ClaimRule -> Try(Charges, Error)
	claim = |problem, seat, insurer, rule| {
		if seat > 2 or !Chance.valid_owner(insurer) {
			return Err(InvalidOwner)
		}
		benefit = if problem == Sickness {
			2000
		} else {
			10000
		}
		match rule {
			HistoricalReinsurance => Ok(Chance.transfer(Bank, Player(seat), benefit).concat(Chance.transfer(insurer, Bank, benefit // 5)))
			InsurerPaysClaim => Ok(Chance.transfer(insurer, Player(seat), benefit))
			BankPaysClaim => Ok(Chance.transfer(Bank, Player(seat), benefit))
		}
	}

	prize : I64, I64, U8, Bool, Chance.Account, PayoutRule -> Try(Charges, Error)
	prize = |race, place, seat, star, service, rule| {
		if seat > 2 or !Chance.valid_owner(service) {
			return Err(InvalidOwner)
		}
		if place < 1 or place > 6 {
			return Err(InvalidCount)
		}
		_ = Programme.race_spec(race)?
		gross = Programme.prize(race, place)
		commission = if star {
			gross // 5
		} else {
			0
		}
		owner_award = if rule == ServiceDeductedFromPrize {
			gross - commission
		} else {
			gross
		}
		Ok(Chance.transfer(Bank, Player(seat), owner_award).concat(Chance.transfer(Bank, service, commission)))
	}

	coupon : U8, I64 -> Try(Charges, Error)
	coupon = |seat, face| {
		if seat > 2 {
			return Err(InvalidOwner)
		}
		if face != 25000 and face != 50000 {
			return Err(InvalidAmount)
		}
		Ok(Chance.transfer(Bank, Player(seat), face // 10))
	}

	debt_interest : U8, I64, Chance.Account -> Try(Charges, Error)
	debt_interest = |seat, debt, private_bank| {
		if seat > 2 or !Chance.valid_owner(private_bank) {
			return Err(InvalidOwner)
		}
		due = Economy.interest(debt)?
		Ok(Chance.transfer(Player(seat), private_bank, due))
	}

	# Pay personal AND prescribed Toto bets on the same actual winning color.
	# Stakes for personal bets were already collected before the start. The
	# official photo gives the printed amount; gross multiplier is an input
	# from the physical board's runner-up placement.
	pay_bets : I64, List(I64), Bool, I64 -> Try(Charges, Error)
	pay_bets = |race, winning_stakes, toto_hit, gross| {
		if winning_stakes.len() != 3 {
			return Err(InvalidCount)
		}
		if gross < 0 or gross > 1000000 or !winning_stakes.all(|s| s >= 0 and s <= 1800) {
			return Err(InvalidAmount)
		}
		stake = Toto.stake(race)?
		bets = actors.join_map(|p| Chance.transfer(Bank, Player(p), winning_stakes.get(p.to_u64()).ok_or(0) * gross))
		Ok(
			if toto_hit {
				bets.concat(Chance.transfer(Bank, Syndicate, stake * gross))
			} else {
				bets
			},
		)
	}

	amendment : Charges -> Chance.Amendment
	amendment = |transfers| { transfers, titles: [], sicken: [], duration: Immediate, tip: NoTip, continuation: Done, force_loan_if_short: False }

	expect entries(1, 0, 1) == Ok([{ payer: Player(0), payee: Bank, amount: 200 }])
	expect entries(10, 2, 2) == Ok([{ payer: Player(2), payee: Bank, amount: 4000 }])
	expect entries(9, 2, 3) == Err(InvalidCount)
	expect premium(1, Player(1)) == Ok([])
	expect coupon(0, 25000) == Ok([{ payer: Bank, payee: Player(0), amount: 2500 }])
	expect coupon(0, 50000) == Ok([{ payer: Bank, payee: Player(0), amount: 5000 }])
	expect coupon(1, 5000) == Err(InvalidAmount)
	expect prize(10, 1, 1, True, Player(2), ServiceDeductedFromPrize) == Ok([{ payer: Bank, payee: Player(1), amount: 80000 }, { payer: Bank, payee: Player(2), amount: 20000 }])
	expect prize(10, 1, 1, True, Player(2), ServicePaidByBank) == Ok([{ payer: Bank, payee: Player(1), amount: 100000 }, { payer: Bank, payee: Player(2), amount: 20000 }])
	expect debt_interest(1, 8000, Player(0)) == Ok([{ payer: Player(1), payee: Player(0), amount: 1000 }])
	expect claim(Lameness, 1, Player(2), HistoricalReinsurance) == Ok([{ payer: Bank, payee: Player(1), amount: 10000 }, { payer: Player(2), payee: Bank, amount: 2000 }])
	expect claim(Sickness, 1, Player(2), HistoricalReinsurance) == Ok([{ payer: Bank, payee: Player(1), amount: 2000 }, { payer: Player(2), payee: Bank, amount: 400 }])
	expect pay_bets(10, [200, 0, 1000], True, 4) == Ok([{ payer: Bank, payee: Player(0), amount: 800 }, { payer: Bank, payee: Player(2), amount: 4000 }, { payer: Bank, payee: Syndicate, amount: 40000 }])
}
