// Public race-boundary features. Shared weights make the three logits
// equivariant to a cyclic relabeling of owners and starting seat.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const bot = @import("policy.zig");
const check = @import("checklist.zig");
const f = bot.f;
pub const X = [3][64]f32;
pub const V = [3]f32;
pub const Mixing = enum(u8) {
    local,
    mean,
    relative,

    // Feature indices match derby_ml.config.FEATURES. Each new pair
    // has a focal-seat layout followed by the symmetric layout.
    pub fn fromFeatures(features: u32) Mixing {
        return switch (features) {
            4, 5 => .mean,
            6, 7, 8, 9 => .relative,
            else => .local,
        };
    }
};

fn top(pair: []f32, x: f32) void {
    pair[1] = @max(pair[1], @min(pair[0], x));
    pair[0] = @max(pair[0], x);
}
pub fn encode(w: *const e.m.World) X {
    var out = X{ .{0} ** 64, .{0} ** 64, .{0} ** 64 };
    const r = w.race;
    const sc = w.score();
    var available = [_]f32{0} ** 10;
    var shares: f32 = 0;
    var rent: f32 = 0;
    var remaining: f32 = 0;
    for (t.stake[r..]) |s| remaining += f(s) * 0.0001;
    for (t.seats) |p| {
        const me = w.ps[p];
        const x = &out[p];
        x[0] = f(sc.wealth[p]) / 600000;
        x[1] = f(sc.wealth[p] - sc.dividend[p]) / 600000;
        x[2] = f(me.cash) / 50000;
        x[3] = @min(1, x[2] * 5);
        x[4] = @min(1, x[2] * 20);
        x[5] = f(me.debt()) / 50000;
        x[6] = f(t.rents[me.row]) / 5000;
        x[7] = f(me.shares) * 0.25;
        x[8] = f(me.shares) * remaining * 0.015;
        x[9] = f(sc.dividend[p]) / 600000;
        x[10] = @floatFromInt(@intFromBool(me.star));
        x[11] = @floatFromInt(@intFromBool(me.out));
        shares += x[7];
        rent += x[6];
        for (w.order[0..w.count], 0..) |q, i| {
            if (p == q) x[12 + i] = 1;
        }
    }
    for (w.owner, 0..) |p, i| {
        if (p == t.bank) {
            if (i < 20 and w.sick & t.bit(i) == 0) {
                if (i / 5 == 1) available[0] = @max(available[0], bot.weight(6, i, 0));
                if (i / 5 == 2) available[1] = @max(available[1], bot.weight(8, i, 0));
                if (w.wins[i] > 0) available[2] = @max(available[2], bot.weight(10, i, 1));
                if (w.eligible(i)) available[3] = @max(available[3], bot.weight(r, i, w.wins[i]));
            } else if (i >= 20 and i < 26) available[i - 16] = 1;
            continue;
        }
        const x = &out[p];
        if (i < 20) {
            const wins = w.wins[i];
            x[15] += 0.4;
            x[16] += f(w.value(i)) / 50000;
            if (w.sick & t.bit(i) != 0) x[17] += 1;
            if (w.eligible(i)) {
                top(x[18..20], bot.weight(r, i, wins));
                x[20] = @max(x[20], f(t.prices[i]) * 0.0001);
            }
            if (wins > 0) top(x[21..23], bot.weight(10, i, wins)) else top(x[23..25], bot.weight(9, i, 0));
            if (r <= 6 and i / 5 == 1) top(x[25..27], bot.weight(6, i, 0));
            if (r <= 8 and i / 5 == 2) top(x[27..29], bot.weight(8, i, 0));
        } else if (i < 26) x[29 + i - 20] = 1 else if (i == 36 or i == 37) x[35] += f(t.prices[i]) / 50000;
    }
    for (t.seats) |p| {
        const x = &out[p];
        const a = &out[(p + 1) % 3];
        const b = &out[(p + 2) % 3];
        x[36] = x[0] - @max(a[0], b[0]);
        x[37] = x[1] - @max(a[1], b[1]);
        x[38] = x[7] - @max(a[7], b[7]);
        x[39] = x[33] * rent;
        x[40] = (x[18] + x[19]) / (@max(0.5, x[18] + x[19] + a[18] + a[19] + b[18] + b[19]));
        x[41] = x[40] * f(t.prize[r][0]) * 0.00001;
        x[42] = @max(a[18], b[18]);
        x[43] = @max(a[21], b[21]);
        x[44] = shares;
        x[45] = f(w.pot) / 100000;
        x[46] = remaining * 0.25;
        x[47] = f(r) * 0.1;
        x[46 + r] = 1;
        @memcpy(x[57..61], available[0..4]);
        @memcpy(x[61..64], available[5..8]);
    }
    return out;
}
const H = @Vector(32, f32);
pub const Net = extern struct {
    a: [64][32]f32,
    b: [32]f32,
    c: [32][32]f32,
    d: [32]f32,
    z: [32]f32,
    fn hidden(net: *const Net, x: *const [64]f32) H {
        var h: H = net.b;
        for (x, 0..) |y, i| {
            if (y != 0) h += @as(H, @splat(y)) * @as(H, net.a[i]);
        }
        return h;
    }
    fn output(net: *const Net, h: H, comptime signed: bool) f32 {
        var l: H = net.d;
        for (0..32) |i| {
            if (if (signed) h[i] != 0 else h[i] > 0)
                l += @as(H, @splat(h[i])) * @as(H, net.c[i]);
        }
        return @reduce(.Add, @max(l, @as(H, @splat(0))) * @as(H, net.z));
    }
    pub fn raw(net: *const Net, x: *const [64]f32) f32 {
        return net.output(net.hidden(x), false);
    }
    pub fn evaluate(net: *const Net, x: *const X, w: *const e.m.World, us: u8, pair: [2]f32, mode: Mixing) V {
        return switch (mode) {
            .local => net.adjusted(x, w, us, pair),
            inline .mean, .relative => |kind| net.mixed(x, w, us, pair, kind),
        };
    }
    // Let seats compare an activated feature with the two rivals. The
    // relative gaps can be negative even though all activations are ReLUs.
    fn mixed(net: *const Net, x: *const X, w: *const e.m.World, us: u8, pair: [2]f32, comptime kind: Mixing) V {
        var hx: [3]H = undefined;
        var logits: V = undefined;
        inline for (0..3) |p| hx[p] = @max(net.hidden(&x[p]), @as(H, @splat(0)));
        inline for (0..3) |p| {
            var h = hx[p];
            const a = hx[(p + 1) % 3];
            const b = hx[(p + 2) % 3];
            if (kind == .relative) {
                inline for (20..32) |i| h[i] -= @max(a[i], b[i]);
            } else {
                inline for (24..32) |i| h[i] = 0.5 * (a[i] + b[i]);
            }
            logits[p] = net.output(h, kind == .relative);
        }
        return normalize(logits, w, us, pair);
    }
    pub fn predict(net: *const Net, x: *const X, w: *const e.m.World) V {
        return net.adjusted(x, w, t.bank, .{ 0, 0 });
    }
    // The optional pair rescales logits and shifts the focal seat before
    // normalization. A zero scale disables calibration for this boundary.
    pub fn adjusted(net: *const Net, x: *const X, w: *const e.m.World, us: u8, pair: [2]f32) V {
        var logits: V = undefined;
        for (t.seats) |p| logits[p] = net.raw(&x[p]);
        return normalize(logits, w, us, pair);
    }
    fn normalize(logits: V, w: *const e.m.World, us: u8, pair: [2]f32) V {
        var v: V = undefined;
        var high: f32 = -1e30;
        for (t.seats) |p| {
            const logit = logits[p];
            const score = if (pair[0] == 0) logit else pair[0] * logit + (if (us == p) pair[1] else 0);
            v[p] = if (w.ps[p].out) -1e30 else score;
            high = @max(high, v[p]);
        }
        var sum: f32 = 0;
        for (&v) |*y| {
            y.* = @exp(y.* - high);
            sum += y.*;
        }
        for (&v) |*y| y.* /= sum;
        return v;
    }
};

