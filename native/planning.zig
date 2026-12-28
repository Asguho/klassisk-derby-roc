// Choose a complete pre-race line under fixed opponent policies. A pilot
// stream selects the line. No pilot outcomes enter its reported estimate.
const std = @import("std");
const e = @import("game.zig");
const search = @import("search.zig");
const Context = search.Context;
const Stats = search.Stats;
const missing = std.math.maxInt(u16);

pub const Line = extern struct {
    // Entry, jockey, wager and insurance. A phase before or at the root,
    // or a phase skipped by cancellation, has no follow-up action.
    moves: [4]u16 = @splat(missing),
    alternatives: u32 = 0,
    // Include every line, even when unresolved draws cost it the pilot.
    // In the final race this statistic bounds the best true win share.
    optimistic_sum: f64 = 0,

    fn observe(line: *Line, result: Stats) void {
        line.alternatives += 1;
        line.optimistic_sum = @max(line.optimistic_sum, result.sum + @as(f64, @floatFromInt(result.failed)));
    }
};

const Planner = struct {
    ctx: Context,
    root: *const e.Game,
    seed: u64,
    n: u32,
    best: f64 = -1,
    line: Line = .{},
    prefix: Context.Prefix = undefined,

    fn visit(planner: *Planner, state: *const e.Game, a: u16, path: [4]u16) void {
        const p = planner.root.actor;
        var g = state.*;
        g.seed = 0;
        g.apply(a);
        while (g.w.race == planner.root.w.race and !g.terminal()) {
            if (g.phase == .sale) break; // Forced liquidation after a cancellation.
            if (g.actor == p) {
                var menu: e.Menu = undefined;
                const actions = g.legal(&menu);
                if (g.phase == .bet) return planner.tickets(&g, actions, path);
                std.debug.assert(g.phase == .entry or g.phase == .jockey);
                for (actions) |action| {
                    var next = path;
                    next[@intFromEnum(g.phase) - 1] = action;
                    planner.visit(&g, action, next);
                }
                return;
            }
            const action = if (g.phase == .manage)
                planner.ctx.reply(&g, p)
            else
                planner.ctx.default(&g, p);
            g.apply(action);
        }
        // No betting if fewer than two runners entered. Use the same
        // financial settlement and value boundary as a played race.
        const prefix = Context.Prefix{ .game = g, .action = null };
        const result = planner.ctx.simulate(planner.root, &prefix, planner.seed, planner.n, 1, null);
        planner.line.observe(result);
        if (result.sum > planner.best) {
            planner.best = result.sum;
            planner.line.moves = path;
            planner.prefix = prefix;
        }
    }

    fn tickets(planner: *Planner, g: *const e.Game, actions: []const u16, path: [4]u16) void {
        var insured: [1296]u16 = undefined;
        var eligible: usize = 0;
        for (actions) |a| {
            if (g.canInsure(Context.stake(Context.chipMask(a, 0)))) {
                insured[eligible] = a;
                eligible += 1;
            }
        }
        var results: [1296]Stats = undefined;
        var ctx = planner.ctx;
        for ([_][]const u16{ actions, insured[0..eligible] }, 0..) |choices, buy| {
            if (choices.len == 0) continue;
            ctx.insure = buy == 1;
            ctx.wagers(g, planner.seed, planner.n, choices, results[0..choices.len]);
            var winner: ?u16 = null;
            for (choices, results[0..choices.len]) |a, result| {
                planner.line.observe(result);
                if (result.sum > planner.best) {
                    planner.best = result.sum;
                    winner = a;
                }
            }
            if (winner) |a| {
                planner.line.moves = path;
                planner.line.moves[2] = a;
                planner.line.moves[3] = @intCast(buy);
                planner.prefix = ctx.prepare(g, a);
            }
        }
    }
};

pub fn pilotSeed(seed: u64) u64 {
    // Disjoint ranges of 2^32 indices. More evaluation draws cannot
    // change the pre-race choices already selected.
    return seed +% e.t.stride *% (@as(u64, 1) << 32);
}

fn init(ctx: Context, root: *const e.Game, seed: u64, n: u32) Planner {
    var inner = ctx;
    inner.cfg.plan = 0;
    inner.streams = null;
    return .{ .ctx = inner, .root = root, .seed = seed, .n = n };
}

pub fn assess(ctx: Context, root: *const e.Game, action: u16, seed: u64, pilot: u32, line: *Line) Context.Prefix {
    var planner = init(ctx, root, seed, pilot);
    const empty = Line{};
    if (root.phase == .bet) {
        planner.tickets(root, &.{action}, empty.moves);
        planner.line.moves[2] = missing;
    } else {
        planner.visit(root, action, empty.moves);
    }
    std.debug.assert(planner.line.alternatives > 0);
    line.* = planner.line;
    return planner.prefix;
}

// For a player making a decision, the pilot need only choose the next
// action. At the next prompt the player can react to the actual replies.
pub noinline fn choose(ctx: Context, g: *const e.Game, seed: u64, n: u32) u16 {
    var planner = init(ctx, g, seed, n);
    var menu: e.Menu = undefined;
    const actions = g.legal(&menu);
    if (actions.len == 1) return actions[0];
    const empty = Line{};
    if (g.phase == .bet) {
        planner.tickets(g, actions, empty.moves);
        return planner.line.moves[2];
    }
    var choice = actions[0];
    for (actions) |a| {
        const previous = planner.best;
        planner.visit(g, a, empty.moves);
        if (planner.best > previous) choice = a;
    }
    return choice;
}
