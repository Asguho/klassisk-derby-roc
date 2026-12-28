const std = @import("std");
const e = @import("game.zig");
const check = @import("checklist.zig");
const bi = @import("bi.zig");
const bot = @import("policy.zig");
const Game = e.Game;
export fn game_size() usize {
    return @sizeOf(Game);
}
export fn reset(g: *Game, seed: u64) void {
    g.* = Game.init(seed);
}
export fn options(g: *const Game, out: *e.Menu) usize {
    return g.legal(out).len;
}
export fn step(g: *Game, a: u16) bool {
    var buf: e.Menu = undefined;
    for (g.legal(&buf)) |x| {
        if (a == x) {
            g.apply(a);
            return true;
        }
    }
    return false;
}
export fn inspect_game(g: *const Game, out: [*]i32) void {
    const w = &g.w;
    const sc = w.score();
    out[0..8].* = .{ @intFromEnum(g.phase), g.actor, w.race, w.pot, @intFromEnum(g.status), g.card, g.idx, g.tr.n };
    out[8..11].* = sc.wealth;
    out[11..14].* = if (g.phase == .frontier) .{ 0, 0, 0 } else sc.utility;
    for (e.t.seats) |p| {
        const me = w.ps[p];
        out[14 + p * 5 ..][0..5].* = .{ me.cash, me.debt(), me.shares, @intFromBool(me.out), @intFromBool(me.insured) };
    }
    for (w.owner, 0..) |p, i| out[29 + i] = p;
    for (w.wins, 0..) |v, i| out[72 + i] = v;
    out[92] = @intCast(w.sick);
    out[93] = g.tr.round;
    out[94] = g.tr.cursor;
    for (g.tr.field(), 0..) |r, i| {
        out[95 + 8 * i ..][0..8].* = .{ r.id, r.owner, r.pos, @intFromBool(r.star), r.skip, r.wait, @intFromBool(r.steady), @intFromBool(r.out) };
    }
    for (g.recap, 0..) |v, i| out[158 + i] = v;
    out[162] = w.count;
    for (w.order, 0..) |p, i| out[163 + i] = p;
    for (g.tr.field(), 0..) |r, i| out[166 + i] = r.last;
    for (0..43) |i| out[172 + i] = w.value(i);
    out[215] = e.t.fees[w.race];
    for (e.t.seats) |p| {
        for (0..5) |c| out[143 + 5 * p + c] = g.wager(p, c);
    }
}
export fn decision(g: *const Game, policy: u8, model: ?*const bi.Bundle, params: [*]const bot.Params) u16 {
    if (policy >= 2) return bot.choose(g, &params[policy - 2]);
    if (g.phase == .manage and policy == 1) return model.?.choose(g);
    return check.choose(g);
}
export fn batch(seeds: [*]const u64, n: usize, policies: [*]const u8, model: ?*const bi.Bundle, params: [*]const bot.Params, out: [*]i32) void {
    for (0..n) |i| {
        var g = Game.init(seeds[i]);
        var front: u8 = 0;
        inline for (e.t.seats) |p| {
            if (policies[i * 3 + p] >= 2) front |= @intCast(e.t.bit(p));
        }
        while (!g.terminal()) g.applyRollout(decision(&g, policies[3 * i + g.actor], model, params), front);
        const sc = g.w.score();
        const row = out + i * 11;
        row[0..3].* = if (g.phase == .frontier) .{ 0, 0, 0 } else sc.utility;
        row[3..6].* = sc.wealth;
        row[6] = g.w.pot;
        row[7] = @intFromEnum(g.status);
        for (e.t.seats) |p| row[8 + p] = g.w.ps[p].shares;
    }
}
const value = @import("value.zig");
export fn generate(seeds: [*]const u64, n: usize, policies: [*]const u8, params: [*]const bot.Params, x: [*]value.X, y: [*]value.V, explore: u32) void {
    for (0..n) |i| {
        var rng = e.t.mix(seeds[i] ^ 0xb62f09526a);
        var g = Game.init(seeds[i]);
        while (!g.terminal()) {
            if (g.phase == .manage and g.idx == 0) x[i * 9 + g.w.race - 2] = value.encode(&g.w);
            const policy = policies[3 * i + g.actor];
            if (g.phase == .manage and e.t.index(&rng, 1000) < explore) {
                var buf: e.Menu = undefined;
                const legal = g.legal(&buf);
                g.apply(legal[e.t.index(&rng, @intCast(legal.len))]);
            } else g.apply(decision(&g, policy, null, params));
        }
        const sc = g.w.score();
        for (e.t.seats) |p| y[i][p] = if (g.phase == .done) bot.f(sc.utility[p]) / 6 else -1;
    }
}
export fn predict(g: *const Game, net: *const value.Net, x: *value.X, y: *value.V) void {
    x.* = value.encode(&g.w);
    y.* = net.predict(x, &g.w);
}
export fn value_scores(net: *const value.Net, x: *const value.X, out: *value.V, mode: value.Mixing) void {
    var w: e.m.World = undefined;
    for (0..3) |i| w.ps[i].out = x[i][11] > 0;
    out.* = net.evaluate(x, &w, 3, .{ 0, 0 }, mode);
}
const search = @import("search.zig");
export fn assess(g: *const Game, params: *const bot.Params, net: *const value.Net, cfg: *const search.Config, model: ?*const bi.Bundle, seed: u64, n: u32, depth: u8, actions: [*]const u16, len: usize, out: [*]search.Stats) void {
    const ctx = search.Context{ .params = params, .net = net, .cfg = cfg.*, .opponent = model };
    if (g.phase == .manage and depth == 1 and cfg.hedge != 0) return ctx.markets(g, seed, n, actions[0..len], out[0..len]);
    if (g.phase == .bet and depth == 1 and cfg.hedge != 0) return ctx.wagers(g, seed, n, actions[0..len], out[0..len]);
    for (0..len) |i| out[i] = ctx.evaluate(g, actions[i], seed, n, depth);
}

