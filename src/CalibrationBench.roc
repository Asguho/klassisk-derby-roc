app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import Calibration
import pf.OsStr
import pf.Stderr
import pf.Stdout

main! = |args| {
	match args {
		[n, r] => {
			count = U64.from_str(OsStr.display(n))?
			reps = U64.from_str(OsStr.display(r))?
			match Calibration.data(count, reps) {
				Ok(lines) => Stdout.line!(lines)
				Err(msg) => {
					Stderr.line!(msg)?
					Err(FailedExperiment)
				}
			}
		}
		_ => Err(ExpectedCasesAndRepeats)
	}
}
