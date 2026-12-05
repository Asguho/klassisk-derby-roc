app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import EconomicFirstCards
import EconomicBounds
import FinancialFile
import engine.Matchups
import pf.OsStr
import pf.Path
import pf.Stdout
main! = |args| match args {
	[file, word, groups] if OsStr.display(word) == "evaluate" => {
		p = FinancialFile.parse(Path.from_os_str(file).read_utf8!()?).map_err(|e| InvalidFixture(e))?
		EconomicBounds.validate(p).map_err(|e| InvalidFixture(e))?
		source = Path.from_os_str(groups).read_utf8!()?
		var $groups = Dict.empty()
		for line in source.trim().split_on("\n") {
			match Matchups.words(line) {
				[r, a, b, c, o, m] => {
					k = (U64.from_str(r)?, [U64.from_str(a)?, U64.from_str(b)?, U64.from_str(c)?, U64.from_str(o)?])
					if $groups.contains(k) {
						return Err(Duplicate)
					}
					$groups = $groups.insert(k, U64.from_str(m)?)
				}
				_ => return Err(InvalidGroup)
			}
		}
		if $groups.values().sum() > 2432902008176640000 {
			return Err(MassOverflow)
		}
		Stdout.line!(EconomicFirstCards.report(p, $groups).map_err(|e| InvalidEnvelope(e))?)
	}
	_ => Err(ExpectedFinancialFixtureEvaluateGroups)
}
