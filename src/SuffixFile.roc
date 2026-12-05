import engine.Board
import engine.Deck
import engine.HorseData
import engine.Race
import Suffix

SuffixFile := {}.{
	words = |line| line.trim().split_on(" ").keep_if(|s| !s.is_empty())
	cards : Str -> Try(List(U8), Str)
	cards = |line| {
		if line.trim() == "-" {
			return Ok([])
		}
		var $out = []
		for w in words(line) {
			n = U8.from_str(w) ?? return Err("Expected physical card numbers 1 through 20.")
			$out = $out.append(n)
		}
		Ok($out)
	}
	canonical : U8 -> U8
	canonical = |n| match n {
		2 | 3 | 4 | 5 => 1
		13 | 14 => 12
		_ => n
	}

	Config : { state : Race.State, depth : U64, nodes : U64 }
	parse : Str -> Try(Config, Str)
	parse = |input| {
		lines = input.trim().split_on("\n").map(Str.trim).keep_if(|line| !line.is_empty() and !line.starts_with("#"))
		match lines {
			[options, unknown, bottom, .. as horses] => {
				tokens = words(options)
				if tokens.len() != 5 and tokens.len() != 6 {
					return Err("Expected five header fields and optionally an observed galop number")
				}
				(round, cursor, depth, nodes, compress) = match tokens.take_first(5) {
					[a, b, c, d, mode] => {
						r = U64.from_str(a) ?? return Err("Invalid round")
						i = U64.from_str(b) ?? return Err("Invalid slot")
						h = U64.from_str(c) ?? return Err("Invalid depth")
						k = U64.from_str(d) ?? return Err("Invalid node budget")
						if r < 1 or r > 1000000 or i < 1 or i > horses.len() or h > 100 {
							return Err("Round, slot or depth outside supported range")
						}
						if mode != "grouped" and mode != "physical" {
							return Err("Expected grouped or physical")
						}
						(r - 1, i - 1, h, k, mode == "grouped")
					}
					_ => return Err("Expected round slot depth nodes grouped|physical")
				}
				unseen = cards(unknown)?
				queue = cards(bottom)?
				all = unseen.concat(queue).sort()
				if all != [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20] {
					return Err("The unknown prefix and known bottom queue must partition the twenty distinct cards.")
				}
				var $runners = []
				for line in horses {
					match line.split_on("|").map(Str.trim) {
						[name, p, last, jockey] => {
							h = HorseData.find(name) ?? return Err("Unknown horse: ${name}")
							pos = U64.from_str(p) ?? return Err("Invalid field")
							prev = U64.from_str(last) ?? return Err("Invalid previous movement")
							if pos >= Board.goal(h.lane) or prev > pos or (jockey != "0" and jockey != "1") {
								return Err("Invalid runner field, previous movement or jockey")
							}
							$runners = $runners.append({ ..Race.runner(h), pos, last_move: prev, star: jockey == "1" })
						}
						_ => return Err("Each runner line is name|field|last movement|star (0 or 1).")
					}
				}
				initial = Race.start($runners) ?? return Err("Invalid lineup")
				key = |c| if compress {
					canonical(c)
				} else {
					c
				}
				galop : Deck
				galop = { unknown: unseen.map(key).sort(), bottom: queue.map(key), held: [] }
				before = { ..initial, round, cursor, galop }
				state = match tokens.get(5) {
					Err(_) => before
					Ok(card) => {
						n = U8.from_str(card) ?? return Err("Invalid observed galop")
						if !unseen.contains(n) and (!unseen.is_empty() or queue.first() != Ok(n)) {
							return Err("Impossible observed physical card")
						}
						Race.apply_galop(Race.advance(before), key(n)) ?? return Err("No such galop draw at this position")
					}
				}
				Ok({ state, depth, nodes })
			}
			_ => Err("Missing suffix header or decks")
		}
	}
	run : Str -> Try(Str, Str)
	run = |input| {
		config = parse(input)?
		result = Suffix.solve(config.state, config.depth, config.nodes) ?? return Err("Inconsistent exact expansion")
		Ok(Suffix.json(result))
	}
}
