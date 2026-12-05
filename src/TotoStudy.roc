app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.OsStr
import pf.Stdout
import engine.Game
import engine.GameInput
import engine.Matchups

# CSV output for the empirical distribution analysis. Choice of a policy
# and computation of a trajectory both stay inside the ordinary Roc engine.
main! : List(OsStr) => Try({}, _)
main! = |args| {
	match args.map(OsStr.display) {
		[count_text, seed_text, odds, policy] => {
			n = U64.from_str(count_text) ?? return Err(InvalidCount)
			base = U64.from_str(seed_text) ?? return Err(InvalidSeed)
			if n == 0 or n > 100000 {
				return Err(InvalidCount)
			}
			if !["cash", "shares", "horses"].contains(policy) {
				return Err(UnsupportedPolicy)
			}
			cfg = GameInput.parse("game 0 0 ${odds}\npolicies ${policy} ${policy} ${policy}") ?? return Err(InvalidProfile)
			Stdout.line!("trial,status,completed,toto,shares,maximum_shares")?
			for i in (0.U64).until(n) {
				seed = Matchups.race_seed(base, i)
				result = Game.simulate({ ..cfg, seed }, False) ?? return Err(SimulationError)
				w = result.f.world
				held = w.context.players.map(|p| p.shares)
				largest = held.fold(0.I64, |x, y| x.max(y))
				status = match result.result {
					Frontier(_) => "unresolved"
					Terminal(_) => "terminal"
				}
				Stdout.line!("${i.to_str()},${status},${w.last_settled.to_str()},${w.context.pot.to_str()},${held.sum().to_str()},${largest.to_str()}")?
			}
			Ok({})
		}
		_ => Err(Usage)
	}
}
