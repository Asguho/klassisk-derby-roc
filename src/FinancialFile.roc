import FinanceActionTable
import engine.Chance
import engine.Deck
import FinalFile
import engine.FinanceSearch
import engine.FinancialReplay
import engine.Matchups
import engine.Race
import engine.RaceFinance
import engine.Scoring
import SuffixFile

FinancialFile := {}.{
	Position : { cfg : SuffixFile.Config, book : FinalFile.Book, state : RaceFinance.State, sampling : List(Str) }
	parse : Str -> Try(Position, Str)
	parse = |input| {
		(a, b, c) = match input.replace_each("\r\n", "\n").split_on("\n---\n") {
			[field_a, field_b, field_c] => (field_a, field_b, field_c)
			_ => return Err("Expected race, finance and chance sections separated by ---")
		}
		cfg = SuffixFile.parse(a)?
		book = FinalFile.book(cfg.state, b)?
		red = c.trim().split_on("\n").map(Str.trim).keep_if(|line| !line.is_empty() and !line.starts_with("#"))
		(unseen, bottom, sampling) = match red {
			[field_unseen, field_bottom, .. as field_sampling] => (field_unseen, field_bottom, field_sampling)
			_ => return Err("Expected unknown chance cards and ordered bottom queue")
		}
		u = SuffixFile.cards(unseen)?
		q = SuffixFile.cards(bottom)?
		tip_card = |clr| match clr {
			Blue => 20.U8
			Black => 21
			White => 22
			Yellow => 23
			Red => 24
		}
		used = book.terms.tips.map(|t| tip_card(t.color))
		if u.concat(q).concat(used).sort() != Matchups.physical(30) {
			return Err("Chance prefix, queue and outstanding tips must partition cards 1 through 30")
		}
		deck : Deck
		deck = { unknown: u.map(Chance.canonical_card).sort(), bottom: q.map(Chance.canonical_card), held: used.sort() }
		held = book.terms.tips.map(|t| Tip(tip_card(t.color), t.seat, t.color))
		blue = cfg.state.galop
		galop : Deck
		galop = { unknown: blue.unknown.map(SuffixFile.canonical).sort(), bottom: blue.bottom.map(SuffixFile.canonical), held: blue.held.map(SuffixFile.canonical).sort() }
		# The optional observed blue card in the input can produce an immediate
		# financial event. Initialize before that draw, then use RaceFinance to post it.
		header = a.split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		option = header.first() ?? return Err("Missing header")
		opt = SuffixFile.words(option)
		pre = if opt.len() == 6 {
			restored = Str.join_with([Str.join_with(opt.take_first(5), " ")].concat(header.drop_first(1)), "\n")
			SuffixFile.parse(restored)?
		} else {
			cfg
		}
		g = pre.state.galop
		correct : Deck
		correct = if opt.len() == 6 {
			{ unknown: g.unknown.map(SuffixFile.canonical).sort(), bottom: g.bottom.map(SuffixFile.canonical), held: g.held.map(SuffixFile.canonical).sort() }
		} else {
			galop
		}
		race = { ..pre.state, galop: correct }
		state : RaceFinance.State
		state = { race, world: book.world, deck, held, pending: Idle, rules: { chance: { global_invoices: AbsoluteSeats, claim_payer: BankOnCard, agency_tie: DrawerChoice }, lameness: BankPaysClaim } }
		observed = match opt.get(5) {
			Ok(s) => RaceFinance.apply_card(RaceFinance.advance(state), U8.from_str(s) ?? return Err("Invalid observation")) ?? return Err("Impossible financial observation")
			Err(_) => state
		}
		Ok({ cfg, book, state: observed, sampling })
	}

	value : Position, RaceFinance.State -> Try(Scoring.Score, Str)
	value = |position, s| {
		# The engine already posted each escrow in finish_tips.
		FinalFile.finish_world(s.world, { ..position.book.terms, tips: [] }, s.race)
	}

	observed_score : Position, RaceFinance.State -> Try(Scoring.Score, Str)
	observed_score = |position, s| {
		end = FinanceSearch.close_tips(s)?
		value(position, end)
	}

	action_table : Str -> Try(Str, Str)
	action_table = |text| {
		p = parse(text)?
		FinanceActionTable.run(p.state, p.cfg.depth, p.cfg.nodes, |s| value(p, s), False, "financial-final-race")
	}
	run : Str -> Try(Str, Str)
	run = |input| {
		p = parse(input)?
		Ok(FinanceSearch.json(FinanceSearch.ordered_search(p.state, p.cfg.depth, p.cfg.nodes, |end| value(p, end), MemoFinancial)))
	}
	sample : Str -> Try(Str, Str)
	sample = |input| {
		p = parse(input)?
		line = match p.sampling {
			[field_line] => field_line
			_ => return Err("Add a final sampling row: seed count event-budget policy0 policy1 policy2")
		}
		(s, n, lim, p0, p1, p2) = match SuffixFile.words(line) {
			[field_s, field_n, field_lim, field_p0, field_p1, field_p2] => (field_s, field_n, field_lim, field_p0, field_p1, field_p2)
			_ => return Err("Invalid sampling row")
		}
		seed = U64.from_str(s) ?? return Err("Invalid seed")
		count = U64.from_str(n) ?? return Err("Invalid count")
		budget = U64.from_str(lim) ?? return Err("Invalid event budget")
		if count < 1 or count > 1000000000 {
			return Err("Expected 1..1000000000 trials")
		}
		var $policies = []
		for word in [p0, p1, p2] {
			v = match word {
				"cash" => PreserveCash
				"shares" => SeekShares
				"first" => FirstLegal
				_ => return Err("Expected policy cash, shares or first")
			}
			$policies = $policies.append(v)
		}
		var $tally = FinancialReplay.zero
		for i in (0.U64).until(count) {
			draw = FinancialReplay.run(p.state, Matchups.mix(seed.plus_wrap(i)), budget, $policies)?
			v = match draw.status {
				RaceWon | AllOut => match observed_score(p, draw.state) {
					Ok(score) => Utility(score.utility_sixths)
					Err(_) => Unresolved
				}
				_ => Unresolved
			}
			$tally = FinancialReplay.observe($tally, v)?
		}
		intervals = FinancialReplay.intervals95($tally)?
		text = Str.join_with(intervals.map(|i| "[${i.lo.to_str()},${i.hi.to_str()}]"), ",")
		Ok("{\"status\":\"sampled-fixed-policies\",\"trials\":${count.to_str()},\"frontier\":${$tally.frontier.to_str()},\"resolved_utility_sixths\":[${$tally.sums.p0.to_str()},${$tally.sums.p1.to_str()},${$tally.sums.p2.to_str()}],\"simultaneous_95pct_intervals\":[${text}]}")
	}
}
