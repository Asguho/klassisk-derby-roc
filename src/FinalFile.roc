import ExactActionTable
import engine.Chance
import engine.FinalSearch
import engine.FinancialRaceEnd
import engine.HorseData
import engine.Ledger
import engine.Market
import engine.Race
import engine.Scoring
import SuffixFile
import engine.TournamentSettlement
import WinReachability

FinalFile := {}.{
	color : Str -> Try(Chance.Color, Str)
	color = |word| match word {
		"blue" => Ok(Blue)
		"white" => Ok(White)
		"black" => Ok(Black)
		"yellow" => Ok(Yellow)
		"red" => Ok(Red)
		_ => Err("Invalid betting color")
	}
	integer = |s| I64.from_str(s).map_err(|_| "Expected an integer")
	owners : List(Str) -> Try(List(Chance.Account), Str)
	owners = |tokens| {
		var $out = []
		for token in tokens {
			owner = match token {
				"-" => Bank
				"0" => Player(0)
				"1" => Player(1)
				"2" => Player(2)
				_ => return Err("Expected owner 0, 1, 2 or - for bank")
			}
			$out = $out.append(owner)
		}
		Ok($out)
	}

	Book : { world : Market.World, terms : FinancialRaceEnd.Terms }
	book : Race.State, Str -> Try(Book, Str)
	book = |race, section| {
		if race.runners.len() != 3 {
			return Err("Finale currently takes one runner for each of three seats")
		}
		lines = section.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		var $src = Market.opening({ horses: [0, 1, 2], first: 0 }, 0) ?? return Err("Failed to create inventory")
		var $ctx = { ..$src.context, race: 10, horses: $src.context.horses.map(|h| { ..h, owner: Bank }) }
		var $bets = []
		var $colors = []
		var $seen = []
		var $seats = 0.U64
		var $pot_given = False
		var $bonds = [Bank, Bank]
		var $companies = False
		var $bonds_given = False
		var $jockeys = []
		var $tips = []
		for row in lines {
			match SuffixFile.words(row) {
				["toto", p, .. as rest] => {
					if $pot_given {
						return Err("Duplicate Toto row")
					}
					$pot_given = True
					$ctx = { ..$ctx, pot: integer(p)? }
					for t in rest {
						c = color(t)?
						if $colors.contains(c) {
							return Err("Duplicate Toto color")
						}
						$colors = $colors.append(c)
					}
				}
				["seat", cash, debt, shares, insured, wins_text, m1, m2, m3, m4] => {
					if $seats >= 3 or (insured != "0" and insured != "1") {
						return Err("Invalid player row")
					}
					p = $seats.to_u8_wrap()
					player = { eliminated: False, cash: integer(cash)?, debt: integer(debt)?, shares: integer(shares)?, insured: insured == "1" }
					runner = race.runners.get($seats) ?? return Err("Missing player runner")
					id = HorseData.all.find_first_index(|h| h.name == runner.horse.name) ?? return Err("Unknown runner")
					wins = U64.from_str(wins_text) ?? return Err("Invalid win count")
					entry = $ctx.horses.get(id) ?? return Err("Unknown horse id")
					prior = WinReachability.layers(entry.age.to_i64()).get(9) ?? return Err("Invalid age")
					if wins == 0 or !prior.contains(wins.to_i64_wrap()) {
						return Err("Runner is ineligible for the Derby")
					}
					value = HorseData.value(runner.horse, wins) ?? return Err("Missing horse valuation")
					$ctx = { ..$ctx, players: $ctx.players.set($seats, player).ok_or($ctx.players), horses: $ctx.horses.set(id, { ..entry, value: value.to_i64_wrap(), buy_price: value.to_i64_wrap(), owner: Player(p), in_race: True }).ok_or($ctx.horses) }
					$src = { ..$src, wins: $src.wins.set(id, { id: id.to_u8_wrap(), wins }).ok_or($src.wins) }
					if runner.star {
						$jockeys = $jockeys.append(Player(p))
					}
					for (chip, t) in [(100, m1), (200, m2), (500, m3), (1000, m4)] {
						if t != "-" {
							c = color(t)?
							if !race.runners.any(|r| r.horse.color == c) {
								return Err("Bet on an absent color")
							}
							$bets = $bets.append({ seat: p, color: c, amount: chip })
						}
					}
					$seats = $seats + 1
				}
				["companies", .. as tokens] => {
					if $companies {
						return Err("Duplicate companies row")
					}
					$companies = True
					who = owners(tokens)?
					match who {
						[jockey, stable, insurer, trainer, lender, agency] => {
							$ctx = { ..$ctx, companies: { jockey, stable, insurer, trainer, lender, agency } }
						}
						_ => return Err("Expected six company owners")
					}
				}
				["bonds", .. as tokens] => {
					if $bonds_given {
						return Err("Duplicate bonds row")
					}
					$bonds_given = True
					$bonds = owners(tokens)?
					if $bonds.len() != 2 {
						return Err("Expected small and large bond owners")
					}
				}
				["reserve", id_txt, owner_txt, wins_txt] => {
					id = U64.from_str(id_txt) ?? return Err("Invalid reserve horse")
					card = HorseData.all.get(id) ?? return Err("No such horse")
					if $seen.contains(id) or race.runners.any(|r| r.horse.name == card.name) {
						return Err("Duplicate reserve horse")
					}
					$seen = $seen.append(id)
					accounts = owners([owner_txt])?
					o = accounts.first() ?? return Err("Invalid reserve owner")
					w = U64.from_str(wins_txt) ?? return Err("Invalid win count")
					h = $ctx.horses.get(id) ?? return Err("Missing horse")
					prior = WinReachability.layers(h.age.to_i64()).get(9) ?? return Err("Invalid age")
					if !prior.contains(w.to_i64_wrap()) {
						return Err("Reserve win count exceeds the programme maximum")
					}
					v = HorseData.value(card, w) ?? return Err("Missing horse value")
					$ctx = { ..$ctx, horses: $ctx.horses.set(id, { ..h, owner: o, value: v.to_i64_wrap(), buy_price: v.to_i64_wrap() }).ok_or($ctx.horses) }
					$src = { ..$src, wins: $src.wins.set(id, { id: id.to_u8_wrap(), wins: w }).ok_or($src.wins) }
				}
				["tip", seat_text, clr] => {
					seat = U8.from_str(seat_text) ?? return Err("Invalid tip seat")
					c = color(clr)?
					if seat > 2 or !race.runners.any(|r| r.horse.color == c) or $tips.any(|t| t.color == c) {
						return Err("Invalid outstanding tip")
					}
					$tips = $tips.append({ seat, color: c })
				}
				_ => return Err("Unknown financial row")
			}
		}
		if $seats != 3 or !$pot_given or $src.wins.map(|r| r.wins).sum() > 9 {
			return Err("Invalid seats, Toto or prior wins")
		}
		if !Chance.validate($ctx) {
			return Err("Invalid financial state")
		}
		for p in Chance.seats {
			if $ctx.companies.lender == Player(p) and ($ctx.players.get(p.to_u64()).map_ok(|x| x.debt) != Ok(0)) {
				return Err("Private banker has debt")
			}
		}
		jocks = $jockeys.concat(List.repeat(Bank, 5 - $jockeys.len()))
		world = Market.from_context($ctx, $src.wins, $bonds, jocks) ?? return Err("Inconsistent market")
		Ok({ world, terms: { bets: $bets, toto_colors: $colors, odds: 0, tips: $tips, jockey_rule: ServicePaidByBank, abandoned: InterestAndCoupons } })
	}

	payoff : Book, Race.State -> Try(Scoring.Score, Str)
	payoff = |b, s| {
		var $w = b.world
		# With no intervening red draw, lameness only introduces the specified claim.
		# Bank-funded insurance here never creates a payment due from another stable.
		for runner in s.runners.keep_if(|r| r.status == Lame) {
			id = HorseData.all.find_first_index(|h| h.name == runner.horse.name) ?? return Err("Missing lame horse")
			h = $w.context.horses.get(id) ?? return Err("Missing title")
			p = match h.owner {
				Player(seat) => seat
				_ => return Err("No racing owner")
			}
			owner = $w.context.players.get(p.to_u64()) ?? return Err("Missing insured stable")
			payments = if owner.insured {
				Ledger.claim(Lameness, p, $w.context.companies.insurer, BankPaysClaim) ?? return Err("Bad claim")
			} else {
				[]
			}
			amendment = { ..Ledger.amendment(payments), titles: [{ id: h.id, owner: Bank }] }
			changed = Chance.settle($w.context, amendment) ?? return Err("Lameness liability")
			$w = { ..$w, context: changed.state, bank_delta: $w.bank_delta + changed.bank_delta }
		}
		finish_world($w, b.terms, s)
	}

	finish_world : Market.World, FinancialRaceEnd.Terms, Race.State -> Try(Scoring.Score, Str)
	finish_world = |w, terms, s| {
		q = TournamentSettlement.quote(s, Strict)?
		bill = FinancialRaceEnd.prepare(w, s, { ..terms, odds: q.odds }) ?? return Err("Invalid final settlement")
		progress = FinancialRaceEnd.resume(bill) ?? return Err("Failed payment")
		TournamentSettlement.liquidate(progress, 10000).map_ok(|result| result.score)
	}
	action_table : Str -> Try(Str, Str)
	action_table = |input| {
		(header, finance) = match input.replace_each("\r\n", "\n").split_on("\n---\n") {
			[h, f] => (h, f)
			_ => return Err("Separate the race suffix and financial state with a line containing ---")
		}
		cfg = SuffixFile.parse(header)?
		b = book(cfg.state, finance)?
		scope = "galop-final-race"
		runners = Race.active(cfg.state)
		if cfg.state.phase == Turn and !runners.is_empty() and runners.all(|r| r.waiting != Free) {
			return Ok(ExactActionTable.no_decision(scope, "forced-wait-cycle", 10))
		}
		event = Race.advance(cfg.state)
		match event.phase {
			DecideFall(_) => {}
			Won | Abandoned => return Ok(ExactActionTable.no_decision(scope, "terminal", 10))
			_ => return Ok(ExactActionTable.no_decision(scope, "card-draw", 10))
		}
		unit = FinalSearch.denominator(event)
		var $left = if cfg.nodes > 0 {
			cfg.nodes - 1
		} else {
			0
		}
		var $rows = []
		for ignore in [False, True] {
			id = $rows.len()
			child = Race.decide_fall(event, ignore) ?? return Err("Invalid jockey action")
			allowance = $left // (2 - id)
			result = FinalSearch.visit(child, cfg.depth, allowance, unit, |s| payoff(b, s))
			$left = $left - result.visited
			v = result.bounds
			wealth = FinalSearch.component(v.wealth, event.cursor)
			$rows = $rows.append({
				id,
				label: if ignore {
					"Use the star jockey to ignore the fall"
				} else {
					"Accept the fall"
				},
				raw: if ignore {
					"ignore-fall"
				} else {
					"accept-fall"
				},
				lo: FinalSearch.component(v.lo, event.cursor),
				hi: FinalSearch.component(v.hi, event.cursor),
				money_known: v.exact,
				money_lo: wealth,
				money_hi: wealth,
			})
		}
		ExactActionTable.json({ scope, phase: "galop-jockey", model: "public-sequential-backward-induction", race: 10, seat: event.cursor, reference: 0, den: 6 * unit, money_den: 6 * unit, work: cfg.nodes - $left }, $rows)
	}
	run : Str -> Try(Str, Str)
	run = |input| match input.replace_each("\r\n", "\n").split_on("\n---\n") {
		[header, finance] => {
			cfg = SuffixFile.parse(header)?
			b = book(cfg.state, finance)?
			Ok(FinalSearch.report(cfg.state, cfg.depth, cfg.nodes, |s| payoff(b, s)))
		}
		_ => Err("Separate the race suffix and financial state with a line containing ---")
	}
}
