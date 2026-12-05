import Cancelled
import engine.Chance
import engine.Game
import engine.GameInput
import engine.Programme
import engine.TrainingPlay

PublicCancelled :: [].{
	# Skip means that general search must continue. A truncated special
	# search returns a bound with its charged node count.
	solve : TrainingPlay.State, U64, GameInput.CancelIncome -> [Skip, Evaluated(Cancelled.Node)]
	solve = |s, budget, income| solve_mode(s, budget, True, income)

	solve_mode : TrainingPlay.State, U64, Bool, GameInput.CancelIncome -> [Skip, Evaluated(Cancelled.Node)]
	solve_mode = |s, budget, grouped, income| {
		if s.spec.number != 10 or Programme.race_spec(10) != Ok(s.spec) or s.f.world.last_settled != 9 or !s.runners.is_empty() or s.live != NoLive {
			return Skip
		}
		if s.order != Game.turn_order(s.f) {
			return Skip
		}
		(order, used, entry_witness) = match s.phase {
			Management(i, actions) => {
				if i >= s.order.len() or !s.entries.is_empty() {
					return Skip
				}
				remaining = s.order.drop_first(i)
				if !Cancelled.check(s.f.world, remaining, actions).is_ok() {
					return Skip
				}
				(remaining, actions, "")
			}
			Entries(i) => {
				if i >= s.order.len() or i != s.entries.len() or !Chance.validate(s.f.world.context) {
					return Skip
				}
				# Entry fees are charged only after every menu closes. For a
				# cancelled race all current and future registrations have the
				# same settlement. Take the first menu witness on an exact tie.
				var $max = s.entries.fold(0.U64, |n, ids| n + ids.len())
				var $witness = ""
				for (j, seat) in s.order.drop_first(i).iter().with_index() {
					if $max >= 2 {
						return Skip
					}
					choices = Game.entry_options(s.f, seat, s.spec) ?? return Skip
					$max = $max + (choices.map(|ids| ids.len()).max() ?? return Skip)
					if j == 0 {
						ids = choices.first() ?? return Skip
						$witness = "seat-${seat.to_str()} register ${Str.inspect(ids)}"
					}
				}
				if $max >= 2 {
					return Skip
				}
				([], [], $witness)
			}
			_ => return Skip
		}
		cleared = Game.clear_cancelled(s.f) ?? return Skip
		ids = s.f.world.context.horses.keep_if(|h| h.sick and cleared.world.context.horses.any(|c| c.id == h.id and !c.sick)).map(|h| h.id)
		terms = { income, jockeys: ExcludeJockeys, grouped }
		stats = { nodes: 0, leaves: 0, branches: 0, merged: 0, stranded: 0, remaining: budget }
		out = Cancelled.visit_ordered(s.f.world, order, used, terms, stats, PublicMenu(ids)) ?? return Skip
		if out.stats.stranded > 0 {
			return Evaluated({ ..out, value: Cancelled.unknown })
		}
		if !entry_witness.is_empty() and out.value.exact {
			v = out.value
			return Evaluated({ ..out, value: { ..v, primary: entry_witness, line: v.line.prepend(entry_witness) } })
		}
		Evaluated(out)
	}
}