const planning = @import("planning.zig");
export fn plan_race_bounds(g: *const Game, params: *const bot.Params, pilot_net: *const value.Net, net: *const value.Net, cfg: *const search.Config, model: ?*const bi.Bundle, seed: u64, pilot: u32, n: u32, depth: u8, actions: [*]const u16, len: usize, out: [*]search.Stats, lines: [*]planning.Line) void {
    const ctx = search.Context{ .params = params, .net = pilot_net, .cfg = cfg.*, .opponent = model };
    var test_ctx = ctx;
    test_ctx.net = net;
    const screen = planning.pilotSeed(seed);
    for (actions[0..len], 0..) |a, i| {
        const prefix = planning.assess(ctx, g, a, screen, pilot, &lines[i]);
        out[i] = test_ctx.simulate(g, &prefix, seed, n, depth, null);
    }
}

const opening = @import("opening.zig");
export fn opening_payoffs(g: *const Game, params: *const bot.Params, net: *const value.Net, cfg: *const search.Config, seed: u64, n: u32, table: *opening.Table) usize {
    const ctx = search.Context{ .params = params, .net = net, .cfg = cfg.* };
    return opening.prices(g, ctx, seed, n, table);
}

// Price a response to a rival opening book. The training caller supplies
// a legal ticket for each slot, including later slots that have yet to bet.
export fn price_opening(g: *const Game, params: *const bot.Params, net: *const value.Net, cfg: *const search.Config, tickets: *const [3]u16, seed: u64, n: u32, actions: [*]const u16, len: usize, out: [*]search.Stats) void {
    const ctx = search.Context{ .params = params, .net = net, .cfg = cfg.*, .tickets = tickets };
    ctx.wagers(g, seed, n, actions[0..len], out[0..len]);
}

// Each worker owns a contiguous part of the ragged menu. Keep the same
// streams and stable legal-order tie breaks as an individual advice call.
export fn assess_many(games: [*]const Game, n: usize, params: *const bot.Params, nets: *const [9]value.Net, cfg: *const search.Config, model: ?*const bi.Bundle, seeds: [*]const u64, samples: u32, depth: u8, offsets: [*]const usize, actions: [*]const u16, out: [*]search.Stats, best: [*]i32) void {
    for (games[0..n], 0..) |*g, i| {
        const start = offsets[i];
        const len = offsets[i + 1] - start;
        if (len == 0) {
            best[i] = -1;
            continue;
        }
        const index = @min(8, g.w.race + depth - 2);
        assess(g, params, &nets[index], cfg, model, seeds[i], samples, depth, actions + start, len, out + start);
        var top = start;
        for (start + 1..start + len) |j| {
            if (out[j].sum > out[top].sum) top = j;
        }
        best[i] = actions[top];
    }
}
export fn think(g: *const Game, params: *const bot.Params, net: *const value.Net, manager: *const value.Net, cfg: *const search.Config, model: ?*const bi.Bundle, race: *const search.RaceModels) u16 {
    const ctx = search.Context{ .params = params, .net = net, .cfg = cfg.*, .manager = manager, .opponent = if (cfg.replies > 0) model else null, .race = race.* };
    return ctx.choose(g);
}
const Lineup = extern struct {
    model: ?*const bi.Bundle,
    params: [*]const bot.Params,
    nets: [*]const [9]value.Net,
    manager: *const value.Net,
    configs: [*]const search.Config,
    race: search.RaceModels,
    schedule: ?[*]const [10]u8,

    pub fn action(players: *const Lineup, g: *const Game, role: u8) u16 {
        if (role < 4) return decision(g, role, players.model, players.params);
        const id = if (players.schedule) |table| table[role][g.w.race - 1] else role;
        const cfg = &players.configs[id - 2];
        const late = cfg.endgame_nodes != 0 and g.w.race == 10 and g.tr.round >= 8;
        if (!late and cfg.sims[@intFromEnum(g.phase)] == 0 and switch (g.phase) {
            .manage => cfg.neural == 0 and cfg.planner == 0,
            .entry => cfg.forecast < 2,
            .bet => cfg.forecast == 0 and cfg.opening == 0,
            .order => cfg.movement == 0 and cfg.scheduled == 0 and cfg.trailing == 0,
            else => true,
        }) return bot.choose(g, &players.params[id - 2]);
        // Table index 0 scores race two. The last race uses actual payouts.
        const next = @min(8, g.w.race - 1);
        return think(g, &players.params[id - 2], &players.nets[id - 2][next], players.manager, cfg, players.model, &players.race);
    }
    // Fuse order and fall decisions into the track loop only when the
    // three players use fixed rules and no caller can pause between turns.
    fn movementMask(players: *const Lineup, seats: *const [3]u8) ?u8 {
        var front: u8 = 0;
        for (seats, 0..) |id, p| {
            if (id == 255) return null;
            if (id >= 4) {
                if (players.schedule != null) return null;
                const cfg = &players.configs[id - 2];
                if (cfg.sims[5] != 0 or cfg.sims[6] != 0 or cfg.scheduled != 0 or cfg.movement != 0 or cfg.endgame_nodes != 0) return null;
                if (cfg.trailing != 0) {
                    front |= @intCast(e.t.bit(p + 3));
                    continue;
                }
            }
            if (id >= 2) front |= @intCast(e.t.bit(p));
        }
        return front;
    }
    pub fn advance(players: *const Lineup, g: *Game, seats: *const [3]u8, turns: usize) void {
        const front = if (turns == std.math.maxInt(usize)) players.movementMask(seats) else null;
        for (0..turns) |_| {
            if (g.terminal()) break;
            const id = seats[g.actor];
            if (id == 255) break; // Await an external policy or human.
            g.applyRollout(players.action(g, id), front);
        }
    }

    // Reseed before applying the move. The move itself may reveal a card
    // or play the race to completion. Return exact sixths or -1 on failure.
    fn finish(players: *const Lineup, root: *const Game, a: u16, seed: u64, seats: *const [3]u8, cache: *bi.Cache) i32 {
        var g = root.*;
        g.seed = seed;
        const front = players.movementMask(seats);
        g.applyRollout(a, front);
        while (!g.terminal()) {
            const id = seats[g.actor];
            g.applyRollout(if (id == 1 and g.phase == .manage)
                cache.choose(players.model.?, &g)
            else
                players.action(&g, id), front);
        }
        return if (g.phase == .done) g.w.score().utility[root.actor] else -1;
    }
};

