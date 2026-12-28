// Learn a fast pre-race forecast of first place and gross winnings per
// krone for each runner. The labels use the track alone. Withdrawals for
// financial reasons are still handled by the full game in search and play.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const bot = @import("policy.zig");
const check = @import("checklist.zig");

pub const tokens = 102;
pub const X = [6][3]u8;
pub const Y = [6][2]f32;
const H = @Vector(32, f32);
const Row = [32]f32;

pub fn encode(tr: *const e.track.Track, front: u8) X {
    var x: X = .{.{tokens} ** 3} ** 6;
    for (tr.field(), 0..) |r, i| {
        // Normal start, miss the first turn, or start three fields ahead.
        const start: u8 = if (r.skip != 0) 20 else if (r.pos != 0) 40 else 0;
        var pair: u8 = 0;
        if (front & t.bit(r.owner) != 0) {
            if (i + 1 < tr.n and tr.rs[i + 1].owner == r.owner) pair = 1;
            if (i > 0 and tr.rs[i - 1].owner == r.owner) pair = 2;
        }
        x[i] = .{
            r.id + start,
            60 + (tr.n - 1) * 6 + @as(u8, @intCast(i)),
            96 + pair + @as(u8, @intFromBool(r.star)) * 3,
        };
    }
    return x;
}

pub const Net = extern struct {
    embedding: [tokens]Row,
    runner: [32]Row,
    field: [32]Row,
    bias: Row,
    win: Row,
    gross: Row,

    pub fn predict(net: *const Net, x: *const X, n: u8) Y {
        const zero: H = @splat(0);
        var hidden: [6]H = undefined;
        var sum = zero;
        for (x[0..n], 0..) |a, i| {
            const z = @as(H, net.embedding[a[0]]) + @as(H, net.embedding[a[1]]) + @as(H, net.embedding[a[2]]);
            hidden[i] = @max(zero, z);
            sum += hidden[i];
        }
        const mean = sum / @as(H, @splat(bot.f(n)));
        var context: H = net.bias;
        for (0..32) |k| context += @as(H, @splat(mean[k])) * @as(H, net.field[k]);
        var y = std.mem.zeroes(Y);
        var high: f32 = -1e30;
        for (hidden[0..n], 0..) |h, i| {
            var z = context;
            for (0..32) |k| {
                if (h[k] > 0) z += @as(H, @splat(h[k])) * @as(H, net.runner[k]);
            }
            const u = @max(z, zero);
            const first = @reduce(.Add, u * @as(H, net.win));
            const gross = @reduce(.Add, u * @as(H, net.gross));
            y[i] = .{ first, @exp(gross) };
            high = @max(first, high);
        }
        var scale: f32 = 0;
        for (y[0..n]) |*v| {
            v[0] = @exp(v[0] - high);
            scale += v[0];
        }
        for (y[0..n]) |*v| v[0] /= scale;
        return y;
    }
    pub fn bet(net: *const Net, g: *const e.Game, front: u8) u16 {
        const y = net.predict(&encode(&g.tr, front), g.tr.n);
        var pool = [_]f32{0} ** 5;
        for (g.tr.field(), 0..) |r, i| pool[r.id % 5] += y[i][1];
        var best: u16 = 0;
        for (1..5) |c| {
            if (pool[c] > pool[best]) best = @intCast(c);
        }
        if (pool[best] < 1) return 0;
        return bot.allIn(g.w.ps[g.actor].cash, best + 1);
    }
};

fn target(initial: *const e.track.Track, seed: u64, draws: u32) Y {
    var y = std.mem.zeroes(Y);
    var index: [20]u8 = undefined;
    for (initial.field(), 0..) |r, i| index[r.id] = @intCast(i);
    for (0..draws) |i| {
        var tr = initial.*;
        var rng = t.mix(seed +% i *% t.stride);
        for (0..10000) |_| {
            switch (tr.event) {
                .turn => tr.turn(false),
                .blue => tr.blue(&rng),
                .red, .lame => tr.next(),
                .order => tr.order(tr.rs[tr.cursor + 1].edge() > tr.cur().edge()),
                .fall => tr.fall(false),
                .abandoned => break,
                .won => {
                    var buf: [6]e.track.Runner = undefined;
                    const order = tr.placing(&buf);
                    const row = &y[index[order[0].id]];
                    row[0] += 1;
                    row[1] += bot.f(e.track.Track.odds(order));
                    break;
                },
            }
        }
    }
    for (y[0..initial.n]) |*row| {
        row[0] /= bot.f(draws);
        row[1] /= bot.f(draws);
    }
    return y;
}

pub fn collect(seed: u64, params: *const bot.Params, draws: u32, x: *[10]X, y: *[10]Y, prior: *[10]u8) void {
    var g = e.Game.init(seed);
    var rng = t.mix(seed ^ 0x75799603);
    while (!g.terminal()) {
        if (g.phase == .bet and g.idx == 0) {
            const k = g.w.race - 1;
            var race = g;
            // Occasional counterfactual stars give the model data about
            // rare assignments without modifying the played game.
            if (t.index(&rng, 5) == 0) {
                const at = t.index(&rng, race.tr.n);
                for (race.tr.rs[0..race.tr.n], 0..) |*r, j| {
                    if (r.owner == race.tr.rs[at].owner) r.star = j == at;
                }
            }
            race.w.ps[race.actor].cash = 1800;
            prior[k] = @intCast(bot.bet(&race) & 7);
            x[k] = encode(&race.tr, 7);
            y[k] = target(&race.tr, t.mix(seed ^ (0x5764d2 + @as(u64, k) * 100003)), draws);
        }
        if (g.phase == .manage and t.index(&rng, 100) < 15) {
            var buf: e.Menu = undefined;
            const legal = g.legal(&buf);
            g.apply(legal[t.index(&rng, @intCast(legal.len))]);
        } else if (g.phase == .entry and t.index(&rng, 5) == 0) {
            g.apply(check.choose(&g));
        } else g.apply(bot.choose(&g, params));
    }
}
