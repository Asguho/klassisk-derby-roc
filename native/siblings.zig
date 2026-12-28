// A training group branches on a single earlier decision. The first path
// is factual. The others vary one wager (race 1) or one management plan.
// No evaluator sees the random stream, the selected action or the outcome.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const value = @import("value.zig");
const policy = @import("policy.zig");
const Snapshot = @import("backward.zig").Snapshot;

pub const width = 4;
pub const Positions = [width][9]Snapshot;
pub const Features = [width][9]value.X;
pub const Moves = [9][width]u16;

fn proposals(g: *const e.Game, current: u16, params: *const policy.Params, rng: *u64) [width]u16 {
    var buf: e.Menu = undefined;
    const legal = g.legal(&buf);
    var scores: [e.max_actions]f32 = undefined;
    if (g.phase == .manage) _ = policy.rank(g, params, legal, &scores);
    const n = @min(width, legal.len);
    var out = [1]u16{current} ** width;
    for (0..n) |i| {
        var best = i;
        if (i == 0) {
            best = std.mem.indexOfScalar(u16, legal, current).?;
        } else if (i == width - 1) {
            // Reserve one unfiltered alternative for coverage.
            best = i + t.index(rng, @intCast(legal.len - i));
        } else if (g.phase == .manage) {
            for (i + 1..legal.len) |j| {
                if (scores[j] > scores[best]) best = j;
            }
        } else {
            const preferred = if (i == 1) policy.bet(g) else 0;
            best = if (std.mem.indexOfScalar(u16, legal[i..], preferred)) |k| i + k else i + t.index(rng, @intCast(legal.len - i));
        }
        out[i] = legal[best];
        std.mem.swap(u16, &legal[i], &legal[best]);
        if (g.phase == .manage) std.mem.swap(f32, &scores[i], &scores[best]);
    }
    return out;
}

fn checkpoint(g: *const e.Game, a: u16, us: u8, stream: u64) Snapshot {
    var s = Snapshot{ .game = g.*, .action = a, .us = us, .stream = stream };
    s.game.seed = 0;
    return s;
}

fn alternative(root: *const e.Game, action: u16, us: u8, stream: u64, players: anytype, seats: *const [3]u8, x: *value.X, out: *Snapshot) bool {
    var g = root.*;
    g.apply(action);
    while (!g.terminal() and g.w.race == root.w.race) g.apply(players.action(&g, seats[g.actor]));
    if (g.terminal()) return false;
    std.debug.assert(g.phase == .manage and g.idx == 0);
    x.* = value.field(&g.w, us);
    const r = g.w.race;
    while (!g.terminal() and g.w.race == r) {
        const a = players.action(&g, seats[g.actor]);
        if (g.idx + 1 == g.w.count) {
            if (g.phase == .insurance) {
                out.* = checkpoint(&g, a, us, stream);
                return true;
            }
            if (g.phase == .entry) out.* = checkpoint(&g, a, us, stream);
        }
        g.apply(a);
    }
    // A race cancelled at the registration deadline has no insurance turn.
    return g.phase != .frontier;
}

pub fn collect(seed: u64, seat: u8, symmetric: bool, players: anytype, seats: *const [3]u8, positions: *Positions, x: *Features, moves: *Moves, final: *value.V) bool {
    var rng = t.mix(seed ^ 0x7d47231);
    const us = if (symmetric) t.bank else seat;
    var g = e.Game.init(seed);
    var assigned = [_]bool{false} ** 9;
    var streams: [9]u64 = undefined;
    for (&streams, 0..) |*s, k| s.* = t.mix(seed ^ (0xd41002 + k * 100003));
    while (!g.terminal()) {
        const r = g.w.race;
        const a = players.action(&g, seats[g.actor]);
        if (g.phase == .manage and g.idx == 0) x[0][r - 2] = value.field(&g.w, us);
        if (r >= 2 and (g.phase == .entry or g.phase == .insurance) and g.idx + 1 == g.w.count)
            positions[0][r - 2] = checkpoint(&g, a, us, streams[r - 2]);
        if (r < 10 and g.actor == seat and (g.phase == .manage or (r == 1 and g.phase == .bet))) {
            const k = r - 1;
            const params = &players.params[seats[seat] - 2];
            const options = proposals(&g, a, params, &rng);
            assigned[k] = true;
            moves[k] = options;
            for (1..width) |j| {
                if (options[j] != a and !alternative(&g, options[j], us, streams[k], players, seats, &x[j][k], &positions[j][k])) return false;
            }
        }
        g.apply(a);
    }
    if (g.phase != .done) return false;
    const sc = g.w.score();
    for (t.seats) |p| final[p] = policy.f(sc.utility[p]) / 6;
    for (0..9) |k| {
        if (!assigned[k]) moves[k] = .{0} ** width;
        for (1..width) |j| {
            if (moves[k][j] == moves[k][0]) {
                x[j][k] = x[0][k];
                positions[j][k] = positions[0][k];
            }
        }
    }
    return true;
}
