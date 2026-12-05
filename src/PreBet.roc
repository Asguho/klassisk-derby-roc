import ExactActionTable
import engine.Betting
import engine.Chance
import engine.FinanceSearch
import FinancialFile
import engine.Ledger
import SuffixFile

# Public betting before race ten, after entry and insurance have been fixed.
# All uncommitted players evaluate the same stochastic economic continuation.
PreBet := {}.{
	Child : { v : FinanceSearch.Bounds, label : Str }
	Search : { children : List(Child), v : FinanceSearch.Bounds, label : Str, profiles : U64, race_nodes : U64, unresolved : U64 }
	post : FinancialFile.Position, U8, Betting.Bet, List(Chance.Color) -> Try(FinancialFile.Position, Str)
	post = |p, who, allocation, colors| {
		state = p.state
		transfer = Chance.transfer(Player(who), Bank, allocation.total)
		paid = Chance.settle(state.world.context, Ledger.amendment(transfer)) ?? return Err("Illegal stake")
		world = { ..state.world, context: paid.state, bank_delta: state.world.bank_delta + paid.bank_delta }
		var $bets = p.book.terms.bets
		for (i, dest) in allocation.chips.iter().with_index() {
			if dest >= 0 {
				c = colors.get(dest.to_u64_try().ok_or(6)) ?? return Err("Invalid chip color")
				kr = [100.I64, 200, 500, 1000].get(i) ?? return Err("Invalid chip number")
				$bets = $bets.append({ seat: who, color: c, amount: kr })
			}
		}
		Ok({ ..p, state: { ..state, world }, book: { ..p.book, world, terms: { ..p.book.terms, bets: $bets } } })
	}

	visit : FinancialFile.Position, List(U8), List(Chance.Color), U64 -> Try(Search, Str)
	visit = |p, order, colors, budget| {
		# Empty budget contributes the entire utility interval for every player.
		none : Search
		none = { children: [], v: FinanceSearch.vacuous, label: "unresolved", profiles: 0, race_nodes: 0, unresolved: 1 }
		if budget == 0 {
			return Ok(none)
		}
		payoff = |end| FinancialFile.value(p, end)
		match order {
			[] => {
				a = FinanceSearch.ordered_search(p.state, p.cfg.depth, budget, payoff, MemoFinancial)
				Ok({
					children: [], v: a.v,
					label: "race",
					profiles: 1,
					race_nodes: a.stats.visited,
					unresolved: if a.v.lo == a.v.hi {
						0
					} else {
						1
					},
				})
			}
			[who, .. as rest] => {
				player = p.state.world.context.players.get(who.to_u64()) ?? return Err("Invalid betting seat")
				all = Betting.legal(colors.len().to_i64_wrap(), player.cash)
				# Divide the remaining work among all actions. Each unevaluated
				# action retains its interval in the max-n comparison.
				n = all.len()
				if n == 0 {
					return Err("Empty betting action set")
				}
				slice = (budget - 1) // n
				extra = (budget - 1) % n
				var $children = []
				var $nodes = 0.U64
				var $profiles = 0.U64
				var $unknown = 0.U64
				for (i, bet) in all.iter().with_index() {
					allowed = slice + (
						if i < extra {
							1
						} else {
							0
						}
					)
					below = if allowed == 0 {
						none
					} else {
						visit(post(p, who, bet, colors)?, rest, colors, allowed)?
					}
					$children = $children.append({ v: below.v, label: Betting.describe(bet) })
					$nodes = $nodes + below.race_nodes
					$profiles = $profiles + below.profiles
					$unknown = $unknown + below.unresolved
				}
				stub = FinanceSearch.search(p.state, 0, 0, payoff)
				best = FinanceSearch.select($children, who.to_u64(), stub.stats)
				Ok({ children: $children, v: best.v, label: best.action, race_nodes: $nodes, profiles: $profiles, unresolved: $unknown })
			}
		}
	}

	run : Str -> Try(Str, Str)
	run = |input| evaluate(input, False)
	action_table = |input| evaluate(input, True)
	evaluate = |input, table| {
		pieces = input.replace_each("\r\n", "\n").split_on("\n---\n")
		if pieces.len() != 4 {
			return Err("Append a fourth section with the uncommitted betting seats in public decision order")
		}
		p = FinancialFile.parse(Str.join_with(pieces.take_first(3), "\n---\n"))?
		rs = p.state.race
		if rs.phase != Turn or rs.cursor != 0 or rs.round != 0 or !rs.runners.all(|r| r.pos == 0) or rs.galop.unknown.len() != 20 or p.state.deck.unknown.len() != 30 or !p.book.terms.tips.is_empty() {
			return Err("Prebet requires an unstarted final race and fresh shuffled decks")
		}
		tail = SuffixFile.words(pieces.last() ?? "")
		var $order = []
		for word in tail {
			seat = U8.from_str(word) ?? return Err("Invalid betting seat")
			if seat > 2 or $order.contains(seat) or p.book.terms.bets.any(|b| b.seat == seat) {
				return Err("Repeated betting seat or wager already committed")
			}
			$order = $order.append(seat)
		}
		if $order.is_empty() {
			return Err("Missing betting order")
		}
		colors = [Blue, Black, White, Yellow, Red].keep_if(|c| rs.runners.any(|r| r.horse.color == c))
		s = visit(p, $order, colors, p.cfg.nodes)?
		if table {
			who = $order.first() ?? return Err("Missing bettor")
			player = p.state.world.context.players.get(who.to_u64()) ?? return Err("Missing bettor")
			legal = Betting.legal(colors.len().to_i64_wrap(), player.cash)
			seat = who.to_u64()
			rows = legal.map_with_index(|bet, i| {
				b = s.children.get(i).map_ok(|child| child.v) ?? FinanceSearch.vacuous
				labels = bet.chips.map_with_index(|dest, k| {
					col = if dest < 0 { "" } else { Str.inspect(colors.get(dest.to_u64_wrap()) ?? crash "invalid legal chip") }
					if col.is_empty() { "" } else { "${[100.I64,200,500,1000].get(k).ok_or(0).to_str()} kr. on ${col}" }
				}).keep_if(|word| !word.is_empty())
				label = if labels.is_empty() { "Pass" } else { Str.join_with(labels, ", ") }
				{ id: i, label, raw: Betting.describe(bet), lo: FinalSearch.component(b.lo, seat), hi: FinalSearch.component(b.hi, seat), money_known: b.known, money_lo: FinalSearch.component(b.wlo, seat), money_hi: FinalSearch.component(b.whi, seat) }
			})
			return ExactActionTable.json_with_chips({ phase: "bet", race: 10, seat, reference: 0, den: FinanceSearch.grid, money_den: FinanceSearch.grid, work: s.race_nodes, scope: "public-final-betting-and-race", model: "Public sequential bets followed by the financial race continuation" }, rows, legal.map(|bet| bet.chips))
		}
		b = s.v
		status = if b.known and b.lo == b.hi and b.wlo == b.whi {
			"exact-conditional"
		} else {
			"bounded-conditional"
		}
		hue = |c| match c {
			Blue => "blue"
			Black => "black"
			White => "white"
			Yellow => "yellow"
			Red => "red"
		}
		text = Str.join_with(colors.map(|c| "\"${hue(c)}\""), ",")
		Ok("{\"scope\":\"public-final-betting-and-race\",\"status\":\"${status}\",\"root_chips\":\"${s.label}\",\"colors\":[${text}],\"seat_order\":${Str.inspect($order)},\"denominator\":\"${FinanceSearch.grid.to_str()}\",\"win_lower_numerators\":${FinalSearch.json_vec(b.lo)},\"win_upper_numerators\":${FinalSearch.json_vec(b.hi)},\"bet_profiles_expanded\":${s.profiles.to_str()},\"race_nodes\":${s.race_nodes.to_str()},\"unresolved_subtrees\":${s.unresolved.to_str()}}")
	}
}
import engine.FinalSearch
