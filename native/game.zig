const std = @import("std");
pub const t = @import("tables.zig");
pub const m = @import("market.zig");
pub const track = @import("track.zig");
const bank = t.bank;
pub const Phase = enum(u8) { manage, entry, jockey, bet, insurance, order, fall, card, sale, done, frontier, before_prizes, draw };
pub const max_actions = 2048;
pub const Menu = [max_actions]u16;
// Three seats and the bank fit in two bits. Bills retain whole kroner,
// including insurance claims and cash-dependent fees.
pub const Bill = packed struct(u32) { payer: u2, to: u2, amount: u28 };
pub const Status = enum(u8) { ok, entry_credit, missing_price, no_survivors, limit };
pub const Game = struct {
    w: m.World = .{},
    tr: track.Track = .{},
    seed: u64,
    red: t.Deck = t.Deck.init(.chance),
    // 0..18 hundreds per colour. Keep the public interface in kroner.
    bet_units: [3][5]u8 = .{.{0} ** 5} ** 3,
    tips: [5]u8 = .{bank} ** 5,
    phase: Phase = .entry,
    status: Status = .ok,
    idx: u8 = 0,
    actor: u8 = 0,
    card: u8 = 0,
    held7: bool = false,
    live: u32 = 0,
    colors: u8 = 0,
    bills: [3]Bill = undefined,
    at: u8 = 0,
    num: u8 = 0,
    settling: bool = false,
    pause_at_prizes: bool = false,
    recap: [4]u16 = .{ 0, 255, 0, 0 },
    winner: u8 = 255,
    odds: i32 = 0,
    steps: u16 = 0, // A race stops after 10,000 steps.
    pending_horse: u8 = 255,
    // Only set by imports that stop inside a two-step Roc choice.
    used: u8 = 0,
    special: bool = false,
    // 0 samples normally. 1 pauses before an unknown draw. Higher values
    // select a specific remaining physical card at the paused chance node.
    reveal: u8 = 0,
    pub fn init(seed: u64) Game {
        var g = Game{ .seed = seed };
        var deal = t.index(&g.seed, 180);
        g.actor = @intCast(deal % 3);
        g.w.rotate(g.actor);
        deal /= 3;
        var ids = [_]u8{ 0, 1, 2, 3, 4 };
        for (t.seats) |p| {
            const div = ([_]u32{ 12, 3, 1 })[p];
            const i = deal / div;
            deal %= div;
            g.w.owner[ids[i]] = p;
            for (i..4) |j| ids[j] = ids[j + 1];
        }
        return g;
    }
    pub fn wager(g: *const Game, p: usize, c: usize) i32 {
        return @as(i32, g.bet_units[p][c]) * 100;
    }
    pub fn terminal(g: *const Game) bool {
        return g.phase == .done or g.phase == .frontier;
    }
    fn fail(g: *Game, status: Status) void {
        g.phase = .frontier;
        g.status = status;
    }
    pub fn entries(g: *const Game, p: u8, buf: []u16) []u16 {
        buf[0] = 0;
        var n: usize = 1;
        for (0..20) |i| {
            if (g.w.owner[i] != p or !g.w.eligible(i)) continue;
            const a: u16 = @intCast(i + 1);
            buf[n] = a;
            n += 1;
            for (i + 1..20) |j| {
                if (g.w.owner[j] != p or !g.w.eligible(j)) continue;
                buf[n] = a | (@as(u16, @intCast(j + 1)) << 8);
                n += 1;
            }
        }
        return buf[0..n];
    }
    pub fn registered(g: *const Game, p: u8) u8 {
        var n: u8 = 0;
        for (g.tr.field()) |r| {
            if (r.owner == p) n += 1;
        }
        return n;
    }
    pub fn canInsure(g: *const Game, stake: i32) bool {
        return g.w.ps[g.actor].cash - stake >= 500 or g.w.owner[22] == g.actor;
    }

    pub fn legal(g: *const Game, buf: *Menu) []u16 {
        const p = g.actor;
        const w = &g.w;
        const me = w.ps[p];
        buf[0] = 0;
        buf[1] = 1;
        buf[2] = 2;
        switch (g.phase) {
            .manage => {
                if (g.used == 0) return w.plans(p, buf);
                const next = w.legal(p, 15 ^ g.used, 0, true);
                for (next.slice(), 1..) |a, i| buf[i] = a;
                return buf[0 .. 1 + next.n];
            },
            .entry => return g.entries(p, buf),
            .jockey => return buf[0..if (me.star) g.registered(p) + 1 else 1],
            .bet => {
                var n: usize = 0;
                g.wagers(0, 0, me.cash, buf, &n);
                return buf[0..n];
            },
            .insurance => return buf[0..if (g.canInsure(0)) @as(usize, 2) else 1],
            .order, .fall => return buf[0..2],
            .sale, .card => {
                const c = g.card;
                if (g.phase == .sale or c == 10 or c == 25 or c == 29) {
                    const sale = g.phase == .sale;
                    const flags: u8 = if (sale or c == 29) 8 else if (c == 10) 15 else if (me.row < 12) 1 else 0;
                    const actions = w.legal(p, flags, if (g.settling) 0 else g.live, !sale);
                    const start: usize = @intFromBool(!sale and !g.special);
                    for (actions.slice(), start..) |a, i| buf[i] = a;
                    return buf[0 .. start + actions.n];
                }
                if (c >= 20 and c <= 24) {
                    if (me.cash >= 1000) for (g.tr.field()) |r| {
                        if (!r.out and r.id % 5 == c - 20) return buf[0..2];
                    };
                    return buf[0..1];
                }
                if (c == 18 and w.owner[25] == p) return buf[0..1];
                var best: i32 = 0;
                var n: usize = @intFromBool(c == 5 or c == 17);
                for (0..20) |i| {
                    if ((w.sick | g.live) & t.bit(i) != 0) continue;
                    const price = w.value(i);
                    if (c == 17 or c == 18) {
                        if (w.owner[i] != p) continue;
                        if (c == 18) {
                            if (price < best) continue;
                            if (price > best) {
                                n = 0;
                                best = price;
                            }
                        }
                    } else {
                        if (w.owner[i] != bank) continue;
                        if (c == 14 and i / 5 != 1) continue;
                        if (c == 5 and me.cash < @divTrunc(price, 2)) continue;
                        if (c == 13 and me.cash < price) continue;
                    }
                    buf[n] = @intCast(i + 1);
                    n += 1;
                }
                return buf[0..@max(n, 1)];
            },
            else => return buf[0..0],
        }
    }
    fn wagers(g: *const Game, comptime i: usize, b: u16, cash: i32, buf: *Menu, n: *usize) void {
        if (i == 4) {
            buf[n.*] = b;
            n.* += 1;
            return;
        }
        g.wagers(i + 1, b, cash, buf, n);
        if (cash >= t.chips[i]) for (0..5) |k| {
            if (g.colors & t.bit(k) != 0) g.wagers(i + 1, b | (@as(u16, @intCast(k + 1)) << (i * 3)), cash - t.chips[i], buf, n);
        };
    }
    pub fn apply(g: *Game, a: u16) void {
        return g.applyRollout(a, null);
    }

    // Fixed rollout policies decline optional falls. For seat p, bit p
    // moves the leader first and bit p+3 moves the trailing runner first.
    // With neither set, keep the current order. Null stops at each choice.
    pub fn applyRollout(g: *Game, a: u16, front: ?u8) void {
        return g.advance(a, front, null);
    }

    // Only search supplies a cursor. Keeping this generic removes the
    // recording hooks entirely from normal play.
    pub fn advance(g: *Game, a: u16, front: ?u8, cursor: anytype) void {
        const p = g.actor;
        const w = &g.w;
        switch (g.phase) {
            .manage => {
                w.plan(p, a);
                g.used = 0;
            },
            .entry => {
                if (a > 255 and (a >> 8) <= (a & 255)) @panic("Entries must be distinct and sorted");
                for ([_]u8{ @truncate(a), @truncate(a >> 8) }) |id| {
                    if (id == 0) continue;
                    const h = id - 1;
                    g.tr.rs[g.tr.n] = .{ .id = h, .owner = p, .pos = if (w.race == 7 and w.wins[h] == 0) 3 else 0, .skip = @intFromBool(w.race == 4 and h >= 10) };
                    g.tr.n += 1;
                    g.colors |= @intCast(t.bit(h % 5));
                    g.live |= t.bit(h);
                }
            },
            .jockey => {
                var k: u8 = 0;
                for (g.tr.rs[0..g.tr.n]) |*r| {
                    if (r.owner == p) {
                        k += 1;
                        r.star = k == a;
                    }
                }
            },
            .bet => {
                inline for (t.chips, 0..) |chip, i| {
                    const b = (a >> (3 * i)) & 7;
                    if (b != 0) {
                        g.bet_units[p][b - 1] += @intCast(@divExact(chip, 100));
                        w.ps[p].cash -= chip;
                    }
                }
            },
            .insurance => if (a == 1) {
                const paid = w.pay(p, w.owner[22], 500);
                std.debug.assert(paid);
                w.ps[p].insured = true;
            },
            .order => {
                g.tr.order(a == 1);
                return g.run(front, cursor);
            },
            .fall => {
                g.tr.fall(a == 1);
                return g.run(front, cursor);
            },
            .card => {
                g.special = false;
                g.chooseCard(@intCast(a));
                if (!g.post()) return;
                g.resumeTrack();
                return g.run(front, cursor);
            },
            .sale => {
                w.act(p, @intCast(a));
                if (!g.post()) return;
                if (g.settling) return g.finish();
                g.resumeTrack();
                return g.run(front, cursor);
            },
            else => unreachable,
        }
        g.idx += 1;
        if (g.idx == w.count) {
            g.idx = 0;
            switch (g.phase) {
                .manage => g.phase = .entry,
                .entry => {
                    if (g.tr.n < 2) {
                        w.sick = 0;
                        g.held7 = false;
                        return g.settle();
                    }
                    g.phase = .jockey;
                },
                .jockey => g.phase = .bet,
                .bet => g.phase = .insurance,
                .insurance => {
                    w.sick = 0;
                    if (g.held7) g.red.release(7);
                    g.held7 = false;
                    return g.run(front, cursor);
                },
                else => unreachable,
            }
        }
        g.actor = w.order[g.idx];
        if (g.phase == .jockey and !w.pay(g.actor, bank, t.fees[w.race] * g.registered(g.actor))) g.fail(.entry_credit);
    }
    fn invoice(g: *Game, p: u8, q: u8, amount: i32) void {
        if (p == q or amount == 0) return;
        g.bills[g.num] = .{ .payer = @intCast(p), .to = @intCast(q), .amount = @intCast(amount) };
        g.num += 1;
    }
    fn post(g: *Game) bool {
        while (g.at < g.num) : (g.at += 1) {
            const b = g.bills[g.at];
            if (g.w.pay(b.payer, b.to, b.amount)) continue;
            if (g.w.legal(b.payer, 8, if (g.settling) 0 else g.live, false).n != 0) {
                g.phase = .sale;
                g.actor = b.payer;
                return false;
            }
            g.w.eliminate(b.payer);
            if (!g.settling) {
                g.tr.withdraw(b.payer);
                for (g.tr.field()) |r| {
                    if (r.owner == b.payer) g.live &= ~t.bit(r.id);
                }
            }
        }
        g.at = 0;
        g.num = 0;
        return true;
    }
    fn credit(g: *Game, p: u8, amount: i32) void {
        if (p != bank and !g.w.ps[p].out) g.w.ps[p].cash += amount;
    }
    fn claim(g: *Game, p: u8, amount: i32) void {
        if (!g.w.ps[p].insured) return;
        g.credit(p, amount);
        g.invoice(g.w.owner[22], bank, @divTrunc(amount, 5));
    }
    fn chooseCard(g: *Game, a: u8) void {
        const w = &g.w;
        const p = g.actor;
        switch (g.card) {
            5, 13, 14 => {
                if (a == 0) {
                    if (g.card == 14) g.credit(p, 3000);
                    return;
                }
                const h = a - 1;
                w.ps[p].cash -= switch (g.card) {
                    5 => @divTrunc(w.value(h), 2),
                    13 => w.value(h),
                    else => 0,
                };
                w.owner[h] = p;
            },
            10, 25, 29 => w.act(p, a),
            17 => if (a != 0) w.act(p, m.sell + a - 1),
            18 => if (a != 0) {
                g.invoice(w.owner[25], p, 10000);
                g.pending_horse = a - 1;
            },
            20...24 => if (a != 0) {
                w.ps[p].cash -= 1000;
                g.tips[g.card - 20] = p;
            },
            else => unreachable,
        }
    }
    fn drawRed(g: *Game, c: u8) bool {
        g.card = c;
        const w = &g.w;
        const p = g.tr.cur().owner;
        g.actor = p;
        switch (c) {
            1, 2, 4, 9, 19, 28 => {
                for (t.seats) |q| {
                    var n: i32 = 0;
                    for (w.owner[0..20], 0..) |owner, i| {
                        if (owner == q and (c != 4 or (w.race <= 5 and i / 5 == 1) or (w.race > 5 and w.race <= 7 and i / 5 == 2))) n += 1;
                    }
                    switch (c) {
                        1 => g.invoice(q, bank, if (w.race < 7) 2000 else 10000),
                        2 => g.invoice(q, bank, @divTrunc(w.ps[q].cash, 2000) * 1000),
                        4 => g.invoice(q, bank, n * if (w.race <= 5) @as(i32, 1000) else 2000),
                        9 => g.invoice(q, w.owner[22], 2000 * n),
                        19 => g.invoice(q, w.owner[21], 2000 * n),
                        else => g.invoice(q, w.owner[23], 3000 * n),
                    }
                }
            },
            3, 6 => {
                var amount: i32 = 0;
                for (w.owner[20..26]) |q| {
                    if (q == p) amount += 10000;
                }
                if (c == 3) g.invoice(p, bank, amount) else g.credit(p, amount);
            },
            7 => {
                g.held7 = true;
                var amount: i32 = 0;
                for (w.owner[0..20], 0..) |q, i| {
                    if (q == p and g.live & t.bit(i) == 0) {
                        w.sick |= t.bit(i);
                        amount += 2000;
                    }
                }
                g.claim(p, amount);
            },
            8 => if (w.race >= 9) g.invoice(p, bank, 20000),
            15 => for (t.seats) |q| g.credit(q, @min(25000, w.ps[q].cash)),
            16 => g.credit(p, 5000),
            26 => {
                const d = w.dividend();
                for (t.seats) |q| {
                    g.credit(q, d[q]);
                    w.pot -= d[q];
                }
            },
            else => {
                g.phase = .card;
                return false;
            },
        }
        return g.post();
    }
    fn resumeTrack(g: *Game) void {
        const c = g.card;
        if (g.pending_horse != 255) {
            const buyer = g.bills[0].payer;
            if (buyer == bank or !g.w.ps[buyer].out) g.w.owner[g.pending_horse] = buyer;
            g.pending_horse = 255;
        }
        if (c != 0 and c != 7 and !(c >= 20 and c <= 24 and g.tips[c - 20] != bank)) g.red.release(c);
        g.card = 0;
        g.tr.next();
    }
    pub fn pendingDeck(g: *const Game) *const t.Deck {
        return if (g.tr.event == .blue) &g.tr.deck else &g.red;
    }
    pub fn revealAt(g: *Game, index: u8) bool {
        if (g.phase != .draw or index >= g.pendingDeck().unknown) return false;
        g.reveal = 2 + index;
        g.run(null, null);
        return true;
    }
    fn pick(g: *Game, deck: *t.Deck) u8 {
        if (g.reveal < 2) return deck.draw(&g.seed);
        const i = g.reveal - 2;
        g.reveal = 1;
        return deck.take(i);
    }
    fn run(g: *Game, front: ?u8, cursor: anytype) void {
        const s = &g.tr;
        while (true) {
            if (g.reveal == 1 and (s.event == .red or s.event == .blue) and g.pendingDeck().unknown != 0) {
                g.phase = .draw;
                return;
            }
            if (@TypeOf(cursor) != @TypeOf(null)) {
                if (s.event == .turn) cursor.forward(g);
                switch (s.event) {
                    .red, .lame, .won, .abandoned => cursor.record(g),
                    else => {},
                }
            }
            g.steps += 1;
            if (g.steps > 10000) return g.fail(.limit);
            switch (s.event) {
                .turn => s.turn(false),
                .blue => s.resolve(g.pick(&s.deck)),
                .order, .fall => {
                    g.phase = if (s.event == .order) .order else .fall;
                    g.actor = s.cur().owner;
                    const mask = front orelse return;
                    if (s.event == .fall) {
                        s.fall(false);
                    } else {
                        const first = s.cur().edge();
                        const second = s.rs[s.cursor + 1].edge();
                        const seat = t.bit(g.actor);
                        s.order((mask & seat != 0 and second > first) or
                            (mask & (seat << 3) != 0 and second < first));
                    }
                },
                .red => {
                    if (!g.drawRed(g.pick(&g.red))) return;
                    g.resumeTrack();
                },
                .lame => {
                    const r = s.cur();
                    g.live &= ~t.bit(r.id);
                    g.w.owner[r.id] = bank;
                    g.claim(r.owner, 10000);
                    if (!g.post()) return;
                    g.resumeTrack();
                },
                .won, .abandoned => {
                    if (g.pause_at_prizes) {
                        g.phase = .before_prizes;
                        return;
                    }
                    return g.settle();
                },
            }
            // A protest removes a runner without transferring its title.
            if (s.event == .turn or s.event == .abandoned) {
                const prev = if (s.cursor == 0) s.n - 1 else s.cursor - 1;
                if (s.rs[prev].out) g.live &= ~t.bit(s.rs[prev].id);
            }
        }
    }
    pub fn settle(g: *Game) void {
        const w = &g.w;
        g.settling = true;
        if (g.tr.event == .won) {
            var buf: [6]track.Runner = undefined;
            const places = g.tr.placing(&buf);
            g.winner = places[0].id;
            g.odds = track.Track.odds(places);
            for (places, 0..) |r, i| {
                const gross = t.prize[w.race][i];
                const service = if (r.star) @divTrunc(gross, 5) else 0;
                g.credit(r.owner, gross - service);
                g.credit(w.owner[20], service);
            }
            const c = g.winner % 5;
            if (t.chart[w.race] & t.bit(c) != 0) w.pot += g.odds * t.stake[w.race];
            for (t.seats) |p| g.credit(p, g.odds * g.wager(p, c));
            g.credit(g.tips[c], 1000 * g.odds);
        } else if (g.tr.event == .abandoned) {
            for (t.seats) |p| {
                for (0..5) |c| g.credit(p, g.wager(p, c));
            }
            for (g.tips) |p| g.credit(p, 1000);
        }
        g.credit(w.owner[36], 2500);
        g.credit(w.owner[37], 5000);
        for (t.seats) |p| g.invoice(p, w.owner[24], t.rents[w.ps[p].row]);
        if (g.post()) g.finish();
    }
    fn finish(g: *Game) void {
        const w = &g.w;
        if (g.winner != 255) {
            const h = g.winner;
            w.wins[h] += 1;
            if (w.wins[h] > 5 or (w.wins[h] == 5 and t.prices[h] == 15000)) return g.fail(.missing_price);
        }
        g.recap = .{ w.race, if (g.tr.n < 2) 254 else g.winner, g.tr.round + 1, @intCast(g.odds) };
        for (&w.ps) |*p| p.insured = false;
        w.rotate((w.order[0] + 1) % 3);
        if (w.count == 0) return g.fail(.no_survivors);
        if (w.race == 10) {
            g.phase = .done;
            return;
        }
        w.race += 1;
        const held = g.held7;
        g.* = .{ .w = w.*, .seed = g.seed, .held7 = held, .actor = w.order[0], .phase = .manage, .recap = g.recap };
        if (held) {
            _ = g.red.take(6);
        }
    }
};
test "random games" {
    var seed: u64 = 5;
    var menu: Menu = undefined;
    for (0..200) |i| {
        var g = Game.init(i);
        while (!g.terminal()) {
            const legal = g.legal(&menu);
            g.apply(legal[t.index(&seed, @intCast(legal.len))]);
            for (g.w.ps) |p| try std.testing.expect(p.cash >= 0);
        }
    }
}

