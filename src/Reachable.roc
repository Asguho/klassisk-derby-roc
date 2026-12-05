import Cancelled
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Programme

Reachable := {}.{
	# Replay an explicitly chosen positive-probability path to a public state.
	# Future management reverts to independent optimizers at the race-10 boundary.
	run : Str -> Try(Str, Str)
	run = |text| {
		cfg = GameInput.parse(text)?
		if cfg.overrides.any(|o| o.race == 10) {
			return Err("Race-ten choices are solved; supply overrides only for the prefix")
		}
		var $f = Game.initial_frame(cfg, True)?
		for spec in Programme.schedule.take_first(9) {
			$f = Game.cycle($f, cfg, spec)?
			if !$f.frontier.is_empty() {
				return Err("Replay hit a rule frontier")
			}
		}
		if $f.used.len() != cfg.overrides.len() {
			return Err("Unused history override")
		}
		order = Game.turn_order($f)
		world = FinancialRaceEnd.next_race($f.world) ?? return Err("Missing race-nine settlement")
		solved = Cancelled.report(world, order, [], { grouped: True, income: cfg.cancel_income, jockeys: ExcludeJockeys }, 1000000)?
		players = world.context.players.map(|p| "{\"cash\":${p.cash.to_str()},\"debt\":${p.debt.to_str()},\"shares\":${p.shares.to_str()}}")
		Ok("{\"scope\":\"reachable-final-management\",\"seed\":${cfg.seed.to_str()},\"opening\":${Str.inspect($f.deal.horses)},\"first\":${$f.deal.first.to_str()},\"prior_wins\":${Str.inspect(world.wins.map(|w| w.wins))},\"toto_before\":${world.context.pot.to_str()},\"seats_before\":[${Str.join_with(players, ",")}],\"solution\":${solved},\"history\":[${Str.join_with($f.log, ",")}]}")
	}
}