// In an asymmetric match the other two seats run the same fixed policy.
// The current race is already one-hot, so its linear copy can identify the
// challenging seat. Never use the actual game seed as a feature.
pub fn vs(w: *const e.m.World, us: u8) X {
    var x = encode(w);
    for (t.seats) |p| x[p][47] = @floatFromInt(@intFromBool(p == us));
    return x;
}

// Race-specific estimators use the race number to select their weights.
// This frees up the nine one-hot columns for comparisons that matter in
// close finishes. Each row is still a seat, with the same weights shared
// by both rivals. Only public information at the next market is used.
pub fn field(w: *const e.m.World, us: u8) X {
    return after(w, us, 0);
}

// Adjacent tickets often change only the bettor's cash. The fast market
// actor reads its own cash and public holdings, debts and prices, never
// rival cash. Cache the last decision per stable for one fixed policy.
pub const ProjectedMoves = struct {
    const Entry = struct { key: e.m.World, action: u16 };
    last: [3]?Entry = .{null} ** 3,

    fn choose(moves: *ProjectedMoves, g: *const e.Game, params: *const bot.Params) u16 {
        const p = g.actor;
        var key = g.w;
        for (t.seats) |q| {
            if (q != p) key.ps[q].cash = 0;
        }
        if (moves.last[p]) |entry| {
            if (std.meta.eql(key, entry.key)) return entry.action;
        }
        const action = bot.choose(g, params);
        moves.last[p] = .{ .key = key, .action = action };
        return action;
    }
};

