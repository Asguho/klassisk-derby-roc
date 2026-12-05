app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import SeatSymmetryStudy
import SeatSymmetry
import engine.Setup
main! : List(OsStr) => Try({}, _)
main! = |args| match args.map(OsStr.display) {
	["opening", mode, times] => {
		reps = U64.from_str(times) ?? return Err(BadCount)
		if reps > 100000 {
			return Err(BadCount)
		}
		if !(mode == "expanded" or mode == "relative") {
			return Err(BadMode)
		}
		deals = Setup.opening().keep_if(|d| mode == "expanded" or d.first == 0)
		var $checksum = 0.U64
		var $rows = 0.U64
		for _ in (0.U64).until(reps) {
			for d in deals {
				lines = SeatSymmetry.opening_lineups(d) ?? return Err(BadDeal)
				$rows = $rows + lines.len()
				for line in lines {
					$checksum = $checksum + line.fold(1.U64, |h, id| h * 7 + 1 + id)
				}
			}
		}
		scale = if mode == "relative" {
			3.U64
		} else {
			1
		}
		Stdout.line!(Json.to_str({ mode, reps, prepared: deals.len(), rows: $rows, weighted_checksum: $checksum * scale }))
	}
	["detail", s, i, a, b, c, outside, .. as extra] => {
		invoices = match extra {
			[] => "absolute"
			[name] => name
			_ => return Err(BadOrder)
		}
		row = SeatSymmetryStudy.detail(U64.from_str(s) ?? return Err(BadSeed), U64.from_str(i) ?? return Err(BadStart), Str.join_with([a, b, c], " "), outside, invoices) ?? return Err(BatchFailed)
		Stdout.line!(row)
	}
	["witness"] => Stdout.line!(Json.to_str(SeatSymmetryStudy.witness({}) ?? return Err(MissingWitness)))
	[s, i, n, a, b, c, outside, .. as extra] => {
		invoices = match extra {
			[] => "absolute"
			[name] => name
			_ => return Err(BadOrder)
		}
		row = SeatSymmetryStudy.batch(U64.from_str(s) ?? return Err(BadSeed), U64.from_str(i) ?? return Err(BadStart), U64.from_str(n) ?? return Err(BadCount), Str.join_with([a, b, c], " "), outside, invoices) ?? return Err(BatchFailed)
		Stdout.line!(row)
	}
	_ => Err(ExpectedSeedStartCountThreePoliciesAndOdds)
}
