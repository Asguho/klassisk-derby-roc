// Distill the expected return of a management successor, including replies.
// Compare eight sibling actions at a time under the same sixteen race streams.
const e = @import("game.zig");
const t = e.t;
const Game = e.Game;
const value = @import("value.zig");
const bot = @import("policy.zig");
const check = @import("checklist.zig");
const std = @import("std");
pub const K = 8;

pub fn encode(w: *const e.m.World, idx: u8) value.X {
    var x = value.encode(w);
    for (t.seats) |p| {
        const a = &x[p];
        a[57] = 0;
        a[58] = 0;
        for (w.order[0..w.count], 0..) |q, i| {
            if (q == p and i >= idx) {
                a[57] = 1;
                a[58] = bot.f(i - idx);
            }
        }
        a[59] = bot.f(w.count - idx);
        a[60] = a[20] * a[40];
    }
    return x;
}
fn sample(g: *const Game, a: u16, params: *const bot.Params, net: *const value.Net, seed: u64, n: u32, x: *value.X, y: *value.V) void {
    var base = g.*;
    base.apply(a);
    x.* = encode(&base.w, g.idx + 1);
    while (base.phase == .manage) base.apply(bot.choose(&base, params));
    var sum = value.V{ 0, 0, 0 };
    var count: u32 = 0;
    for (0..n) |i| {
        var s = base;
        s.seed = t.mix(seed +% t.stride *% i);
        while (s.w.race == g.w.race and !s.terminal()) s.apply(bot.choose(&s, params));
        if (s.phase == .frontier) continue;
        count += 1;
        if (s.phase == .done) {
            const u = s.w.score().utility;
            for (t.seats) |p| sum[p] += bot.f(u[p]) / 6;
        } else {
            const input = value.encode(&s.w);
            const v = net.predict(&input, &s.w);
            for (t.seats) |p| sum[p] += v[p];
        }
    }
    for (t.seats) |p| y[p] = if (count == 0) -1 else sum[p] / bot.f(count);
}

pub fn group(g: *const Game, params: *const bot.Params, net: *const value.Net, rng: *u64, n: u32, x: [*]value.X, y: [*]value.V) u16 {
    var buf: e.Menu = undefined;
    const legal = g.legal(&buf);
    var scores: [e.max_actions]f32 = undefined;
    const base = bot.rank(g, params, legal, &scores);
    const seed = t.mix(rng.*);
    // Half exploit the current prior. Include pass, one checklist candidate
    // and two uniformly sampled alternatives to expose blind spots.
    var actions: [K]u16 = undefined;
    for (0..4) |i| {
        var high: usize = 0;
        for (legal, 0..) |_, j| {
            if (scores[j] > scores[high]) high = j;
        }
        actions[i] = legal[high];
        scores[high] = -1e30;
    }
    actions[4] = 0;
    actions[5] = check.choose(g);
    for (6..K) |i| actions[i] = legal[t.index(rng, @intCast(legal.len))];
    for (actions, 0..) |a, i| sample(g, a, params, net, seed, n, &x[i], &y[i]);
    return if (t.index(rng, 10) < 2) actions[t.index(rng, K)] else base;
}
