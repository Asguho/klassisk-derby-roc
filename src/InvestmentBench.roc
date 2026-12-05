app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import InvestmentStudy
main! : List(OsStr) => Try({}, _)
main! = |args| {
	match args.map(OsStr.display) {
		[mode, arg] => {
			offset = I64.from_str(arg) ?? return Err(ExpectedOffset)
			result = match mode {
				"investment" => InvestmentStudy.benchmark(offset)
				"management" => InvestmentStudy.management_metrics(offset)
				_ => return Err(ExpectedMode)
			}
			Stdout.line!(result ?? return Err(BenchmarkFailed))
		}
		_ => Err(ExpectedModeAndOffset)
	}
}