export fn audit_lineup(root: *const Game, a: u16, seed: u64, n: usize, seats: *const [3]u8, players: *const Lineup, out: [*]f32) void {
    var cache = bi.Cache{};
    for (0..n) |i| {
        const v = players.finish(root, a, e.t.mix(seed +% i *% e.t.stride), seats, &cache);
        out[i] = if (v < 0) -1 else bot.f(v) / 6;
    }
}

export fn opening_outcomes(root: *const Game, seed: u64, n: usize, seats: *const [3]u8, players: *const Lineup, out: [*][17]u8) bool {
    return opening.returns(root, players, seats, seed, out[0..n]);
}

// One row per race and phase. All decisions in a game share a sample unit.
// Only branch when the policies disagree. Both branches switch to the old
// policy after the tested choice. Continue the real path under the new one.
const Credit = extern struct {
    decisions: i64 = 0,
    changed: i64 = 0,
    delta: i64 = 0,
    failed_new: i64 = 0,
    failed_old: i64 = 0,
};
const Breakdown = [10][9]Credit;
export fn attribute(seeds: [*]const u64, n: usize, first: u64, samples: u32, current: *const Lineup, seats: *const [3][3]u8, old: *const Lineup, baseline: *const [3][3]u8, credit: [*]Breakdown, scores: [*][4]i32) void {
    for (0..n) |i| {
        const id = first + i;
        const p = id % 3;
        var g = Game.init(seeds[i]);
        var control = g;
        var cache = bi.Cache{};
        old.advance(&control, &baseline[p], std.math.maxInt(usize));
        credit[i] = @splat(@splat(.{}));
        var branch = e.t.mix(0x348b912f8af039c1 ^ id);
        while (!g.terminal()) {
            const a = current.action(&g, seats[p][g.actor]);
            if (g.actor == p) {
                const b = old.action(&g, baseline[p][p]);
                const cell = &credit[i][g.w.race - 1][@intFromEnum(g.phase)];
                cell.decisions += 1;
                branch +%= e.t.stride;
                if (b != a) {
                    cell.changed += 1;
                    const key = e.t.mix(branch);
                    for (0..samples) |k| {
                        const stream = e.t.mix(key +% k *% e.t.stride);
                        const x = old.finish(&g, a, stream, &baseline[p], &cache);
                        const y = old.finish(&g, b, stream, &baseline[p], &cache);
                        cell.failed_new += @intFromBool(x < 0);
                        cell.failed_old += @intFromBool(y < 0);
                        cell.delta += @as(i64, @max(x, 0)) - @as(i64, @max(y, 0));
                    }
                }
            }
            g.apply(a);
        }
        scores[i] = .{
            if (g.phase == .done) g.w.score().utility[p] else 0,
            if (control.phase == .done) control.w.score().utility[p] else 0,
            @intFromEnum(g.status),
            @intFromEnum(control.status),
        };
    }
}

export fn arena(seeds: [*]const u64, n: usize, policies: [*]const [3]u8, players: *const Lineup, out: [*]i32) void {
    for (0..n) |i| {
        var g = Game.init(seeds[i]);
        players.advance(&g, &policies[i], std.math.maxInt(usize));
        const sc = g.w.score();
        const row = out + i * 11;
        row[0..3].* = if (g.phase == .frontier) .{ 0, 0, 0 } else sc.utility;
        row[3..6].* = sc.wealth;
        row[6] = g.w.pot;
        row[7] = @intFromEnum(g.status);
        for (e.t.seats) |p| row[8 + p] = g.w.ps[p].shares;
    }
}

// Each game draws three management policies from the evolving population.
// Reuse the same three fully configured table seats and shared race models.
// Slots two and three in the engine's policy numbering are reserved for
// the two built-in actors, so the first configurable seat has role four.
export fn arena_variants(seeds: [*]const u64, n: usize, choices: [*]const [3]u8, population: [*]const bot.Params, table: *const Lineup, out: [*]i32) void {
    const seats = [1][3]u8{.{ 4, 5, 6 }};
    var selected: [5]bot.Params = undefined;
    var players = table.*;
    players.params = &selected;
    for (0..n) |i| {
        for (0..3) |p| selected[p + 2] = population[choices[i][p]];
        arena(seeds + i, 1, &seats, &players, out + i * 11);
    }
}

