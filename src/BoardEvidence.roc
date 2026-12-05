import engine.Board

BoardEvidence := {}.{
	# Independent lane-edge ordering and colored-field coordinates, extracted from
	# Lane{2,3,4,5}Years.cs at 3e3818da. See research/RACE.md and data/MIT-derby-simulator.txt.
	LaneData : { lane : Board.Lane, edges : List(U64), blue : List(U64), red : List(U64) }
	lanes : List(LaneData)
	lanes = [
		{ lane: Two, edges: [0, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 1100, 1200, 1300, 1400, 1500, 1600, 1700, 1800, 1900, 2000, 2100, 2200, 2300, 2400, 2500, 2600, 2700, 2800, 2900, 3000, 3100, 3200], blue: [2, 6, 12, 17, 22, 27], red: [4, 9, 14, 19, 25, 29] },
		{ lane: Three, edges: [0, 100, 200, 300, 400, 500, 600, 671, 742, 814, 885, 957, 1028, 1100, 1200, 1300, 1400, 1500, 1600, 1700, 1800, 1900, 1971, 2043, 2114, 2186, 2257, 2329, 2400, 2500, 2600, 2700, 2800, 2900, 3000, 3100, 3200], blue: [2, 6, 14, 19, 25, 31], red: [4, 10, 16, 21, 29, 33] },
		{ lane: Four, edges: [0, 100, 200, 300, 400, 500, 600, 656, 711, 767, 822, 878, 933, 989, 1044, 1100, 1200, 1300, 1400, 1500, 1600, 1700, 1800, 1900, 1956, 2011, 2067, 2122, 2178, 2233, 2289, 2344, 2400, 2500, 2600, 2700, 2800, 2900, 3000, 3100, 3200], blue: [2, 6, 16, 21, 28, 35], red: [4, 11, 18, 23, 33, 37] },
		{ lane: Five, edges: [0, 100, 200, 300, 400, 500, 600, 645, 691, 736, 782, 827, 873, 918, 964, 1009, 1055, 1100, 1200, 1300, 1400, 1500, 1600, 1700, 1800, 1900, 1945, 1991, 2036, 2082, 2127, 2173, 2218, 2264, 2309, 2355, 2400, 2500, 2600, 2700, 2800, 2900, 3000, 3100, 3200], blue: [2, 6, 18, 23, 31, 39], red: [4, 12, 20, 25, 37, 41] },
	]
	cells = lanes.fold([], |acc, l| acc.concat(l.edges.map_with_index(|edge, i| { edge, physical: Board.progress_in(SimulatorBends, l.lane, i) })))

	expect lanes.all(|l| Board.goal(l.lane) + 1 == l.edges.len() and Board.galops(l.lane) == l.blue and Board.chances(l.lane) == l.red)
	expect cells.len() == 156
	expect cells.all(|a| cells.all(|b| (a.physical < b.physical) == (a.edge < b.edge) and (a.physical == b.physical) == (a.edge == b.edge)))

	# Every runner on this eight-field suffix sees exactly the translated
	# inner-lane terrain and physical progress. Movement on this suffix is monotone.
	expect lanes.all(
		|l| [0, 1, 2, 3, 4, 5, 6, 7, 8].all(
			|d| {
				a = Board.goal(l.lane) - d
				b = Board.goal(Two) - d
				Board.field(l.lane, a) == Board.field(Two, b)
					and Board.progress(l.lane, a) == Board.progress(Two, b)
					and Board.progress_in(SimulatorBends, l.lane, a) == Board.progress_in(SimulatorBends, Two, b)
			},
		),
	)
}
