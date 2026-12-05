import engine.FinancialReplay
import engine.Game
import engine.GameInput
import engine.Matchups

GameTrials := {}.{
	# The first line gives sample count. The rest is an ordinary game profile.
	run : Str -> Try(Str, Str)
	run = |source| {
		lines = source.trim().split_on("\n")
		first = lines.first() ?? return Err("Missing trial count")
		n = U64.from_str(first.trim()) ?? return Err("Expected an integer trial count")
		if n == 0 or n > 1000000 {
			return Err("Supported trial count is 1..1000000")
		}
		cfg = GameInput.parse(Str.join_with(lines.drop_first(1), "\n"))?
		var $all = FinancialReplay.zero
		var $pot = 0.I128
		var $max_pot = 0.I64
		var $count400 = 0.U64
		var $by_race = List.repeat(0.U64, 10)
		var $reasons = Dict.empty()
		for i in (0.U64).until(n) {
			sample = Game.outcome({ ..cfg, seed: Matchups.mix(cfg.seed.plus_wrap(i)) })?
			match sample {
				Frontier(problem) => {
					$all = FinancialReplay.observe($all, Unresolved)?
					$reasons = $reasons.insert(problem.reason, ($reasons.get(problem.reason) ?? 0.U64) + 1)
					j = problem.race.to_u64() - 1
					$by_race = $by_race.set(j, ($by_race.get(j) ?? 0) + 1).ok_or($by_race)
				}
				Terminal(t) => {
					$all = FinancialReplay.observe($all, Utility(t.utility_sixths))?
					$pot = $pot + t.toto.to_i128()
					$max_pot = $max_pot.max(t.toto)
					if t.toto >= 400000 {
						$count400 = $count400 + 1
					}
				}
			}
		}
		intervals = FinancialReplay.intervals95($all)?
		bands = Str.join_with(intervals.map(|i| "[${i.lo.to_str()},${i.hi.to_str()}]"), ",")
		# Only the begin/end of the constructed diagnostics contains quotes.
		clean = |s| s.replace_each("\\", "\\\\").replace_each("\"", "\\\"").replace_each("\n", "\\n")
		reasons = Str.join_with($reasons.to_list().map(|(s, k)| "{\"reason\":\"${clean(s)}\",\"count\":${k.to_str()}}"), ",")

		names = Str.join_with(cfg.policies.map(GameInput.policy_name), ",")
		outside = match cfg.outside {
			Strict => "0"
			Multiplier(x) => x.to_str()
		}
		Ok("{\"invoice_order\":\"${GameInput.invoice_name(cfg.invoice_order)}\",\"status\":\"sampled-fixed-policies\",\"scope\":\"ten-race-profile\",\"seed\":${cfg.seed.to_str()},\"policies\":\"${names}\",\"initial_toto\":${cfg.pot.to_str()},\"unmarked_multiplier\":${outside},\"samples\":${n.to_str()},\"frontier\":${$all.frontier.to_str()},\"utility_sixths_resolved\":[${$all.sums.p0.to_str()},${$all.sums.p1.to_str()},${$all.sums.p2.to_str()}],\"simultaneous_95pct_intervals\":[${bands}],\"preliquidation_pot_sum_resolved\":\"${$pot.to_str()}\",\"max_pot_resolved\":${$max_pot.to_str()},\"pot_at_least_400000_resolved\":${$count400.to_str()},\"frontiers_by_race\":${Str.inspect($by_race)},\"frontier_reasons\":[${reasons}]}")
	}
}
