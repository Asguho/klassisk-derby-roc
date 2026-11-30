import MixedPlay

## Three independently randomizing seats. For discovery, each has two supported
## actions with masses 1/6 through 5/6. Deviations always use the entire menu.
ThreeMixed := {}.{
	Weights : { counts : List(I64), i : U64, j : U64 }
	Found : [Absent, Found(MixedPlay.Certificate)]
	Answer : { search : Found, profiles : U64, reply_tables : U64 }
	mass : I64
	mass = 6

	mixes : U64 -> List(Weights)
	mixes = |n| {
		var $out = []
		for i in (0.U64).until(n) {
			for j in (i + 1).until(n) {
				for k in (1.I64).until(mass) {
					base = MixedPlay.replace(List.repeat(0.I64, n), i, k)
					$out = $out.append({ counts: MixedPlay.replace(base, j, mass - k), i, j })
				}
			}
		}
		$out
	}

	## Given the next and preceding seats' two independent distributions,
	## list every own pure best response for the full lexicographic objective.
	replies : MixedPlay.Table, U64, Weights, Weights -> List(Bool)
	replies = |table, seat, first, second| {
		ours = MixedPlay.at(table.seats, seat)
		dummy = List.repeat(0.I64, ours.len())
		counts = match seat {
			0 => [dummy, first.counts, second.counts]
			1 => [second.counts, dummy, first.counts]
			_ => [first.counts, second.counts, dummy]
		}
		us = MixedPlay.at(MixedPlay.utilities(table, counts), seat)
		win = us.max() ?? crash "empty action menu"
		ev = ours.map_with_index(|m, a| { ev: m.ev, utility: MixedPlay.at(us, a) }).keep_if(|m| m.utility == win).map(|m| m.ev).max() ?? crash "empty action menu"
		us.map_with_index(|u, a| u == win and MixedPlay.at(ours, a).ev == ev)
	}

	contains_both : List(Bool), Weights -> Bool
	contains_both = |best, mix| MixedPlay.at(best, mix.i) and MixedPlay.at(best, mix.j)

	discover : MixedPlay.Table -> Try(Answer, Str)
	discover = |table| {
		if table.seats.len() != 3 or !table.seats.all(|s| s.len() >= 2 and s.len() <= 5) {
			return Err("Three-seat support discovery accepts two to five legal actions per seat")
		}
		ms = table.seats.map(|s| mixes(s.len()))
		nr = |i| MixedPlay.at(ms, i)
		cache = [0.U64, 1, 2].map(
			|p| nr((p + 1) % 3).map(|x| nr((p + 2) % 3).map(|y| replies(table, p, x, y))),
		)
		get = |p, i, j| MixedPlay.at(MixedPlay.at(MixedPlay.at(cache, p), i), j)
		reply_tables = nr(0).len() * nr(1).len() + nr(1).len() * nr(2).len() + nr(2).len() * nr(0).len()
		var $profiles = 0.U64
		for (a, x) in nr(0).iter().with_index() {
			for (b, y) in nr(1).iter().with_index() {
				best2 = get(2, a, b)
				for (c, z) in nr(2).iter().with_index() {
					$profiles = $profiles + 1
					if contains_both(best2, z) and contains_both(get(0, b, c), x) and contains_both(get(1, c, a), y) {
						cert = MixedPlay.certify(table, [x.counts, y.counts, z.counts], mass)
						if cert.worst != 0 or cert.tie_gain.any(|u| u != 0) {
							return Err("Inconsistent exact deviation certificate")
						}
						return Ok({ search: Found(cert), profiles: $profiles, reply_tables })
					}
				}
			}
		}
		Ok({ search: Absent, profiles: $profiles, reply_tables })
	}
}

# Both own actions have zero chance against these opponents. Only the action
# with larger expected final wealth survives the secondary comparison.
expect {
	theirs = [{ wealth: [100.I64], ev: 100.I64 }, { wealth: [200.I64], ev: 200.I64 }]
	table = MixedPlay.prepare([1], [[{ wealth: [-2], ev: -2 }, { wealth: [-1], ev: -1 }], theirs, theirs])
	m = { i: 0.U64, j: 1.U64, counts: [3.I64, 3] }
	ThreeMixed.replies(table, 0, m, m) == [False, True]
}
