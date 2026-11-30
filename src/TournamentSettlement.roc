import Chance
import FinancialRaceEnd
import GameInput
import Market
import Race
import RaceFinance
import Scoring

TournamentSettlement := {}.{
	Quote : { odds : I64, assumed : Bool, irrelevant : Bool }
	quote : Race.State, [Strict, Multiplier(I64)] -> Try(Quote, Str)
	quote = |race, outside| {
		if race.phase == Abandoned {
			return Ok({ odds: 0, assumed: False, irrelevant: True })
		}
		if race.phase != Won {
			return Err("Race is unfinished")
		}
		places = Race.placing(race)
		gross = Race.finish_odds_in(places, outside) ?? return Err("Invalid final placement")
		assumed = gross != 0 and places.len() > 1 and outside != Strict and Race.finish_odds(places) == Ok(0)
		Ok({ odds: gross.to_i64_wrap(), assumed, irrelevant: False })
	}

	value_at : Scoring.Seats, U8 -> I64
	value_at = |v, seat| match seat {
		0 => v.p0
		1 => v.p1
		_ => v.p2
	}

	# Post-race forced sales form a finite tree. Each branch surrenders a
	# distinct title. If a possible successor is unruled or exceeds the work
	# allowance, propagate a frontier to the financial search.
	SaleResult : { score : Scoring.Score, remaining : U64 }
	liquidate : FinancialRaceEnd.Progress, U64 -> Try(SaleResult, Str)
	liquidate = |progress, budget| {
		if budget == 0 {
			return Err("Post-race sale budget")
		}
		match progress {
			Complete(w) => {
				score = FinancialRaceEnd.score(w) ?? return Err("Final scoring")
				Ok({ score, remaining: budget - 1 })
			}
			NeedSale(seat, _, pending) => {
				slots = Market.forced_sales(pending.world, seat) ?? return Err("Invalid forced-sale inventory")
				var $best = []
				var $remaining = budget - 1
				for slot in slots {
					child = FinancialRaceEnd.sell(progress, slot) ?? return Err("Failed forced sale")
					result = liquidate(child, $remaining)?
					$remaining = result.remaining
					prefer = match $best.first() {
						Err(_) => True
						Ok(old) => {
							u = value_at(result.score.utility_sixths, seat)
							v = value_at(old.utility_sixths, seat)
							u > v or (u == v and value_at(result.score.wealth_sixths, seat) > value_at(old.wealth_sixths, seat))
						}
					}
					if prefer {
						$best = [result.score]
					}
				}
				Ok({ score: $best.first() ?? return Err("Empty sale menu"), remaining: $remaining })
			}
		}
	}

	payoff : RaceFinance.State, List(FinancialRaceEnd.Bet), List(Chance.Color), GameInput.Config -> Try(Scoring.Score, Str)
	payoff = |s, bets, row, cfg| {
		var $tips = []
		for card in s.held {
			match card {
				Tip(_, seat, color) => {
					$tips = $tips.append({ seat, color })
				}
				_ => {}
			}
		}
		q = quote(s.race, cfg.outside)?
		terms = { bets, tips: $tips, odds: q.odds, toto_colors: row, jockey_rule: ServiceDeductedFromPrize, abandoned: InterestAndCoupons }
		bills = FinancialRaceEnd.prepare_in(s.world, s.race, terms, cfg.outside) ?? return Err("Settlement frontier")
		progress = FinancialRaceEnd.resume(bills) ?? return Err("Payment frontier")
		liquidate(progress, 10000).map_ok(|result| result.score)
	}
}
