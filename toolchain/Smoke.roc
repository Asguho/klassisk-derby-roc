app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst" }

import pf.OsStr
import pf.Path
import pf.Stdout

main! : List(OsStr) => Try({}, _)
main! = |args| {
	match args {
		[arg] => {
			path = Path.from_os_str(arg)
			contents = path.read_utf8!()?
			Stdout.write!(contents)?
			Ok({})
		}
		_ => Err(ExpectedOneFile)
	}
}

expect [1, 2, 3].len() == 3
