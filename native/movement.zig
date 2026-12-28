// Learn the difference in game value between moving either stablemate first.
// Both alternatives use the same featurizer and the same scalar network.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const value = @import("value.zig");
const bot = @import("policy.zig");
const forecast = @import("forecast.zig");
const f = bot.f;
pub const X = [2][64]f32;
pub const Y = [2]f32;

fn flag(v: bool) f32 {
    return @floatFromInt(@intFromBool(v));
}
fn describe(g: *const e.Game, swap: bool, x: *[64]f32) void {
    const s = &g.tr;
    const r = s.rs[s.cursor + @as(u8, @intFromBool(swap))];
    const p = r.owner;
    const w = &g.w;
    const h = r.id;
    const left = r.goal() - r.pos;
    const c = h % 5;
    x[0] = f(r.edge()) / 1920;
    x[1] = @min(1, f(left) / 10);
    for (0..4) |i| x[2 + i] = f(t.program[h][(s.round + i) % 12]) / 6;
    x[6] = flag(r.skip != 0 or r.wait != 0);
    x[7] = flag(r.wait != 0);
    x[8] = flag(r.skip != 0);
    x[9] = flag(r.star);
    x[10] = flag(r.steady);
    // Column 11 is the shared MLP's mask for inactive alternatives.
    x[12] = f(r.last) / 6;
    var tr = s.*;
    tr.order(swap);
    x[13] = flag(tr.event == .blue);
    x[14] = flag(tr.event == .red);
    x[15] = flag(tr.event == .blue and tr.stretch);

    // Probe just the next movement card. Weight the unseen physical
    // copies, or use the known top card after the unknown part is gone.
    const d = &s.deck;
    const n = if (tr.event == .blue and d.unknown != 0) d.unknown else 1;
    const rate = 1 / f(n);
    for (0..n) |i| {
        var next = tr;
        if (next.event == .blue) {
            next.resolve(if (d.unknown != 0) d.unseen(i) else d.bottom[d.head & 31]);
            if (next.event == .fall) next.fall(false);
        }
        const runner = next.rs[s.cursor];
        const won = next.event == .won;
        x[16] += rate * flag(won);
        x[17] += rate * flag(runner.out);
        x[18] += rate * (f(runner.edge()) - f(r.edge())) / 360;
        x[19] += rate * flag(next.event == .red);
        if (won) {
            var buf: [6]e.track.Runner = undefined;
            x[20] += rate * f(e.track.Track.odds(next.placing(&buf))) / 20;
        }
    }
    const a = (p + 1) % 3;
    const b = (p + 2) % 3;
    const bet = g.wager(p, c) + @as(i32, @intFromBool(g.tips[c] == p)) * 1000;
    const other = @max(g.wager(a, c), g.wager(b, c)) + @as(i32, @intFromBool(g.tips[c] == a or g.tips[c] == b)) * 1000;
    const pool = if (t.chart[w.race] & t.bit(c) != 0) t.stake[w.race] else 0;
    x[21] = f(bet - other) / 2000;
    x[22] = f(pool) * (f(w.ps[p].shares) - f(@max(w.ps[a].shares, w.ps[b].shares))) / 20000;
    x[23] = bot.weight(w.race, h, w.wins[h]) * 0.4;
    x[24 + h] = 1;
}

pub fn encode(g: *const e.Game) X {
    var x: X = @splat(@splat(0));
    describe(g, false, &x[0]);
    describe(g, true, &x[1]);
    const p = g.actor;
    const wealth = g.w.score().wealth;
    var leader: f32 = 0;
    var rival: f32 = 0;
    var active: f32 = 0;
    for (g.tr.field()) |r| {
        if (r.out) continue;
        active += 1;
        if (r.owner == p) continue;
        leader = @max(leader, f(r.edge()) / 1920);
        rival = @max(rival, bot.runnerWeight(&g.w, r));
    }
    for (0..2) |k| {
        const h = &x[k];
        const mate = &x[1 - k];
        for ([_]usize{ 0, 1, 6, 9, 13, 14, 15, 16, 18, 21 }, 0..) |j, i| h[44 + i] = mate[j];
        h[54] = h[0] - mate[0];
        h[55] = h[0] - leader;
        h[56] = rival * 0.4;
        h[57] = active / 6;
        h[58] = f(g.tr.cursor) / 5;
        h[59] = f(g.w.race) * 0.1;
        h[60] = f(t.prize[g.w.race][0]) / 100000;
        h[61] = f(wealth[p] - @max(wealth[(p + 1) % 3], wealth[(p + 2) % 3])) / 600000;
        h[62] = f(g.tr.deck.unknown) / 30;
        h[63] = f(g.red.unknown) / 30;
    }
    return x;
}

