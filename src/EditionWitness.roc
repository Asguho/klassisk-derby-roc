app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import pf.Path
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Programme
import engine.Scoring

# Stop once the two rule profiles can no longer share this public history.
# Both use the ordinary engine and the same public actor policies for all
# other transitions. At the final split, require no forced-sale choices.
candidate = |cfg| {
	var $frame = Game.initial_frame(cfg, False)?
	var $played = []
	var $same_cancel = []
	for spec in Programme.schedule {
		o = Game.turn_order($frame)
		if o.is_empty() {
			return Ok("")
		}
		w = if spec.number == 1 {
			$frame.world
		} else {
			FinancialRaceEnd.next_race($frame.world) ?? return Err("race boundary")
		}
		managed = Game.register(
			{ ..$frame, world: w },
			cfg,
			spec,
			o,
			if spec.number == 1 {
				[]
			} else {
				o
			},
		)?
		n = managed.entries.fold(0.U64, |k, ids| k + ids.len())
		if n < 2 {
			cleared = Game.clear_cancelled(managed.f)?
			a = FinancialRaceEnd.cancel(cleared.world, InterestAndCoupons) ?? return Err("scheduled cancellation")
			b = FinancialRaceEnd.cancel(cleared.world, NoScheduledIncome) ?? return Err("no-income cancellation")
			match (a, b) {
				(Complete(wa), Complete(wb)) => {
					if spec.number == 10 {
						sa = FinancialRaceEnd.score(wa) ?? return Ok("")
						sb = FinancialRaceEnd.score(wb) ?? return Ok("")
						if sa.utility_sixths != sb.utility_sixths {
							balances = cleared.world.context.players.map(|p| { cash: p.cash, debt: p.debt, shares: p.shares })
							return Ok(Json.to_str({ seed: cfg.seed, deal: $frame.deal.horses, first: $frame.deal.first, played: $played, prior_identical_cancellations: $same_cancel, entries: managed.entries, order: o, balances, pot: cleared.world.context.pot, scheduled: sa, no_income: sb }))
						}
					}
					if wa != wb {
						return Ok("")
					}
					$same_cancel = $same_cancel.append(spec.number)
				}
				_ => return Ok("")
			}
		} else {
			if spec.number == 10 {
				return Ok("")
			}
			$played = $played.append(spec.number)
		}
		after = Game.play_race(managed.f, cfg, o, managed.entries, spec)?
		if !after.frontier.is_empty() {
			return Ok("")
		}
		first = o.first() ?? return Err("starter")
		$frame = { ..after, next_seat: (first.to_u64() + 1) % 3 }
	}
	Ok("")
}

# Compare the same completed trajectory, changing only terminal debt treatment.
estate = |cfg| {
	report = Game.simulate(cfg, False)?
	match report.result {
		Terminal(_) => {}
		_ => return Ok("")
	}
	w = report.f.world
	score = FinancialRaceEnd.score(w) ?? return Err("final valuation")
	match w.context.players.map(|p| p.debt) {
		[a, b, c] => {
			v = score.wealth_sixths
			gross = { p0: v.p0 + 6 * a, p1: v.p1 + 6 * b, p2: v.p2 + 6 * c }
			u = Scoring.utility_for(gross, score.eligible_mask) ?? return Err("final eligibility")
			if u == score.utility_sixths {
				return Ok("")
			}
			Ok(Json.to_str({ seed: cfg.seed, deal: report.f.deal.horses, first: report.f.deal.first, pot: w.context.pot, debt: [a, b, c], net: score, gross_sixths: gross, gross_utility_sixths: u }))
		}
		_ => Err("three final debts required")
	}
}

main! = |args| match args.map(OsStr.display) {
	[mode, _] => {
		f = args.get(1) ?? return Err(MissingInput)
		contents = Path.from_os_str(f).read_utf8!()?
		cfg = GameInput.parse(contents).map_err(|s| InvalidGame(s))?
		output = match mode {
			"cancel" => candidate(cfg)
			"estate" => estate(cfg)
			_ => return Err(ExpectedCancelOrEstate)
		}
		line = output.map_err(|s| EngineError(s))?
		if line.is_empty() {
			return Err(NoWitnessUnderCriteria)
		}
		Stdout.line!(line)?
		Ok({})
	}
	_ => Err(ExpectedModeAndGameFile)
}
