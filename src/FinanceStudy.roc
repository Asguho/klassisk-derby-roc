app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import pf.OsStr
import pf.Path
import pf.Stdout
import FinancialFile
import engine.FinanceSearch
import FinanceProof
import OpeningGrowth

main! = |args| {
	match args {
		[cmd] if OsStr.display(cmd) == "opening" => {
			Stdout.line!(OpeningGrowth.report())?
			Ok({})
		}
		[mode, count, filename] if ["proof", "proof-stretch"].contains(OsStr.display(mode)) => {
			trials = U64.from_str(OsStr.display(count))?
			contents = Path.from_os_str(filename).read_utf8!()?
			p = FinancialFile.parse(contents).map_err(|_| BadPosition)?
			Stdout.line!(FinanceProof.collect(p.state, 2023, trials, 200, |end| FinancialFile.value(p, end), OsStr.display(mode) == "proof-stretch"))?
			Ok({})
		}
		[mode, filename] => {
			order = match OsStr.display(mode) {
				"memo" => MemoFinancial
				"memo-full" => MemoFull
				"dfs" => DepthFirst
				"split" => SplitDecisions
				"finish-first" => FinishFirst
				_ => return Err(UnknownOrder)
			}
			contents = Path.from_os_str(filename).read_utf8!()?
			p = FinancialFile.parse(contents).map_err(|_| BadPosition)?
			res = FinanceSearch.ordered_search(p.state, p.cfg.depth, p.cfg.nodes, |end| FinancialFile.value(p, end), order)
			Stdout.line!(FinanceSearch.json(res))?
			Ok({})
		}
		_ => Err(ExpectedOrderAndFile)
	}
}
