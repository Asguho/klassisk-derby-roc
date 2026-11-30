# Exact nonnegative integers for counts of shuffled-deck permutations.
# Little-endian base 10^9. Multipliers and divisors fit in U32.
Weight :: [Digits(List(U64))].{
	base : U64
	base = 1000000000
	one : Weight
	one = Digits([1])
	zero : Weight
	zero = Digits([])

	times : Weight, U32 -> Weight
	times = |Digits(digits), m| {
		if m == 0 {
			return zero
		}
		var $out = []
		var $carry = 0.U64
		for digit in digits {
			n = digit * m.to_u64() + $carry
			$out = $out.append(n % base)
			$carry = n // base
		}
		while $carry != 0 {
			$out = $out.append($carry % base)
			$carry = $carry // base
		}
		Digits($out)
	}

	times64 : Weight, U64 -> Weight
	times64 = |w, n| {
		upper = times(w, n.shr_zf_wrap(32).to_u32_wrap())
		plus(times(times(upper, 65536), 65536), times(w, n.to_u32_wrap()))
	}

	order : Weight, Weight -> [Less, Equal, Greater]
	order = |Digits(a), Digits(b)| {
		if a.len() < b.len() {
			return Less
		}
		if a.len() > b.len() {
			return Greater
		}
		for (i, digit) in a.rev().iter().with_index() {
			other = b.get(b.len() - 1 - i) ?? crash "limb index"
			if digit < other {
				return Less
			}
			if digit > other {
				return Greater
			}
		}
		Equal
	}

	plus : Weight, Weight -> Weight
	plus = |Digits(a), Digits(b)| {
		var $out = []
		var $carry = 0.U64
		var $i = 0.U64
		while $i < a.len().max(b.len()) {
			n = (a.get($i) ?? 0) + (b.get($i) ?? 0) + $carry
			$out = $out.append(n % base)
			$carry = n // base
			$i = $i + 1
		}
		if $carry == 0 {
			Digits($out)
		} else {
			Digits($out.append($carry))
		}
	}

	minus : Weight, Weight -> Try(Weight, [Negative])
	minus = |Digits(a), Digits(b)| {
		var $digits = []
		var $borrow = 0.U64
		var $i = 0.U64
		while $i < a.len().max(b.len()) {
			left = a.get($i) ?? 0
			right = (b.get($i) ?? 0) + $borrow
			if left >= right {
				$digits = $digits.append(left - right)
				$borrow = 0
			} else {
				$digits = $digits.append(left + base - right)
				$borrow = 1
			}
			$i = $i + 1
		}
		if $borrow > 0 {
			return Err(Negative)
		}
		var $len = $digits.len()
		while $len > 0 and $digits.get($len - 1) == Ok(0) {
			$len = $len - 1
		}
		Ok(Digits($digits.take_first($len)))
	}

	div_exact : Weight, U32 -> Try(Weight, [NonIntegral])
	div_exact = |Digits(digits), d| {
		if d == 0 {
			return Err(NonIntegral)
		}
		var $carry = 0.U64
		var $out = []
		for digit in digits.rev() {
			n = $carry * base + digit
			q = n // d.to_u64()
			if q != 0 or !$out.is_empty() {
				$out = $out.append(q)
			}
			$carry = n % d.to_u64()
		}
		if $carry == 0 {
			Ok(Digits($out.rev()))
		} else {
			Err(NonIntegral)
		}
	}

	factorial_times : Weight, U32 -> Weight
	factorial_times = |w, n| {
		var $i = 1.U32
		var $w = w
		while $i < n {
			$i = $i + 1
			$w = times($w, $i)
		}
		$w
	}

	decimal : Weight -> Str
	decimal = |Digits(digits)| match digits.rev() {
		[] => "0"
		[head, .. as tail] => {
			tail.fold(
				head.to_str(),
				|out, d| {
					text = d.to_str()
					out.concat("0".repeat(9 - text.to_utf8().len())).concat(text)
				},
			)
		}
	}
}
expect Weight.decimal(Weight.factorial_times(Weight.one, 30)) == "265252859812191058636308480000000"
expect Weight.decimal(Weight.factorial_times(Weight.factorial_times(Weight.one, 20), 30)) == "645334215311676394593146071296945369907200000000000"
expect Weight.decimal(Weight.plus(Weight.times(Weight.one, 999999999), Weight.one)) == "1000000000"
expect Weight.div_exact(Weight.one, 2).is_err()
expect Weight.div_exact(Weight.factorial_times(Weight.one, 30), 30).map_ok(Weight.decimal) == Ok(Weight.decimal(Weight.factorial_times(Weight.one, 29)))

expect Weight.minus(Weight.times(Weight.one, 1000000000), Weight.one).map_ok(Weight.decimal) == Ok("999999999")
expect Weight.minus(Weight.zero, Weight.one).is_err()
expect Weight.minus(Weight.one, Weight.one).map_ok(Weight.decimal) == Ok("0")
