// Exhaustive final-race play. Count physical permutations instead of
// dividing at chance nodes. The largest common denominator is 6*20!*30!.
// Even a signed 32-bit wealth in sixths times 20!*30! fits in 201 bits.
const std = @import("std");
const game = @import("game.zig");
const bot = @import("policy.zig");
const check = @import("checklist.zig");
const Game = game.Game;

const factorial = blk: {
    var values: [31]i256 = undefined;
    values[0] = 1;
    for (1..values.len) |i| values[i] = values[i - 1] * i;
    break :blk values;
};
const Row = [6]i256;
pub const Encoded = [6][32]u8;
pub const Bound = [2][32]u8;
pub const Policy = enum(u8) { maxn, sprint, best_sprint, best_checklist };
pub const budget = 5;
pub const depth_limit = 6;
pub const invalid = 7;
pub const memory = 8;
const max_depth = 256;

fn mass(g: *const Game) i256 {
    return 6 * factorial[g.tr.deck.unknown] * factorial[g.red.unknown];
}

fn terminal(g: *const Game) Row {
    // All unobserved suffixes are equivalent after the programme ends.
    const weight = factorial[g.tr.deck.unknown] * factorial[g.red.unknown];
    const score = g.w.score();
    var result: Row = undefined;
    for (game.t.seats) |p| {
        result[p] = weight * score.utility[p];
        result[p + 3] = weight * score.wealth[p];
    }
    return result;
}

const Frame = struct {
    g: Game,
    menu: game.Menu,
    index: usize,
    count: usize,
    copies: u8,
    result: Row,

    fn open(node: *Frame, mode: Policy, us: u8, params: *const bot.Params) void {
        const g = &node.g;
        node.index = 0;
        if (g.phase == .draw) {
            node.count = g.pendingDeck().unknown;
            node.result = @splat(0);
        } else if (mode == .maxn or (mode != .sprint and g.actor == us)) {
            node.count = g.legal(&node.menu).len;
        } else {
            node.count = 1;
            node.menu[0] = if (mode == .best_checklist) check.choose(g) else bot.choose(g, params);
        }
    }

    fn descend(node: *Frame, child: *Game) void {
        child.* = node.g;
        const i = node.index;
        node.index += 1;
        if (node.g.phase == .draw) {
            // Equal printed cards are adjacent in the sorted unseen set.
            // Revealing any of the copies leaves the same public state.
            const d = node.g.pendingDeck();
            const face = d.unseen(i);
            while (node.index < node.count and d.unseen(node.index) == face) node.index += 1;
            node.copies = @intCast(node.index - i);
            if (!child.revealAt(@intCast(i))) unreachable;
        } else {
            child.reveal = 1;
            child.apply(node.menu[i]);
        }
    }

    fn accept(node: *Frame, child: *const Row) void {
        if (node.g.phase == .draw) {
            for (&node.result, child) |*total, value| total.* += node.copies * value;
        } else {
            const p = node.g.actor;
            // Each action starts with identical unknown sets. A strict
            // comparison preserves the first legal action on a tie.
            if (node.index == 1 or child[p] > node.result[p]) node.result = child.*;
        }
    }

    // At interruption, only the last opened child can be incomplete.
    // Each interval is in sixths times the node's unseen permutations.
    fn interval(node: *const Frame, us: u8, child: ?Interval) Interval {
        const total = mass(&node.g);
        const partial = child orelse Interval{ .low = 0, .high = 0 };
        if (node.g.phase == .draw) {
            const base = node.result[us];
            const copies = if (child != null) node.copies else 0;
            const remaining = (node.count - node.index) * @divExact(total, node.count);
            return .{ .low = base + copies * partial.low, .high = base + copies * partial.high + remaining };
        }
        const any = node.index > @intFromBool(child != null);
        if (node.count > 1 and node.g.actor != us) {
            // A MaxN opponent can guarantee at least the best value
            // seen so far. The other seats divide what is left.
            const secured = if (any) node.result[node.g.actor] else 0;
            return .{ .low = 0, .high = total - secured };
        }
        const best = if (any) node.result[us] else 0;
        return .{
            .low = @max(best, partial.low),
            .high = if (node.index < node.count) total else @max(best, partial.high),
        };
    }
};

const Interval = struct {
    low: i256,
    high: i256,

    fn write(value: Interval, dest: *Bound) void {
        std.mem.writeInt(i256, &dest[0], value.low, .little);
        std.mem.writeInt(i256, &dest[1], value.high, .little);
    }
};

