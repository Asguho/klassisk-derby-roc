app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst" }

import pf.OsStr
import pf.Stdout

fields : List(U8)
fields = [2, 6, 12, 17, 22, 27]

# Probe every integer 0 through 31, including misses, in a reproducible order.
count_hits : U64, (U8 -> Bool) -> U64
count_hits = |iterations, contains| {
	var $i = 0
	var $field = 0.U8
	var $hits = 0
	while $i < iterations {
		$field = ($field + 13) % 32
		if contains($field) {
			$hits = $hits + 1
		}
		$i = $i + 1
	}
	$hits
}

probe : Str, U64 -> Try(U64, [UnknownMode])
probe = |mode, n| match mode {
	"list" => Ok(count_hits(n, |field| fields.contains(field)))
	"dense" => {
		table = List.repeat(Bool.False, 32)
		indexed = fields.fold(table, |acc, field| acc.set(field.to_u64(), Bool.True).ok_or(acc))
		Ok(count_hits(n, |field| indexed.get(field.to_u64()).ok_or(Bool.False)))
	}
	"set" => {
		indexed = Set.from_list(fields)
		Ok(count_hits(n, |field| indexed.contains(field)))
	}
	"mask" => {
		mask = fields.fold(0.U64, |acc, field| U64.bitwise_or(acc, U64.shl_wrap(1, field)))
		Ok(count_hits(n, |field| U64.bitwise_and(U64.shr_zf_wrap(mask, field), 1) == 1))
	}
	_ => Err(UnknownMode)
}

main! : List(OsStr) => Try({}, _)
main! = |args| match args {
	[mode, repetitions] => {
		n = U64.from_str(OsStr.display(repetitions))?
		hits = probe(OsStr.display(mode), n)?
		Stdout.line!(hits.to_str())?
		Ok({})
	}
	_ => Err(ExpectedModeAndIterations)
}

expect ["list", "dense", "set", "mask"].all(|mode| probe(mode, 64) == Ok(12))