// Record public features *before* any decision at each market. The actor
// follows the same Lineup.advance path as a tournament, with no exploration.
// Store all seats clockwise from the focal role, independent of turn order.
export fn trace_markets(seeds: [*]const u64, n: usize, policies: [*]const [3]u8, rotations: [*]const u8, players: *const Lineup, x: [*][9]value.X, out: [*][4]u8, actor: *const bot.Params, shared: ?[*][9]value.X, vs_checklist: ?[*][9]value.X) void {
    for (0..n) |i| {
        var g = Game.init(seeds[i]);
        const us = rotations[i];
        while (!g.terminal()) {
            if (g.phase == .manage and g.idx == 0) {
                const row = value.field(&g.w, us);
                for (e.t.seats) |p| x[i][g.w.race - 2][p] = row[(us + p) % 3];
                if (shared) |dst| {
                    const estimate = value.projected(&g.w, e.t.bank, actor, null);
                    for (e.t.seats) |p| dst[i][g.w.race - 2][p] = estimate[(us + p) % 3];
                }
                if (vs_checklist) |dst| {
                    const estimate = value.projected(&g.w, us, actor, null);
                    for (e.t.seats) |p| dst[i][g.w.race - 2][p] = estimate[(us + p) % 3];
                }
            }
            players.advance(&g, &policies[i], 1);
        }
        const sc = g.w.score();
        for (e.t.seats) |p| out[i][p] = if (g.phase == .done) @intCast(sc.utility[(us + p) % 3]) else 0;
        out[i][3] = @intFromEnum(g.status);
    }
}

fn summarize(g: *const Game, row: *[7]i32) void {
    row[0..4].* = .{ @intFromEnum(g.phase), g.actor, g.w.race, @intFromEnum(g.status) };
    row[4..7].* = if (g.phase == .done) g.w.score().utility else .{ 0, 0, 0 };
}

export fn drive(games: [*]Game, n: usize, policies: [*]const [3]u8, players: *const Lineup, turns: usize, out: [*][7]i32) void {
    for (games[0..n], 0..) |*g, i| {
        players.advance(g, &policies[i], turns);
        summarize(g, &out[i]);
    }
}

// Pause at the first matching decision. Some races are cancelled, some
// seats are eliminated, and a requested card or order may never appear.
export fn seek_many(games: [*]Game, n: usize, policies: [*]const [3]u8, players: *const Lineup, phase: u8, races: [*]const u8, seats: [*]const u8, found: [*]u8) void {
    for (games[0..n], 0..) |*g, i| {
        found[i] = 0;
        const race = races[i];
        while (!g.terminal() and g.w.race <= race) {
            if (g.w.race == race and @intFromEnum(g.phase) == phase and g.actor == seats[i]) {
                found[i] = 1;
                break;
            }
            if (policies[i][g.actor] == 255) break;
            players.advance(g, &policies[i], 1);
        }
    }
}

// Price competing recommendations with one fixed continuation. It may
// include actual BI replies and a new registration decision after the
// market closes. These follow-up searches use separate public streams.
export fn review(g: *const Game, players: *const Lineup, id: u8, seed: u64, n: u32, actions: [*]const u16, len: usize, out: [*]search.Stats) void {
    const idx = id - 2;
    const next = @min(8, g.w.race - 1);
    var ctx = search.Context{
        .params = &players.params[idx],
        .net = &players.nets[idx][next],
        .manager = players.manager,
        .cfg = players.configs[idx],
        .opponent = if (players.configs[idx].replies > 0) players.model else null,
        .race = players.race,
    };
    if (g.w.race < ctx.cfg.plan_from) ctx.cfg.plan = 0;
    switch (g.phase) {
        .manage => ctx.markets(g, seed, n, actions[0..len], out[0..len]),
        .bet => ctx.wagers(g, seed, n, actions[0..len], out[0..len]),
        else => for (0..len) |i| {
            out[i] = ctx.evaluate(g, actions[i], seed, n, 1);
        },
    }
}

// A caller-owned slab, one independent game per row. No global mutable
// state and no heap traffic across reset, copy, decision or settlement.
export fn start_many(games: [*]Game, seeds: [*]const u64, n: usize) void {
    for (0..n) |i| games[i] = Game.init(seeds[i]);
}

export fn reset_rows(games: [*]Game, rows: [*]const usize, seeds: [*]const u64, n: usize) void {
    for (0..n) |i| games[rows[i]] = Game.init(seeds[i]);
}

export fn fork_many(dst: [*]Game, src: [*]const Game, rows: ?[*]const usize, seeds: [*]const u64, n: usize) void {
    for (0..n) |i| {
        dst[i] = src[if (rows) |indices| indices[i] else 0];
        dst[i].seed = seeds[i];
    }
}
export fn tick(games: [*]Game, n: usize, params: ?*const bot.Params, turns: usize, summary: [*]i32) void {
    const front: ?u8 = if (turns != std.math.maxInt(usize)) null else if (params == null) 0 else 7;
    for (games[0..n], 0..) |*g, i| {
        for (0..turns) |_| {
            if (g.terminal()) break;
            g.applyRollout(if (params) |p| bot.choose(g, p) else check.choose(g), front);
        }
        summarize(g, summary[7 * i ..][0..7]);
    }
}

