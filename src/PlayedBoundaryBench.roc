app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import PlayedBoundary
main! : List(OsStr) => Try({}, _)
main! = |args| match args.map(OsStr.display) {
	["sample", p, seed, n] => {
		cash = I64.from_str(p) ?? return Err(BadPot)
		random = U64.from_str(seed) ?? return Err(BadSeed)
		count = U64.from_str(n) ?? return Err(BadCount)
		output = PlayedBoundary.sample(cash, random, count) ?? return Err(CalculationFailed)
		Stdout.line!(output)
	}

	[p, d, w, m] => {
		pot = I64.from_str(p) ?? return Err(BadPot)
		depth = U64.from_str(d) ?? return Err(BadDepth)
		width = U64.from_str(w) ?? return Err(BadWidth)
		pool = match m {
			"pooled" | "near-finish" => True
			"raw" => False
			_ => return Err(BadMode)
		}
		s = PlayedBoundary.report_profile(
			pot,
			depth,
			width,
			pool,
			if m == "near-finish" {
				NearFinish
			} else {
				HighestMass
			},
		) ?? return Err(CalculationFailed)
		Stdout.line!(s)
	}
	_ => Err(ExpectedPotDepthWidthMode)
}
