// Price the entire first betting round for a symmetric continuation.
// If all four chips are spent, before settlement each ticket has exactly
// the same effect on cash. With one runner per stable, the fast policy
// never inspects its ticket during the race. Only the four bits backing
// the eventual winner matter. Abandonment refunds all four chips.
const std = @import("std");
const e = @import("game.zig");
const t = e.t;
const Track = @import("track.zig").Track;
const Runner = @import("track.zig").Runner;
const policy = @import("policy.zig");
const value = @import("value.zig");
const Context = @import("search.zig").Context;

const Payoff = [3]f64;
pub const Table = [3][16][16][16]Payoff;

// Settlement depends on the public finances, bonus bets, placings and
// odds. The rest of the track and prior card stream never enter the
// market encoder. Compare the full key on hash collisions.
const Key = struct {
    world: e.m.World,
    tips: [5]u8,
    places: [3]u8 = .{255} ** 3,
    odds: i32 = 0,

    fn from(g: *const e.Game) Key {
        var key = Key{ .world = g.w, .tips = g.tips };
        if (g.tr.event == .won) {
            var buf: [6]Runner = undefined;
            const places = g.tr.placing(&buf);
            key.odds = Track.odds(places);
            for (places, 0..) |r, i| {
                key.places[i] = r.id | (r.owner << 5) | (@as(u8, @intFromBool(r.star)) << 7);
            }
        }
        return key;
    }
};

const Outcome = struct {
    game: e.Game,
    count: u32,
};

// For one fixed lineup, train directly on final wins. A complete four-chip
// ticket leaves the same cash in every case. The allowed opponents use a
// fixed opening book, and the opening field has one runner per seat, so
// the ticket cannot affect the race before prizes. Branch at the payout
// into the 16 subsets of chips which might have backed the winner.
pub fn returns(root: *const e.Game, players: anytype, seats: *const [3]u8, seed: u64, rows: [][17]u8) bool {
    if (root.w.race != 1 or root.phase != .bet or root.tr.n != 3 or root.w.count != 3 or
        root.w.ps[root.actor].cash != 1800 or root.w.pot != 0 or @popCount(root.colors) != 3 or
        players.schedule != null) return false;
    for (root.tr.field(), 0..) |r, i| {
        if (r.id >= 5 or r.owner != root.w.order[i] or seats[i] < 4 or seats[i] == 255) return false;
        const cfg = players.configs[seats[i] - 2];
        if (cfg.opening == 0) return false;
        for (cfg.sims) |count| if (count != 0) return false;
    }
    const p = root.actor;
    var start = root.*;
    start.apply(@as(u16, start.tr.rs[0].id + 1) * 585);
    while (start.phase == .bet or (start.phase == .insurance and start.idx < 2))
        start.apply(players.action(&start, seats[start.actor]));
    if (start.phase != .insurance) return false;
    const insurance = players.action(&start, seats[start.actor]);
    start.pause_at_prizes = true;
    for (rows, 0..) |*row, i| {
        row.* = .{255} ** 17;
        var g = start;
        g.seed = t.mix(seed +% i *% t.stride);
        g.apply(insurance);
        while (!g.terminal() and g.phase != .before_prizes) g.apply(players.action(&g, seats[g.actor]));
        if (g.phase != .before_prizes) continue;
        const won = g.tr.event == .won;
        row[0] = if (won) g.tr.cur().id else 5;
        for (row[1..], 0..) |*score, mask| {
            if (!won and mask != 0) {
                score.* = row[1];
                continue;
            }
            var branch = g;
            if (won) branch.bet_units[p][row[0]] = @intCast(@divExact(Context.stake(@intCast(mask)), 100));
            branch.pause_at_prizes = false;
            branch.settle();
            players.advance(&branch, seats, std.math.maxInt(usize));
            if (branch.phase == .done) score.* = @intCast(branch.w.score().utility[p]);
        }
    }
    return true;
}

fn settled(sample: *const e.Game, ctx: Context, moves: *value.ProjectedMoves) ?value.V {
    var g = sample.*;
    g.settle();
    while (g.phase == .sale) g.apply(policy.choose(&g, ctx.params));
    if (g.phase != .manage or g.w.race != 2) return null;
    return ctx.boundary(&g.w, t.bank, moves);
}

pub fn prices(root: *const e.Game, ctx: Context, seed: u64, n: u32, table: *Table) usize {
    if (n == 0 or root.w.race != 1 or root.phase != .bet or root.idx != 0 or
        root.w.count != 3 or root.tr.n != 3 or @popCount(root.colors) != 3) return 0;
    for (root.tr.field(), 0..) |runner, i| {
        if (runner.id >= 5 or runner.owner != i or root.w.order[i] != i or root.w.ps[i].cash != 1800) return 0;
    }
    const ticket = @as(u16, root.tr.rs[0].id + 1) * 585;
    var start = root.*;
    for (0..3) |_| start.apply(ticket);
    while (start.phase == .insurance and start.idx < 2) start.apply(policy.choose(&start, ctx.params));
    if (start.phase != .insurance) return 0;
    const insurance = policy.choose(&start, ctx.params);
    start.pause_at_prizes = true;

    var groups = std.AutoHashMap(Key, Outcome).init(std.heap.page_allocator);
    defer groups.deinit();
    for (0..n) |i| {
        var g = start;
        g.seed = t.mix(seed +% i *% t.stride);
        g.apply(insurance);
        while (g.phase != .before_prizes and !g.terminal()) g.apply(policy.choose(&g, ctx.params));
        if (g.phase != .before_prizes) return 0;
        const entry = groups.getOrPut(Key.from(&g)) catch return 0;
        if (!entry.found_existing) entry.value_ptr.* = .{ .game = g, .count = 0 };
        entry.value_ptr.count += 1;
    }

    var amounts: [16]u8 = undefined;
    for (&amounts, 0..) |*amount, mask| amount.* = @intCast(@divExact(Context.stake(@intCast(mask)), 100));
    var cursor = groups.valueIterator();
    var moves = value.ProjectedMoves{};
    while (cursor.next()) |outcome| {
        var g = &outcome.game;
        const weight = @as(f64, @floatFromInt(outcome.count)) / @as(f64, @floatFromInt(n));
        if (g.tr.event == .abandoned) {
            // Every joint ticket receives this term exactly once.
            const v = settled(g, ctx, &moves) orelse return 0;
            for (&table[0]) |*a| for (a) |*b| for (b) |*c| {
                inline for (t.seats) |p| c[p] += weight * v[p];
            };
            continue;
        }
        const color = g.tr.cur().id;
        var slot: usize = 0;
        while (root.tr.rs[slot].id != color) slot += 1;
        for (&table[slot], 0..) |*a, i| {
            g.bet_units[0][color] = amounts[i];
            for (a, 0..) |*b, j| {
                g.bet_units[1][color] = amounts[j];
                for (b, 0..) |*c, k| {
                    g.bet_units[2][color] = amounts[k];
                    const v = settled(g, ctx, &moves) orelse return 0;
                    inline for (t.seats) |p| c[p] += weight * v[p];
                }
            }
        }
    }
    return groups.count();
}
