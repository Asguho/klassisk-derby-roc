app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import engine.Game
import engine.GameInput
import engine.Programme
import SurvivorSearch

main! : List(OsStr) => Try({}, _)
main! = |args| match args.map(OsStr.display) {
	[seed, round, budget] => {
		cfg = GameInput.parse("game ${seed} 0 0\npolicies horses horses horses") ?? return Err(InvalidConfig)
		n = I64.from_str(round) ?? return Err(InvalidRace)
		limit = U64.from_str(budget) ?? return Err(InvalidBudget)
		var $f = Game.initial_frame(cfg, False) ?? return Err(BadInitialDeal)
		for spec in Programme.schedule.keep_if(|r| r.number < n) {
			$f = Game.cycle($f, cfg, spec) ?? return Err(BadPrefix)
		}
		seat = Game.turn_order($f).first() ?? return Err(NoSurvivor)
		r = SurvivorSearch.search($f, seat, limit) ?? return Err(SearchFailed)
		flag = |v| if v { "true" } else { "false" }
		Stdout.line!("{\"seed\":\"${seed}\",\"next_race\":${round},\"seat\":${seat.to_str()},\"status\":\"${Str.inspect(r.state)}\",\"nodes\":${r.nodes.to_str()},\"possible_race\":${flag(r.possible_race)},\"cutoff\":${flag(r.cutoff)},\"path\":${Str.inspect(r.path)}}")
	}
	_ => Err(ExpectedSeedNextRaceBudget)
}
