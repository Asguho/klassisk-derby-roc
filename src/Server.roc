app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import pf.Duration
import pf.OsStr
import pf.Path
import pf.Stderr
import pf.Stdout
import pf.Tcp
import pf.Utc
import bi.Advisor
import PlaySession

# Local web server: play seat 0 in the browser with BI advice at every decision.
#
#   scripts/roc build --opt=speed --output=.build/derby-web src/Server.roc
#   .build/derby-web [PORT] [MODELS]      then open http://127.0.0.1:PORT/
#
# GET /                 the page (web/index.html), other files from web/
# GET /api/game         the current game
# POST /api/new?seed=N  a new game (seed optional)
# POST /api/act?id=K&v=V   take option K at seat 0's decision
# POST /api/undo?v=V       take back seat 0's last decision
# `v` is the `version` of the game the page shows (optional; a stale one gets 409).

Request : { method : Str, path : Str, query : List((Str, Str)) }
Response : { status : U16, kind : Str, body : List(U8) }
Game : [NoGame, Playing(PlaySession.Session)]
# Every change of the game bumps `version`; a request carrying an older `v`
# (a double click or a second tab) is refused instead of applied to a newer menu.
State : { game : Game, version : U64 }

path_of : Str -> Path.Path
path_of = |s| Path.from_os_str(OsStr.from_str(s))

json : U16, Str -> Response
json = |status, body| { status, kind: "application/json", body: body.to_utf8() }

failure : U16, Str -> Response
failure = |status, message| json(status, "{\"error\":${Json.to_str(message)}}")

reason : U16 -> Str
reason = |status| match status {
	200 => "OK"
	400 => "Bad Request"
	404 => "Not Found"
	409 => "Conflict"
	_ => "Error"
}

query_of : Str -> List((Str, Str))
query_of = |text| text.split_on("&").keep_if(|p| !p.is_empty()).map(
	|pair| match pair.split_first("=") {
		Ok({ before, after }) => (before, after)
		Err(_) => (pair, "")
	},
)

param : Request, Str -> Try(U64, [Missing])
param = |req, name| match req.query.find_first(|(k, _)| k == name) {
	Ok((_, v)) => U64.from_str(v).map_err(|_| Missing)
	Err(_) => Err(Missing)
}

read_request! : Tcp.Connection => Try(Request, [Bad(Str)])
read_request! = |conn| {
	start = conn.read_line!() ?? return Err(Bad("No request line"))
	(method, target) = match start.trim().split_on(" ") {
		[m, t, ..] => (m, t)
		_ => return Err(Bad("Malformed request line"))
	}
	var $length = 0.U64
	var $reading = True
	while $reading {
		line = conn.read_line!() ?? return Err(Bad("Truncated headers"))
		if line.trim().is_empty() {
			$reading = False
		} else {
			match line.split_first(":") {
				Ok({ before, after }) => if before.trim().with_ascii_lowercased() == "content-length" {
					$length = U64.from_str(after.trim()) ?? 0
				}
				Err(_) => {}
			}
		}
	}
	if $length > 0 {
		_ = conn.read_exactly!($length.min(1048576)) ?? return Err(Bad("Truncated body"))
	}
	(path, query) = match target.split_first("?") {
		Ok({ before, after }) => (before, query_of(after))
		Err(_) => (target, [])
	}
	Ok({ method, path, query })
}

write_response! : Tcp.Connection, Response => {}
write_response! = |conn, r| {
	head = "HTTP/1.1 ${r.status.to_str()} ${reason(r.status)}\r\nContent-Type: ${r.kind}\r\nContent-Length: ${r.body.len().to_str()}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
	_ = conn.write_bytes!(head.to_utf8().concat(r.body))
	{}
}

content_type : Str -> Str
content_type = |name| if name.ends_with(".html") {
	"text/html; charset=utf-8"
} else if name.ends_with(".js") {
	"text/javascript; charset=utf-8"
} else if name.ends_with(".css") {
	"text/css; charset=utf-8"
} else if name.ends_with(".svg") {
	"image/svg+xml"
} else {
	"application/octet-stream"
}

static! : Str => Response
static! = |path| {
	name = if path == "/" { "index.html" } else { path.drop_prefix("/") }
	if name.contains("..") or name.starts_with("/") {
		return failure(404, "Not found")
	}
	match path_of("web/${name}").read_bytes!() {
		Ok(bytes) => { status: 200, kind: content_type(name), body: bytes }
		Err(_) => failure(404, "Not found")
	}
}

game_json : U64, PlaySession.Session -> Response
game_json = |version, s| json(200, "{\"version\":${version.to_str()},${PlaySession.to_json(s).drop_prefix("{")}")

respond : State, Try(PlaySession.Session, Str) -> (State, Response)
respond = |state, result| match result {
	Ok(s) => {
		version = state.version + 1
		({ game: Playing(s), version }, game_json(version, s))
	}
	Err(e) => (state, failure(400, e))
}

stale : State, Request -> Bool
stale = |state, req| match param(req, "v") {
	Ok(v) => v != state.version
	Err(_) => False
}

handle! : Advisor.Models, State, Request => (State, Response)
handle! = |models, state, req| match (req.method, req.path, state.game) {
	("GET", "/api/game", NoGame) => (state, json(200, "{\"status\":\"none\"}"))
	("GET", "/api/game", Playing(s)) => (state, game_json(state.version, s))
	("POST", "/api/new", _) => {
		seed = match param(req, "seed") {
			Ok(n) => n
			Err(_) => Utc.now!().to_nanos_since_epoch().to_u64_wrap()
		}
		respond(state, PlaySession.new(models, seed))
	}
	("POST", "/api/act", _) | ("POST", "/api/undo", _) if stale(state, req) => (state, failure(409, "The game changed (another tab or a repeated click); reload it"))
	("POST", "/api/act", Playing(s)) => match param(req, "id") {
		Ok(id) => respond(state, PlaySession.act(models, s, id))
		Err(_) => (state, failure(400, "Missing id"))
	}
	("POST", "/api/undo", Playing(s)) => respond(state, PlaySession.undo(models, s))
	("POST", "/api/act", NoGame) | ("POST", "/api/undo", NoGame) => (state, failure(400, "Start a game first"))
	("GET", p, _) if !p.starts_with("/api/") => (state, static!(p))
	_ => (state, failure(404, "Not found"))
}

main! = |args| {
	words = args.map(OsStr.display)
	port = match words.get(0) {
		Ok(p) => U16.from_str(p) ?? 8080
		Err(_) => 8080
	}
	models_path = words.get(1) ?? "benchmarks/backward/pass4/bundle.txt"
	Stdout.line!("Loading ${models_path} ...")?
	bundle = path_of(models_path).read_utf8!()?
	models = Advisor.load(bundle).map_err(|e| BadModels(e))?
	listener = Tcp.listen!("127.0.0.1", port, Duration.seconds(5))?
	Stdout.line!("Open http://127.0.0.1:${port.to_str()}/")?
	var $state = { game: NoGame, version: 0 }
	var $running = True
	while $running {
		match listener.accept!({ accept_timeout: NoTimeout, io_timeout: Duration.millis(250) }) {
			Ok(conn) => {
				limited = conn.with_line_limit(8192)
				match read_request!(limited) {
					Ok(req) => {
						(next, response) = handle!(models, $state, req)
						$state = next
						write_response!(limited, response)
					}
					Err(Bad(why)) => {
						Stderr.line!("Bad request: ${why}") ?? {}
					}
				}
			}
			Err(Closed) => {
				$running = False
			}
			Err(_) => {}
		}
	}
	Ok({})
}
