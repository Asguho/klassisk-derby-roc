app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import TwoRaceStudy
main! : List(OsStr) => Try({}, _)
main! = |args| match args.map(OsStr.display) {
	[p, b, .. as mode] => {
		pot = I64.from_str(p) ?? return Err(BadPot)
		budget = U64.from_str(b) ?? return Err(BadBudget)
		grouped = match mode {
			[] | ["grouped"] => True
			["raw"] => False
			_ => return Err(ExpectedMode)
		}
		response = TwoRaceStudy.report_with(pot, budget, grouped) ?? return Err(ExperimentFailed)
		Stdout.line!(response)
	}
	_ => Err(ExpectedInitialPotAndBudget)
}
