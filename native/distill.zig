// One evaluation of the public market produces prices for the individual
// trades, financing pairs and remaining liquidity. A legal plan needs four
// table lookups even if the full menu contains hundreds of alternatives.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const m = e.m;
const policy = @import("policy.zig");
const value = @import("value.zig");
const check = @import("checklist.zig");
const bi = @import("bi.zig");
const f = policy.f;

pub const candidates = 32;
pub const X = [320]f32;
pub const Ids = [4]u8;
pub const Example = extern struct {
    x: X,
    ids: [candidates]Ids,
    gaps: [candidates]f32,
};

pub fn encode(g: *const e.Game) X {
    const w = &g.w;
    const p = g.actor;
    const seat = w.ps[p];
    const rows = value.after(w, p, g.idx);
    var x: X = @splat(0);
    for (0..3) |i| @memcpy(x[64 * i ..][0..64], &rows[(p + i) % 3]);
    for (0..20) |i| {
        x[192 + i] = @floatFromInt(@intFromBool(w.owner[i] == p));
        x[212 + i] = @floatFromInt(@intFromBool(w.owner[i] == t.bank));
        x[232 + i] = @floatFromInt(@intFromBool(w.eligible(i)));
        x[252 + i] = f(w.wins[i]) * 0.25;
        x[272 + i] = @floatFromInt(@intFromBool(w.sick & t.bit(i) != 0));
    }
    for ([_]usize{ 20, 21, 22, 23, 24, 25, 26, 36, 37, 38 }, 0..) |i, j|
        x[292 + j] = @floatFromInt(@intFromBool(w.owner[i] == t.bank));
    x[@as(usize, w.race) + 300] = 1;
    x[@as(usize, g.idx) + 311] = 1;
    x[314] = f(seat.row) / 14;
    x[315] = f(t.fees[w.race]) / 10000;
    x[316] = if (seat.row == 14 or w.owner[24] == p) 0 else f(t.debts[seat.row + 1] - seat.debt()) / 10000;
    x[317] = f(t.prize[w.race][0]) / 100000;
    x[318] = f(t.stake[w.race]) / 10000;
    x[319] = f(w.count) / 3;
    return x;
}

// Shares and jockeys are interchangeable within each class.
fn token(a: u8) u8 {
    if (a < m.buy) return a;
    const base: u8 = if (a < m.sell) m.buy else m.sell;
    const id = a - base;
    if (id >= 26 and id < 36) return base + 26;
    if (id >= 38) return base + 38;
    return a;
}
pub fn ids(a: u16, cash: i32) Ids {
    const b = token(@truncate(a));
    const c = token(@truncate(a >> 8));
    const kind: u8 = if (b == 0) 0 else if (c == 0) 1 else if (@max(b, c) < m.buy) 2 else if (@min(b, c) < m.buy) (if (@max(b, c) < m.sell) @as(u8, 3) else 4) else 5;
    var bucket: u8 = 108;
    inline for ([_]i32{ 100, 500, 1000, 2000, 3000, 5000, 8000, 12000, 20000, 32000, 64000 }) |threshold|
        bucket += @intFromBool(cash >= threshold);
    return .{ b, c, bucket, 120 + kind };
}

fn collectMarket(ctx: anytype, g: *const e.Game, rng: *u64, row: *Example) u16 {
    var menu: e.Menu = undefined;
    const actions = g.legal(&menu);
    var scores: [e.max_actions]f32 = undefined;
    _ = policy.rank(g, ctx.params, actions, &scores);
    ctx.scorePlans(g, actions, &scores);
    store(g, rng, row, actions, &scores);
    // Explore occasionally so later markets include recovery decisions.
    return actions[if (t.index(rng, 10) == 0) t.index(rng, @intCast(@min(actions.len, 12))) else 0];
}

