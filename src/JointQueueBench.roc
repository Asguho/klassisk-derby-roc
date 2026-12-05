app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import JointQueues
import pf.OsStr
import pf.Stdout
import pf.Stderr
main! = |args| {
	match JointQueues.run(args.map(OsStr.display)) {
		Ok(s) => Stdout.line!(s)
		Err(e) => {
			Stderr.line!(e)?
			Err(InvalidQueueRequest)
		}
	}
}
