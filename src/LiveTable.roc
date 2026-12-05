import engine.Chance
import DecisionRollouts
import engine.Game
import engine.GameInput
import engine.Matchups
import engine.TrainingPlay
import TrainingExact
import TrainingView

LiveTable := {}.{
	Request : { cfg : GameInput.Config, trials : U64, analysis_seed : U64, answers : List(U64) }
	parse : Str -> Try(Request, Str)
	parse = |input| {
		lines = input.trim().split_on("\n").map(Str.trim).keep_if(|l| !l.is_empty() and !l.starts_with("#"))
		h = lines.first() ?? return Err("Missing training header")
		(trials, analysis_seed) = match Matchups.words(h) {
			["training", n, seed] => (U64.from_str(n) ?? return Err("Invalid trial count"), U64.from_str(seed) ?? return Err("Invalid analysis seed"))
			_ => return Err("Expected training SAMPLES ANALYSIS_SEED, followed by a game profile and answer INDEX lines")
		}
		if trials == 0 or trials > 1000000 {
			return Err("Use between 1 and 1000000 future trials per action")
		}
		var $profile = []
		var $answers = []
		for l in lines.drop_first(1) {
			match Matchups.words(l) {
				["answer", id] => {
					$answers = $answers.append(U64.from_str(id) ?? return Err("Invalid answer index"))
				}
				_ if !$answers.is_empty() => return Err("Only answer INDEX lines can follow the training transcript")
				_ => {
					$profile = $profile.append(l)
				}
			}
		}
		cfg = GameInput.parse(Str.join_with($profile, "\n"))?
		Ok({ cfg, trials, analysis_seed, answers: $answers })
	}
	reach : Request -> Try(TrainingPlay.Event, Str)
	reach = |request| {
		var $state = TrainingPlay.start(request.cfg)?
		for index in request.answers {
			match TrainingPlay.next($state, request.cfg)? {
				Decision(s, m) => {
					$state = TrainingPlay.apply(s, m, index)?
				}
				Ended(_, _) => return Err("The transcript includes an answer after the game ended")
			}
		}
		TrainingPlay.next($state, request.cfg)
	}
	table : Str -> Try(Str, Str)
	table = |input| render(input, True)
	menu : Str -> Try(Str, Str)
	menu = |input| render(input, False)
	race_results : TrainingPlay.History -> Str
	race_results = |history| {
		rows = match history {
			Unrecorded => []
			Recaps(r) => r
		}
		items = rows.map(
			|r| {
				(status, winner, round, odds) = match r.result {
					Played(name, n, q) => ("played", Json.to_str(name), n.to_str(), q.to_str())
					Abandoned(n) => ("abandoned", "null", n.to_str(), "null")
					Cancelled => ("cancelled", "null", "null", "null")
				}
				"{\"race\":${r.race.to_str()},\"status\":\"${status}\",\"winner\":${winner},\"round\":${round},\"odds\":${odds},\"toto\":${r.toto.to_str()}}"
			},
		)
		"[${Str.join_with(items, ",")}]"
	}
	no_actions : Str, TrainingPlay.History -> Str
	no_actions = |metadata, history| "${metadata.drop_suffix("}")},\"race_results\":${race_results(history)},\"seat\":null,\"actions\":[],\"reference_id\":null,\"recommended_id\":null,\"policy_action_id\":null}"
	render : Str, Bool -> Try(Str, Str)
	render = |input, estimate| {
		r = parse(input)?
		event = reach(r)?
		match event {
			Ended(s, Frontier(f)) => Ok(no_actions(Json.to_str({ status: "frontier", phase: "frontier", race: f.race, reason: f.reason, completed_races: s.f.world.last_settled, legal_action_count: 0.U64, answers_consumed: r.answers.len() }), s.history))
			Ended(s, Terminal(t)) => {
				if s.f.used.len() != r.cfg.overrides.len() {
					return Err("An override was never reached")
				}
				w = t.wealth_sixths
				u = t.utility_sixths
				active = Chance.seats.keep_if(|p| Chance.active(s.f.world.context, p))
				Ok(no_actions(Json.to_str({ status: "terminal", phase: "terminal", race: s.spec.number, completed_races: s.f.world.last_settled, utility_sixths: [u.p0, u.p1, u.p2], wealth_sixths: [w.p0, w.p1, w.p2], active_seats: active, active_names: active.map(|p| "Seat ${p.to_str()}"), toto: t.toto, legal_action_count: 0.U64, answers_consumed: r.answers.len() }), s.history))
			}
			Decision(s, m) => {
				labels = TrainingView.labels(s, m)
				default = TrainingPlay.policy_id(s, m, r.cfg)?
				policies = r.cfg.policies.map(GameInput.policy_name)
				extra = "\"race_results\":${race_results(s.history)},\"state\":${TrainingView.state(s, m)},\"policy_action_id\":${default.to_str()},\"answers_consumed\":${r.answers.len().to_str()},\"configured_policies\":${Json.to_str(policies)}"
				race = s.f.world.context.race
				if !estimate {
					rows = labels.map_with_index(|label, i| { id: i, label })
					base = Json.to_str({ status: "menu", phase: m.phase, race, seat: m.seat, actions: rows, reference_id: 0.U64, legal_action_count: rows.len() })
					return Ok("${base.drop_suffix("}")},${extra},\"recommended_id\":null}")
				}
				match TrainingExact.decision(s, m, r.cfg, labels)? {
					Found(body) => return Ok("${body.drop_suffix("}")},${extra}}")
					Uncertified => {}
				}
				estimate_ = DecisionRollouts.evaluate(labels, m.seat, race, m.phase, r.trials, r.analysis_seed, |i, seed| TrainingPlay.continuation(s, m, i, seed, r.cfg))?
				Ok("${estimate_.drop_suffix("}")},${extra},\"continuation_policies\":${Json.to_str(policies)},\"future_scripted_overrides\":\"ignored after the decision\"}")
			}
		}
	}
}
