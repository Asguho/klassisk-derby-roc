app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst" }

import pf.OsStr
import pf.Stdout

# A mixed-radix digit stores how many cards of a kind remain (zero included).
Digit : { unit : U64, radix : U64, skip : Bool }

Pool : { key : U64, next_unit : U64, digits : List(Digit) }

empty_pool : Pool
empty_pool = { key: 0, next_unit: 1, digits: [] }

add_group : Pool, U64, Bool -> Pool
add_group = |p, copies, skip| {
	digit = { unit: p.next_unit, radix: copies + 1, skip }
	{ key: p.key + copies * digit.unit, next_unit: digit.unit * digit.radix, digits: p.digits.append(digit) }
}

pool : Str -> Try(Pool, [UnknownPool])
pool = |name| {
	match name {
		"observable" => Ok(add_group(add_group(empty_pool, 17, False), 3, True))
		"physical" => {
			var $p = empty_pool
			for card in (1.U64).to(20) {
				$p = add_group($p, 1, card >= 12 and card <= 14)
			}
			Ok($p)
		}
		"effects" => {
			var $p = add_group(add_group(empty_pool, 5, False), 3, True)
			for _ in (1.U64).to(12) {
				$p = add_group($p, 1, False)
			}
			Ok($p)
		}
		_ => Err(UnknownPool)
	}
}

Stats : { table : Dict(U64, U64), evaluated : U64, reused : U64 }

empty_stats : Stats
empty_stats = { table: Dict.empty(), evaluated: 0, reused: 0 }

# Key alone is sufficient in one root search: the counts removed from the root
# imply both remaining depth and skip count. Each horizon gets a fresh table.
count : List(Digit), U64, U64, U64, Bool, Stats -> (U64, Stats)
count = |digits, key, depth, skips, memo, stats| {
	if memo {
		match stats.table.get(key) {
			Ok(mass) => return (mass, { ..stats, reused: stats.reused + 1 })
			Err(_) => {}
		}
	}
	var $stats = { ..stats, evaluated: stats.evaluated + 1 }
	var $mass = 0
	if depth == 0 {
		if skips == 2 {
			$mass = 1
		}
	} else {
		for digit in digits {
			copies = (key // digit.unit) % digit.radix
			if copies != 0 {
				next_skips = if digit.skip {
					skips + 1
				} else {
					skips
				}
				(branch, updated) = count(digits, key - digit.unit, depth - 1, next_skips, memo, $stats)
				$stats = updated
				$mass = $mass + copies * branch
			}
		}
	}
	if memo {
		$stats = { ..$stats, table: $stats.table.insert(key, $mass) }
	}
	($mass, $stats)
}

denominator : U64 -> U64
denominator = |depth| {
	var $ways = 1
	var $i = 0
	while $i < depth {
		$ways = $ways * (20 - $i)
		$i = $i + 1
	}
	$ways
}

main! : List(OsStr) => Try({}, _)
main! = |args| match args {
	[representation, caching, depth_arg] => {
		p = pool(OsStr.display(representation))?
		memo = match OsStr.display(caching) {
			"memo" => True
			"tree" => False
			_ => return Err(UnknownMode)
		}
		depth = U64.from_str(OsStr.display(depth_arg))?
		if depth > 20 {
			return Err(OutOfRange)
		}
		(successes, stats) = count(p.digits, p.key, depth, 0, memo, empty_stats)
		Stdout.line!("${successes.to_str()},${denominator(depth).to_str()},${stats.evaluated.to_str()},${stats.reused.to_str()}")?
		Ok({})
	}
	_ => Err(ExpectedRepresentationModeDepth)
}

expect {
	["physical", "effects", "observable"].all(
		|kind| {
			p = pool(kind).ok_or(empty_pool)
			[False, True].all(
				|caching| {
					(mass, _) = count(p.digits, p.key, 3, 0, caching, empty_stats)
					mass == 306 and denominator(3) == 6840
				},
			)
		},
	)
}

expect denominator(20) == 2_432_902_008_176_640_000
