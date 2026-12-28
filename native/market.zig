const std = @import("std");
const t = @import("tables.zig");
const bank = t.bank;
pub const Player = packed struct(u64) {
    cash: i32 = 2000,
    row: u8 = 1,
    shares: u8 = 0,
    star: bool = false,
    out: bool = false,
    insured: bool = false,
    padding: u13 = 0,
    pub fn debt(p: Player) i32 {
        return t.debts[p.row];
    }
    pub fn loan(p: *Player, row: u8) void {
        p.cash += t.debts[row] - p.debt();
        p.row = row;
    }
};
pub const Triple = [3]i32;
pub const Score = struct { wealth: Triple, utility: Triple, dividend: Triple };
pub fn utility(wealth: Triple, ps: [3]Player) Triple {
    var high: i32 = std.math.minInt(i32);
    for (t.seats) |p| {
        if (!ps[p].out) high = @max(high, wealth[p]);
    }
    var n: i32 = 0;
    var u = Triple{ 0, 0, 0 };
    for (t.seats) |p| {
        if (!ps[p].out and wealth[p] == high) {
            u[p] = 1;
            n += 1;
        }
    }
    if (n > 0) for (&u) |*v| {
        v.* *= @divTrunc(6, n);
    };
    return u;
}
// Actions fit in a byte. A plan packs the first action in the low byte.
pub const borrow = 1;
pub const repay = 2;
pub const buy = 16;
pub const sell = 64;
pub const List = struct {
    a: [64]u8 = undefined,
    n: u8 = 0,
    fn add(l: *List, v: u8) void {
        l.a[l.n] = v;
        l.n += 1;
    }
    pub fn slice(l: *const List) []const u8 {
        return l.a[0..l.n];
    }
};
pub fn category(a: u8) u8 {
    return if (a >= sell) 8 else if (a >= buy) 4 else if (a >= repay) 2 else if (a == borrow) 1 else 0;
}
fn ownerBits(comptime n: usize, items: *const [n]u8, id: u8) u32 {
    const values: @Vector(n, u8) = items.*;
    const result: std.meta.Int(.unsigned, n) = @bitCast(values == @as(@Vector(n, u8), @splat(id)));
    return result;
}
pub const World = struct {
    ps: [3]Player = .{ .{}, .{}, .{} },
    owner: [43]u8 = .{bank} ** 43,
    wins: [20]u8 = .{0} ** 20,
    sick: u32 = 0,
    pot: i32 = 0,
    race: u8 = 1,
    order: [3]u8 = t.seats,
    count: u8 = 3,
    pub fn rotate(w: *World, first: u8) void {
        w.count = 0;
        for (t.seats) |i| {
            const p = (first + i) % 3;
            if (!w.ps[p].out) {
                w.order[w.count] = p;
                w.count += 1;
            }
        }
    }
    pub fn value(w: *const World, i: usize) i32 {
        if (i >= 20) return t.prices[i];
        const price = t.prices[i];
        const wins = w.wins[i];
        return price * (1 + @as(i32, @min(wins, if (price == 2000 or price == 10000) @as(u8, 4) else 5)));
    }
    pub fn cost(w: *const World, p: u8, i: usize) i32 {
        return if (i < 20 and w.owner[25] == p) @divTrunc(w.value(i), 2) else w.value(i);
    }
    pub fn eligible(w: *const World, h: usize) bool {
        return w.sick & t.bit(h) == 0 and t.eligible(w.race, h, w.wins[h]);
    }
    pub fn dividend(w: *const World) Triple {
        var v = Triple{ 0, 0, 0 };
        if (w.pot >= 10000) for (t.seats) |p| {
            v[p] = @divTrunc(w.pot * w.ps[p].shares, 1000) * 100;
        };
        return v;
    }
    pub fn score(w: *const World) Score {
        var d = w.dividend();
        var left = w.pot;
        var high: u8 = 0;
        var n: i32 = 0;
        var x: Triple = undefined;
        for (t.seats) |p| {
            const me = w.ps[p];
            x[p] = me.cash - me.debt();
            left -= d[p];
            if (me.shares > high) {
                high = me.shares;
                n = 0;
            }
            if (me.shares == high) n += 1;
        }
        for (w.owner[0..38], 0..) |p, i| {
            if (p != bank and (i < 26 or i >= 36)) x[p] += w.value(i);
        }
        for (t.seats) |p| {
            d[p] *= 6;
            if (high > 0 and w.ps[p].shares == high) d[p] += left * @divTrunc(6, n);
            x[p] = x[p] * 6 + d[p];
        }
        return .{ .wealth = x, .utility = utility(x, w.ps), .dividend = d };
    }
    pub fn pay(w: *World, p: u8, q: u8, amount: i32) bool {
        if (p == q or amount == 0 or (p != bank and w.ps[p].out) or (q != bank and w.ps[q].out)) return true;
        if (p != bank) {
            const me = &w.ps[p];
            if (me.cash < amount and w.owner[24] != p) {
                var row = me.row;
                while (row < 14 and t.debts[row] - me.debt() < amount - me.cash) row += 1;
                me.loan(row);
            }
            if (me.cash < amount) return false;
            me.cash -= amount;
        }
        if (q != bank) w.ps[q].cash += amount;
        return true;
    }
    pub fn eliminate(w: *World, p: u8) void {
        for (&w.owner) |*q| {
            if (q.* == p) q.* = bank;
        }
        w.ps[p].out = true;
        w.ps[p].insured = false;
        w.ps[p].star = false;
        w.ps[p].shares = 0;
    }
    pub fn horses(w: *const World, p: u8) u32 {
        return ownerBits(16, w.owner[0..16], p) | (ownerBits(4, w.owner[16..20], p) << 16);
    }

    fn titles(w: *const World, p: u8) u64 {
        // Overlap the last five slots to keep all vector loads in bounds.
        return @as(u64, ownerBits(16, w.owner[0..16], p)) |
            (@as(u64, ownerBits(16, w.owner[16..32], p)) << 16) |
            (@as(u64, ownerBits(16, w.owner[27..43], p)) << 27);
    }
    const Lots = struct {
        stock: u64 = 0,
        held: u64 = 0,
        fn init(w: *const World, p: u8, locked: u32) Lots {
            var slots = Lots{ .stock = w.titles(bank), .held = w.titles(p) };
            const open = ~@as(u64, w.sick | locked);
            slots.stock &= open;
            slots.held &= open;
            return slots;
        }
        fn after(slots: Lots, a: u8) Lots {
            const id = slot(a);
            if (id == 0) return slots;
            const bit = @as(u64, 1) << @intCast(id - 1);
            return .{ .stock = slots.stock ^ bit, .held = slots.held ^ bit };
        }
        // Only the lowest slot represents a given class of shares or stars.
        fn reps(mask: u64) u64 {
            const shares = mask & (0x3ff << 26);
            const stars = mask & (0x1f << 38);
            return (mask ^ shares ^ stars) | (shares & (0 -% shares)) | (stars & (0 -% stars));
        }
    };
    pub fn legal(w: *const World, p: u8, allowed: u8, locked: u32, collapse: bool) List {
        const slots = if (allowed & 12 == 0) Lots{} else Lots.init(w, p, locked);
        return w.available(p, allowed, slots, collapse);
    }
    inline fn available(w: *const World, p: u8, allowed: u8, slots: Lots, collapse: bool) List {
        var l = List{};
        const me = w.ps[p];
        if (allowed & 1 != 0 and me.row < 14 and w.owner[24] != p) l.add(borrow);
        if (allowed & 2 != 0) for (0..me.row) |row| {
            if (me.debt() - t.debts[row] <= me.cash) l.add(repay + @as(u8, @intCast(row)));
        };
        const buyable = if (allowed & 4 == 0) 0 else if (collapse) Lots.reps(slots.stock) else slots.stock;
        const saleable = if (allowed & 8 == 0) 0 else if (collapse) Lots.reps(slots.held) else slots.held;
        var both = buyable | saleable;
        while (both != 0) : (both &= both - 1) {
            const i: u8 = @intCast(@ctz(both));
            if (w.owner[i] == bank) {
                if ((i == 24 and me.row != 0) or (i >= 38 and me.star) or w.cost(p, i) > me.cash) continue;
                l.add(buy + i);
            } else l.add(sell + i);
        }
        return l;
    }
    pub fn act(w: *World, p: u8, a: u8) void {
        const me = &w.ps[p];
        switch (a) {
            0 => {},
            borrow => me.loan(me.row + 1),
            repay...buy - 1 => me.loan(a - repay),
            else => {
                const buying = a < sell;
                const i = if (buying) a - buy else a - sell;
                me.cash += if (buying) -w.cost(p, i) else w.value(i);
                w.owner[i] = if (buying) p else bank;
                if (i >= 26 and i < 36) {
                    if (buying) me.shares += 1 else me.shares -= 1;
                }
                if (i >= 38) me.star = buying;
            },
        }
    }
    pub fn plan(w: *World, p: u8, a: u16) void {
        w.act(p, @truncate(a));
        w.act(p, @truncate(a >> 8));
    }
    const Collector = struct {
        buf: []u16,
        n: usize = 0,
        pub fn accept(c: *Collector, action: u16, _: *const World) void {
            c.buf[c.n] = action;
            c.n += 1;
        }
    };
    pub fn plans(w: *const World, p: u8, buf: []u16) []u16 {
        var c = Collector{ .buf = buf };
        w.visitPlans(p, &c);
        return buf[0..c.n];
    }
    // Financing can accompany one trade, and buy+sell leaves debt unchanged.
    // At a given debt those titles fix the cash balance, except when the
    // agency discount changes on the second action or generates a profit.
    const PlanSet = struct {
        // Bits 0..14 are debt rows. Higher bits identify the sold title.
        seen: [44]u64 = .{0} ** 44,
        profits: u128 = 0,
        fn insert(set: *PlanSet, w: *const World, p: u8, a: u8, b: u8, row: u8) bool {
            const i = slot(a);
            const j = slot(b);
            var title = @max(i, j);
            var key = row;
            if (i == j) {
                if (i != 0 and i <= 20 and w.owner[25] == p) {
                    // Same horse back and forth at half and full price.
                    // Horse prices are multiples of 1,000 up to 90,000.
                    const gain = @as(u128, 1) << @intCast(@divExact(w.value(i - 1), 1000));
                    if (set.profits & gain != 0) return false;
                    set.profits |= gain;
                    return true;
                }
                title = 0;
            } else if (i != 0 and j != 0) {
                title = if (a < sell) i else j;
                const sold = if (a < sell) j else i;
                key = if (a == sell + 25 and j <= 20) 59 else 15 + sold;
            }
            const bit = @as(u64, 1) << @intCast(key);
            if (set.seen[title] & bit != 0) return false;
            set.seen[title] |= bit;
            return true;
        }
    };
    // The rollout player scores successors in place. Menu callers just
    // collect the codes. Both paths use the same order and deduplication.
    pub fn visitPlans(w: *const World, p: u8, visitor: anytype) void {
        var known = PlanSet{};
        const lots = Lots.init(w, p, 0);
        var first = w.available(p, 15, lots, true);
        first.add(0);
        for (0..first.n) |j| {
            const a = if (j == 0) 0 else first.a[j - 1];
            var mid = w.*;
            mid.act(p, a);
            // Before a purchase, any loan or repayment that would still
            // be legal afterwards has already been enumerated. Borrowing
            // also commutes with a sale, except when selling the lender
            // itself unlocks credit. A sale can fund a new repayment.
            // After a purchase only a sale can follow. Traverse its
            // ownership mask directly, in the same canonical slot order.
            if (a >= buy and a < sell) {
                if (known.insert(w, p, a, 0, mid.ps[p].row)) visitor.accept(a, &mid);
                var mask = Lots.reps(lots.after(a).held);
                while (mask != 0) : (mask &= mask - 1) {
                    const b = sell + @as(u8, @intCast(@ctz(mask)));
                    if (!known.insert(w, p, a, b, mid.ps[p].row)) continue;
                    var end = mid;
                    end.act(p, b);
                    visitor.accept(a | (@as(u16, b) << 8), &end);
                }
                continue;
            }
            const allowed: u8 = if (a >= sell and a != sell + 24)
                6
            else
                15 ^ category(a);
            const second = if (a == 0) List{} else mid.available(p, allowed, lots.after(a), true);
            for (0..second.n + 1) |k| {
                const b = if (k == 0) 0 else second.a[k - 1];
                const row = switch (b) {
                    borrow => mid.ps[p].row + 1,
                    repay...buy - 1 => b - repay,
                    else => mid.ps[p].row,
                };
                if (!known.insert(w, p, a, b, row)) continue;
                var end = mid;
                end.act(p, b);
                visitor.accept(a | (@as(u16, b) << 8), &end);
            }
        }
    }
    fn slot(a: u8) u8 {
        return if (a < buy) 0 else if (a < sell) a - buy + 1 else a - sell + 1;
    }
};

