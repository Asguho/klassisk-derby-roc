// Evaluate registrations after predicting the rest of the field. The model
// compares full-game outcomes of sibling entries, including cancellation.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const value = @import("value.zig");
const bot = @import("policy.zig");
const f = bot.f;
const check = @import("checklist.zig");
const forecast = @import("forecast.zig");

pub const width = 4;
pub const Context = struct {
    params: *const bot.Params,
    payout: *const forecast.Net,
    checklist: bool = false,

    fn project(ctx: Context, root: *const e.Game, action: u16, x: *value.X) e.Game {
        var g = root.*;
        g.seed = 0;
        const p = root.actor;
        g.apply(action);
        while (g.phase == .entry or g.phase == .jockey) {
            g.apply(if (ctx.checklist and g.phase == .entry) check.choose(&g) else bot.choose(&g, ctx.params));
        }
        // The last declaration may cancel a race without any runner fees.
        // Keep the features in the same time frame as a played race.
        const active = g.phase == .bet;
        const before = if (active) g.w else root.w;
        x.* = value.encode(&before);
        for (x) |*row| {
            @memset(row[18..21], 0);
            @memset(row[40..43], 0);
            @memset(row[57..64], 0);
            row[47] = @floatFromInt(@intFromBool(!active));
        }
        if (!active) return g;
        const w = &g.w;
        const r = w.race;
        const mask: u8 = if (ctx.checklist) @intCast(t.bit(p)) else 7;
        const prediction = ctx.payout.predict(&forecast.encode(&g.tr, mask), g.tr.n);
        var pool = [_]f32{0} ** 5;
        var extra: f32 = 0;
        var total: f32 = 0;
        for (g.tr.field(), 0..) |runner, i| {
            const color = runner.id % 5;
            const y = prediction[i];
            pool[color] += y[1];
            if (t.chart[r] & t.bit(color) != 0) extra += y[1] * f(t.stake[r]);
            total += y[0] / @max(0.001, 1 - y[0]);
        }
        var best: u16 = 0;
        for (1..5) |c| {
            if (pool[c] > pool[best]) best = @intCast(c);
        }
        var post = before;
        post.pot += @intFromFloat(extra);
        const score = post.score();
        var lead: value.V = undefined;
        for (t.seats) |q| lead[q] = f(score.wealth[q]) / 600000;
        for (g.tr.field(), 0..) |runner, i| {
            const q = runner.owner;
            const prob = prediction[i][0];
            // Approximate second place by removing each possible winner
            // and proportionally redistributing the remaining mass.
            const second = prob * (total - prob / @max(0.001, 1 - prob));
            const gross = (prob * f(t.prize[r][0]) + second * f(t.prize[r][1])) * 0.00001;
            const service = if (runner.star) gross * 0.2 else 0;
            const appreciation = prob * f(t.prices[runner.id]) * 0.00001;
            const row = &x[q];
            row[18] += prob;
            row[19] += second;
            row[20] += 0.5;
            row[40] += gross - service;
            row[41] += appreciation;
            row[57] = @max(row[57], prob);
            lead[q] += gross - service + appreciation;
            if (w.owner[20] != t.bank) lead[w.owner[20]] += service;
        }
        while (g.phase == .bet) {
            const q = g.actor;
            const b = if (ctx.checklist and p != q)
                check.bet(&g, q)
            else if (pool[best] >= 1)
                bot.allIn(w.ps[q].cash, best + 1)
            else
                0;
            var expected: f32 = 0;
            inline for (t.chips, 0..) |chip, i| {
                const c = (b >> (i * 3)) & 7;
                if (c != 0) expected += f(chip) * (pool[c - 1] - 1);
            }
            lead[q] += expected * 0.00001;
            x[q][58] = expected * 0.0001;
            g.apply(b);
        }
        for (t.seats) |q| {
            const a = (q + 1) % 3;
            const b = (q + 2) % 3;
            const row = &x[q];
            row[42] = @max(x[a][18], x[b][18]);
            row[59] = lead[q] - @max(lead[a], lead[b]);
            row[60] = lead[q];
            row[61] = f(g.tr.n) / 6;
            row[62] = extra * 0.00001;
            row[63] = @min(1, f(w.ps[q].cash) * 0.0005);
        }
        return g;
    }

    pub fn choose(ctx: Context, root: *const e.Game, net: *const value.Net) u16 {
        var buf: [211]u16 = undefined;
        const legal = root.entries(root.actor, &buf);
        if (legal.len == 1) return legal[0];
        const base = bot.entry(root);
        var best = base;
        var high: f32 = -1;
        for (legal) |a| {
            var x: value.X = undefined;
            const g = ctx.project(root, a, &x);
            if (g.phase == .frontier) continue;
            const v = if (g.phase == .done)
                f(g.w.score().utility[root.actor]) / 6
            else
                net.predict(&x, &root.w)[root.actor];
            if (v > high or (v == high and a == base)) {
                high = v;
                best = a;
            }
        }
        return best;
    }

    fn sample(ctx: Context, root: *const e.Game, a: u16, seed: u64, n: u32, net: *const value.Net, x: *value.X) value.V {
        var start = ctx.project(root, a, x);
        while (start.phase == .insurance and start.idx + 1 < start.w.count) start.apply(check.choose(&start));
        var sum = value.V{ 0, 0, 0 };
        var count: u32 = 0;
        for (0..n) |i| {
            var s = start;
            s.seed = t.mix(seed +% t.stride *% i);
            while (!s.terminal() and s.w.race == root.w.race) s.applyRollout(bot.choose(&s, ctx.params), 7);
            if (s.phase == .frontier) continue;
            if (s.phase == .done) {
                const sc = s.w.score();
                for (t.seats) |q| sum[q] += f(sc.utility[q]) / 6;
            } else {
                const v = net.predict(&value.encode(&s.w), &s.w);
                for (t.seats) |q| sum[q] += v[q];
            }
            count += 1;
            if (start.phase != .insurance) break;
        }
        for (&sum) |*v| v.* = if (count == 0) -1 else v.* / f(count);
        return sum;
    }

    pub fn collect(ctx: Context, seed: u64, n: u32, net: *const value.Net, x: *[10][width]value.X, y: *[10][width]value.V, actors: *[10]u8) void {
        var g = e.Game.init(seed);
        var rng = t.mix(seed ^ 0x57f9eb3);
        var target = t.index(&rng, 3);
        while (!g.terminal()) {
            if (g.phase == .entry and g.idx == @min(target, g.w.count - 1)) {
                const r = g.w.race - 1;
                const p = g.actor;
                var buf: [211]u16 = undefined;
                const legal = g.entries(p, &buf);
                if (legal.len > 1) {
                    var choices: [width]u16 = undefined;
                    choices[0] = bot.entry(&g);
                    choices[1] = 0;
                    var count: usize = 2;
                    var left = legal.len;
                    while (count < width and left > 0) {
                        const at = t.index(&rng, @intCast(left));
                        const a = legal[at];
                        left -= 1;
                        legal[at] = legal[left];
                        if (std.mem.indexOfScalar(u16, choices[0..count], a) == null) {
                            choices[count] = a;
                            count += 1;
                        }
                    }
                    const stream = t.mix(rng ^ 0xf146ab29);
                    actors[r] = p;
                    for (0..width) |j| {
                        if (j >= count) {
                            x[r][j] = x[r][j - count];
                            y[r][j] = y[r][j - count];
                        } else {
                            y[r][j] = ctx.sample(&g, choices[j], stream, n, net, &x[r][j]);
                        }
                    }
                }
                // Compare simultaneous siblings at a single seat per race.
                while (g.phase == .entry) g.apply(bot.entry(&g));
                target = t.index(&rng, 3);
                continue;
            }
            if (g.phase == .manage and t.index(&rng, 100) < 8) {
                var menu: e.Menu = undefined;
                const legal = g.legal(&menu);
                g.apply(legal[t.index(&rng, @intCast(legal.len))]);
            } else if (g.phase == .bet) {
                g.apply(ctx.payout.bet(&g, 7));
            } else g.apply(bot.choose(&g, ctx.params));
        }
    }
};
