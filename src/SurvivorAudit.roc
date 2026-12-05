app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Programme
import engine.TrainingPlay

Counts : { menus : U64, no_survivors : U64, solvent : U64, playable : U64 }
zero : Counts
zero = { menus: 0, no_survivors: 0, solvent: 0, playable: 0 }

# Traverse the exact public interactive menus, keeping both entry [] and each
# singleton entry, all sale orders, and every syntactically legal trade plan.
walk : TrainingPlay.State, GameInput.Config -> Try(Counts, Str)
walk = |start, cfg| {
	var $s = start
	while True {
		match $s.phase {
			ChargeEntries(_) => return Ok({ ..zero, playable: 1 })
			_ => {}
		}
		match TrainingPlay.transition($s, cfg)? {
			End(Frontier(v)) => {
				if v.reason == "No surviving stable for final valuation" { return Ok({ ..zero, no_survivors: 1 }) }
				return Err(v.reason)
			}
			End(Terminal(_)) => return Ok({ ..zero, solvent: 1 })
			Continue(v) => { $s = v }
			Choose(m) => {
				var $c = { ..zero, menus: 1 }
				for i in (0.U64).until(m.actions.len()) {
					t = TrainingPlay.apply($s, m, i)?
					x = walk(t, cfg)?
					$c = { menus: $c.menus + x.menus, no_survivors: $c.no_survivors + x.no_survivors, solvent: $c.solvent + x.solvent, playable: $c.playable + x.playable }
				}
				return Ok($c)
			}
		}
	}
}

main! : List(OsStr) => Try({}, _)
main! = |args| match args.map(OsStr.display) {
	[seed, race] => {
		cfg = GameInput.parse("game ${seed} 0 0\npolicies horses horses horses") ?? return Err(InvalidConfig)
		n = I64.from_str(race) ?? return Err(InvalidRace)
		var $f = Game.initial_frame(cfg, False) ?? return Err(BadInitialDeal)
		for spec in Programme.schedule.keep_if(|r| r.number < n) {
			$f = Game.cycle($f, cfg, spec) ?? return Err(BadPrefix)
		}
		if Game.turn_order($f).len() != 1 { return Err(ExpectedOneSurvivor) }
		w = FinancialRaceEnd.next_race($f.world) ?? return Err(InvalidBoundary)
		s = TrainingPlay.open({ ..$f, world: w }) ?? return Err(BadState)
		c = walk(s, cfg) ?? return Err(UnexpectedRuleFrontier)
		Stdout.line!("{\"seed\":\"${seed}\",\"next_race\":${race},\"public_decision_nodes\":${c.menus.to_str()},\"all_exit_histories\":${c.no_survivors.to_str()},\"solvent_histories\":${c.solvent.to_str()},\"playable_race_histories\":${c.playable.to_str()}}")
	}
	_ => Err(ExpectedSeedAndNextRace)
}
