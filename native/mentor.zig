// Learn to rank trades against the original player. The network sees only
// the result of our trade. Training targets include subsequent BI replies.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const value = @import("value.zig");
const bot = @import("policy.zig");
const check = @import("checklist.zig");
const teacher = @import("teacher.zig");
const backward = @import("backward.zig");
const search = @import("search.zig");

pub const width = 8;
pub const X = [width]value.X;
pub const Y = [width]value.V;

// Compare several likely actions with alternatives from the rest of the
// menu. The first is the current neural shortlist leader. Sample without
// replacement unless the entire menu has fewer than eight legal actions.
fn proposals(g: *const e.Game, ctx: search.Context, rng: *u64) [width]u16 {
    var menu: e.Menu = undefined;
    const legal = g.legal(&menu);
    var scores: [e.max_actions]f32 = undefined;
    const fast = bot.rank(g, ctx.params, legal, &scores);
    const p = g.actor;
    for (legal, 0..) |a, i| {
        var w = g.w;
        w.plan(p, a);
        const v = ctx.manager.?.predict(&teacher.encode(&w, g.idx + 1), &w)[p];
        scores[i] = 0.6 * scores[i] + 160 * v;
    }
    var out: [width]u16 = undefined;
    const n = @min(width, legal.len);
    for (0..n) |i| {
        var best = i;
        if (i < 4) {
            for (i + 1..legal.len) |j| {
                if (scores[j] > scores[best]) best = j;
            }
        } else {
            const random = i + t.index(rng, @intCast(legal.len - i));
            const candidate = if (i == 4) fast else if (i == 5) 0 else legal[random];
            best = if (std.mem.indexOfScalar(u16, legal[i..], candidate)) |j| i + j else random;
        }
        out[i] = legal[best];
        std.mem.swap(u16, &legal[i], &legal[best]);
        std.mem.swap(f32, &scores[i], &scores[best]);
    }
    for (n..width) |i| out[i] = out[i % n];
    return out;
}

fn evaluate(ctx: search.Context, g: *const e.Game, a: u16, seed: u64, draws: u32) value.V {
    const prefix = ctx.prepare(g, a);
    if (prefix.action) |action| {
        const s = backward.Snapshot{ .game = prefix.game, .action = action, .us = g.actor, .stream = seed };
        return backward.target(&s, ctx.params, ctx.net, draws, value.Mixing.fromFeatures(ctx.cfg.features));
    }
    // A canceled race may already have reached the next market or payout.
    const end = &prefix.game;
    if (end.phase == .frontier) return .{ -1, -1, -1 };
    if (end.phase == .done) {
        const sc = end.w.score();
        var out: value.V = undefined;
        for (t.seats) |p| out[p] = bot.f(sc.utility[p]) / 6;
        return out;
    }
    return ctx.net.predict(&value.field(&end.w, g.actor), &end.w);
}

pub fn collect(base: search.Context, nets: *const [9]value.Net, seed: u64, draws: u32, x: *[9]X, y: *[9]Y) void {
    var ctx = base;
    var g = e.Game.init(seed);
    var rng = t.mix(seed ^ 0x916df855);
    const p = t.index(&rng, 3);
    while (!g.terminal()) {
        const r = g.w.race;
        ctx.net = &nets[@min(8, r - 1)];
        if (g.actor != p) {
            g.apply(if (g.phase == .manage) ctx.opponent.?.choose(&g) else check.choose(&g));
        } else if (g.phase != .manage) {
            g.apply(ctx.choose(&g));
        } else {
            const actions = proposals(&g, ctx, &rng);
            const stream = t.mix(seed ^ (0x4abc7 + 100003 * @as(u64, r)));
            var best = actions[0];
            var high: f32 = -1;
            for (actions, 0..) |a, i| {
                var w = g.w;
                w.plan(g.actor, a);
                x[r - 2][i] = value.after(&w, g.actor, g.idx + 1);
                const v = evaluate(ctx, &g, a, stream, draws);
                y[r - 2][i] = v;
                if (v[p] > high) {
                    best = a;
                    high = v[p];
                }
            }
            // Explore occasionally. Applying the real action still uses the
            // untouched game's stream, never the draws that selected it.
            if (t.index(&rng, 100) < 8) best = actions[t.index(&rng, width)];
            g.apply(best);
        }
    }
}
