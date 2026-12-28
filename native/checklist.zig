const e = @import("game.zig");
const t = e.t;
const m = e.m;
const Game = e.Game;

// The checklist buys only one of two horse classes or a share, then
// repays as much as the cash reserve permits. Scan just these slots.
fn manage(w: *const m.World, p: u8, used: u8) u8 {
    const me = w.ps[p];
    if (used & m.category(m.buy) == 0) {
        ages: for (1..3) |age| {
            if (w.race > 4 + 2 * age) continue;
            const reserve: i32 = @intCast(500 + 500 * age);
            var price = me.cash - reserve + 1;
            var best: u8 = 0;
            for (age * 5..age * 5 + 5) |i| {
                if (w.sick & t.bit(i) != 0) continue;
                if (w.owner[i] == p) continue :ages;
                if (w.owner[i] != t.bank) continue;
                const cost = w.cost(p, i);
                if (cost < price) {
                    price = cost;
                    best = m.buy + @as(u8, @intCast(i));
                }
            }
            if (best != 0) return best;
        }
        if (me.cash >= t.prices[26]) for (26..36) |i| {
            if (w.owner[i] == t.bank) return m.buy + @as(u8, @intCast(i));
        };
    }
    if (used & m.category(m.repay) == 0) for (0..me.row) |row| {
        if (me.cash - me.debt() + t.debts[row] >= 2000) return m.repay + @as(u8, @intCast(row));
    };
    return 0;
}
pub fn plan(w: *const m.World, p: u8) u16 {
    const a = manage(w, p, 0);
    if (a == 0) return 0;
    var mid = w.*;
    mid.act(p, a);
    const b = manage(&mid, p, m.category(a));
    if (a >= m.repay and a < m.buy and b == 0 and w.ps[p].row < 14 and w.owner[24] != p) return m.borrow | (@as(u16, a) << 8);
    // Repaying first gives the same end state and precedes buying
    // in the canonical menu.
    if (a >= m.buy and b >= m.repay and b < m.buy) return b | (@as(u16, a) << 8);
    return a | (@as(u16, b) << 8);
}
// Form the twenty owned-and-healthy bits in board order. The checklist
// can stop at the second eligible horse regardless of its rating or price.
fn owned(w: *const m.World, p: u8) u32 {
    return w.horses(p) & ~w.sick;
}
test "owned mask stays in horse order and skips illness" {
    const std = @import("std");
    var seed: u64 = 329052;
    for (0..256) |_| {
        var world = m.World{};
        for (0..20) |i| world.owner[i] = @intCast(t.index(&seed, 4));
        world.sick = @truncate(t.mix(seed));
        for (t.seats) |p| {
            var mask: u32 = 0;
            for (0..20) |i| {
                if (world.owner[i] == p and world.sick & t.bit(i) == 0) mask |= t.bit(i);
            }
            try std.testing.expectEqual(mask, owned(&world, p));
        }
    }
}
pub fn entry(g: *const Game, p: u8) u16 {
    const w = &g.w;
    const cash = w.ps[p].cash;
    const fee = t.fees[w.race];
    var a: u16 = 0;
    if (cash < fee) return 0;
    var eligible = owned(w, p);
    while (eligible != 0) : (eligible &= eligible - 1) {
        const i: usize = @ctz(eligible);
        if (!t.eligible(w.race, i, w.wins[i])) continue;
        if (a != 0) {
            a |= @as(u16, @intCast(i + 1)) << 8;
            break;
        }
        a = @intCast(i + 1);
        if (cash < 2 * fee) break;
    }
    if (w.race == 10 and g.tr.n < 2 and a != 0) {
        var others = g.tr.n;
        for (w.order[g.idx + 1 .. w.count]) |q| {
            for (0..20) |i| {
                if (w.owner[i] == q and w.eligible(i)) others += 1;
            }
        }
        if (others < 2 and (others > 0 or a > 255)) {
            var end = g.*;
            end.tr.n = 0;
            end.idx = w.count - 1;
            end.actor = w.order[end.idx];
            end.apply(0);
            if (end.phase == .done and end.w.score().utility[p] == 6) return 0;
        }
    }
    return a;
}
pub fn bet(g: *const Game, p: u8) u16 {
    const w = &g.w;
    var left = w.ps[p].cash - @as(i32, if (w.race < 10) 200 else 0);
    if (left < 100 or @popCount(g.colors) < 2) return 0;
    if (w.race == 10) {
        const wealth = w.score().wealth;
        for (t.seats) |q| {
            if (q != p and !w.ps[q].out and wealth[p] - wealth[q] <= 6 * 34200) break;
        } else return 0;
    }
    var first: u16 = 0;
    var second: u16 = 0;
    for (g.tr.field()) |r| {
        if (r.id >= 5 or r.star or r.skip != 0 or r.pos != g.tr.rs[0].pos) {
            first = 0;
            break;
        }
        if (r.id == 2) first = 3;
    }
    for (g.tr.field()) |r| {
        const c = r.id % 5 + 1;
        if (first == 0) first = c else if (c != first) {
            second = c;
            break;
        }
    }
    var a: u16 = 0;
    inline for (0..4) |j| {
        const i = 3 - j;
        if (left >= t.chips[i]) {
            left -= t.chips[i];
            a |= first << (i * 3);
            first = second;
        }
    }
    return a;
}
pub fn star(g: *const Game, p: u8) u16 {
    if (!g.w.ps[p].star) return 0;
    const n = g.registered(p);
    if (n < 2) return n;
    const seed = t.mix(g.seed ^ (0x57A2000000000000 + @as(u64, g.w.race)));
    var best: u16 = 1;
    var high: usize = 0;
    for (1..3) |k| {
        var initial = g.tr;
        var j: usize = 0;
        for (initial.rs[0..initial.n]) |*r| {
            if (r.owner == p) {
                j += 1;
                r.star = j == k;
            }
        }
        var wins: usize = 0;
        for (0..256) |i| {
            var stream = t.mix(t.mix(seed +% t.stride *% i));
            var tr = initial;
            for (0..10000) |_| {
                switch (tr.event) {
                    .turn => tr.turn(false),
                    .order => tr.order(tr.rs[tr.cursor + 1].edge() > tr.cur().edge()),
                    .fall => tr.fall(false),
                    .blue => tr.blue(&stream),
                    .red, .lame => tr.next(),
                    .won => {
                        if (tr.cur().owner == p) wins += 1;
                        break;
                    },
                    .abandoned => break,
                }
            }
        }
        if (wins > high) {
            high = wins;
            best = @intCast(k);
        }
    }
    return best;
}
pub fn choose(g: *const Game) u16 {
    const p = g.actor;
    const w = &g.w;
    switch (g.phase) {
        .manage => return if (g.used != 0) manage(w, p, g.used) else plan(w, p),
        .entry => return entry(g, p),
        .jockey => return star(g, p),
        .bet => return bet(g, p),
        .insurance => return @intFromBool(w.owner[22] == p or (w.ps[p].cash >= 500 and g.registered(p) > 0)),
        .order, .fall => return 0,
        .card, .sale => {
            // The fixed policy declines the optional choices, except
            // when card ten offers an affordable Toto share. A resumed
            // nested trade has already committed to taking an action.
            if (g.phase == .card and !g.special) switch (g.card) {
                5, 17, 20...25, 29 => return 0,
                10 => {
                    if (w.ps[p].cash >= t.prices[26]) {
                        for (w.owner[26..36], 26..) |owner, i| {
                            if (owner == t.bank) return m.buy + @as(u16, @intCast(i));
                        }
                    }
                    return 0;
                },
                else => {},
            };
            var buf: e.Menu = undefined;
            const options = g.legal(&buf);
            if (g.phase == .sale) return options[0];
            if (g.card == 10) for (options) |a| {
                if (a >= m.buy + 26 and a < m.buy + 36) return a;
            };
            var a = options[0];
            if (g.card == 13 and a != 0) for (options) |h| {
                if (w.value(h - 1) < w.value(a - 1)) a = h;
            };
            return a;
        },
        else => unreachable,
    }
}
test "Roc seed 42" {
    const std = @import("std");
    var g = Game.init(42);
    while (!g.terminal()) g.apply(choose(&g));
    try std.testing.expectEqual(m.Triple{ 1301400, 775800, 1624200 }, g.w.score().wealth);
}