const teacher = @import("teacher.zig");
export fn branches(seeds: [*]const u64, n: usize, params: *const bot.Params, net: *const value.Net, sims: u32, x: [*]value.X, y: [*]value.V) void {
    for (0..n) |i| {
        var g = Game.init(seeds[i]);
        var rng = e.t.mix(seeds[i] ^ 0xd96df46);
        var target = e.t.index(&rng, 3);
        while (!g.terminal()) {
            if (g.phase == .manage and g.idx == @min(target, g.w.count - 1)) {
                const offset = (i * 9 + g.w.race - 2) * teacher.K;
                const a = teacher.group(&g, params, net, &rng, sims, x + offset, y + offset);
                g.apply(a);
                // One sibling group per scheduled race.
                while (g.phase == .manage) g.apply(bot.choose(&g, params));
                target = e.t.index(&rng, 3);
            } else g.apply(bot.choose(&g, params));
        }
    }
}

// Evaluate an improved generation. Branch the race after management to
// reduce card variance. Keep one of the independent draws as the trajectory.
export fn improve(seeds: [*]const u64, n: usize, params: *const bot.Params, net: *const value.Net, manager: *const value.Net, cfg: *const search.Config, sims: u32, x: [*]value.X, y: [*]value.V, terminal: [*]value.V) void {
    const ctx = search.Context{ .params = params, .net = net, .manager = manager, .cfg = cfg.* };
    for (0..n) |i| {
        var g = Game.init(seeds[i]);
        var rng = e.t.mix(seeds[i] ^ 0xcd96a1d6);
        while (g.w.race == 1 and !g.terminal()) g.apply(ctx.choose(&g));
        while (!g.terminal()) {
            const r = g.w.race;
            const at = i * 9 + r - 2;
            x[at] = value.encode(&g.w);
            while (g.phase == .manage) {
                const roll = e.t.index(&rng, 100);
                if (roll < 6) {
                    var buf: e.Menu = undefined;
                    const legal = g.legal(&buf);
                    g.apply(legal[e.t.index(&rng, @intCast(legal.len))]);
                } else g.apply(if (roll < 25) bot.choose(&g, params) else ctx.choose(&g));
            }
            // Entries, stars and bets are chosen before the first random draw.
            // A cancellation can already end the race at the entry decision.
            if (cfg.sims[0] != 0) {
                while (!g.terminal() and g.w.race == r and g.phase != .insurance)
                    g.apply(ctx.choose(&g));
            }
            const base = g;
            var sum = value.V{ 0, 0, 0 };
            var count: u32 = 0;
            const stream = e.t.mix(rng);
            rng +%= e.t.stride;
            for (0..sims) |j| {
                var s = base;
                s.seed = e.t.mix(stream +% e.t.stride *% j);
                while (s.w.race == r and !s.terminal()) s.apply(bot.choose(&s, params));
                if (j == 0) g = s;
                if (s.phase == .frontier) continue;
                count += 1;
                if (s.phase == .done) {
                    const sc = s.w.score();
                    for (e.t.seats) |p| sum[p] += bot.f(sc.utility[p]) / 6;
                } else {
                    const input = value.encode(&s.w);
                    const v = net.predict(&input, &s.w);
                    for (e.t.seats) |p| sum[p] += v[p];
                }
            }
            for (e.t.seats) |p| y[at][p] = if (count == 0) -1 else sum[p] / bot.f(count);
        }
        const sc = g.w.score();
        for (e.t.seats) |p| terminal[i][p] = if (g.phase == .done) bot.f(sc.utility[p]) / 6 else -1;
    }
}

export fn audit(g: *const Game, params: *const bot.Params, net: *const value.Net, cfg: *const search.Config, model: ?*const bi.Bundle, seed: u64, n: u32, depth: u8, a: u16, out: [*]f32) void {
    const ctx = search.Context{ .params = params, .net = net, .cfg = cfg.*, .opponent = model };
    _ = ctx.samples(g, a, seed, n, depth, out);
}

// Import a validated between-manager position in the same slot order as
// inspect_game. No bytes from an external file become an opaque Game.
export fn management(g: *Game, s: [*]const i32, seed: u64) void {
    g.* = .{ .seed = seed, .phase = .manage, .idx = @intCast(s[6]), .actor = @intCast(s[1]), .held7 = s[7] == 1 };
    const w = &g.w;
    w.race = @intCast(s[2]);
    w.pot = s[3];
    w.sick = @intCast(s[92]);
    for (e.t.seats) |p| {
        const me = &w.ps[p];
        const i = 14 + p * 5;
        me.cash = s[i];
        me.row = @intCast(s[i + 1]);
        me.shares = @intCast(s[i + 2]);
        me.out = s[i + 3] == 1;
    }
    for (&w.owner, 0..) |*owner, i| {
        owner.* = @intCast(s[29 + i]);
        if (i >= 38 and owner.* < 3) w.ps[owner.*].star = true;
    }
    for (&w.wins, 0..) |*v, i| v.* = @intCast(s[72 + i]);
    w.rotate(@intCast(s[0]));
    if (g.held7) {
        _ = g.red.take(6);
    }
}

