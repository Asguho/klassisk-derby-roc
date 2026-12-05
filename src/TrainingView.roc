import Cancelled
import engine.HorseData
import engine.Ledger
import ManagementTable
import engine.Market
import engine.TrainingPlay

TrainingView := {}.{
	horse = |id| (HorseData.all.get(id) ?? crash "missing horse in legal menu").name
	label : TrainingPlay.State, TrainingPlay.Menu, TrainingPlay.Action -> Str
	label = |s, m, act| {
		w = s.f.world
		match act {
			PassManagement => "Finish management"
			ManageAsset(a) => {
				used = match s.phase {
					Management(_, categories) => categories
					_ => crash "regular management action outside its phase"
				}
				phase = Market.phase(w, m.seat, used) ?? crash "missing market for legal action"
				description = ManagementTable.moves(w, phase, [a]) ?? crash "invalid legal management quote"
				description.label
			}
			Register(ids) => if ids.is_empty() { "Enter no horses" } else { "Enter ${Str.join_with(ids.map(horse), " and ")}" }
			AssignStar(k) => if k == 0 { "Assign no star jockey" } else {
				i = s.order.find_first_index(|p| p == m.seat) ?? crash "missing jockey owner"
				ids = s.entries.get(i) ?? crash "missing entries"
				"Assign star jockey to ${horse(ids.get(k - 1) ?? crash "missing entrant")}"
			}
			Wager(b) => {
				colors = TrainingPlay.colors(s)
				parts = b.chips.map_with_index(|dest, i| if dest < 0 { "" } else {
					kr = [100.I64,200,500,1000].get(i) ?? crash "missing betting marker"
					color = colors.get(dest.to_u64_wrap()) ?? crash "missing betting color"
					"${kr.to_str()} kr. on ${Str.inspect(color)}"
				}).keep_if(|part| !part.is_empty())
				if parts.is_empty() { "Place no bet" } else { Str.join_with(parts, ", ") }
			}
			Insurance(yes) => if yes {
				charges = Ledger.premium(m.seat, w.context.companies.insurer) ?? crash "invalid insurance owner"
				premium = charges.map(|t| t.amount).sum()
				"Insure the stable for ${premium.to_str()} kr."
			} else { "Decline insurance" }
			ForcedSale(slot) => "Sell ${Cancelled.lot_name(w,slot)} to pay the bill"
			RaceAction(a) => match a {
				HorseOrder(swap) => match s.live {
					Live(v) => {
						i = v.race.cursor + (if swap { 1 } else { 0 })
						r = v.race.runners.get(i) ?? crash "missing ordered horse"
						"Move ${r.horse.name} first"
					}
					NoLive => crash "race order without race"
				}
				Jockey(ignore) => if ignore { "Use the star jockey to avoid the fall" } else { "Accept the fall" }
				Trade(trade) | SellForDebt(trade) => Cancelled.action_text(w,trade)
				RedChoice(d) => match d {
					Pass => "Pass"
					AcquireHorse(id,price) => "Buy ${horse(id.to_u64())} for ${price.to_str()} kr."
					SellHorse(id,owner,price) => "Sell ${horse(id.to_u64())} to ${Str.inspect(owner)} for ${price.to_str()} kr."
					PlaceTip(color) => "Bet the 1,000 kr. stable tip on ${Str.inspect(color)}"
					OneTradeOrLoan => "Take the extra management action"
					OneLoan => "Take the offered loan"
					OneOrdinarySale => "Use the special sale"
				}
			}
		}
	}
	labels : TrainingPlay.State, TrainingPlay.Menu -> List(Str)
	labels = |s, m| m.actions.map(|a| label(s,m,a))
	state : TrainingPlay.State, TrainingPlay.Menu -> Str
	state = |s, m| {
		w = s.f.world
		c = w.context
		seats = c.players.map_with_index(|p,i| {
			id = i.to_u8_wrap()
			holdings = w.lots.map_with_index(|lot,k| if Market.effective_owner(w,lot) == Ok(Player(id)) { Cancelled.lot_name(w,k) } else { "" }).keep_if(|name| !name.is_empty())
			{seat:i, cash:p.cash, debt:p.debt, shares:p.shares, insured:p.insured, eliminated:p.eliminated, holdings}
		})
		pool = c.horses.map(|h| {name:horse(h.id.to_u64()), color:Str.inspect(h.color), age:h.age, value_kr:h.value, owner:Str.inspect(h.owner), sick:h.sick, wins:w.wins.find_first(|v| v.id == h.id).map_ok(|v| v.wins).ok_or(0)})
		runner_info = |r| {horse:r.horse.name, field:r.pos, status:Str.inspect(r.status), star:r.star, last_move:r.last_move, waiting:Str.inspect(r.waiting), steady:r.steady, skip:r.skip}
		positions = match s.live {
			Live(v) => v.race.runners.map(runner_info)
			NoLive => s.runners.map(runner_info)
		}
		event = match s.live {
			Live(v) => when_pending(v.pending,v.race.phase)
			NoLive => m.phase
		}
		bets = s.bets.map(|b| {seat:b.seat,color:Str.inspect(b.color),kr:b.amount})
		entries = s.entries.map(|ids| ids.map(horse))
		deck_info = |d| {unseen_cards:d.unknown.sort(), known_bottom:d.bottom, held:d.held}
		public = Json.to_str({seats, horses:pool, positions, event, entries, seat_order:s.order, pot:c.pot, bets, entry_fee_kr:s.spec.fee})
		match s.live {
			Live(v) => {
				track = Json.to_str({round:v.race.round+1, current_slot:v.race.cursor, galop:deck_info(v.race.galop), chance:deck_info(v.deck), held_effects:Str.inspect(v.held)})
				"${public.drop_suffix("}")},\"race_state\":${track}}"
			}
			NoLive => "${public.drop_suffix("}")},\"chance_deck\":${Json.to_str(deck_info(s.f.deck))}}"
		}
	}
	when_pending = |pending, phase| match pending {
		SelectRed(n) => "Chance card ${n.to_str()}"
		Special(n,_) => "Chance card ${n.to_str()}: extra action"
		Liquidate(p,short,_) => "Seat ${p.to_str()} needs ${short.to_str()} kr."
		ChooseOrder(p) => "Seat ${p.to_str()} chooses the horse order"
		_ => Str.inspect(phase)
	}
}