test "checklist shortcut agrees with ranking the complete trade menu" {
    const std = @import("std");
    var seed: u64 = 47112;
    for (0..4096) |_| {
        var w = m.World{};
        const p: u8 = @intCast(t.index(&seed, 3));
        w.race = @intCast(1 + t.index(&seed, 10));
        w.ps[p].cash = @intCast(100 * t.index(&seed, 500));
        w.ps[p].row = @intCast(t.index(&seed, 15));
        w.sick = @intCast(t.index(&seed, 1 << 20) & t.index(&seed, 1 << 20));
        for (&w.owner) |*q| q.* = @intCast(t.index(&seed, 4));
        for (&w.wins) |*n| n.* = @intCast(t.index(&seed, 6));
        for ([_]u8{ 0, 1, 2, 4, 8 }) |used| {
            const legal = w.legal(p, 15 ^ used, 0, true);
            const me = w.ps[p];
            var expected: u8 = 0;
            var high: i32 = 0;
            for (legal.slice()) |a| {
                var score: i32 = 0;
                if (a >= m.buy + 5 and a < m.buy + 15) {
                    const h = a - m.buy;
                    const age = h / 5;
                    const cost = w.cost(p, h);
                    if (w.race > 4 + 2 * age or me.cash - cost < 500 + 500 * @as(i32, age)) continue;
                    for (age * 5..age * 5 + 5) |i| {
                        if (w.owner[i] == p and w.sick & t.bit(i) == 0) break;
                    } else score = 300000 - 80000 * @as(i32, age) - cost;
                } else if (a >= m.buy + 26 and a < m.buy + 36) {
                    score = 100;
                } else if (a >= m.repay and a < m.buy and me.cash - me.debt() + t.debts[a - m.repay] >= 2000) {
                    score = 1;
                }
                if (score > high) {
                    high = score;
                    expected = a;
                }
            }
            try std.testing.expectEqual(expected, manage(&w, p, used));
        }
    }
}

test "optional card fast paths agree with the first legal action or first share" {
    const std = @import("std");
    var seed: u64 = 453;
    var menu: e.Menu = undefined;
    var decisions: usize = 0;
    for (0..200) |_| {
        var g = Game.init(t.index(&seed, 1000000));
        while (!g.terminal()) {
            const action = choose(&g);
            if (g.phase == .card) {
                const legal = g.legal(&menu);
                var expected = legal[0];
                if (g.card == 10) {
                    for (legal) |a| {
                        if (a >= m.buy + 26 and a < m.buy + 36) {
                            expected = a;
                            break;
                        }
                    }
                }
                if (g.card == 13 and expected != 0) {
                    for (legal) |a| {
                        if (g.w.value(a - 1) < g.w.value(expected - 1)) expected = a;
                    }
                }
                try std.testing.expectEqual(expected, action);
                decisions += 1;
            }
            g.apply(action);
        }
    }
    try std.testing.expect(decisions > 1000);
}
