app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

# Test root for the slow certificate and search modules: `scripts/check-overnight`.
import PublicMarketSolve
import RaceHorizon
import SurvivorCertificate
import SurvivorSearch
import TournamentBound

main! = |_args| Ok({})