// External policies can inspect contiguous windows of a slab. Menus are
// returned in CSR form so tiny choice sets do not pay for 1,296 bet slots.
export fn observe_many(games: [*]const Game, n: usize, rows: [*]i32) void {
    for (games[0..n], 0..) |*g, i| inspect_game(g, rows + 216 * i);
}
// The compact observation remains useful for finance-only clients. Full
// observations add both public decks, pending invoices and card choices.
export fn observe_full(games: [*]const Game, n: usize, rows: [*][371]i32) void {
    for (games[0..n], 0..) |*g, i| {
        inspect_game(g, &rows[i]);
        inspect_cards(g, rows[i][216..].ptr);
    }
}
export fn menu_lengths(games: [*]const Game, n: usize, lengths: [*]usize) void {
    var buf: e.Menu = undefined;
    for (games[0..n], 0..) |*g, i| lengths[i] = g.legal(&buf).len;
}
export fn menu_write(games: [*]const Game, n: usize, offsets: [*]const usize, actions: [*]u16) bool {
    var buf: e.Menu = undefined;
    for (games[0..n], 0..) |*g, i| {
        const choices = g.legal(&buf);
        if (choices.len != offsets[i + 1] - offsets[i]) return false;
        @memcpy(actions[offsets[i]..offsets[i + 1]], choices);
    }
    return true;
}
const pause = 0xffff;
export fn preflight(games: [*]const Game, n: usize, actions: [*]const u16, ok: [*]u8) void {
    var buf: e.Menu = undefined;
    for (games[0..n], 0..) |*g, i| {
        ok[i] = @intFromBool(actions[i] == pause or @import("std").mem.indexOfScalar(u16, g.legal(&buf), actions[i]) != null);
    }
}
export fn apply_many(games: [*]Game, n: usize, actions: [*]const u16) void {
    for (games[0..n], 0..) |*g, i| {
        if (actions[i] != pause) g.apply(actions[i]);
    }
}
export fn network_rows() usize {
    return 9;
}
export fn lineup_size() usize {
    return @sizeOf(Lineup);
}
export fn config_size() usize {
    return @sizeOf(search.Config);
}

// Generate independent games against two copies of the reference. The
// search player never sees the deck state beyond its public draw history.
export fn versus(seeds: [*]const u64, n: usize, params: *const bot.Params, net: *const value.Net, manager: *const value.Net, cfg: *const search.Config, model: *const bi.Bundle, x: [*]value.X, y: [*]value.V) void {
    const ctx = search.Context{ .params = params, .net = net, .manager = manager, .cfg = cfg.* };
    for (0..n) |i| {
        var g = Game.init(seeds[i]);
        var rng = e.t.mix(seeds[i] ^ 0x95fccd95);
        const us: u8 = @intCast(e.t.index(&rng, 3));
        while (!g.terminal()) {
            if (g.phase == .manage and g.idx == 0) x[i * 9 + g.w.race - 2] = value.vs(&g.w, us);
            if (g.actor != us) {
                g.apply(decision(&g, 1, model, @ptrCast(params)));
            } else if (g.phase == .manage and e.t.index(&rng, 100) < 6) {
                var menu: e.Menu = undefined;
                const legal = g.legal(&menu);
                g.apply(legal[e.t.index(&rng, @intCast(legal.len))]);
            } else g.apply(ctx.choose(&g));
        }
        const sc = g.w.score();
        for (e.t.seats) |p| y[i][p] = if (g.phase == .done) bot.f(sc.utility[p]) / 6 else -1;
    }
}

const transcript = @import("transcript.zig");
export fn resume_training(g: *Game, seed: u64, pot: i32, answers: [*]const u16, n: usize) usize {
    g.* = Game.init(seed);
    g.w.pot = pot;
    return transcript.reach(g, answers, n);
}
export fn answer_ids(g: *const Game, a: u16, out: *[2]u16) usize {
    return transcript.translate(g, a, out);
}

// Branch at an action or a chance node without ever consulting the game's
// sampling seed. FIFO returns are known, so only unrevealed cards pause.
const endgame = @import("endgame.zig");
export fn exact_tree(g: *const Game, mode: u8, params: *const bot.Params, limit: u64, count: *u64, rows: [*]endgame.Encoded, bounds: [*]endgame.Bound, n: usize) u8 {
    const policy = std.meta.intToEnum(endgame.Policy, mode) catch return endgame.invalid;
    return endgame.solve(g, policy, params, limit, count, rows, bounds, n);
}

export fn expand(g: *Game, a: u16) bool {
    if (g.phase == .draw) return a < 32 and g.revealAt(@intCast(a));
    g.reveal = 1;
    return step(g, a);
}
export fn remaining(g: *const Game, cards: [*]u8) u8 {
    if (g.phase != .draw) return 0;
    const d = g.pendingDeck();
    for (0..d.unknown) |i| cards[i] = d.unseen(i);
    return d.unknown;
}

// A sorted multiset of unseen cards followed by known FIFO returns.
// Never expose generator state or uninitialized deck/runner storage.
export fn inspect_cards(g: *const Game, out: [*]i32) void {
    for ([_]*const e.t.Deck{ &g.tr.deck, &g.red }, 0..) |deck, k| {
        const a = out + 66 * k;
        a[0] = deck.unknown;
        for (0..deck.unknown) |i| a[1 + i] = deck.unseen(i);
        const queued = deck.tail -% deck.head;
        a[33] = queued;
        for (0..queued) |i| a[34 + i] = deck.bottom[(deck.head + i) & 31];
    }
    out[132..138].* = .{ @intFromBool(g.held7), @intCast(g.live), @intFromBool(g.tr.stretch), g.used, @intFromBool(g.special), g.pending_horse };
    for (g.tips, 0..) |q, i| out[138 + i] = q;
    out[143] = g.num - g.at;
    for (g.bills[g.at..g.num], 0..) |bill, i| out[144 + 3 * i ..][0..3].* = .{ bill.payer, bill.to, bill.amount };
    out[153] = @intFromBool(g.settling);
    out[154] = @intCast(g.steps);
}

