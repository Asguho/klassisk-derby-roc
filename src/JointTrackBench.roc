app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }
import JointTrackKernel
import pf.OsStr
import pf.Stdout
import pf.Stderr

main! = |args| {
	match args.map(OsStr.display) {
		[a, b, h_, cap_, .. as cards] => {
			h = U64.from_str(h_)?
			cap = U64.from_str(cap_)?
			var $prefix = []
			for c in cards {
				$prefix = $prefix.append(U8.from_str(c)?)
			}
			match JointTrackKernel.run(a, b, h, cap, $prefix) {
				Ok(s) => Stdout.line!(s)
				Err(e) => {
					Stderr.line!(e)?
					Err(InvalidKernel)
				}
			}
		}
		_ => Err(ExpectedTwoHorseNamesHorizonCapAndOptionalPrefix)
	}
}
