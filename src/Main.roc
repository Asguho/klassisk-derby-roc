app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.OsStr
import pf.Path
import pf.Stderr
import pf.Stdout
import engine.Game
import Backward
import ManagementAdvice
import ManagementSolver
import LiveTable
import InterventionStudy
import Reachable
import PlayedReach
import EntryAdvice
import DuelStudy
import DuelBetting
import TrackFactor
import engine.RaceTable
import EconomicBeam
import FullRaceEnvelope
import TrackDP
import TwoRaceStudy
import PlayedBoundary
import GameTrials
import CancelledFile
import Endgame
import FinalFile
import FinancialFile
import PreBet
import FinanceProof
import SuffixFile
import engine.Matchups
import engine.Scoring
import engine.Setup
import engine.Programme
import engine.HorseData

usage = "Use derby [--human] COMMAND [arguments].\nPlay: play FILE, replay FILE, simulate FILE, trials FILE.\nTraining: actions FILE, training-menu FILE. Use ./derby train to play interactively.\nStrategy: advise FILE, solve FILE, financial FILE, finale FILE, prebet FILE, cancelled FILE, management-advice FILE, entry-advice FILE.\nResearch: bound FILE, certify FILE, track-bound FILE, track-factor FILE, race-table FILE, duel FILE, duel-bets FILE, economic-bound DEPTH WIDTH FILE, sample-final FILE, reachable FILE, played-final FILE, two-race POT BUDGET, played-boundary POT DEPTH WIDTH, race-effects COUNT, solve-management FILE.\nData: horses, programme, openings, envelope CASH0 CASH1 CASH2 POT CAP, settle BASE0 BASE1 BASE2 POT SHARES0 SHARES1 SHARES2.\nVerification: validate, benchmark. See README.md for inputs and exactness conditions."

triple : Scoring.Seats -> Str
triple = |s| "[${s.p0.to_str()},${s.p1.to_str()},${s.p2.to_str()}]"

settle : List(Str) -> Try(Str, Str)
settle = |args| {
	var $ns = []
	for arg in args {
		$ns = $ns.append(I64.from_str(arg) ?? return Err("Expected integer net wealths, pot and share counts."))
	}
	match $ns {
		[p0, p1, p2, pot, a, b, c] => {
			s = Scoring.terminal({ p0, p1, p2 }, pot, { p0: a, p1: b, p2: c }) ?? return Err("Invalid pot, share counts or amount outside supported range.")
			Ok("{\"status\":\"exact-conditional\",\"rules\":\"historical-toto\",\"wealth_sixths\":${triple(s.wealth_sixths)},\"utility_sixths\":${triple(s.utility_sixths)},\"unclaimed_sixths\":${s.unclaimed_sixths.to_str()}}")
		}
		_ => Err(usage)
	}
}

program_json = || {
	rows = Programme.schedule.map(
		|r| {
			prizes = Str.join_with(r.prizes.map(I64.to_str), ",")
			ages = Str.join_with(r.ages.map(I64.to_str), ",")
			wins = match r.wins {
				Any => "any"
				Maiden => "none"
				PreviousWinner => "at-least-one"
			}
			delayed = if r.delay_veterans {
				"true"
			} else {
				"false"
			}
			"{\"race\":${r.number.to_str()},\"entry_fee\":${r.fee.to_str()},\"ages\":[${ages}],\"previous_wins\":\"${wins}\",\"only_three_year_olds_move_in_round_one\":${delayed},\"maiden_head_start_fields\":${r.maiden_head_start.to_str()},\"prizes\":[${prizes}]}"
		},
	)
	"[${Str.join_with(rows, ",")}]"
}

horse_json = || {
	rows = HorseData.all.map_with_index(
		|h, i| {
			program = Str.join_with(h.program.map(U64.to_str), ",")
			values = [0.U64, 1, 2, 3, 4, 5].map(
				|wins| match HorseData.value(h, wins) {
					Ok(value) => value.to_str()
					Err(_) => "null"
				},
			)
			evidence = if ["Orkan", "Rusch", "Whispering"].contains(h.name) {
				"historical-card-and-independent-simulator"
			} else {
				"user-card-and-independent-simulator"
			}
			"{\"id\":${i.to_str()},\"name\":\"${h.name}\",\"color\":\"${Str.inspect(h.color)}\",\"age\":${Setup.age(h.lane).to_str()},\"movement\":[${program}],\"value_kr_0_to_5_wins\":[${Str.join_with(values, ",")}],\"movement_evidence\":\"${evidence}\"}"
		},
	)
	"[${Str.join_with(rows, ",")}]"
}