fn store(g: *const e.Game, rng: *u64, row: *Example, actions: []u16, scores: []f32) void {
    row.* = .{ .x = encode(g), .ids = @splat(@splat(0)), .gaps = @splat(-1e30) };
    // Keep difficult alternatives and an unbiased sample of the rest.
    for (0..@min(actions.len, candidates)) |i| {
        var pick = i;
        if (i < 12) {
            for (i + 1..actions.len) |j| {
                if (scores[j] > scores[pick]) pick = j;
            }
        } else pick += t.index(rng, @intCast(actions.len - i));
        std.mem.swap(u16, &actions[i], &actions[pick]);
        std.mem.swap(f32, &scores[i], &scores[pick]);
        var end = g.w;
        end.plan(g.actor, actions[i]);
        row.ids[i] = ids(actions[i], end.ps[g.actor].cash);
        row.gaps[i] = scores[i] - scores[0];
    }
}

pub fn collect(ctx: anytype, seed: u64, rows: *[9]Example) void {
    var g = e.Game.init(seed);
    var rng = t.mix(seed ^ 0xf5622bde166);
    var student: u8 = t.bank;
    const checklist = t.index(&rng, 4) == 0;
    while (!g.terminal()) {
        if (g.phase == .manage and g.idx == 0) student = g.w.order[t.index(&rng, g.w.count)];
        const a = if (g.phase == .manage and g.actor == student)
            collectMarket(ctx, &g, &rng, &rows[g.w.race - 2])
        else if (g.actor != student)
            (if (checklist) check.choose(&g) else policy.choose(&g, ctx.params))
        else
            ctx.choose(&g);
        g.apply(a);
    }
    if (g.phase != .done) rows[0].gaps[0] = -1;
}

// A search teacher supplies just its decision. Keep likely alternatives
// from the frozen proposal model, plus a random sample from the full menu.
// The gap here is the zero-one imitation loss, never a search value.
pub fn decision(g: *const e.Game, chosen: u16, proposal: *const Net, rng: *u64, row: *Example) void {
    var buf: e.Menu = undefined;
    var scores: [e.max_actions]f32 = undefined;
    const menu = g.legal(&buf);
    _ = proposal.rank(g, menu, &scores);
    const ix = std.mem.indexOfScalar(u16, menu, chosen).?;
    // Keep the selected action first even if the proposal priced it last.
    scores[ix] = std.math.floatMax(f32);
    store(g, rng, row, menu, &scores);
    for (row.gaps[1..@min(menu.len, candidates)]) |*v| v.* = -1;
}

// Price the complete BI menu at one opponent's decision per market.
// The other manager's true response affects all following positions.
pub fn replies(model: *const bi.Bundle, params: *const policy.Params, seed: u64, rows: *[9]Example) void {
    var g = e.Game.init(seed);
    var rng = t.mix(seed ^ 0x726573706f6e64);
    const us: u8 = @intCast(t.index(&rng, 3));
    var teacher: u8 = t.bank;
    while (!g.terminal()) {
        if (g.phase == .manage and g.idx == 0) {
            var other: [2]u8 = undefined;
            var n: u8 = 0;
            for (g.w.order[0..g.w.count]) |q| {
                if (q != us) {
                    other[n] = q;
                    n += 1;
                }
            }
            if (n == 0) break;
            teacher = other[t.index(&rng, n)];
        }
        var a: u16 = undefined;
        if (g.actor == us) {
            if (g.phase == .manage and t.index(&rng, 10) == 0) {
                var buf: e.Menu = undefined;
                const menu = g.legal(&buf);
                a = menu[t.index(&rng, @intCast(menu.len))];
            } else a = policy.choose(&g, params);
        } else if (g.phase != .manage) {
            a = check.choose(&g);
        } else if (g.actor == teacher) {
            var buf: e.Menu = undefined;
            var scores: [e.max_actions]f32 = undefined;
            const menu = g.legal(&buf);
            a = model.rank(&g, menu, &scores);
            // Rounding near-equal scores to f32 must not change the label.
            const top = std.mem.indexOfScalar(u16, menu, a).?;
            std.mem.swap(u16, &menu[0], &menu[top]);
            std.mem.swap(f32, &scores[0], &scores[top]);
            store(&g, &rng, &rows[g.w.race - 2], menu, &scores);
        } else a = model.choose(&g);
        g.apply(a);
    }
    if (g.phase != .done) rows[0].gaps[0] = -1;
}