// Price the next market with each stable's predicted purchases already
// applied. This input deliberately excludes the real choices, seed and decks.
// The bank sentinel uses the same policy for all three stables.
pub fn projected(w: *const e.m.World, us: u8, params: *const bot.Params, moves: ?*ProjectedMoves) X {
    var g = e.Game{ .w = w.*, .phase = .manage, .seed = 0 };
    for (w.order[0..w.count], 0..) |p, j| {
        g.actor = p;
        g.idx = @intCast(j);
        const action = if (us != t.bank and p != us)
            check.choose(&g)
        else if (moves) |cache|
            cache.choose(&g, params)
        else
            bot.choose(&g, params);
        g.w.plan(p, action);
    }
    return after(&g.w, us, g.w.count);
}

pub fn after(w: *const e.m.World, us: u8, managed: u8) X {
    var x = vs(w, us);
    var stock: u8 = 10;
    for (w.ps) |p| stock -= p.shares;
    var buy: V = undefined;
    for (w.ps, 0..) |seat, p| buy[p] = f(seat.shares);
    var exposure = [_]f32{0} ** 3;
    var rival = [_]f32{0} ** 3;
    var chances = [_]f32{0} ** 3;
    // Forecast a contested share sale in turn order. A seat can purchase
    // at most one share, and it may use its next loan increment.
    for (w.order[managed..w.count]) |p| {
        const seat = w.ps[p];
        const credit = if (seat.row == 14 or w.owner[24] == p) 0 else t.debts[seat.row + 1] - seat.debt();
        const increment: u8 = @intFromBool(stock > 0 and seat.cash + credit >= 6000);
        stock -= increment;
        buy[p] += f(increment);
    }
    const first = f(t.prize[w.race][0]) * 0.00001;
    const second = f(t.prize[w.race][1]) * 0.00001;
    const total = f(w.pot) * 0.00001 + f(t.stake[w.race]) * 0.00004;
    const residual = total * (1 - (buy[0] + buy[1] + buy[2]) * 0.1);
    for (t.seats) |p| {
        const a = (p + 1) % 3;
        const b = (p + 2) % 3;
        const high = @max(buy[p], buy[a], buy[b]);
        const n = @as(u8, @intFromBool(buy[p] == high)) + @as(u8, @intFromBool(buy[a] == high)) + @as(u8, @intFromBool(buy[b] == high));
        const pool = if (high > 0 and buy[p] == high) residual / f(n) else 0;
        exposure[p] = total * buy[p] * 0.1 + pool;
        rival[p] = x[p][1] + exposure[p] - 0.06 * (buy[p] - f(w.ps[p].shares));
        chances[p] = x[p][18] + x[p][19];
    }
    for (t.seats) |p| {
        const a = (p + 1) % 3;
        const b = (p + 2) % 3;
        const diff = rival[p] - @max(rival[a], rival[b]);
        const stake = first - second;
        x[p][48] = buy[p] - @max(buy[a], buy[b]);
        x[p][49] = exposure[p];
        x[p][50] = diff;
        x[p][51] = @min(1, @max(-1, (diff - stake) * 5));
        x[p][52] = @min(1, @max(-1, (diff + stake) * 5));
        x[p][53] = @floatFromInt(@intFromBool(chances[p] == 0));
        x[p][54] = chances[p] / @max(0.5, chances[a] + chances[b] + chances[p] + x[p][60]);
        x[p][55] = @max(chances[a], chances[b]);
        x[p][56] = f(stock) * 0.1;
    }
    if (managed != 0) {
        for (t.seats) |p| {
            x[p][57] = 0;
            x[p][58] = f(w.count - managed) * 0.5;
        }
        for (w.order[managed..w.count], 0..) |p, i| x[p][57] = 1 - 0.5 * f(i);
    }
    return x;
}

