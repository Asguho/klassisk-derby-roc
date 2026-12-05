app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Matchups
import engine.Programme
import engine.RaceFinance
import SurvivorCertificate
import engine.TrainingPlay

scale : I128
scale = 1_000_000_000_000_000_000_000_000_000_000_000_000
Leaf : { won : Bool, mass : I128, actions : List(U8) }

# A trial discovers a public chance history. Its lower probability comes
# solely from the actual without-replacement branches, never the PRNG.
trial : TrainingPlay.State, GameInput.Config, U64 -> Try(Leaf, Str)
trial = |start, cfg, seed| {
	var $s = { ..start, f: { ..start.f, seed } }
	var $mass = scale
	var $trace = []
	while True {
		if $s.phase == Boundary and $s.f.world.last_settled < 10 {
			v = SurvivorCertificate.prove($s.f, cfg)?
			match v {
				Certified(_) => return Ok({ won: True, mass: $mass, actions: $trace })
				_ => {}
			}
		}
		if $s.phase == Running {
			match $s.live {
				Live(r) if r.pending == Idle => {
					if SurvivorCertificate.racing_safe(r) { return Ok({ won: True, mass: $mass, actions: $trace }) }
					options = RaceFinance.outcomes(r)
					if options.len() > 1 {
						d = if r.race.phase == Red { r.deck } else { r.race.galop }
						(_, next) = Matchups.pick(d, $s.f.seed)
						b = options.find_first(|o| o.card == next) ?? return Err("Missing physical draw")
						$mass = ($mass * b.weight.to_i128()) // b.total.to_i128()
						$trace = $trace.append(next)
					}
				}
				_ => {}
			}
		}
		match TrainingPlay.transition($s, cfg)? {
			End(Terminal(_)) => return Ok({ won: True, mass: $mass, actions: $trace })
			End(Frontier(_)) => return Ok({ won: False, mass: 0, actions: $trace })
			Continue(t) => { $s = t }
			Choose(m) => {
				i = TrainingPlay.policy_id($s, m, cfg)?
				$s = TrainingPlay.apply($s, m, i)?
			}
		}
	}
}

main! : List(OsStr) => Try({}, _)
main! = |args| match args.map(OsStr.display) {
	[seed, race, count] => {
		cfg = GameInput.parse("game ${seed} 0 0\npolicies horses horses horses") ?? return Err(InvalidConfig)
		n = I64.from_str(race) ?? return Err(InvalidRace)
		trials = U64.from_str(count) ?? return Err(InvalidCount)
		var $f = Game.initial_frame(cfg, False) ?? return Err(BadInitialDeal)
		for spec in Programme.schedule.keep_if(|r| r.number < n) {
			$f = Game.cycle($f, cfg, spec) ?? return Err(BadPrefix)
		}
		if Game.turn_order($f).len() != 1 { return Err(ExpectedOneSurvivor) }
		w = FinancialRaceEnd.next_race($f.world) ?? return Err(InvalidBoundary)
		s = TrainingPlay.open({ ..$f, world: w }) ?? return Err(BadState)
		var $histories = Set.empty()
		var $sum = 0.I128
		var $won = 0.U64
		for i in (0.U64).until(trials) {
			discovery = if i == 0 { $f.seed } else { Matchups.mix(i) }
			x = trial(s, cfg, discovery) ?? return Err(InvalidContinuation)
			if x.won {
				$won = $won + 1
				key = Str.inspect(x.actions)
				if !$histories.contains(key) {
					$histories = $histories.insert(key)
					$sum = $sum + x.mass
				}
			}
		}
		Stdout.line!("{\"seed\":\"${seed}\",\"next_race\":${race},\"trials\":${count},\"successful_trials\":${$won.to_str()},\"distinct_winning_cylinders\":${$histories.len().to_str()},\"numerator_lower\":\"${$sum.to_str()}\",\"denominator\":\"${scale.to_str()}\"}")
	}
	_ => Err(ExpectedSeedRaceCount)
}