main! : List(OsStr) => Try({}, _)
main! = |args| {
	match args.map(OsStr.display) {
		[operation, _] if ["bound", "finale", "financial", "sample-final", "simulate", "replay", "play", "cancelled", "trials", "prebet", "certify", "reachable", "played-final", "entry-advice", "duel", "duel-bets", "track-factor", "race-table", "track-bound", "management-advice", "solve-management"].contains(operation) => {
			file = args.last() ?? return Err(MissingFile)
			contents = Path.from_os_str(file).read_utf8!()?
			is_game = contents.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#")).first().ok_or("").starts_with("game ")
			match operation {
				"play" => result!(Game.run(contents))
				"simulate" if is_game => result!(Game.run(contents))
				"replay" if is_game => result!(Game.run(contents))
				"cancelled" => result!(CancelledFile.run(contents))
				"trials" => result!(GameTrials.run(contents))
				"management-advice" => result!(ManagementAdvice.run(contents))
				"solve-management" => result!(ManagementSolver.run(contents))
				"reachable" => result!(Reachable.run(contents))
				"played-final" => result!(PlayedReach.run(contents))
				"entry-advice" => result!(EntryAdvice.run(contents))
				"duel" => result!(DuelStudy.run(contents))
				"duel-bets" => result!(DuelBetting.run(contents))
				"track-factor" => result!(TrackFactor.run(contents))
				"race-table" => result!(RaceTable.run(contents))
				"track-bound" => result!(TrackDP.run(contents))
				"prebet" => result!(PreBet.run(contents))
				"certify" => {
					p = FinancialFile.parse(contents) ?? return Err(InvalidCertificateInput)
					result!(Ok(FinanceProof.report(p.state, 2023, p.cfg.nodes, p.cfg.depth, |end| FinancialFile.value(p, end))))
				}
				"finale" => result!(FinalFile.run(contents))
				"financial" => result!(FinancialFile.run(contents))
				"sample-final" => result!(FinancialFile.sample(contents))
				"bound" => result!(SuffixFile.run(contents))
				"replay" => result!(Matchups.replay(contents))
				_ => result!(Matchups.run(contents))
			}
		}
		["actions", _] | ["action-table", _] | ["training-menu", _] => {
			file = args.last() ?? return Err(MissingFile)
			raw = Path.from_os_str(file).read_utf8!()?
			source = raw.replace_each("\r\n","\n")
			lines = source.split_on("\n").map(Str.trim).keep_if(|line| !line.is_empty() and !line.starts_with("#"))
			first = lines.first() ?? return Err(EmptyFile)
			sections = source.split_on("\n---\n").len()
			if first.starts_with("game ") or first.starts_with("training ") {
				training = if first.starts_with("game ") { "training 16 2024\n${source}" } else { source }
				if args.first().map_ok(OsStr.display) == Ok("training-menu") { result!(LiveTable.menu(training)) } else { result!(LiveTable.table(training)) }
			} else if args.first().map_ok(OsStr.display) == Ok("training-menu") {
				result!(Err("A training menu needs a game or training file"))
			} else if first.starts_with("checkpoint ") {
				result!(PlayedReach.action_table(source))
			} else if first.starts_with("advice ") {
				result!(ManagementAdvice.table(source))
			} else if first.starts_with("management ") {
				result!(CancelledFile.action_table(source))
			} else if first.starts_with("registration ") {
				result!(EntryAdvice.action_table(source))
			} else if sections == 4 {
				result!(PreBet.action_table(source))
			} else if sections == 3 {
				result!(FinancialFile.action_table(source))
			} else if sections == 2 {
				result!(FinalFile.action_table(source))
			} else {
				result!(Endgame.action_table(source))
			}
		}
		["advise", _] | ["solve", _] => {
			file = args.last() ?? return Err(MissingFile)
			contents = Path.from_os_str(file).read_utf8!()?
			normalized = contents.replace_each("\r\n", "\n")
			lines = normalized.split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
			first = lines.first() ?? ""
			sections = normalized.split_on("\n---\n").len()
			if first.starts_with("registration ") {
				result!(EntryAdvice.run(contents))
			}
			else if first.starts_with("checkpoint ") {
				result!(PlayedReach.run(contents))
			}
			else if first.starts_with("advice ") {
				result!(ManagementAdvice.run(contents))
			}
			else if first.starts_with("management ") {
				result!(CancelledFile.run(contents))
			}
			else if sections == 4 {
				result!(PreBet.run(contents))
			}
			else if sections == 3 {
				result!(FinancialFile.run(contents))
			}
			else if sections == 2 {
				result!(FinalFile.run(contents))
			}
			else if first.starts_with("game ") {
				result!(Ok("{\"status\":\"unsolved\",\"scope\":\"ten-race-opening-equilibrium\",\"denominator\":1,\"win_lower_numerators\":[0,0,0],\"win_upper_numerators\":[1,1,1],\"policy_available\":false}"))
			}
			else {
				result!(Endgame.run(contents))
			}
		}
		["bi", _] => {
			file = args.last() ?? return Err(MissingFile)
			contents = Path.from_os_str(file).read_utf8!()?
			models = contents.split_on("\n").map(Str.trim).find_first(|l| l.starts_with("models ")).map_ok(|l| l.drop_prefix("models ").trim()).ok_or("none")
			bundle = if models == "none" { "" } else { Path.from_os_str(OsStr.from_str(models)).read_utf8!()? }
			result!(Backward.run(contents, bundle))
		}
		["envelope", cash0, cash1, cash2, pot, ceiling] => {
			f = { cash0: I64.from_str(cash0) ?? return Err(InvalidCash), cash1: I64.from_str(cash1) ?? return Err(InvalidCash), cash2: I64.from_str(cash2) ?? return Err(InvalidCash), pot: I64.from_str(pot) ?? return Err(InvalidPot), cap: U64.from_str(ceiling) ?? return Err(InvalidOdds) }
			b = FullRaceEnvelope.bounds(f) ?? return Err(UnsupportedEnvelope)
			result!(
				Ok(
					"{\"scope\":\"registered-figaro-rigoletto-prescribed-assets\",\"certificate\":${Json.to_str(b)},\"primary_utility_sixths\":${
						if b.certified {
							"[0,0,6]"
						} else {
							"null"
						}
					}}",
				),
			)
		}
		["economic-bound", depth, width, _] => {
			file = args.last() ?? return Err(MissingFile)
			text = Path.from_os_str(file).read_utf8!()?
			p = FinancialFile.parse(text) ?? return Err(InvalidCertificateInput)
			d = U64.from_str(depth) ?? return Err(InvalidDepth)
			n = U64.from_str(width) ?? return Err(InvalidWidth)
			result!(EconomicBeam.solve(p, d, n, True, 2048))
		}
		["race-effects", count] => result!(InterventionStudy.run(U64.from_str(count) ?? return Err(InvalidCount)))
		["played-boundary", pot, depth, width] => result!(PlayedBoundary.report(I64.from_str(pot) ?? return Err(InvalidPot), U64.from_str(depth) ?? return Err(InvalidDepth), U64.from_str(width) ?? return Err(InvalidWidth), True))
		["two-race", pot, budget] => result!(TwoRaceStudy.report(I64.from_str(pot) ?? return Err(InvalidPot), U64.from_str(budget) ?? return Err(InvalidBudget)))
		["settle", .. as rest] => result!(settle(rest))
		["horses"] => result!(Ok(horse_json()))
		["programme"] => result!(Ok(program_json()))
		["openings"] => {
			rows = Setup.opening().map(
				|d| {
					ids = Str.join_with(d.horses.map(U64.to_str), ",")
					"{\"horses\":[${ids}],\"first\":${d.first.to_str()}}"
				},
			)
			result!(Ok("{\"unit_weight\":1,\"denominator\":${rows.len().to_str()},\"states\":[${Str.join_with(rows, ",")}]}"))
		}
		[] | ["help"] | ["--help"] => result!(Ok(usage))
		_ => result!(Err(usage))
	}
}

result! = |result| match result {
	Ok(message) => {
		Stdout.line!(message)?
		Ok({})
	}
	Err(problem) => {
		Stderr.line!(problem)?
		Err(InvalidRequest)
	}
}
