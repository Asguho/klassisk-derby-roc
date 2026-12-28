// Fast rollout policy. Utilities are in thousands of kroner. Python learns
// the marginal values by playing perturbed policies against a league.
const std = @import("std");
const e = @import("game.zig");
const check = @import("checklist.zig");
const t = e.t;
const m = e.m;
const Game = e.Game;
pub const Params = [10][32]f32;
pub fn f(x: anytype) f32 {
    return @floatFromInt(x);
}
pub fn weight(r: u8, h: usize, wins: u8) f32 {
    return @floatCast(t.ratings[@as(usize, @max(r, 2)) - 2][h + if (r == 7 and wins == 0) @as(usize, 20) else 0]);
}
pub fn runnerWeight(w: *const m.World, r: e.track.Runner) f32 {
    return weight(w.race, r.id, w.wins[r.id]) * (if (r.star) @as(f32, 1.28) else 1);
}
fn add(pair: *[2]f32, x: f32) void {
    pair[1] = @max(pair[1], @min(pair[0], x));
    pair[0] = @max(pair[0], x);
}
// A market menu can contain hundreds of plans. Horse prices and ratings
// do not change between siblings. Resolve them once, then track the two
// best runners in four race categories using four SIMD lanes.
const Strengths = @Vector(4, f32);
const Horse = struct {
    scores: Strengths,
    price: f32,
    bonus: f32,
    eligible: bool,
    fn init(w: *const m.World, i: usize, k: *const [32]f32, late: bool) Horse {
        const r = w.race;
        const wins = w.wins[i];
        const price = f(w.value(i)) * 0.001;
        const eligible = !late and w.eligible(i);
        return .{
            .price = price,
            .bonus = if (wins == 0 and r < 9) k[20] * weight(9, i, 0) else 0,
            .eligible = eligible,
            .scores = .{
                if (eligible) weight(r, i, wins) * (1 + k[18] * f(t.prices[i]) * 0.0001) - price * k[19] * 0.1 else 0,
                if (r < 6 and i / 5 == 1) weight(6, i, 0) else 0,
                if (r < 8 and i / 5 == 2) weight(8, i, 0) else 0,
                if (r < 10 and wins > 0) weight(10, i, wins) else 0,
            },
        };
    }
};
const Eval = struct {
    p: u8,
    k: *const [32]f32,
    other: f32,
    share: f32,
    max_shares: f32,
    rent: f32,
    owned: u32,
    field: [20]Horse = undefined,
    fn init(g: *const Game, k: *const [32]f32, comptime late: bool) Eval {
        const w = &g.w;
        const p = g.actor;
        var other: f32 = 0;
        var rent: f32 = 0;
        var total: f32 = 0;
        var max_shares: f32 = 0;
        for (t.seats) |q| {
            total += f(w.ps[q].shares);
            if (q == p) continue;
            rent += f(t.rents[w.ps[q].row]) * 0.001;
            max_shares = @max(max_shares, f(w.ps[q].shares));
            // After registration a new title cannot enter the current
            // race. Its immediate race strength and entry cost are zero.
            if (late) continue;
            var top = [_]f32{ 0, 0 };
            var rivals = w.horses(q) & ~w.sick;
            while (rivals != 0) : (rivals &= rivals - 1) {
                const h = @ctz(rivals);
                if (t.eligible(w.race, h, w.wins[h])) add(&top, weight(w.race, h, w.wins[h]));
            }
            other += top[0] + top[1];
        }
        const owned = w.horses(p);
        var result = Eval{ .p = p, .owned = owned, .k = k, .other = other, .share = k[23] + f(w.pot) * 0.0001 * k[24] + k[25] * total * 0.1, .rent = rent, .max_shares = max_shares };
        if (!late) {
            for (&result.field, 0..) |*h, i| h.* = Horse.init(w, i, k, false);
        }
        return result;
    }
    fn update(mask: u32, action: u8) u32 {
        if (action >= m.buy and action < m.buy + 20) return mask | t.bit(action - m.buy);
        if (action >= m.sell and action < m.sell + 20) return mask & ~t.bit(action - m.sell);
        return mask;
    }
    fn after(v: *const Eval, a: u16) u32 {
        return update(update(v.owned, @truncate(a)), @truncate(a >> 8));
    }
    fn score(v: *const Eval, w: *const m.World, horses: u32, comptime late: bool) f32 {
        const p = v.p;
        const k = v.k;
        const me = w.ps[p];
        const r = w.race;
        const cash = f(me.cash) * 0.001;
        var x = cash - f(me.debt()) * 0.001;
        var first: Strengths = @splat(0);
        var second: Strengths = @splat(0);
        const count = f(@popCount(horses));
        var entries: u8 = 0;
        var mask = horses;
        while (mask != 0) : (mask &= mask - 1) {
            const i = @ctz(mask);
            const h = if (late) Horse.init(w, i, k, true) else v.field[i];
            x += h.price;
            x += h.bonus;
            entries += @intFromBool(h.eligible);
            second = @max(second, @min(first, h.scores));
            first = @max(first, h.scores);
        }
        const runners = f(@min(2, entries));
        x += k[0] * count + k[1] * first[1] + k[2] * second[1] + k[3] * first[2] + k[4] * second[2] + k[5] * first[3] + k[6] * second[3];
        const strength = first[0] + k[7] * second[0];
        const chance = if (late) 0 else strength / @max(0.5, strength + @max(k[8], v.other));
        if (!late) x += chance * k[9] + runners * k[10];
        inline for (w.owner[20..26], 0..) |q, i| {
            if (q == p) x += f(t.prices[20 + i]) * 0.001 + k[11 + i];
        }
        if (w.owner[24] == p) x += v.rent * k[17];
        if (!late and me.star) x += chance * k[21];
        if (w.owner[36] == p) x += 25 + 2.5 * k[22];
        if (w.owner[37] == p) x += 50 + 5 * k[22];
        const shares = f(me.shares);
        x += shares * v.share;
        if (shares > 0 and shares >= v.max_shares) x += k[26] * (if (shares == v.max_shares) @as(f32, 0.5) else 1);
        x -= f(t.rents[me.row]) * 0.001 * k[27];
        const fee = if (late) 0 else runners * f(t.fees[r]) * 0.001;
        const spend = cash - fee;
        x += k[28] * @min(2.3, spend) + k[29] * @min(8, cash) + k[30] * @min(25, cash) + k[31] * cash;
        return x;
    }
};
pub fn rank(g: *const Game, params: *const Params, actions: []const u16, values: []f32) u16 {
    return if (g.phase == .manage) rankRows(g, params, actions, values, false) else rankRows(g, params, actions, values, true);
}
fn rankRows(g: *const Game, params: *const Params, actions: []const u16, values: []f32, comptime late: bool) u16 {
    const v = Eval.init(g, &params[g.w.race - 1], late);
    const p = g.actor;
    var best = actions[0];
    var high: f32 = -1e30;
    for (actions, 0..) |a, i| {
        var w = g.w;
        var mask = v.owned;
        if (g.phase == .manage or g.phase == .sale or g.card == 10 or g.card == 25 or g.card == 29) {
            w.plan(p, a);
            mask = v.after(a);
        } else if (a != 0) {
            const h = a - 1;
            switch (g.card) {
                5, 13, 14 => {
                    w.ps[p].cash -= switch (g.card) {
                        5 => @divTrunc(w.value(h), 2),
                        13 => w.value(h),
                        else => 0,
                    };
                    w.owner[h] = p;
                    mask |= t.bit(h);
                },
                17, 18 => {
                    w.ps[p].cash += if (g.card == 17) w.value(h) else 10000;
                    w.owner[h] = t.bank;
                    mask &= ~t.bit(h);
                },
                else => unreachable,
            }
        }
        const x = v.score(&w, mask, late);
        values[i] = x;
        if (x > high + 0.0001) {
            high = x;
            best = a;
        }
    }
    return best;
}
pub fn entry(g: *const Game) u16 {
    const p = g.actor;
    const w = &g.w;
    if (w.race == 10 and check.entry(g, p) == 0 and w.ps[p].cash >= 2000) return 0;
    var best = [_]u8{ 0, 0 };
    var scores = [_]f32{ 0, 0 };
    for (w.owner[0..20], 0..) |q, h| {
        if (q != p or !w.eligible(h)) continue;
        const wt = weight(w.race, h, w.wins[h]) * (1 + f(t.prices[h]) / @max(10000, f(t.prize[w.race][0])));
        const id: u8 = @intCast(h + 1);
        if (wt > scores[0]) {
            best[1] = best[0];
            best[0] = id;
            scores[1] = scores[0];
            scores[0] = wt;
        } else if (wt > scores[1]) {
            best[1] = id;
            scores[1] = wt;
        }
    }
    const can = w.ps[p].cash + if (w.owner[24] == p) @as(i32, 0) else 100000 - w.ps[p].debt();
    if (can < t.fees[w.race]) return 0;
    if (can < 2 * t.fees[w.race] or best[1] == 0) return best[0];
    return @min(best[0], best[1]) | (@as(u16, @max(best[0], best[1])) << 8);
}
pub fn bet(g: *const Game) u16 {
    var pool = [_]f32{0} ** 5;
    var total: f32 = 0;
    for (g.tr.field(), 0..) |r, i| {
        const v = runnerWeight(&g.w, r) * (1 - 0.045 * f(i));
        total += v;
        pool[r.id % 5] += v;
    }
    var top: usize = 0;
    for (1..5) |i| {
        if (pool[i] > pool[top]) top = i;
    }
    if (pool[top] * 6 < total) return 0;
    return allIn(g.w.ps[g.actor].cash, @intCast(top + 1));
}
pub fn allIn(cash: i32, color: u16) u16 {
    var left = cash;
    var a: u16 = 0;
    inline for (0..4) |j| {
        const i = 3 - j;
        if (left >= t.chips[i]) {
            left -= t.chips[i];
            a |= color << (i * 3);
        }
    }
    return a;
}
const BestPlan = struct {
    v: Eval,
    best: u16 = 0,
    high: f32 = -1e30,
    pub fn accept(b: *BestPlan, a: u16, w: *const m.World) void {
        const x = b.v.score(w, b.v.after(a), false);
        if (x > b.high + 0.0001) {
            b.best = a;
            b.high = x;
        }
    }
};
pub fn choose(g: *const Game, params: *const Params) u16 {
    const p = g.actor;
    const w = &g.w;
    switch (g.phase) {
        .manage, .card, .sale => {
            if (g.phase == .manage and g.used == 0) {
                var best = BestPlan{ .v = Eval.init(g, &params[w.race - 1], false) };
                w.visitPlans(p, &best);
                return best.best;
            }
            var buf: e.Menu = undefined;
            const actions = g.legal(&buf);
            if (actions.len == 1) return actions[0];
            if (g.phase == .card and g.card >= 20 and g.card <= 24) {
                var own: f32 = 0;
                var total: f32 = 0;
                for (g.tr.field()) |r| {
                    if (r.out) continue;
                    const x = (1 + f(r.edge()) * 0.002) * runnerWeight(w, r);
                    if (r.id % 5 == g.card - 20) own += x;
                    total += x;
                }
                return @intFromBool(own * 5 > total);
            }
            var values: [e.max_actions]f32 = undefined;
            return rank(g, params, actions, &values);
        },
        .entry => return entry(g),
        .jockey => {
            if (!w.ps[p].star) return 0;
            var high: f32 = 0;
            var k: u16 = 0;
            var best: u16 = 0;
            for (g.tr.field()) |r| {
                if (r.owner != p) continue;
                k += 1;
                const x = runnerWeight(w, r);
                if (x > high) {
                    high = x;
                    best = k;
                }
            }
            return best;
        },
        .bet => return bet(g),
        .order => {
            const s = &g.tr;
            return @intFromBool(s.rs[s.cursor + 1].edge() > s.rs[s.cursor].edge());
        },
        .insurance, .fall => return check.choose(g),
        else => unreachable,
    }
}
test "every policy action is legal, including distinct registrations" {
    var menu: e.Menu = undefined;
    var params: Params = undefined;
    var seed: u64 = 3;
    for (0..2000) |i| {
        for (&params) |*row| {
            for (row) |*x| x.* = f(t.index(&seed, 201)) * 0.1 - 5;
        }
        var g = Game.init(i);
        while (!g.terminal()) {
            const a = if (t.index(&seed, 4) == 0) check.choose(&g) else choose(&g, &params);
            const actions = g.legal(&menu);
            if (std.mem.indexOfScalar(u16, actions, a) == null) {
                std.debug.print("seed {d} race {d} phase {s} action {d} legal {any}\n", .{ i, g.w.race, @tagName(g.phase), a, actions });
                return error.BadPolicy;
            }
            g.apply(a);
        }
    }
}