const H = @Vector(64, f32);
const Z = @Vector(128, f32);
pub const Prices = [128]f32;
pub const Net = extern struct {
    a: [320][64]f32,
    b: [64]f32,
    c: [64][64]f32,
    d: [64]f32,
    z: [64]Prices,
    bias: Prices,

    pub fn predict(net: *const Net, x: *const X) Prices {
        var h: H = net.b;
        for (x, 0..) |v, i| {
            if (v != 0) h += @as(H, @splat(v)) * @as(H, net.a[i]);
        }
        var y: H = net.d;
        for (0..64) |j| {
            if (h[j] > 0) y += @as(H, @splat(h[j])) * @as(H, net.c[j]);
        }
        var out: Z = net.bias;
        for (0..64) |j| {
            if (y[j] > 0) out += @as(Z, @splat(y[j])) * @as(Z, net.z[j]);
        }
        return out;
    }
    pub fn choose(net: *const Net, g: *const e.Game) u16 {
        var table = Best{ .prices = net.predict(&encode(g)), .p = g.actor };
        if (g.used == 0) g.w.visitPlans(g.actor, &table) else {
            var menu: e.Menu = undefined;
            for (g.legal(&menu)) |a| {
                var w = g.w;
                w.plan(g.actor, a);
                table.accept(a, &w);
            }
        }
        return table.best;
    }
    pub fn rank(net: *const Net, g: *const e.Game, actions: []const u16, scores: []f32) u16 {
        const prices = net.predict(&encode(g));
        var best: usize = 0;
        for (actions, 0..) |a, i| {
            var end = g.w;
            end.plan(g.actor, a);
            scores[i] = score(&prices, ids(a, end.ps[g.actor].cash));
            if (scores[i] > scores[best]) best = i;
        }
        return actions[best];
    }

    // Predict the most plausible replies with one network pass. The
    // original forest scores only these, in legal order for exact ties.
    pub fn refine(net: *const Net, g: *const e.Game, model: *const bi.Bundle, width: usize) u16 {
        var menu: e.Menu = undefined;
        const legal = g.legal(&menu);
        if (legal.len <= width) return model.rank(g, legal, null);
        var scores: [e.max_actions]f32 = undefined;
        _ = net.rank(g, legal, &scores);
        var indices: [64]usize = undefined;
        var count: usize = 0;
        for (scores[0..legal.len], 0..) |v, i| {
            if (count == width and v <= scores[indices[width - 1]]) continue;
            var j = @min(width - 1, count);
            while (j > 0 and v > scores[indices[j - 1]]) : (j -= 1) indices[j] = indices[j - 1];
            indices[j] = i;
            count = @min(count + 1, width);
        }
        std.mem.sort(usize, indices[0..count], {}, std.sort.asc(usize));
        var subset: [64]u16 = undefined;
        for (indices[0..count], 0..) |i, j| subset[j] = legal[i];
        return model.rank(g, subset[0..count], null);
    }
};

pub fn score(prices: *const Prices, keys: Ids) f32 {
    return prices[keys[0]] + prices[keys[1]] + prices[keys[2]] + prices[keys[3]];
}
const Best = struct {
    prices: Prices,
    p: u8,
    best: u16 = 0,
    high: f32 = -1e30,
    pub fn accept(b: *Best, a: u16, w: *const m.World) void {
        const v = score(&b.prices, ids(a, w.ps[b.p].cash));
        if (v > b.high) {
            b.high = v;
            b.best = a;
        }
    }
};