// Softmax(logits)[0] - softmax(logits)[1] equals tanh of half their
// difference. The target is game win share for keeping minus swapping.
pub fn advantage(net: *const value.Net, x: *const X) f32 {
    return std.math.tanh((net.raw(&x[0]) - net.raw(&x[1])) * 0.5);
}

// A pair of ordinary moves often leaves the same two runners in the
// same positions. A future choice of order is available again next turn.
// This is a budget heuristic. Equal positions, card releases and waiting
// runners can all break the symmetry.
pub const Urgency = enum(u8) { quiet, early, late, finish };
pub fn urgency(g: *const e.Game) Urgency {
    const s = &g.tr;
    const a = s.rs[s.cursor];
    const b = s.rs[s.cursor + 1];
    var left = s.*;
    var right = s.*;
    left.order(false);
    right.order(true);
    if ((left.event == .blue and left.stretch) or (right.event == .blue and right.stretch)) return .finish;
    if (left.event == .turn and right.event == .turn and s.waiting == 0 and
        a.skip <= 1 and b.skip <= 1 and left.rs[s.cursor].edge() != right.rs[s.cursor].edge()) return .quiet;
    return if (@max(a.edge(), b.edge()) >= 1200) .late else .early;
}

const Positions = struct {
    states: [10]e.Game = undefined,
    count: [10]u32 = .{0} ** 10,
};

// One uniformly chosen eligible decision in each race. Selecting a
// reservoir slot and generating labels never consume the game's stream.
fn positions(ctx: anytype, payout: *const forecast.Net, seed: u64, out: *Positions) void {
    var g = e.Game.init(seed);
    var random = t.mix(seed ^ 0x7650867719c6);
    while (!g.terminal()) {
        const r = g.w.race - 1;
        if (g.phase == .order) {
            out.count[r] += 1;
            if (t.index(&random, out.count[r]) == 0) out.states[r] = g;
            if (t.index(&random, 5) == 0) {
                g.apply(@intCast(t.index(&random, 2)));
                continue;
            }
        }
        g.apply(if (g.phase == .bet) payout.bet(&g, 7) else bot.choose(&g, ctx.params));
    }
}

pub fn collect(ctx: anytype, payout: *const forecast.Net, seed: u64, draws: u32, x: *[10]X, y: *[10]Y) void {
    var sample = Positions{};
    positions(ctx, payout, seed, &sample);
    for (sample.count, 0..) |n, k| {
        if (n == 0) continue;
        const state = &sample.states[k];
        x[k] = encode(state);
        const stream = t.mix(seed ^ (0xc726ad3 + k * 100003));
        for (0..2) |i| {
            const st = ctx.evaluate(state, @intCast(i), stream, draws, 1);
            y[k][i] = if (st.failed > 0) -1 else @floatCast(st.sum / @as(f64, @floatFromInt(draws)));
        }
    }
}

// Keep the sample used to judge decisions independent of every search
// prefix. Each pair of candidate orders uses the same streams.
pub const Trial = [14]f32;
pub fn study(ctx: anytype, payout: *const forecast.Net, net: *const value.Net, seed: u64, draws: u32, out: *[10]Trial) void {
    var sample = Positions{};
    positions(ctx, payout, seed, &sample);
    for (sample.count, 0..) |n, k| {
        if (n == 0) continue;
        const state = &sample.states[k];
        const audit = t.mix(seed ^ (0xef046af695 + k * 100003));
        const screen = t.mix(seed ^ (0x62f20d940a + k * 100003));
        var probe: [2][256]f32 = undefined;
        var target: [2]f64 = undefined;
        for (0..2) |a| {
            const st = ctx.evaluate(state, @intCast(a), audit, draws, 1);
            const test_set = ctx.samples(state, @intCast(a), screen, 256, 1, &probe[a]);
            if (st.failed > 0 or test_set.failed > 0) break;
            target[a] = st.sum / @as(f64, @floatFromInt(draws));
        } else {
            const row = &out[k];
            row[0] = f(n);
            row[1] = f(bot.choose(state, ctx.params));
            row[2] = advantage(net, &encode(state));
            row[3] = f(@intFromEnum(urgency(state)));
            row[4] = @floatCast(target[0] - target[1]);
            var sums = [2]f64{ 0, 0 };
            for (1..257) |i| {
                for (0..2) |a| sums[a] += probe[a][i - 1];
                if (std.math.isPowerOfTwo(i)) row[5 + std.math.log2_int(usize, i)] = @as(f32, @floatCast(sums[0])) - @as(f32, @floatCast(sums[1]));
            }
        }
    }
}
