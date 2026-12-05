app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import engine.Game
import engine.GameInput
import engine.Matchups
import engine.Programme
import SurvivorCertificate

main! : List(OsStr) => Try({}, _)
main! = |args| match args.map(OsStr.display) {
	[start, count, profile] => {
		first = U64.from_str(start) ?? return Err(BadStart)
		n = U64.from_str(count) ?? return Err(BadCount)
		cfg = GameInput.parse("game 1 0 0\npolicies ${profile}") ?? return Err(BadPolicies)
		Stdout.line!("index,seed,next_race,seat,plan,wealth_sixths")?
		var $blocked = 0.U64
		for i in first.until(first + n) {
			game = { ..cfg, seed: Matchups.mix(i) }
			var $f = Game.initial_frame(game, False) ?? return Err(BadSetup)
			for spec in Programme.schedule.take_first(9) {
				match Game.cycle($f, game, spec) {
					Err(_) => {
						$blocked = $blocked + 1
						break
					}
					Ok(next) => { $f = next }
				}
				seats = Game.turn_order($f)
				if !$f.frontier.is_empty() or seats.is_empty() {
					$blocked = $blocked + 1
					break
				}
				match seats {
					[p] => {
						v = SurvivorCertificate.prove($f, game) ?? return Err(ProofFailure)
						prefix = "${i.to_str()},${game.seed.to_str()},${(spec.number + 1).to_str()},${p.to_str()}"
						match v {
							Certified(w) => Stdout.line!("${prefix},${Str.inspect(w.plan)},${w.wealth_sixths.to_str()}")?
							Unknown => Stdout.line!("${prefix},Unknown,")?
							_ => return Err(UnexpectedBoundary)
						}
					}
					_ => {}
				}
			}
		}
		Stdout.line!("# sampled ${n.to_str()}, interrupted by race nine ${$blocked.to_str()}")
	}
	_ => Err(ExpectedStartCountPolicies)
}