const backward = @import("backward.zig");
const siblings = @import("siblings.zig");
export fn collect_branches(seeds: [*]const u64, n: usize, seats: [*]const [3]u8, players: *const Lineup, rotations: [*]const u8, symmetric: bool, states: [*]siblings.Positions, x: [*]siblings.Features, moves: [*]siblings.Moves, actual: [*]value.V, valid: [*]u8) void {
    for (0..n) |i| valid[i] = @intFromBool(siblings.collect(seeds[i], rotations[i], symmetric, players, &seats[i], &states[i], &x[i], &moves[i], &actual[i]));
}

// Price the same four neighbouring markets all the way to settlement.
// The snapshot includes the chosen last registration or insurance move.
// Reseed before that move, since it can already start or cancel the race.
export fn settle_branches(records: [*]const siblings.Positions, n: usize, stage: u8, seats: [*]const [3]u8, players: *const Lineup, draws: u32, out: [*][siblings.width]value.V) void {
    for (0..n) |i| {
        const front = players.movementMask(&seats[i]);
        for (0..siblings.width) |j| {
            const s = &records[i][j][stage];
            var sum = [_]u64{0} ** 3;
            out[i][j] = .{-1} ** 3;
            for (0..draws) |draw| {
                var g = s.game;
                g.seed = e.t.mix(s.stream +% e.t.stride *% draw);
                g.applyRollout(s.action, front);
                players.advance(&g, &seats[i], std.math.maxInt(usize));
                if (g.phase != .done) break;
                const score = g.w.score();
                for (e.t.seats) |p| sum[p] += @intCast(score.utility[p]);
            } else {
                for (e.t.seats) |p| out[i][j][p] = bot.f(sum[p]) / (6 * bot.f(draws));
            }
        }
    }
}

export fn snapshot_size() usize {
    return @sizeOf(backward.Snapshot);
}
export fn collect_race_states(seeds: [*]const u64, n: usize, exploration: u8, params: *const bot.Params, nets: *const [9]value.Net, manager: *const value.Net, cfg: *const search.Config, model: ?*const bi.Bundle, race: *const search.RaceModels, records: [*][9]backward.Snapshot, x: [*][9]value.X, old: [*][9]value.V, final: [*]value.V, projected: ?[*][9]value.X) void {
    const ctx = search.Context{ .params = params, .net = &nets[0], .manager = manager, .cfg = cfg.*, .race = race.*, .opponent = if (cfg.replies > 0) model else null };
    for (0..n) |i| backward.capture(seeds[i], exploration, ctx, nets, model, &records[i], &x[i], &old[i], &final[i], if (projected) |rows| &rows[i] else null);
}
export fn backward_labels(records: [*]const [9]backward.Snapshot, n: usize, stage: u8, params: *const bot.Params, next: *const value.Net, draws: u32, mixing: value.Mixing, out: [*]value.V) void {
    for (0..n) |i| out[i] = backward.target(&records[i][stage], params, next, draws, mixing);
}

export fn backward_policy_labels(records: [*]const [9]backward.Snapshot, n: usize, stage: u8, params: *const bot.Params, next: *const value.Net, draws: u32, mixing: value.Mixing, out: [*]value.V, nets: *const [9]value.Net, manager: *const value.Net, cfg: *const search.Config, model: ?*const bi.Bundle, race: *const search.RaceModels) void {
    const ctx = search.Context{ .params = params, .net = &nets[@min(8, stage + 1)], .manager = manager, .cfg = cfg.*, .race = race.*, .opponent = if (cfg.replies > 0) model else null };
    for (0..n) |i| out[i] = backward.estimate(&records[i][stage], params, next, draws, mixing, &ctx);
}

test "fast race continuations match individual order and fall decisions" {
    var rng: u64 = 79;
    const params = std.mem.zeroes(bot.Params);
    for (0..128) |i| {
        var mask: u8 = 0;
        for (0..3) |p| {
            const mode = (i / ([_]usize{ 1, 3, 9 })[p]) % 3;
            if (mode != 0) mask |= @intCast(e.t.bit(p + (mode - 1) * 3));
        }
        var plain = Game.init(i);
        var fast = plain;
        var buf: e.Menu = undefined;
        while (!plain.terminal()) {
            const legal = plain.legal(&buf);
            const a = if (plain.phase == .entry)
                bot.entry(&plain)
            else
                legal[e.t.index(&rng, @intCast(legal.len))];
            fast.applyRollout(a, mask);
            plain.apply(a);
            while (plain.phase == .order or plain.phase == .fall) {
                const front = mask & e.t.bit(plain.actor) != 0;
                const rear = mask & e.t.bit(plain.actor + 3) != 0;
                plain.apply(if (rear and plain.phase == .order)
                    @intFromBool(plain.tr.rs[plain.tr.cursor + 1].edge() < plain.tr.cur().edge())
                else if (front) bot.choose(&plain, &params) else check.choose(&plain));
            }
            try std.testing.expectEqual(plain.seed, fast.seed);
            var x = [_]i32{0} ** 371;
            var y = x;
            inspect_game(&plain, &x);
            inspect_game(&fast, &y);
            inspect_cards(&plain, x[216..]);
            inspect_cards(&fast, y[216..]);
            try std.testing.expectEqualSlices(i32, &x, &y);
        }
    }
}

