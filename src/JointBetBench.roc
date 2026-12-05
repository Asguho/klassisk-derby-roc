app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import JointBetStudy
import pf.OsStr
import pf.Path
import pf.Stdout
import pf.Stderr

main! = |args| match args {
	[f] => {
		input = Path.from_os_str(f).read_utf8!()?
		match JointBetStudy.run(input) {
			Ok(out) => Stdout.line!(out)
			Err(reason) => {
				Stderr.line!(reason)?
				Err(InvalidJointBetStudyInput)
			}
		}
	}
	_ => Err(ExpectedOneInputFile)
}