test "deck preserves FIFO on reuse while unknowns remain sorted" {
    var d = t.Deck.init(.chance);
    var seed: u64 = 19;
    var seen: [30]u8 = undefined;
    for (&seen) |*s| {
        s.* = d.draw(&seed);
        if (s.* != 7) d.release(s.*);
    }
    d.release(7);
    for (seen) |s| {
        if (s != 7) try std.testing.expectEqual(s, d.draw(&seed));
    }
    try std.testing.expectEqual(7, d.draw(&seed));
}
test "final Toto split pays residual in sixths and excludes jockey value" {
    var w = m.World{};
    for (&w.ps) |*p| p.shares = 3;
    w.pot = 1400;
    w.owner[38] = 0;
    try std.testing.expectEqual(m.Triple{ 2800, 2800, 2800 }, w.score().wealth);
    try std.testing.expectEqual(m.Triple{ 2, 2, 2 }, w.score().utility);
    w.ps[1].out = true;
    try std.testing.expectEqual(m.Triple{ 3, 0, 3 }, w.score().utility);
}
test "agency round trip uses discounted buy and full sale price" {
    var w = m.World{};
    w.owner[25] = 0;
    w.ps[0].cash = 7500;
    var buf: Menu = undefined;
    const plan: u16 = (m.buy + 17) | ((m.sell + 17) << 8);
    try std.testing.expect(std.mem.indexOfScalar(u16, w.plans(0, &buf), plan) != null);
    w.plan(0, plan);
    try std.testing.expectEqual(15000, w.ps[0].cash);
    try std.testing.expectEqual(bank, w.owner[17]);
}
test "no saleable titles leaves invoice unpaid and removes insolvent stable" {
    var g = Game.init(3);
    const p = g.actor;
    g.w.ps[p].row = 14;
    g.w.sick = (1 << 20) - 1;
    g.invoice(p, (p + 1) % 3, 3000);
    try std.testing.expect(g.post());
    try std.testing.expect(g.w.ps[p].out);
    try std.testing.expectEqual(2000, g.w.ps[(p + 1) % 3].cash);
    for (g.w.owner) |owner| try std.testing.expect(owner != p);
}
test "race cancellation avoids fees but charges interest and rotates" {
    var g = Game.init(1);
    const first = g.actor;
    g.apply(0);
    g.apply(0);
    g.apply(0);
    try std.testing.expectEqual(Phase.manage, g.phase);
    try std.testing.expectEqual(2, g.w.race);
    try std.testing.expectEqual((first + 1) % 3, g.actor);
    for (g.w.ps) |p| try std.testing.expectEqual(1800, p.cash);
}
test "owning the lender prevents credit until it is sold" {
    var w = m.World{};
    w.owner[24] = 0;
    w.ps[0].row = 0;
    try std.testing.expect(!w.pay(0, bank, 3000));
    try std.testing.expectEqual(2000, w.ps[0].cash);
    w.act(0, m.sell + 24);
    try std.testing.expect(w.pay(0, bank, 32000));
    try std.testing.expectEqual(8000, w.ps[0].debt());
    try std.testing.expectEqual(3000, w.ps[0].cash);
}
test "entry liquidation is an unresolved rule, not a race winner" {
    var g = Game{ .seed = 0 };
    g.w.race = 10;
    g.w.ps[0].row = 14;
    g.w.ps[0].cash = 200;
    g.w.owner[0..3].* = .{ 0, 0, 1 };
    g.w.wins[0..3].* = .{ 1, 1, 1 };
    g.apply(1 | (2 << 8));
    g.apply(3);
    g.apply(0);
    try std.testing.expectEqual(Phase.frontier, g.phase);
    try std.testing.expectEqual(Status.entry_credit, g.status);
    try std.testing.expectEqual(200, g.w.ps[0].cash);
}
