import Chance

GameInput := {}.{
	Policy : [Cash, Shares, Horses, Adaptive, FinishAware, ProtectLead, Checklist, Solver]
	Override : { race : U8, seat : U8, phase : Str, index : U64 }
	Strip : [AsLaid, Upright, Historical]
	CancelIncome : [InterestAndCoupons, NoScheduledIncome]
	cancel_name : CancelIncome -> Str
	cancel_name = |c| match c {
		InterestAndCoupons => "scheduled"
		NoScheduledIncome => "none"
	}
	Config : { cancel_income : CancelIncome, invoice_order : Chance.InvoiceOrder, seed : U64, pot : I64, outside : [Strict, Multiplier(I64)], policies : List(Policy), strip : Strip, overrides : List(Override) }
	invoice_name : Chance.InvoiceOrder -> Str
	invoice_name = |order| match order {
		AbsoluteSeats => "absolute"
		DrawerClockwise => "drawer"
	}
	policy = |s| match s {
		"protect-lead" => Ok(ProtectLead)
		"finish-aware" => Ok(FinishAware)
		"adaptive" => Ok(Adaptive)
		"cash" => Ok(Cash)
		"shares" => Ok(Shares)
		"horses" => Ok(Horses)
		"checklist" => Ok(Checklist)
		"solver" => Ok(Solver)
		_ => Err("Unknown policy. Use cash, shares, horses, adaptive, finish-aware, protect-lead, checklist or solver.")
	}
	policy_name : Policy -> Str
	policy_name = |p| match p {
		Cash => "cash"
		Shares => "shares"
		Horses => "horses"
		Adaptive => "adaptive"
		ProtectLead => "protect-lead"
		FinishAware => "finish-aware"
		Checklist => "checklist"
		Solver => "solver"
	}
	adaptive : Policy -> Bool
	adaptive = |p| p == Adaptive or p == FinishAware or p == ProtectLead
	checklist_like : Policy -> Bool
	checklist_like = |p| p == Checklist or p == Solver
	parse : Str -> Try(Config, Str)
	parse = |text| {
		lines = text.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		words = |line| line.split_on(" ").keep_if(|s| !s.is_empty())
		match lines.map(words) {
			[["game", s, p, b], ["policies", a, d, e], .. as rest] => {
				seed = U64.from_str(s) ?? return Err("Invalid seed")
				pot = I64.from_str(p) ?? return Err("Invalid initial pot")
				if pot < 0 or pot > 1000000000 {
					return Err("Initial pot must be in 0..1000000000")
				}
				outside = if b == "strict" {
					Strict
				} else {
					n = I64.from_str(b) ?? return Err("Use strict or a multiplier for an unmarked runner-up field")
					if n < 0 or n > 100 {
						return Err("Conditional multiplier must be in 0..100")
					}
					Multiplier(n)
				}
				policies = [policy(a)?, policy(d)?, policy(e)?]
				var $overrides = []
				var $strip = AsLaid
				var $declared = False
				var $invoice_order = AbsoluteSeats
				var $invoice_declared = False
				var $cancel_income = InterestAndCoupons
				var $cancel_declared = False
				for line in rest {
					match line {
						["cancel-income", name] => {
							if $cancel_declared {return Err("Repeated cancellation income rule")}
							$cancel_declared = True
							$cancel_income = match name {
								"scheduled" => InterestAndCoupons
								"none" => NoScheduledIncome
								_ => return Err("Use cancel-income scheduled or none")
							}
						}
						["invoice-order", name] => {
							if $invoice_declared {
								return Err("Repeated invoice order")
							}
							$invoice_declared = True
							$invoice_order = match name {
								"absolute" => AbsoluteSeats
								"drawer" => DrawerClockwise
								_ => return Err("Use invoice-order absolute or drawer")
							}
						}
						["toto-strip", name] => {
							if $declared {
								return Err("Repeated Toto strip")
							}
							$declared = True
							$strip = match name {
								"as-laid" => AsLaid
								"upright" => Upright
								"historical" => Historical
								_ => return Err("Unknown Toto strip")
							}
						}
						["choose", r, stage, actor, idx] => {
							race = U8.from_str(r) ?? return Err("Invalid race")
							seat = U8.from_str(actor) ?? return Err("Invalid seat")
							index = U64.from_str(idx) ?? return Err("Invalid choice index")
							order = match stage.split_on("-") {
								[keyword, label] if ["order", "card", "sale"].contains(keyword) => {
									nr = U64.from_str(label) ?? return Err("Order round must be a positive whole number")
									if nr < 1 or label != nr.to_str() or (keyword == "order" and index > 1) {
										return Err("Expected a positive one-based decision number or round (order choices are 0 or 1)")
									}
									True
								}
								_ => False
							}
							if race < 1 or race > 10 or seat > 2 or !(order or ["manage1", "manage2", "entry", "jockey", "insurance", "bet"].contains(stage)) {
								return Err("Invalid choice key")
							}
							if $overrides.any(|v| v.race == race and v.seat == seat and v.phase == stage) {
								return Err("Repeated choice key")
							}
							$overrides = $overrides.append({ race, seat, phase: stage, index })
						}
						_ => return Err("Expected choose RACE PHASE SEAT INDEX, toto-strip, invoice-order, or cancel-income")
					}
				}
				Ok({ seed, pot, outside, policies, strip: $strip, overrides: $overrides, invoice_order: $invoice_order, cancel_income: $cancel_income })
			}
			_ => Err("Expected game SEED POT strict|MULTIPLIER, then policies cash|shares|horses|adaptive|finish-aware|protect-lead|checklist|solver for three seats")
		}
	}
}

expect {
	base = "game 1 0 strict\npolicies cash cash cash"
	GameInput.parse(base).map_ok(|c| c.invoice_order) == Ok(AbsoluteSeats) and
		GameInput.parse(base.concat("\ninvoice-order drawer")).map_ok(|c| c.invoice_order) == Ok(DrawerClockwise) and
			GameInput.parse(base.concat("\ninvoice-order absolute")).map_ok(|c| c.invoice_order) == Ok(AbsoluteSeats) and
				GameInput.parse(base.concat("\ninvoice-order xyz")).is_err() and
					GameInput.parse(base.concat("\ninvoice-order drawer\ninvoice-order absolute")).is_err()
}

expect {
	base_game = "game 3 0 strict\npolicies cash cash horses"
	GameInput.parse(base_game).map_ok(|c| c.cancel_income) == Ok(InterestAndCoupons) and
	GameInput.parse(base_game.concat("\ncancel-income none")).map_ok(|c| c.cancel_income) == Ok(NoScheduledIncome) and
	GameInput.parse(base_game.concat("\ncancel-income bad")).is_err() and
	GameInput.parse(base_game.concat("\ncancel-income none\ncancel-income scheduled")).is_err()
}