test "projected market matches public management in order for both lineups" {
    var params: bot.Params = undefined;
    var rng: u64 = 709;
    for (&params) |*row| {
        for (row) |*v| v.* = f(t.index(&rng, 201)) * 0.1 - 5;
    }
    for (0..32) |i| {
        var g = e.Game.init(i);
        const us: u8 = @intCast(i % 4);
        while (!g.terminal()) {
            if (g.phase != .manage) {
                g.apply(check.choose(&g));
                continue;
            }
            const estimate = projected(&g.w, us, &params, null);
            var moves = ProjectedMoves{};
            for (t.seats) |p| {
                var other = g.w;
                other.ps[p].cash += 100 * @as(i32, @intCast(t.index(&rng, 80)));
                try std.testing.expectEqualDeep(projected(&other, us, &params, null), projected(&other, us, &params, &moves));
            }
            try std.testing.expectEqualDeep(estimate, projected(&g.w, us, &params, &moves));
            while (g.phase == .manage) {
                g.apply(if (us == t.bank or g.actor == us) bot.choose(&g, &params) else check.choose(&g));
            }
            try std.testing.expectEqual(e.Phase.entry, g.phase);
            try std.testing.expectEqualDeep(after(&g.w, us, g.w.count), estimate);
        }
    }
}

test "share projection retains purchases by managers who have already acted" {
    var w = e.m.World{ .race = 10, .pot = 60000 };
    w.ps[0].shares = 4;
    w.ps[1].shares = 3;
    w.ps[2].shares = 2;
    for (&w.ps) |*p| p.cash = 6000;
    const last = after(&w, 0, 3);
    try std.testing.expectEqual(@as(f32, 1), last[0][48]);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), last[0][49], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.1), last[2][56], 1e-6);
    const first = after(&w, 0, 1);
    try std.testing.expectEqual(@as(f32, 0), first[0][48]);
    try std.testing.expectEqual(@as(f32, 0), first[1][48]);
    try std.testing.expectEqual(@as(f32, -2), first[2][48]);
    try std.testing.expectEqual(@as(f32, 0), first[2][56]);
}
