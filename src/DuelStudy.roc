import engine.Deck
import engine.HorseData
import engine.Matchups
import engine.Race
import TrackDP

DuelStudy := {}.{
	grid : Str, Str -> Try(Race.State, Str)
	grid = |name0, name1| {
		a = HorseData.find(name0) ?? return Err("Unknown first horse")
		b = HorseData.find(name1) ?? return Err("Unknown second horse")
		Race.start([Race.runner(a), Race.runner(b)]).map_err(|_| "Two distinct horses required")
	}

	# The conditional physical multiplicity of each observed canonical prefix
	# accounts for exchangeable copies drawn so far. At most 20 unknown draws.
	posterior : Race.State, List(U8) -> Try({ state : Race.State, multiplicity : U64 }, Str)
	posterior = |base, prefix| {
		if prefix.len() > 20 {
			return Err("Maximum prefix length is 20")
		}
		var $s = TrackDP.project(base)
		var $mult = 1.U64
		for id in prefix {
			d = $s.galop
			o = Deck.outcomes(d).find_first(|edge| edge.card == id) ?? return Err("Invalid prefix card")
			child = Race.apply_galop($s, id) ?? return Err("Prefix continues beyond race termination")
			$s = TrackDP.project(child)
			$mult = $mult * o.weight
		}
		Ok({ state: $s, multiplicity: $mult })
	}

	# First line: draw horizon and retained width. Two ordered horse names follow.
	# The optional last line is an observed sequence of canonical Galop IDs.
	run : Str -> Try(Str, Str)
	run = |contents| {
		lines = contents.trim().split_on("\n").map(Str.trim).keep_if(|x| !x.is_empty() and !x.starts_with("#"))
		(options, name0, name1, prefix_text) = match lines {
			[o, a, b] => (o, a, b, "")
			[o, a, b, p] => (o, a, b, p)
			_ => return Err("Expected HORIZON WIDTH, two names, then optional Galop prefix")
		}
		match Matchups.words(options) {
			["sample", a, b] => {
				if !prefix_text.is_empty() {
					return Err("Samples require starting grid")
				}
				seed = U64.from_str(a) ?? return Err("Invalid seed")
				n = U64.from_str(b) ?? return Err("Invalid count")
				if n == 0 {
					return Err("Positive count required")
				}
				rs = grid(name0, name1)?
				observed = sample({ ..rs, galop: Deck.shuffled(Matchups.physical(20)) }, seed, n)
				return Ok("{\"status\":\"sampled\",\"order\":[\"${name0}\",\"${name1}\"],\"seed\":${seed.to_str()},\"n\":${n.to_str()},\"wins\":[${observed.wins0.to_str()},${observed.wins1.to_str()}],\"abandoned\":${observed.abandoned.to_str()},\"censored\":${observed.censored.to_str()}}")
			}
			_ => {}
		}
		tokens = Matchups.words(options)
		(detailed, profile) = match tokens {
			[_, _, "joint", name] => (True, name)
			[_, _, "joint"] => (True, "base")
			[_, _, name] => (False, name)
			[_, _] => (False, "base")
			_ => return Err("Expected HORIZON WIDTH [joint] [PROFILE]")
		}
		rules = Matchups.rules_for(profile)?
		(depth, width) = match tokens.take_first(2) {
			[h, w] => {
				d = U64.from_str(h) ?? return Err("Invalid horizon")
				n = U64.from_str(w) ?? return Err("Invalid width")
				if d > 100 or n == 0 {
					return Err("Require horizon at most 100 and positive width")
				}
				(d, n)
			}
			_ => return Err("Expected HORIZON WIDTH")
		}
		var $prefix = []
		for x in Matchups.words(prefix_text) {
			$prefix = $prefix.append(U8.from_str(x) ?? return Err("Invalid Galop card"))
		}
		base = grid(name0, name1)?
		child = posterior({ ..base, rules }, $prefix)?
		s = child.state
		branch = if s.phase == Won or s.phase == Abandoned {
			[]
		} else {
			Deck.outcomes(s.galop).map(|o| o.card)
		}
		result = TrackDP.solve_detail(s, depth, width, Prefix, detailed)
		status = if result.unknown == 0 {
			"exact-conditional"
		} else {
			"bounded-conditional"
		}
		c = result.counts
		joint = Str.join_with(result.joint.to_list().map(|(k, n)| "{\"outcome\":${k},\"mass\":\"${n.to_str()}\"}"), ",")
		scope = if detailed {
			"solvent-two-runner-joint-track"
		} else {
			"solvent-two-runner-winner-only"
		}
		Ok("{\"status\":\"${status}\",\"scope\":\"${scope}\",\"profile\":\"${profile}\",\"joint\":[${joint}],\"order\":[\"${name0}\",\"${name1}\"],\"prefix\":${Str.inspect($prefix)},\"next\":${Str.inspect(branch)},\"multiplicity\":${child.multiplicity.to_str()},\"units\":\"${result.units.to_str()}\",\"won\":[\"${result.wins.p0.to_str()}\",\"${result.wins.p1.to_str()}\"],\"upper\":[\"${result.upper.p0.to_str()}\",\"${result.upper.p1.to_str()}\"],\"abandoned\":\"${result.wins.abandoned.to_str()}\",\"unresolved\":\"${result.unknown.to_str()}\",\"arcs\":${c.arcs.to_str()},\"merges\":${c.merges.to_str()},\"dropped_cells\":${c.dropped.to_str()},\"peak_layer\":${c.peak.to_str()}}")
	}

	sample : Race.State, U64, U64 -> { wins0 : U64, wins1 : U64, abandoned : U64, censored : U64 }
	sample = |s, seed, count| {
		var $out = { wins0: 0, wins1: 0, abandoned: 0, censored: 0 }
		for i in (0.U64).until(count) {
			r = Matchups.one(s, Deck.shuffled(Matchups.physical(30)), Matchups.race_seed(seed, i), False)
			if r.censored {
				$out = { ..$out, censored: $out.censored + 1 }
			}
			else if r.end.phase == Abandoned {
				$out = { ..$out, abandoned: $out.abandoned + 1 }
			}
			else if r.end.cursor == 0 {
				$out = { ..$out, wins0: $out.wins0 + 1 }
			}
			else {
				$out = { ..$out, wins1: $out.wins1 + 1 }
			}
		}
		$out
	}

	expect {
		s = grid("Figaro", "Tristan") ?? crash "Invalid fixture"
		x = posterior(s, []) ?? crash "Invalid prefix"
		f = Race.current(x.state)
		f.horse.name == "Figaro" and f.pos == 12 and x.state.phase == Blue(Field)
	}
	expect {
		s = grid("Tristan", "Figaro") ?? crash "Invalid fixture"
		x = posterior(s, [1]) ?? crash "Invalid prefix"
		x.multiplicity == 5 and x.state.galop.unknown.len() == 19
	}
	expect grid("Figaro", "Figaro").is_err()
}
