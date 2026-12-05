app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.OsStr
import pf.Path
import pf.Stdout

# Each numerical input is the sum of win utilities in sixths; a missing
# history can contribute between 0 and 6 to any one seat.
Cell : { u : List(I64), unknown : I64 }

Reply : { low : List(I64), high : List(I64) }

count = 4.U64

grid = 4.I64

at = |xs, i| xs.get(i) ?? crash "validated table"

number = |s| I64.from_str(s).map_err(|_| "expected integer")

read_cell : Str -> Try(Cell, Str)
read_cell = |s| match s.split_on(" ") {
	[a, b, c, f] => Ok({ u: [number(a)?, number(b)?, number(c)?], unknown: number(f)? })
	_ => Err("expected 3 utility sums and a missing count")
}

mixtures = || {
	var $result = []
	for a in (0.I64).to(grid) {
		for b in (0.I64).to(grid - a) {
			for c in (0.I64).to(grid - a - b) {
				$result = $result.append([a, b, c, grid - a - b - c])
			}
		}
	}
	$result
}

# Rotate the indices of two opposing choices while preserving physical seat.
pure_responses : List(Cell), U64, List(I64), List(I64) -> Reply
pure_responses = |cells, seat, next, last| {
	var $low = []
	var $high = []
	for own in (0.U64).until(count) {
		var $lo = 0.I64
		var $hi = 0.I64
		for b in (0.U64).until(count) {
			for c in (0.U64).until(count) {
				slot = match seat {
					0 => own * 16 + b * 4 + c
					1 => c * 16 + own * 4 + b
					_ => b * 16 + c * 4 + own
				}
				row = at(cells, slot)
				weight = at(next, b) * at(last, c)
				u = at(row.u, seat)
				$lo = $lo + weight * u
				$hi = $hi + weight * (u + row.unknown * 6)
			}
		}
		$low = $low.append($lo)
		$high = $high.append($hi)
	}
	{ low: $low, high: $high }
}

# Denominator is 6 * number of deals * grid^3. For a deviation to
# policy j the portion that already plays j cancels, even at a frontier.
regret = |replies, own| {
	var $mixed_low = 0.I64
	for i in (0.U64).until(count) {
		$mixed_low = $mixed_low + at(own, i) * at(replies.low, i)
	}
	var $max = 0.I64
	for i in (0.U64).until(count) {
		share = at(own, i)
		gain = (grid - share) * at(replies.high, i) + share * at(replies.low, i) - $mixed_low
		$max = $max.max(gain)
	}
	$max
}

fit : List(Cell) -> Try(Str, Str)
fit = |cells| {
	if cells.len() != 64 {
		return Err("expected all 64 ordered profiles")
	}
	first = at(cells, 0)
	total = first.u.fold(0.I64, |p, x| p + x) + 6 * first.unknown
	if total <= 0 or total % 6 != 0 or total > 6000000 or !cells.all(|r| r.unknown >= 0 and r.u.all(|x| x >= 0) and r.u.fold(0.I64, |p, x| p + x) + 6 * r.unknown == total) {
		return Err("invalid mass")
	}
	mixes = mixtures()
	n = mixes.len()
	cache = [0.U64, 1, 2].map(|s| mixes.map(|b| mixes.map(|c| pure_responses(cells, s, b, c))))
	size = |x| x.count_if(|v| v != 0)
	var $best = total * grid * grid * grid + 1
	var $support = 13.U64
	var $choice = [0.U64, 0, 0]
	var $exact = 0.U64
	for a in (0.U64).until(n) {
		for b in (0.U64).until(n) {
			for c in (0.U64).until(n) {
				ids = [a, b, c]
				var $epsilon = 0.I64
				for seat in (0.U64).until(3) {
					next = at(ids, (seat + 1) % 3)
					last = at(ids, (seat + 2) % 3)
					replies = at(at(at(cache, seat), next), last)
					$epsilon = $epsilon.max(regret(replies, at(mixes, at(ids, seat))))
				}
				if $epsilon == 0 {
					$exact = $exact + 1
				}
				support = size(at(mixes, a)) + size(at(mixes, b)) + size(at(mixes, c))
				if $epsilon < $best or ($epsilon == $best and support < $support) {
					$best = $epsilon
					$choice = ids
					$support = support
				}
			}
		}
	}
	Ok(Json.to_str({ weights: $choice.map(|id| at(mixes, id)), grid, scored: n * n * n, zero_primary_regret: $exact, upper_regret: $best, denominator: total * grid * grid * grid }))
}

main! = |args| match args {
	[p] => {
		raw = Path.from_os_str(p).read_utf8!()?
		var $rows = []
		for s in raw.trim().split_on("\n") {
			$rows = $rows.append(read_cell(s) ?? return Err(InvalidPayoff))
		}
		result = fit($rows) ?? return Err(InvalidTable)
		Stdout.line!(result)
	}
	_ => Err(ExpectedPayoffFile)
}

expect mixtures().len() == 35
expect regret({ low: [6, 8, 3, 6], high: [7, 8, 3, 6] }, [0, 4, 0, 0]) == 0
expect regret({ low: [6, 8, 3, 6], high: [7, 8, 3, 6] }, [2, 2, 0, 0]) == 4
