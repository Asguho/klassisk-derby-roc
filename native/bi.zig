// Port of bi/StateFeatures and bi/Advisor for the frozen reference opponent.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const m = e.m;
const V = [3]f64;
// Every perspective refers to the same three economic blocks and global
// features. Only the two wealth comparisons and relative owner IDs change.
const X = [240]i32;
const Mapping = [196]u8;
const perspectives = blk: {
    @setEvalBranchQuota(5000);
    var views: [3]Mapping = undefined;
    for (t.seats) |p| {
        const view = &views[p];
        for (0..144) |j| view[j] = @intCast((j + 48 * p) % 144);
        for (144..154) |j| view[j] = @intCast(j);
        view[154] = 154 + 2 * p;
        view[155] = 155 + 2 * p;
        for (0..20) |j| {
            view[156 + 2 * j] = @intCast(180 + 20 * p + j);
            view[157 + 2 * j] = @intCast(160 + j);
        }
    }
    break :blk views;
};
const Horse = struct { p: u8, wt: f64 };
const Field = struct {
    rs: [6]Horse = undefined,
    n: u8 = 0,
    total: f64 = 0,
    chance: V = .{ 0, 0, 0 },
    fn init(w: *const m.World, r: u8, sick: bool) Field {
        var f = Field{};
        for (t.seats) |p| {
            var n: i32 = @min(2, @divTrunc(w.ps[p].cash, t.fees[r]));
            var horses = w.horses(p);
            if (sick) horses &= ~w.sick;
            while (n > 0 and horses != 0) : (horses &= horses - 1) {
                const i: usize = @ctz(horses);
                if (!t.eligible(r, i, w.wins[i])) continue;
                const wt = t.ratings[r - 2][i + if (r == 7 and w.wins[i] == 0) @as(usize, 20) else 0];
                f.rs[f.n] = .{ .p = p, .wt = wt };
                f.n += 1;
                f.total += wt;
                f.chance[p] += wt;
                n -= 1;
            }
        }
        for (&f.chance) |*v| v.* = if (f.n >= 2 and f.total > 0) v.* / f.total else 0;
        return f;
    }
};
fn float(i: anytype) f64 {
    return @floatFromInt(i);
}
fn milli(x: f64) i32 {
    return @intFromFloat(x * 1000);
}
fn top(b: []i32, x: i32) void {
    b[1] = @max(b[1], b[0] + x);
    b[0] = @max(b[0], x);
}
fn features(w: *const m.World, idx: u8, out: *X) void {
    @setFloatMode(.strict);
    const r = w.race;
    const sc = w.score();
    var wealth: m.Triple = undefined;
    var blocks = [_][48]i32{.{0} ** 48} ** 3;
    var globals = [_]i32{ r, w.count - idx, w.count, w.pot, 0, 0, 0, 0, 0, 0 };
    for (t.stake[r..]) |v| globals[4] += v;
    for (t.seats) |p| {
        const me = w.ps[p];
        const b = &blocks[p];
        wealth[p] = @divTrunc(sc.wealth[p], 6);
        b[0] = @intFromBool(!me.out);
        b[1] = me.cash;
        b[2] = me.debt();
        b[3] = me.row;
        b[4] = t.rents[me.row];
        b[5] = me.shares;
        b[6] = wealth[p];
        b[7] = sc.utility[p];
        globals[5] += me.shares;
        b[16] = @intFromBool(me.star);
        b[36] = -1;
        b[45] = -1;
        for (w.order[0..w.count], 0..) |q, i| {
            if (q == p) {
                b[45] = @intCast(i);
                if (i >= idx) b[36] = @intCast(i - idx);
            }
        }
        if (w.pot > 0) b[47] = milli(float(sc.dividend[p]) / (6 * float(w.pot)));
    }
    for (w.owner, 0..) |p, i| {
        if (p == t.bank) {
            if (i < 20 and w.sick & t.bit(i) == 0) {
                if (i / 5 == 1) globals[6] += 1;
                if (i / 5 == 2) globals[7] += 1;
                if (w.wins[i] != 0) globals[8] += 1;
            }
            if (i >= 38) globals[9] += 1;
            continue;
        }
        const b = &blocks[p];
        if (i < 20) {
            const sick = w.sick & t.bit(i) != 0;
            const wins = w.wins[i];
            b[17] += 1;
            b[18] += w.value(i);
            if (!sick) b[19 + i / 5] += 1 else b[25] += 1;
            b[23] += @intFromBool(wins > 0);
            b[24] += wins;
            for (r..11) |k| {
                if ((k != r or !sick) and t.eligible(@intCast(k), i, wins)) b[24 + k] += 1;
            }
            var speed: i32 = 0;
            for (t.program[i]) |s| speed += s;
            if (w.eligible(i)) top(b[37..39], speed);
            if (wins > 0) top(b[39..41], speed);
        } else if (i < 26) {
            b[9] += t.prices[i];
            b[i - 10] = 1;
        } else if (i == 36 or i == 37) b[8] += t.prices[i];
    }
    const here = Field.init(w, r, true);
    const final = Field.init(w, 10, false);
    const now = m.utility(wealth, w.ps);
    var expected: V = .{ 0, 0, 0 };
    var placed: V = .{ 0, 0, 0 };
    var mass: f64 = 0;
    const nobody = 1 - (here.chance[0] + here.chance[1] + here.chance[2]);
    for (t.seats) |p| {
        const b = &blocks[p];
        b[35] = @min(2, b[24 + @as(usize, r)]) * t.fees[r];
        b[41] = milli(here.chance[p]);
        b[42] = milli(final.chance[p]);
        var x = wealth;
        x[p] += t.prize[r][0];
        const u = m.utility(x, w.ps);
        b[43] = milli(float(u[p]) / 6);
        for (t.seats) |q| expected[q] += here.chance[p] * (float(u[q]) / 6);
    }
    if (here.n >= 2 and here.total > 0) {
        for (here.rs[0..here.n], 0..) |a, i| {
            for (here.rs[0..here.n], 0..) |b, j| {
                if (i == j) continue;
                const prob = a.wt / here.total * b.wt / (here.total - a.wt);
                var x = wealth;
                x[a.p] += t.prize[r][0];
                x[b.p] += t.prize[r][1];
                const u = m.utility(x, w.ps);
                for (t.seats) |q| placed[q] += prob * (float(u[q]) / 6);
                mass += prob;
            }
        }
    }
    for (t.seats) |p| {
        blocks[p][44] = milli(nobody * (float(now[p]) / 6) + expected[p]);
        blocks[p][46] = milli(placed[p] + (1 - mass) * (float(now[p]) / 6));
    }
    inline for (0..3) |p| @memcpy(out[p * 48 ..][0..48], &blocks[p]);
    @memcpy(out[144..154], &globals);
    for (0..20) |i| out[160 + i] = w.wins[i];
    for (t.seats) |p| {
        var rival: i32 = std.math.minInt(i32);
        var rank: i32 = 0;
        for (t.seats) |q| {
            if (q != p and !w.ps[q].out) {
                rival = @max(rival, wealth[q]);
                rank += @intFromBool(wealth[q] > wealth[p]);
            }
        }
        out[154 + p * 2] = if (rival == std.math.minInt(i32)) 0 else wealth[p] - rival;
        out[155 + p * 2] = rank;
        for (0..20) |i| {
            const q = w.owner[i];
            out[180 + p * 20 + i] = if (q == t.bank) 0 else 1 + (q + 3 - p) % 3;
        }
    }
}
const Header = extern struct { base: f64, start: u32, end: u32 };
pub const Bundle = extern struct {
    cells: [44]Header,
    n: u64,
    // All candidate plans face exactly the same tree ensemble. At a node,
    // a bitset describes every plan that reached it. Constant features take
    // a scalar branch, varying features use a SIMD comparison for the block.
    // Each plan still adds one f64 leaf per tree, in the original order.
    const width = 128;
    const Bits = std.meta.Int(.unsigned, width);
    const Column = @Vector(width, i32);
    const ColumnSet = [@typeInfo(X).array.len]Column;
    const Branch = struct { at: usize, mask: Bits };
    const Scores = [width]f64;
    const Activation = @Vector(8, u64);
    const activation = blk: {
        @setEvalBranchQuota(5000);
        var out: [256]Activation = undefined;
        for (0..256) |i| {
            for (0..8) |b| out[i][b] = if (i & (@as(usize, 1) << @intCast(b)) == 0) 0 else std.math.maxInt(u64);
        }
        break :blk out;
    };
    fn forest(model: *const Bundle, h: Header, cols: *const ColumnSet, lo: *const X, hi: *const X, map: *const Mapping, n: usize, scores: *Scores) void {
        const nodes: [*]const u64 = @ptrFromInt(@intFromPtr(model) + @sizeOf(Bundle));
        const leaves: [*]const f64 = @ptrCast(nodes + model.n);
        const all = @as(Bits, std.math.maxInt(Bits)) >> @as(std.math.Log2Int(Bits), @intCast(width - n));
        scores.* = .{h.base} ** width;
        var pending: [width]Branch = undefined;
        var tree: usize = h.start;
        while (tree < h.end) : (tree += nodes[tree]) {
            var count: usize = 0;
            var at = tree + 1;
            var mask: Bits = all;
            while (true) {
                const node = nodes[at];
                const index: u8 = @truncate(node);
                if (index == 255) {
                    const y = leaves[node >> 8];
                    if (mask == all) {
                        const vec: @Vector(width, f64) = scores.*;
                        scores.* = vec + @as(@Vector(width, f64), @splat(y));
                    } else if (@popCount(mask) >= 54) {
                        // Add a dense leaf in eight-lane blocks. Masking the
                        // addend preserves the exact order of the f64 sums.
                        inline for (0..width / 8) |j| {
                            const lane: u8 = @truncate(mask >> (8 * j));
                            const bits: Activation = @splat(@as(u64, @bitCast(y)));
                            const delta: @Vector(8, f64) = @bitCast(bits & activation[lane]);
                            const s: @Vector(8, f64) = scores[j * 8 ..][0..8].*;
                            scores[j * 8 ..][0..8].* = s + delta;
                        }
                    } else {
                        while (mask != 0) : (mask &= mask - 1) scores[@ctz(mask)] += y;
                    }
                    if (count == 0) break;
                    count -= 1;
                    at = pending[count].at;
                    mask = pending[count].mask;
                    continue;
                }
                const feature = map[index];
                const cut: i32 = @bitCast(@as(u32, @truncate(node >> 32)));
                const right = at + @as(u16, @truncate(node >> 8));
                at += 1;
                if (hi[feature] <= cut) continue;
                if (lo[feature] > cut) {
                    at = right;
                    continue;
                }
                const left = mask & @as(Bits, @bitCast(cols[feature] <= @as(Column, @splat(cut))));
                if (left == 0) {
                    at = right;
                } else if (left != mask) {
                    pending[count] = .{ .at = right, .mask = mask ^ left };
                    count += 1;
                    mask = left;
                }
            }
        }
    }

    pub fn choose(model: *const Bundle, g: *const e.Game) u16 {
        var buf: e.Menu = undefined;
        if (g.w.count == 1) return 0;
        return model.rank(g, g.legal(&buf), null);
    }

    // Keep the original f64 comparison and tie order. Only the optional
    // supervision targets use a smaller representation and a change of scale.
    pub fn rank(model: *const Bundle, g: *const e.Game, legal: []const u16, targets: ?[]f32) u16 {
        const p = g.actor;
        var high: f64 = -1;
        var best: u16 = 0;
        if (g.w.count == 1) {
            if (targets) |out| @memset(out[0..legal.len], 400);
            return 0;
        }
        const h = model.cells[4 * g.w.race + g.w.count - g.idx - 1];
        var start: usize = 0;
        while (start < legal.len) : (start += width) {
            const actions = legal[start..@min(start + width, legal.len)];
            var cols: ColumnSet = undefined;
            var scores: [3]Scores = undefined;
            for (actions, 0..) |a, i| {
                var w = g.w;
                w.plan(p, a);
                var x: X = undefined;
                features(&w, g.idx + 1, &x);
                for (x, 0..) |v, j| {
                    if (i == 0) cols[j] = @splat(v) else {
                        const lane: *[width]i32 = @ptrCast(&cols[j]);
                        lane[i] = v;
                    }
                }
            }
            // The first lane fills unused lanes so both reductions cover
            // only values present in this menu, even for a short last block.
            var lo: X = undefined;
            var hi: X = undefined;
            for (&cols, 0..) |values, j| {
                lo[j] = @reduce(.Min, values);
                hi[j] = @reduce(.Max, values);
            }
            for (t.seats) |q| {
                if (!g.w.ps[q].out) model.forest(h, &cols, &lo, &hi, &perspectives[q], actions.len, &scores[q]);
            }
            for (actions, 0..) |a, i| {
                var total: f64 = 0;
                for (t.seats) |q| {
                    scores[q][i] = if (g.w.ps[q].out) 0 else std.math.clamp(scores[q][i], 0, 1);
                    total += scores[q][i];
                }
                const v = if (total > 0) scores[p][i] / total else 1 / float(g.w.count);
                if (targets) |out| out[start + i] = @floatCast(v * 400);
                if (v > high) {
                    high = v;
                    best = a;
                }
            }
        }
        return best;
    }
};

// Branches from the same decision often reconverge. The original market
// policy depends only on these public fields. The table belongs to a
// single audit with one fixed bundle. Never trust a hash alone.
pub const Cache = struct {
    const Key = struct { world: e.m.World, actor: u8, idx: u8, used: u8 };
    const count = 256;
    present: [count]bool = .{false} ** count,
    keys: [count]Key = undefined,
    actions: [count]u16 = undefined,

    pub fn choose(cache: *Cache, model: *const Bundle, g: *const e.Game) u16 {
        std.debug.assert(g.phase == .manage);
        var h: u32 = @bitCast(g.w.pot);
        for (g.w.ps) |player| h = h *% 103 +% @as(u32, @bitCast(player.cash));
        h = (h *% 37 +% g.w.race) *% 3 +% g.idx;
        const k = (h *% 0x9e3779b9) >> 24;
        const key = Key{ .world = g.w, .idx = g.idx, .used = g.used, .actor = g.actor };
        if (cache.present[k] and std.meta.eql(cache.keys[k], key)) return cache.actions[k];
        const a = model.choose(g);
        cache.present[k] = true;
        cache.keys[k] = key;
        cache.actions[k] = a;
        return a;
    }
};