// Fold the unfinished path once, leaving the hot path unchanged. Completed
// root children are exact. Unopened children retain the entire [0,1] range.
fn unwind(stack: []const Frame, rows: [*]const Encoded, bounds: [*]Bound, reason: u8) u8 {
    const root = &stack[0];
    const us = root.g.actor;
    var child: ?Interval = null;
    var depth = stack.len - 1;
    while (depth > 0) : (depth -= 1) {
        const node = &stack[depth];
        child = if (node.g.phase == .frontier) .{ .low = 0, .high = mass(&node.g) } else node.interval(us, child);
    }
    const finished = root.index - @intFromBool(child != null);
    for (0..finished) |i| bounds[i] = .{ rows[i][us], rows[i][us] };
    if (child) |value| value.write(&bounds[finished]);
    const unknown = Interval{ .low = 0, .high = mass(&root.g) };
    for (root.index..root.count) |i| unknown.write(&bounds[i]);
    return reason;
}

// One bounded stack per request. No allocation, sorting or rational
// reduction at individual nodes. Only read rows on success, bounds on cutoff.
pub fn solve(root: *const Game, mode: Policy, params: *const bot.Params, limit: u64, count: *u64, rows: [*]Encoded, bounds: [*]Bound, n: usize) u8 {
    count.* = 1;
    if (root.w.race != 10 or @intFromEnum(root.phase) >= 9 or limit == 0) return invalid;
    if (mode == .best_checklist and @intFromEnum(root.phase) < @intFromEnum(game.Phase.bet)) return invalid;
    const allocator = std.heap.c_allocator;
    const stack = allocator.create([max_depth + 1]Frame) catch return memory;
    defer allocator.destroy(stack);
    stack[0].g = root.*;
    stack[0].g.seed = 0;
    stack[0].open(.maxn, root.actor, params);
    if (n == 0 or stack[0].count != n) return invalid;
    var depth: usize = 0;
    while (true) {
        if (count.* == limit) return unwind(stack[0 .. depth + 1], rows, bounds, budget);
        if (depth == max_depth) return unwind(stack[0 .. depth + 1], rows, bounds, depth_limit);
        count.* += 1;
        const child = &stack[depth + 1];
        stack[depth].descend(&child.g);
        depth += 1;
        switch (child.g.phase) {
            .frontier => return unwind(stack[0 .. depth + 1], rows, bounds, @intFromEnum(child.g.status)),
            .done => child.result = terminal(&child.g),
            else => {
                child.open(mode, root.actor, params);
                if (child.count == 0) return invalid;
                continue;
            },
        }
        // Fold a finished subtree into its parent. At the root keep
        // every action's value, including exact ties, in menu order.
        while (true) {
            const row = &stack[depth].result;
            depth -= 1;
            const parent = &stack[depth];
            if (depth == 0) {
                for (&rows[parent.index - 1], row) |*bytes, value| std.mem.writeInt(i256, bytes, value, .little);
            } else parent.accept(row);
            if (parent.index < parent.count) break;
            if (depth == 0) return 0;
        }
    }
}

// Agents ask only about on-track decisions with small menus. If the
// budget runs out, use a move only when its guarantee beats or ties
// every alternative's upper bound. Otherwise let ordinary search choose.
pub noinline fn pick(g: *const Game, mode: Policy, params: *const bot.Params, limit: u32) ?u16 {
    var menu: game.Menu = undefined;
    const legal = g.legal(&menu);
    if (legal.len == 1) return legal[0];
    if (legal.len == 0 or legal.len > 64) return null;
    var rows: [64]Encoded = undefined;
    var bounds: [64]Bound = undefined;
    var count: u64 = 0;
    const status = solve(g, mode, params, limit, &count, &rows, &bounds, legal.len);
    if (status != 0 and status != budget and status != depth_limit) return null;
    var best: usize = 0;
    var high: i256 = -1;
    for (0..legal.len) |i| {
        const bytes = if (status == 0) &rows[i][g.actor] else &bounds[i][0];
        const guaranteed = std.mem.readInt(i256, bytes, .little);
        if (guaranteed > high) {
            high = guaranteed;
            best = i;
        }
    }
    if (status != 0) {
        for (0..legal.len) |i| {
            if (i != best and std.mem.readInt(i256, &bounds[i][1], .little) > high) return null;
        }
    }
    return legal[best];
}
