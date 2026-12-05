app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Path
import pf.Stdout
import EconomicBounds
import EconomicBeam
import FinancialFile

main! = |args| {
	match args {
		[mode, d, order_text, file] if OsStr.display(mode) == "tally" => {
			red = U64.from_str(OsStr.display(d))?
			var $order = []
			for token in OsStr.display(order_text).split_on(",") {
				$order = $order.append(U64.from_str(token)?)
			}
			if $order.len() != 4 or $order.take_first(3).sort() != [0, 1, 2] {
				return Err(ExpectedOrderingAndOdds)
			}
			contents = Path.from_os_str(file).read_utf8!()?
			pos = FinancialFile.parse(contents).map_err(|e| InvalidState(e))?
			EconomicBounds.validate(pos).map_err(|e| Unsupported(e))?
			var $ranges = []
			for seat in [0.U8, 1, 2] {
				$ranges = $ranges.append(EconomicBounds.ranges(pos, seat).map_err(|e| Unsupported(e))?)
			}
			tally = EconomicBounds.tallies(pos, $ranges, red, $order, 2048).map_err(|e| Unsupported(e))?
			Stdout.line!("[${Str.inspect(tally.wins)},${Str.inspect(tally.losses)}]")?
			Ok({})
		}
		[mode, d, n, file] => {
			depth = U64.from_str(OsStr.display(d))?
			width = U64.from_str(OsStr.display(n))?
			contents = Path.from_os_str(file).read_utf8!()?
			position = FinancialFile.parse(contents).map_err(|e| InvalidState(e))?
			m = OsStr.display(mode)
			if !["beam", "tree", "beam-tips", "beam-core"].contains(m) {
				return Err(UnknownMode)
			}
			rows = if m == "beam-core" {
				256
			} else if m == "beam-tips" {
				1024
			} else {
				2048
			}
			answer = EconomicBeam.solve(position, depth, width, m != "tree", rows).map_err(|e| Unsupported(e))?
			Stdout.line!(answer)?
			Ok({})
		}
		[mode, n, file] => {
			m = OsStr.display(mode)
			if !["words-core", "words-tips"].contains(m) {
				return Err(UnknownMode)
			}
			rows = if m == "words-core" {
				256
			} else {
				1024
			}
			count = U64.from_str(OsStr.display(n))?
			contents = Path.from_os_str(file).read_utf8!()?
			position = FinancialFile.parse(contents).map_err(|e| InvalidState(e))?
			answer = EconomicBounds.report(position, 2023, count, rows).map_err(|e| Unsupported(e))?
			Stdout.line!(answer)?
			Ok({})
		}
		[ds, file] if OsStr.display(ds) == "ranges" => {
			contents = Path.from_os_str(file).read_utf8!()?
			pos = FinancialFile.parse(contents).map_err(|e| InvalidState(e))?
			for i in [0.U8, 1, 2] {
				rr = EconomicBounds.ranges(pos, i).map_err(|e| Unsupported(e))?
				Stdout.line!(Str.inspect(rr.map(|x| [x.lo, x.hi])))?
			}
			Ok({})
		}
		[n, file] => {
			count = U64.from_str(OsStr.display(n))?
			contents = Path.from_os_str(file).read_utf8!()?
			position = FinancialFile.parse(contents).map_err(|e| InvalidState(e))?
			answer = EconomicBounds.report(position, 2023, count, 2048).map_err(|e| Unsupported(e))?
			Stdout.line!(answer)?
			Ok({})
		}
		_ => Err(ExpectedCountAndPosition)
	}
}
