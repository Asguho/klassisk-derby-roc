app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Stdout
import EarlyInvestment
main! : List(OsStr) => Try({}, _)
main! = |args| {
	text = match args.map(OsStr.display) {
		["find", s, n] => EarlyInvestment.find(U64.from_str(s) ?? return Err(BadSeed), U64.from_str(n) ?? return Err(BadCount))
		["run", s, off, n, rival, odds] => EarlyInvestment.run(U64.from_str(s) ?? return Err(BadSeed), U64.from_str(off) ?? return Err(BadOffset), U64.from_str(n) ?? return Err(BadCount), rival == "contest", odds == "strict")
		_ => return Err(BadArguments)
	}
	match text {
		Ok(value) => Stdout.line!(value)
		Err(reason) => {
			Stdout.line!(reason)?
			Err(ResearchError)
		}
	}
}