test "market order agrees with all legal pairs and full ownership keys" {
    const Key = struct { cash: i32, row: u8, owners: [43]u8 };
    var seen = std.AutoHashMap(Key, void).init(std.testing.allocator);
    defer seen.deinit();
    var seed: u64 = 1789;
    var menu: [2048]u16 = undefined;
    for (0..1024) |case| {
        var w = World{};
        const me = &w.ps[0];
        me.cash = @intCast(100 * t.index(&seed, 1400));
        me.row = @intCast(t.index(&seed, 15));
        for (&w.owner, 0..) |*owner, i| {
            const q: u8 = @intCast(t.index(&seed, 4));
            if (i >= 38 or i == 24) continue;
            owner.* = q;
            if (i >= 26 and i < 36 and q == 0) me.shares += 1;
        }
        if (case % 3 == 0) {
            me.star = true;
            w.owner[38] = 0;
        }
        if (case % 4 == 0) {
            me.row = 0;
            w.owner[24] = 0;
        }
        w.sick = @intCast(t.index(&seed, 1 << 20) & t.index(&seed, 1 << 20));
        for (&w.wins) |*wins| wins.* = @intCast(t.index(&seed, 6));
        const actual = w.plans(0, &menu);
        seen.clearRetainingCapacity();
        const first = w.legal(0, 15, 0, true);
        var pos: usize = 0;
        for (0..first.n + 1) |i| {
            const a = if (i == 0) 0 else first.a[i - 1];
            var mid = w;
            mid.act(0, a);
            const second = if (a == 0) List{} else mid.legal(0, 15 ^ category(a), 0, true);
            for (0..second.n + 1) |j| {
                const b = if (j == 0) 0 else second.a[j - 1];
                var child = mid;
                child.act(0, b);
                const found = try seen.getOrPut(.{ .cash = child.ps[0].cash, .row = child.ps[0].row, .owners = child.owner });
                if (found.found_existing) continue;
                try std.testing.expect(pos < actual.len);
                try std.testing.expectEqual(a | (@as(u16, b) << 8), actual[pos]);
                pos += 1;
            }
        }
        try std.testing.expectEqual(pos, actual.len);
    }
}
