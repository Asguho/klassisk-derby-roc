app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

# Test root for modules that no app reaches: `scripts/roc test src/ModuleTests.roc`
# runs their expects. Modules that use package imports cannot be tested alone.
import BoardEvidence
import DuelBetting
import EarlyInvestment
import EconomicBeam
import ExactFinanceMass
import FinanceProof
import FullRaceEnvelope
import InvestmentStudy
import ManagementAdvice
import OpeningGrowth
import PlayedBoundary
import PublicCancelled
import RaceEvidence
import SeatSymmetryStudy
import SimpleBetRules
import ThreeMixedAudit
import TournamentBound
import TrackFactor
import TrainingEvidence
import TrainingExact
import TwoRaceStudy
import WinRecords

main! = |_args| Ok({})