const forecast = @import("forecast.zig");
export fn forecast_size() usize {
    return @sizeOf(forecast.Net);
}
export fn forecast_set(seeds: [*]const u64, n: usize, params: *const bot.Params, draws: u32, x: [*][10]forecast.X, y: [*][10]forecast.Y, prior: [*][10]u8) void {
    for (0..n) |i| forecast.collect(seeds[i], params, draws, &x[i], &y[i], &prior[i]);
}
export fn forecast_race(g: *const Game, net: *const forecast.Net, x: *forecast.X, y: *forecast.Y) bool {
    if (g.phase != .bet) return false;
    x.* = forecast.encode(&g.tr, 7);
    y.* = net.predict(x, g.tr.n);
    return true;
}

const registration = @import("registration.zig");
export fn entry_set(seeds: [*]const u64, n: usize, params: *const bot.Params, net: *const value.Net, payout: *const forecast.Net, draws: u32, x: [*][10][4]value.X, y: [*][10][4]value.V, actor: [*][10]u8) void {
    const ctx = registration.Context{ .params = params, .payout = payout };
    for (0..n) |i| ctx.collect(seeds[i], draws, net, &x[i], &y[i], &actor[i]);
}

const mentor = @import("mentor.zig");
export fn mentor_set(seeds: [*]const u64, n: usize, params: *const bot.Params, nets: *const [9]value.Net, manager: *const value.Net, model: *const bi.Bundle, cfg: *const search.Config, payout: *const forecast.Net, draws: u32, x: [*][9]mentor.X, y: [*][9]mentor.Y) void {
    const ctx = search.Context{ .params = params, .net = &nets[0], .manager = manager, .opponent = model, .cfg = cfg.*, .race = .{ .payout = payout } };
    for (0..n) |i| mentor.collect(ctx, nets, seeds[i], draws, &x[i], &y[i]);
}

const movement = @import("movement.zig");
export fn movement_set(seeds: [*]const u64, n: usize, params: *const bot.Params, net: *const value.Net, payout: *const forecast.Net, draws: u32, x: [*][10]movement.X, y: [*][10]movement.Y) void {
    const ctx = search.Context{ .params = params, .net = net, .cfg = std.mem.zeroes(search.Config) };
    for (0..n) |i| movement.collect(ctx, payout, seeds[i], draws, &x[i], &y[i]);
}

export fn order_gap(g: *const Game, net: *const value.Net, x: *movement.X) f32 {
    x.* = movement.encode(g);
    return movement.advantage(net, x);
}

export fn order_study(seeds: [*]const u64, n: usize, params: *const bot.Params, net: *const value.Net, payout: *const forecast.Net, order: *const value.Net, draws: u32, out: [*][10]movement.Trial) void {
    const ctx = search.Context{ .params = params, .net = net, .cfg = std.mem.zeroes(search.Config) };
    for (0..n) |i| movement.study(ctx, payout, order, seeds[i], draws, &out[i]);
}

const distill = @import("distill.zig");
export fn distill_size() usize {
    return @sizeOf(distill.Example);
}
export fn distill_set(seeds: [*]const u64, n: usize, params: *const bot.Params, cfg: *const search.Config, race: *const search.RaceModels, out: [*][9]distill.Example) void {
    const ctx = search.Context{ .params = params, .cfg = cfg.*, .net = &race.markets.?[0], .race = race.* };
    for (0..n) |i| distill.collect(ctx, seeds[i], &out[i]);
}
export fn distill_bi(seeds: [*]const u64, n: usize, params: *const bot.Params, model: *const bi.Bundle, out: [*][9]distill.Example) void {
    for (0..n) |i| distill.replies(model, params, seeds[i], &out[i]);
}

export fn distill_search(seeds: [*]const u64, n: usize, first: usize, players: *const Lineup, roles: *const [3]u8, proposal: *const distill.Net, out: [*][9]distill.Example) void {
    for (0..n) |i| {
        var g = Game.init(seeds[i]);
        var rng = e.t.mix(seeds[i] ^ 0x74656163686572);
        const seat: u8 = @intCast((first + i) % 3);
        var count: usize = 0;
        while (!g.terminal()) {
            const action = players.action(&g, roles[(g.actor + 3 - seat) % 3]);
            if (g.phase == .manage and g.actor == seat) {
                distill.decision(&g, action, proposal, &rng, &out[i][g.w.race - 2]);
                count += 1;
            }
            g.apply(action);
        }
        if (count != 9 or g.phase != .done) out[i][0].gaps[0] = -1;
    }
}

export fn planner_size() usize {
    return @sizeOf(distill.Net);
}
export fn planner_scores(g: *const Game, net: *const distill.Net, x: *distill.X, keys: [*]distill.Ids, scores: [*]f32) bool {
    if (g.phase != .manage) return false;
    x.* = distill.encode(g);
    const prices = net.predict(x);
    var buf: e.Menu = undefined;
    for (g.legal(&buf), 0..) |a, i| {
        var end = g.w;
        end.plan(g.actor, a);
        keys[i] = distill.ids(a, end.ps[g.actor].cash);
        scores[i] = distill.score(&prices, keys[i]);
    }
    return true;
}
