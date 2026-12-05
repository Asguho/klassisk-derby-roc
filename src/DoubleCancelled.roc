import Cancelled
import engine.Chance
import engine.Economy
import engine.FinancialRaceEnd
import engine.Game
import engine.GameInput
import engine.Market
import engine.Programme
import engine.TrainingPlay

# Independent exact backward induction for the last TWO cancelled races.
# The memo belongs to a single initial world, rules profile and rotation.
DoubleCancelled :: [].{
	Result : { value : Cancelled.Value, stats : Stats }
	Stats : { nodes : U64, leaves : U64, cuts : U64, stranded : U64, race10 : U64, hits : U64, merged : U64, remaining : U64, memo_on : Bool, memo : Dict(List(I64), Cancelled.Value) }
	Env : { f : Game.Frame, starter : U64, income : GameInput.CancelIncome }
	Guard : { order : List(U8), used : List(Economy.Category), witness : Str }
	guard : TrainingPlay.State -> [Skip, Applies(Guard)]
	guard = |s| {
		w = s.f.world
		if s.spec.number != 9 or Programme.race_spec(9) != Ok(s.spec) or w.last_settled != 8 or w.context.race != 9 or s.live != NoLive or !s.runners.is_empty() or s.order.is_empty() or s.order != Game.turn_order(s.f) { return Skip }
		if !Chance.validate(w.context) or w.wins.len() != 20 or w.context.horses.len() != 20 or w.context.horses.any(|h| h.in_race) { return Skip }
		# No ninth winner will be added. Even all healthy horses at every
		# bank and stable together can never supply two Derby entrants.
		if w.wins.count_if(|v| v.wins > 0) > 1 { return Skip }
		match s.phase {
			Management(i, used) => {
				if i >= s.order.len() or !s.entries.is_empty() { return Skip }
				order = s.order.drop_first(i)
				buyers = order.len() - (if used.contains(Buying) or used.len() >= 2 { 1 } else { 0 })
				var $owned = 0.U64
				var $bank = 0.U64
				for h in w.context.horses {
					tally = w.wins.find_first(|v| v.id == h.id) ?? return Skip
					if Programme.eligible(s.spec, h.age.to_i64(), tally.wins.to_i64_wrap(), h.sick) {
						if h.owner == Bank { $bank = $bank + 1 } else { $owned = $owned + 1 }
					}
				}
				if $owned + $bank.min(buyers) > 1 { return Skip }
				Applies({order, used, witness:""})
			}
			Entries(i) => {
				if i >= s.order.len() or s.entries.len() != i { return Skip }
				var $max = s.entries.fold(0.U64, |n, xs| n + xs.len())
				var $witness = ""
				for (j, seat) in s.order.drop_first(i).iter().with_index() {
					choices = Game.entry_options(s.f, seat, s.spec) ?? return Skip
					$max = $max + (choices.map(|ids| ids.len()).max() ?? return Skip)
					if $max >= 2 { return Skip }
					if j == 0 { $witness = "seat-${seat.to_str()} register ${Str.inspect(choices.first() ?? return Skip)}" }
				}
				Applies({order:[], used:[], witness:$witness})
			}
			_ => Skip
		}
	}

	owner : Chance.Account -> I64
	owner = |a| match a {
		Bank => 0
		Player(i) => i.to_i64() + 1
		_ => 4
	}
	category : Economy.Category -> I64
	category = |a| match a { Buying => 1 Selling => 2 Borrowing => 4 Repaying => 8 }

	# All static quotes, win tallies, next rotation and recovery IDs are
	# fixed for this invocation. The two-bit packed physical ownership
	# codes are injective for validated bank/seat owners. Keep sickness
	# separate; all-root hashes use exact key equality inside Dict.
	key : Market.World, List(U8), List(Economy.Category) -> List(I64)
	key = |w, order, used| {
		c = w.context
		var $key = [w.last_settled.to_i64(), c.race.to_i64(), w.bank_delta, c.pot,
			order.fold(0.I64, |v,p| 4 * v + p.to_i64() + 1), used.map(category).sum()]
		for p in c.players {
			$key = $key.concat([p.cash, p.debt, p.shares, if p.eliminated { 1 } else { 0 }])
		}
		var $sick = 0.I64
		var $owners = 0.I64
		for h in c.horses {
			$sick = 2 * $sick + (if h.sick { 1 } else { 0 })
			$owners = 4 * $owners + owner(h.owner)
		}
		$key = $key.append($sick).append($owners)
		$key = $key.append(Market.companies.fold(0.I64, |v,k| 4*v + owner(Market.owner_of_company(c.companies,k))))
		# Fixed 2023 inventory has 17 non-horse/company physical lots.
		# Chunking also works for wider user inventories.
		var $packed = 0.I64
		var $n = 0.U64
		for l in w.lots {
			match l.asset.kind {
				Horse | Company(_) => {}
				_ => {
					$packed = 4 * $packed + owner(l.owner)
					$n = $n + 1
					if $n == 30 { $key = $key.append($packed)
						$n = 0
						$packed = 0 }
				}
			}
		}
		$key.append($packed)
	}

	cut : Stats -> Result
	cut = |stats| {stats:{..stats,cuts:stats.cuts + 1},value:Cancelled.unknown}
	spend = |st| { ..st, nodes: st.nodes + 1, remaining: st.remaining - 1 }
	terminal : Market.World, Stats -> Try(Result, Str)
	terminal = |w, stats| {
		if w.context.players.all(|p| p.eliminated) { return Ok({stats:{..stats,stranded:stats.stranded+1},value:Cancelled.unknown}) }
		v = FinancialRaceEnd.score(w) ?? return Err("valuation")
		Ok({stats:{..stats,leaves:stats.leaves+1},value:{ ..Cancelled.unknown, exact:True, low:v.utility_sixths, high:v.utility_sixths, wealth:v.wealth_sixths }})
	}
	settle : FinancialRaceEnd.Progress, Env, Stats -> Try(Result, Str)
	settle = |progress, env, st| match progress {
		Complete(w) => {
			if w.context.race == 10 or w.context.players.all(|p| p.eliminated) { return terminal(w,st) }
			next = FinancialRaceEnd.next_race(w) ?? return Err("next race")
			order = Game.rotation(env.starter).keep_if(|p| Chance.active(next.context,p))
			turn(next, order, [], env, { ..st, race10:st.race10+1 })
		}
		NeedSale(seat, _, pending) => {
			slots = Market.forced_sales(pending.world,seat) ?? return Err("sale menu")
			var $branches = []
			var $stats = st
			for slot in slots {
				if $stats.remaining == 0 {
					missed = cut($stats)
					$stats = missed.stats
					$branches = $branches.append({move:"unexpanded",value:missed.value})
					break
				}
				next = FinancialRaceEnd.sell(progress,slot) ?? return Err("forced sale")
				n = settle(next,env,spend($stats))?
				$stats = n.stats
				$branches = $branches.append({move:"seat-${seat.to_str()} sell ${Cancelled.lot_name(pending.world,slot)}",value:n.value})
			}
			Ok({stats:$stats, value:Cancelled.select_mode($branches,seat,PublicMenu([]))})
		}
	}

	turn : Market.World, List(U8), List(Economy.Category), Env, Stats -> Try(Result, Str)
	turn = |w, order, used, env, st| {
		if st.remaining == 0 { return Ok(cut(st)) }
		stats = spend(st)
		id = if stats.memo_on { key(w,order,used) } else { [] }
		if stats.memo_on {
			match stats.memo.get(id) { Ok(v) => return Ok({stats:{ ..stats,hits:stats.hits+1 },value:v})
				Err(_) => {} }
		}
		result = match order {
			[] => {
				prepared = if w.context.race == 9 { (Game.clear_cancelled({..env.f,world:w}) ?? return Err("illness release")).world } else { w }
				progress = FinancialRaceEnd.cancel(prepared,env.income) ?? return Err("cancellation")
				settle(progress,env,stats)?
			}
			[seat, .. as rest] => {
				p = Market.phase(w,seat,used) ?? return Err("market phase")
				# Across the race-nine boundary every active stable can trade
				# again. Disable all physical-slot permutations before then.
				plans = Cancelled.public_plans(p,Cancelled.public_blocks(w,p,rest,w.context.race==10))
				var $stats = { ..stats,merged:stats.merged+plans.removed }
				var $branches = []
				for plan in plans.kept {
					if $stats.remaining == 0 {
						missed = cut($stats)
						$stats = missed.stats
						$branches = $branches.append({move:"unexpanded",value:missed.value})
						break
					}
					world = Market.install(w,seat,p,plan.result) ?? return Err("apply plan")
					row = turn(world,rest,[],env,$stats)?
					$stats = row.stats
					move = if plan.actions.is_empty() { "pass" } else { Str.join_with(plan.actions.map(|a| Cancelled.action_text(w,a))," then ") }
					$branches = $branches.append({move:"seat-${seat.to_str()} ${move}",value:row.value})
				}
				{stats:$stats,value:Cancelled.select_mode($branches,seat,PublicMenu([]))}
			}
		}
		# Cache points only. Exclude unresolved no-survivor terminals.
		if stats.memo_on and result.value.exact and result.stats.stranded == stats.stranded and result.stats.memo.len() < 65000 {
			return Ok({ ..result, stats:{ ..result.stats,memo:result.stats.memo.insert(id,result.value) }})
		}
		Ok(result)
	}

	solve : TrainingPlay.State, GameInput.CancelIncome, U64, Bool -> Try([Skip, Evaluated(Result)], Str)
	solve = |s,income,budget,memo| {
		g = match guard(s) { Skip => return Ok(Skip) Applies(v) => v }
		st = { nodes:0, leaves:0, cuts:0, stranded:0, race10:0, hits:0, merged:0, remaining:budget, memo_on:memo, memo:Dict.empty() }
		first = s.order.first() ?? return Err("no first manager")
		env = {f:s.f,starter:(first.to_u64()+1)%3,income}
		n = turn(s.f.world,g.order,g.used,env,st)?
		v = if n.stats.stranded > 0 { Cancelled.unknown } else if !g.witness.is_empty() and n.value.exact { { ..n.value,primary:g.witness,line:n.value.line.prepend(g.witness) } } else { n.value }
		Ok(Evaluated({..n,value:v}))
	}
}
