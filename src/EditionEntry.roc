import engine.Chance
import engine.Deck
import engine.Economy
import engine.Game
import engine.HorseData
import engine.GameInput
import engine.Market
import engine.Programme
import engine.Race

EditionEntry := {}.{
	# A particular pair of shuffled prefixes at a reached final entry menu.
	# Each red is a zero-invoice card here, a no-share dividend, or a tip.
	red_prefix : List(U8)
	red_prefix = [3, 4, 6, 26, 26, 20, 21, 22, 23]
	safe_red_kinds : List(U8)
	safe_red_kinds = [3, 4, 6, 26, 20, 21, 22, 23, 24]
	blue_prefix : List(U8)
	blue_prefix = [10, 1, 1, 1, 7]

	certify = || {
		cfg = GameInput.parse("game 3696 0 strict\npolicies horses horses horses\ncancel-income none\nchoose 10 entry 0 0\nchoose 10 entry 1 1\nchoose 10 entry 2 2")?
		opening = Game.final_open(cfg, False)?
		order = Game.turn_order(opening)
		last = Programme.race_spec(10) ?? return Err("race 10")
		x = Game.register(opening, cfg, last, order, order)?
		w = x.f.world
		c = w.context
		if x.entries != [[], [6], [0, 2]] or c.players.map(|p| p.cash) != [4000, 4700, 1400] or c.players.map(|p| p.debt) != [40000, 18000, 24000] {
			return Err("different entry position")
		}
		if c.players.any(|p| p.shares != 0) or !Market.companies.all(|k| Market.owner_of_company(c.companies, k) == Bank) or w.lots.any(|l| l.owner != Bank and (l.asset.kind == Bond or l.asset.kind == Jockey)) {
			return Err("additional property")
		}
		if !x.f.held.all(
			|h| match h {
				Illness(_, _) => True
				_ => False
			},
		) {
			return Err("another held red effect")
		}
		without_charges = Game.cancellation_score(x.f, NoScheduledIncome)?
		if without_charges.wealth_sixths != { p0: 60000, p1: -13800, p2: 56400 } {
			return Err("baseline estates")
		}
		roster = Game.runners(x.f, x.entries.join_map(|ids| ids), last)?
		var $s = Race.start(roster) ?? return Err("starting lineup")
		safe_red = x.f.deck.unknown.count_if(|c_| safe_red_kinds.contains(c_))
		if safe_red != 10 or x.f.deck.unknown.len() > 30 or !x.f.deck.bottom.is_empty() {
			return Err("red deck composition")
		}
		caruso = HorseData.find("Caruso") ?? return Err("missing winner")
		record = w.wins.find_first(|v| v.id == 0) ?? return Err("winner history")
		before = HorseData.value(caruso, record.wins) ?? return Err("prior horse value")
		after = HorseData.value(caruso, record.wins + 1) ?? return Err("next horse value")
		if after < before {
			return Err("winner lost asset value")
		}
		var $red = x.f.deck
		var $r = 0.U64
		var $b = 0.U64
		var $drawers = []
		var $numer = 1.U128
		var $denom = 1.U128
		# Keep the current order for the only pair, controlled by seat 2.
		while True {
			$s = Race.advance($s)
			match $s.phase {
				Won => break
				Red => {
					card = red_prefix.get($r) ?? return Err("red prefix ended")
					# On the ten safe physical cards every permutation has the same
					# movement. Count all nine-draw safe prefixes, without replacement.
					$numer = $numer * (safe_red - $r).to_u128()
					$denom = $denom * (30 - $r).to_u128()
					$red = Deck.draw($red, card) ?? return Err("red card unavailable")
					owner = if Race.current($s).horse.name == "Rapid" {
						1.U8
					} else {
						2.U8
					}
					$drawers = $drawers.append(owner)
					$r = $r + 1
					$s = Race.end_chance($s) ?? return Err("red movement")
				}
				Blue(_) => {
					card = blue_prefix.get($b) ?? return Err("blue prefix ended")
					branch = Deck.outcomes($s.galop).find_first(|o| o.card == card) ?? return Err("unavailable blue")
					$numer = $numer * branch.weight.to_u128()
					$denom = $denom * branch.total.to_u128()
					$b = $b + 1
					$s = Race.apply_galop($s, card) ?? return Err("blue movement")
				}
				_ => return Err("unexpected race decision")
			}
		}
		places = Race.placing($s)
		odds = Race.finish_odds(places) ?? return Err("odds")
		if $r != red_prefix.len() or $b != blue_prefix.len() or (places.first() ?? return Err("winner")).horse.name != "Caruso" or odds != 4 {
			return Err("wrong finish")
		}
		if last.prizes.take_first(2) != [100000, 25000] or last.fee != 2000 or Economy.interest(30000) != Ok(4000) {
			return Err("different programme or interest")
		}
		if $numer * 44363610720 != $denom {
			return Err("event probability bound")
		}
		Ok({ drawers: $drawers, round: $s.round + 1, places: places.map(|r| r.horse.name), odds, unknown_red: x.f.deck.unknown.len() })
	}
	expect {
		x = certify() ?? crash "invalid certificate"
		x.round == 10 and x.places.first() == Ok("Caruso") and x.odds == 4 and x.unknown_red <= 30
	}
}
