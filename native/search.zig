const std = @import("std");
const e = @import("game.zig");
const History = @import("replay.zig").History;
const sampling = @import("sampling.zig");
const t = e.t;
const bot = @import("policy.zig");
const check = @import("checklist.zig");
const value = @import("value.zig");
const bi = @import("bi.zig");
const teacher = @import("teacher.zig");
const forecast = @import("forecast.zig");
const movement = @import("movement.zig");
const registration = @import("registration.zig");
const Game = e.Game;
const planner = @import("distill.zig");
const planning = @import("planning.zig");
const endgame = @import("endgame.zig");
const f = bot.f;

// Each budget is a count of public continuations per action. Zero leaves
// that phase to the fast policy. A flag selects checklist race opponents.
pub const Config = extern struct {
    sims: [9]u32,
    width: u32,
    first: u32,
    checklist: u32,
    prior: f32,
    neural: f32,
    refine: u32,
    hedge: u32,
    replies: u32,
    plan: u32,
    screen: u32,
    features: u32,
    balanced: u32,
    finalists: u32,
    joint: u32,
    forecast: u32,
    mentor: u32,
    halving: u32,
    movement: u32,
    scheduled: u32,
    order_schedule: [4][2]u32,
    planner: u32,
    preselect: u32,
    plan_from: u32,
    opening: u32,
    split_until: u32,
    proxy: u32,
    reply_width: u32,
    complete_plan: u32,
    endgame_nodes: u32,
    trailing: u32,
    calibration: [9][2]f32,
};
pub const RaceModels = extern struct {
    payout: ?*const forecast.Net = null,
    entries: ?*const value.Net = null,
    ordering: ?*const value.Net = null,
    markets: ?*const [9]value.Net = null,
    planner: ?*const planner.Net = null,
    opening: ?[*]const [5][5][5][3]u16 = null,
    proxy: ?*const [9]planner.Net = null,
};
pub const Context = struct {
    params: *const bot.Params,
    net: *const value.Net,
    manager: ?*const value.Net = null,
    opponent: ?*const bi.Bundle = null,
    race: RaceModels = .{},
    cfg: Config,
    streams: ?[*]const sampling.Pair = null,
    insure: ?bool = null,
    tickets: ?*const [3]u16 = null,

    fn shared(ctx: Context, g: *const Game, seed: u64, n: u32, storage: *[sampling.capacity]sampling.Pair) Context {
        var copy = ctx;
        copy.streams = null;
        if (ctx.cfg.balanced != 0 and n > 0 and n <= sampling.capacity) {
            sampling.allocate(storage[0..n], g, seed);
            copy.streams = storage;
        }
        return copy;
    }
    pub fn default(ctx: Context, g: *const Game, p: u8) u16 {
        if (g.phase == .bet and g.actor != p) {
            if (ctx.tickets) |tickets| return tickets[g.idx];
        }
        if (ctx.cfg.checklist == 2 and g.actor != p) return check.choose(g);
        if (ctx.cfg.replies == 3 and g.actor != p) {
            if (g.phase == .manage) {
                if (ctx.opponent) |model| return model.choose(g);
                return bot.choose(g, ctx.params);
            }
            return check.choose(g);
        }
        if (ctx.cfg.checklist != 0 and g.actor != p and g.phase != .manage and g.phase != .jockey) return check.choose(g);
        if (ctx.cfg.trailing != 0 and g.actor == p and g.phase == .order)
            return @intFromBool(g.tr.rs[g.tr.cursor + 1].edge() < g.tr.rs[g.tr.cursor].edge());
        if (ctx.cfg.forecast != 0 and g.phase == .bet) return ctx.race.payout.?.bet(g, ctx.frontMask(p));
        if (ctx.cfg.forecast == 2 and g.phase == .entry) {
            const entry = registration.Context{ .params = ctx.params, .payout = ctx.race.payout.?, .checklist = ctx.cfg.checklist != 0 };
            return entry.choose(g, ctx.race.entries.?);
        }
        return bot.choose(g, ctx.params);
    }
    fn frontMask(ctx: Context, p: u8) u8 {
        const seat: u8 = @intCast(t.bit(p));
        const active: u8 = if (ctx.cfg.checklist != 0 or ctx.cfg.replies == 3) seat else 7;
        return if (ctx.cfg.trailing == 0) active else (active ^ seat) | (seat << 3);
    }
    pub fn boundary(ctx: Context, w: *const e.m.World, p: u8, moves: ?*value.ProjectedMoves) value.V {
        const x = switch (ctx.cfg.features) {
            8 => value.projected(w, p, ctx.params, moves),
            9 => value.projected(w, t.bank, ctx.params, moves),
            3, 5, 7 => value.field(w, t.bank),
            2, 4, 6 => value.field(w, p),
            1 => value.vs(w, p),
            else => value.encode(w),
        };
        const pair = ctx.cfg.calibration[w.race - 2];
        return ctx.net.evaluate(&x, w, p, pair, value.Mixing.fromFeatures(ctx.cfg.features));
    }
    fn leaf(ctx: Context, g: *const Game, p: u8, moves: ?*value.ProjectedMoves) f32 {
        if (g.phase == .frontier) return -1;
        if (g.w.ps[p].out) return 0;
        if (g.phase == .done) return f(g.w.score().utility[p]) / 6;
        if (g.w.count == 1) return 1;
        return ctx.boundary(&g.w, p, moves)[p];
    }
    // Many different track histories have identical financial results.
    // A hit requires equality of the whole next market, including ownership
    // and turn order. A hash collision only costs a prediction.
    const Cache = struct {
        const slots = 128;
        ready: [slots]bool = .{false} ** slots,
        keys: [slots]e.m.World = undefined,
        values: [slots]f32 = undefined,
        moves: value.ProjectedMoves = .{},
        fn get(cache: *Cache, ctx: Context, g: *const Game, p: u8) f32 {
            if (g.terminal()) return ctx.leaf(g, p, null);
            const w = &g.w;
            var h: u32 = @bitCast(w.pot);
            for (w.ps) |s| h = h *% 103 +% @as(u32, @bitCast(s.cash));
            const k = (h *% 0x9e3779b9) >> 25;
            if (cache.ready[k] and std.meta.eql(cache.keys[k], w.*)) return cache.values[k];
            const score = ctx.leaf(g, p, &cache.moves);
            cache.ready[k] = true;
            cache.keys[k] = w.*;
            cache.values[k] = score;
            return score;
        }
    };
    // The rollout policies make deterministic decisions until the last
    // insurance action. Cache the whole prefix, stopping BEFORE that action
    // because applying it can already reveal cards.
    pub const Prefix = struct { game: Game, action: ?u16 };
    pub fn reply(ctx: Context, g: *const Game, p: u8) u16 {
        if (ctx.opponent) |model| {
            if (ctx.cfg.reply_width != 0)
                return ctx.race.proxy.?[g.w.race - 2].refine(g, model, ctx.cfg.reply_width);
            return model.choose(g);
        }
        if (g.actor != p and ctx.cfg.proxy != 0)
            return ctx.race.proxy.?[g.w.race - 2].choose(g);
        return ctx.default(g, p);
    }

    fn selectPrefix(ctx: Context, root: *const Game, a: u16, seed: u64) Prefix {
        if (ctx.cfg.complete_plan != 0 and ctx.cfg.plan != 0 and
            root.w.race >= ctx.cfg.plan_from and @intFromEnum(root.phase) <= @intFromEnum(e.Phase.bet))
        {
            var line: planning.Line = undefined;
            return planning.assess(ctx, root, a, planning.pilotSeed(seed), ctx.cfg.plan, &line);
        }
        return ctx.prepare(root, a);
    }

    pub fn prepare(ctx: Context, root: *const Game, a: u16) Prefix {
        var g = root.*;
        g.seed = 0;
        const p = root.actor;
        var action = a;
        while (true) {
            switch (g.phase) {
                .manage, .entry, .jockey, .bet => {},
                .insurance => if (g.idx + 1 == g.w.count) break,
                else => break,
            }
            g.apply(action);
            if (g.w.race != root.w.race or g.terminal()) return .{ .game = g, .action = null };
            action = if (g.phase == .insurance and g.actor == p and ctx.insure != null)
                @intFromBool(ctx.insure.? and g.canInsure(0))
            else if (g.phase == .manage)
                ctx.reply(&g, p)
            else if (ctx.cfg.plan != 0 and p == g.actor and
                (g.phase == .entry or g.phase == .jockey or g.phase == .bet))
                ctx.followup(&g)
            else
                ctx.default(&g, p);
        }
        return .{ .game = g, .action = action };
    }
    // At a finalist, model our opportunity to choose an entry, star and
    // wager after seeing the other managers' responses. The inner policy
    // has a disjoint simulation stream and cannot recurse again.
    fn followup(ctx: Context, g: *const Game) u16 {
        var inner = ctx;
        inner.streams = null;
        const n = ctx.cfg.plan;
        inner.cfg.sims = .{ 0, n, n, n, 0, 0, 0, 0, 0 };
        inner.cfg.plan = 0;
        inner.cfg.hedge = 0;
        inner.cfg.refine = 0;
        return inner.choose(g);
    }
    pub fn evaluate(ctx: Context, root: *const Game, a: u16, seed: u64, n: u32, depth: u8) Stats {
        return ctx.samples(root, a, seed, n, depth, null);
    }
    pub fn samples(ctx: Context, root: *const Game, a: u16, seed: u64, n: u32, depth: u8, draws: ?[*]f32) Stats {
        const prefix = ctx.selectPrefix(root, a, seed);
        return ctx.simulate(root, &prefix, seed, n, depth, draws);
    }

    pub fn simulate(ctx: Context, root: *const Game, prefix: *const Prefix, seed: u64, n: u32, depth: u8, draws: ?[*]f32) Stats {
        const p = root.actor;
        const stop = @as(u16, root.w.race) + depth;
        var stats = Stats{};
        if (prefix.game.terminal() or prefix.game.w.race >= stop) {
            const v = ctx.leaf(&prefix.game, p, null);
            if (draws) |dst| @memset(dst[0..n], v);
            if (v < 0) return .{ .failed = n };
            const times: f64 = @floatFromInt(n);
            return .{ .sum = times * v, .square = times * @as(f64, v) * v };
        }
        const front = ctx.frontMask(p);
        var cache = Cache{};
        for (0..n) |i| {
            var g = prefix.game;
            g.seed = t.mix(seed +% i *% t.stride);
            if (ctx.streams) |decks| decks[i].install(&g);
            if (prefix.action) |action| g.applyRollout(action, front);
            while (!g.terminal() and g.w.race < stop) g.applyRollout(ctx.default(&g, p), front);
            const v = cache.get(ctx, &g, p);
            if (draws) |dst| dst[i] = v;
            if (v < 0) {
                stats.failed += 1;
                continue;
            }
            stats.sum += v;
            stats.square += @as(f64, v) * v;
        }
        return stats;
    }

    const max_group = 6;
    const block = 96;
    // Simulate compatible management plans one stream at a time. Each
    // arm keeps its own prediction cache and its own ordered sum.
    noinline fn together(ctx: Context, root: *const Game, prefixes: []const Prefix, group: []const usize, seed: u64, n: u32, results: []Stats) void {
        const p = root.actor;
        const front = ctx.frontMask(p);
        var caches: [max_group]Cache = undefined;
        for (group, 0..) |k, j| {
            caches[j] = .{};
            results[k] = .{};
        }
        for (0..n) |i| {
            const stream = t.mix(seed +% i *% t.stride);
            var history = History{};
            for (group, 0..) |k, j| {
                var g = prefixes[k].game;
                var cursor = History.Cursor.init(&history, &g);
                g.seed = stream;
                g.advance(prefixes[k].action.?, front, &cursor);
                while (!g.terminal() and g.w.race == root.w.race)
                    g.advance(ctx.default(&g, p), front, &cursor);
                const v = caches[j].get(ctx, &g, p);
                if (v < 0) results[k].failed += 1 else {
                    results[k].sum += v;
                    results[k].square += @as(f64, v) * v;
                }
            }
        }
    }

    pub noinline fn markets(ctx: Context, root: *const Game, seed: u64, n: u32, actions: []const u16, results: []Stats) void {
        std.debug.assert(root.phase == .manage);
        var prepared: [block]Prefix = undefined;
        var begin: usize = 0;
        while (begin < actions.len) : (begin += block) {
            const end = @min(actions.len, begin + block);
            const out = results[begin..end];
            var done = [_]bool{false} ** block;
            for (actions[begin..end], 0..) |a, i| prepared[i] = ctx.selectPrefix(root, a, seed);
            for (0..out.len) |i| {
                if (done[i]) continue;
                var group: [max_group]usize = undefined;
                group[0] = i;
                var count: usize = 1;
                if (ctx.streams == null and prepared[i].action != null) {
                    for (i + 1..out.len) |j| {
                        if (done[j] or prepared[j].action == null or !History.compatible(&prepared[i].game, &prepared[j].game)) continue;
                        group[count] = j;
                        count += 1;
                        done[j] = true;
                        if (count == max_group) break;
                    }
                }
                if (count == 1) out[i] = ctx.simulate(root, &prepared[i], seed, n, 1, null) else ctx.together(root, &prepared, group[0..count], seed, n, out);
            }
        }
    }
    // Replaying the original opponent's management trees is expensive.
    // Compute its response to each finalist once, then allocate the same
    // total simulation budget over progressively smaller groups. Every
    // survivor has seen the same draws when we rank the next round.
    fn halve(ctx: Context, g: *const Game, actions: []const u16, prior: []const f32, screen: []f32, seed: u64, n: u32) u16 {
        const Arm = struct { action: u16, prefix: Prefix, total: f64, penalty: f64 };
        var arms: [64]Arm = undefined;
        const cfg = ctx.cfg;
        const changed = cfg.plan != 0 or (cfg.replies == 1 and g.idx + 1 < g.w.count);
        var count: usize = 0;
        for (0..@min(actions.len, cfg.finalists)) |_| {
            const at = std.mem.indexOfMax(f32, screen);
            if (screen[at] < -1e20) break;
            arms[count] = .{
                .action = actions[at],
                .prefix = ctx.selectPrefix(g, actions[at], seed),
                .total = if (changed) 0 else screen[at] * f(n),
                .penalty = cfg.prior * (prior[0] - prior[at]) * 0.001,
            };
            count += 1;
            screen[at] = -1e30;
        }
        if (count == 0) return actions[0];
        var budget = @as(u64, cfg.refine) * count;
        var stream = seed +% t.stride *% n;
        var storage: [sampling.capacity]sampling.Pair = undefined;
        while (count > 1) {
            const rounds = std.math.log2_int_ceil(usize, count);
            const draws: u32 = @intCast(@max(1, budget / (count * rounds)));
            const fresh = ctx.shared(g, stream, draws, &storage);
            for (arms[0..count]) |*arm| {
                const extra = fresh.simulate(g, &arm.prefix, stream, draws, 1, null);
                arm.total = if (extra.failed > 0) -1e30 else arm.total + extra.sum - arm.penalty * f(draws);
            }
            stream +%= t.stride *% draws;
            budget -|= count * draws;
            const keep = (count + 1) / 2;
            for (0..keep) |i| {
                var at = i;
                for (i + 1..count) |j| {
                    if (arms[j].total > arms[at].total) at = j;
                }
                std.mem.swap(Arm, &arms[at], &arms[i]);
            }
            count = keep;
        }
        return arms[0].action;
    }
    // The rollout policies observe posted cash but never condition on the
    // destinations of other seats' chips. For each of 16 sets of paid chips,
    // a draw stream therefore needs only one race. After the finish, branch
    // on the subset backing the winning colour, BEFORE interest and sales.
    pub fn wagers(ctx: Context, root: *const Game, seed: u64, n: u32, actions: []const u16, out: []Stats) void {
        const p = root.actor;
        const front = ctx.frontMask(p);
        // Shortlists usually contain only a pass and an all-in wager on
        // each colour. Settle only the winning stakes a caller requested.
        var needed = std.mem.zeroes([16][5]u16);
        for (actions) |a| {
            const mask = chipMask(a, 0);
            for (0..5) |c| {
                const subset = chipMask(a, @intCast(c + 1));
                needed[mask][c] |= @as(u16, 1) << @intCast(subset);
            }
        }
        var masks: [16]u8 = undefined;
        var count: usize = 0;
        var prefixes: [16]Prefix = undefined;
        var seen = [_]bool{false} ** 16;
        var sums: [16][6][16]Stats = undefined;
        var cache = Cache{};
        var replay = ctx.streams == null;
        for (actions) |a| {
            const mask = chipMask(a, 0);
            if (seen[mask]) continue;
            seen[mask] = true;
            sums[mask] = std.mem.zeroes([6][16]Stats);
            const prefix = ctx.prepare(root, a);
            prefixes[mask] = prefix;
            masks[count] = mask;
            count += 1;
            replay = replay and History.compatible(&prefixes[masks[0]].game, &prefix.game);
        }
        // A change in the amount paid can change card choices, sales
        // and solvency. Reuse just the track events, and replay every
        // financial decision with the cash balance for this mask.
        for (0..n) |j| {
            var history = History{};
            for (masks[0..count]) |mask| {
                const prefix = &prefixes[mask];
                var s = prefix.game;
                s.pause_at_prizes = true;
                s.seed = t.mix(seed +% j *% t.stride);
                if (ctx.streams) |decks| decks[j].install(&s);
                if (replay and count > 1) {
                    var cursor = History.Cursor.init(&history, &s);
                    s.advance(prefix.action.?, front, &cursor);
                    while (!s.terminal() and s.phase != .before_prizes) s.advance(ctx.default(&s, p), front, &cursor);
                } else {
                    s.applyRollout(prefix.action.?, front);
                    while (!s.terminal() and s.phase != .before_prizes) s.applyRollout(ctx.default(&s, p), front);
                }
                if (s.phase != .before_prizes) {
                    sums[mask][5][0].failed += 1;
                    continue;
                }
                const c = if (s.tr.event == .won) s.tr.cur().id % 5 else @as(u8, 5);
                var bits = if (c == 5) @as(u16, 1) else needed[mask][c];
                while (bits != 0) : (bits &= bits - 1) {
                    const subset: u8 = @intCast(@ctz(bits));
                    var end = s;
                    if (c < 5) {
                        end.bet_units[p][c] = @intCast(@divExact(stake(subset), 100));
                    }
                    end.settle();
                    while (end.phase == .sale) end.apply(ctx.default(&end, p));
                    const v = cache.get(ctx, &end, p);
                    const result = &sums[mask][c][subset];
                    if (v < 0) result.failed += 1 else {
                        result.sum += v;
                        result.square += @as(f64, v) * v;
                    }
                }
            }
        }
        for (actions, 0..) |a, i| {
            const mask = chipMask(a, 0);
            out[i] = sums[mask][5][0];
            for (0..5) |c| {
                const part = sums[mask][c][chipMask(a, @intCast(c + 1))];
                out[i].sum += part.sum;
                out[i].square += part.square;
                out[i].failed += part.failed;
            }
        }
    }
    pub fn chipMask(a: u16, color: u16) u8 {
        var mask: u8 = 0;
        inline for (0..4) |i| {
            const dest = (a >> (3 * i)) & 7;
            if (dest != 0 and (color == 0 or color == dest)) mask |= 1 << i;
        }
        return mask;
    }
    pub fn stake(mask: u8) i32 {
        var sum: i32 = 0;
        inline for (t.chips, 0..) |v, i| {
            if (mask & (1 << i) != 0) sum += v;
        }
        return sum;
    }
    // The rollout policies make deterministic decisions until the first
    // card. At registration we can therefore compare fields by the best
    // wager available in each field, including the option to abstain.
    fn projected(ctx: Context, root: *const Game, a: u16, seed: u64, n: u32) f64 {
        const p = root.actor;
        var g = root.*;
        g.seed = 0;
        g.apply(a);
        while (g.w.race == root.w.race and !g.terminal()) {
            if (g.actor == p) {
                if (g.phase == .jockey and g.w.ps[p].star and g.registered(p) != 0) {
                    var menu: e.Menu = undefined;
                    var high: f64 = -1;
                    for (g.legal(&menu)) |j| high = @max(high, ctx.projected(&g, j, seed, n));
                    return high;
                }
                if (g.phase == .bet) {
                    var bets: [7]u16 = undefined;
                    var results: [7]Stats = undefined;
                    const choices = shortlist(&g, &bets);
                    ctx.wagers(&g, seed, n, choices, results[0..choices.len]);
                    var high: f64 = -1;
                    for (results[0..choices.len]) |s| {
                        if (s.failed == 0) high = @max(high, s.sum);
                    }
                    return high;
                }
            }
            std.debug.assert(g.phase == .entry or g.phase == .jockey or g.phase == .bet);
            g.apply(ctx.default(&g, p));
        }
        return @as(f64, ctx.leaf(&g, p, null)) * @as(f64, @floatFromInt(n));
    }
    fn shortlist(g: *const Game, buf: *[7]u16) []u16 {
        const cash = g.w.ps[g.actor].cash;
        const base = bot.bet(g);
        buf[0] = base;
        var len: usize = 1;
        if (base != 0) {
            buf[len] = 0;
            len += 1;
        }
        if (cash >= 100) for (0..5) |i| {
            if (g.colors & t.bit(i) == 0) continue;
            const a = bot.allIn(cash, @intCast(i + 1));
            if (a != base) {
                buf[len] = a;
                len += 1;
            }
        };
        return buf[0..len];
    }
    pub fn scorePlans(ctx: Context, g: *const Game, actions: []const u16, scores: []f32) void {
        const cfg = ctx.cfg;
        const r = g.w.race;
        const model = if (cfg.mentor != 0) &ctx.race.markets.?[r - 2] else ctx.manager.?;
        for (actions, 0..) |a, i| {
            var w = g.w;
            w.plan(g.actor, a);
            const x = if (cfg.mentor != 0) value.after(&w, g.actor, g.idx + 1) else teacher.encode(&w, g.idx + 1);
            const v = model.predict(&x, &w)[g.actor];
            scores[i] = (1 - cfg.neural) * scores[i] + cfg.neural * 400 * v;
        }
    }
    pub fn choose(ctx: Context, g: *const Game) u16 {
        const cfg = ctx.cfg;
        const r = g.w.race;
        if (cfg.endgame_nodes != 0 and r == 10 and g.tr.round >= 8 and @intFromEnum(g.phase) >= @intFromEnum(e.Phase.order)) {
            const mode: endgame.Policy = if (cfg.checklist != 0 or cfg.replies == 3) .best_checklist else .maxn;
            if (endgame.pick(g, mode, ctx.params, cfg.endgame_nodes)) |a| return a;
        }
        // Opening prices only cover the standard three registered
        // two-year-olds. Other declarations use the live policy.
        if (cfg.opening != 0 and r == 1 and g.phase == .bet and g.tr.n == 3 and
            g.w.pot == 0 and g.w.ps[g.actor].cash == 1800)
        {
            const rs = &g.tr.rs;
            if (rs[0].id < 5 and rs[1].id < 5 and rs[2].id < 5 and rs[g.idx].owner == g.actor) {
                const book = &ctx.race.opening.?[cfg.opening - 1];
                return book[rs[0].id][rs[1].id][rs[2].id][g.idx];
            }
        }
        if (cfg.plan != 0 and r < cfg.plan_from) {
            var early = ctx;
            early.cfg.plan = 0;
            return early.choose(g);
        }
        var n = cfg.sims[@intFromEnum(g.phase)];
        var prior = cfg.movement;
        if (g.phase == .order and cfg.scheduled != 0 and r >= cfg.first) {
            const budget = cfg.order_schedule[@intFromEnum(movement.urgency(g))];
            n = budget[0];
            prior = budget[1];
        }
        const use_order = g.phase == .order and prior > 0 and r >= cfg.first;
        const gap = if (use_order) movement.advantage(ctx.race.ordering.?, &movement.encode(g)) else 0;
        if (use_order and n == 0) return @intFromBool(gap < 0);
        const neural = g.phase == .manage and cfg.neural > 0;
        const use_planner = g.phase == .manage and cfg.planner != 0;
        if (use_planner and ((n == 0 and !neural) or r < cfg.first)) return ctx.race.planner.?.choose(g);
        if ((n == 0 and !neural) or r < cfg.first) return ctx.default(g, g.actor);
        const seed = t.mix(0xacd9ce57 + @as(u64, r) * 100003 + @as(u64, g.actor) * 10007 + @as(u64, @intFromEnum(g.phase)) * 101 + g.steps);
        if (cfg.complete_plan != 0 and cfg.joint != 0 and r >= cfg.joint and
            (g.phase == .entry or g.phase == .jockey or g.phase == .bet))
            return planning.choose(ctx, g, seed, n);
        var buf: e.Menu = undefined;
        var actions: []u16 = undefined;
        var base: u16 = 0;
        var ranked = false;
        var scores: [e.max_actions]f32 = undefined;
        var screen: [e.max_actions]f32 = undefined;
        var storage: [sampling.capacity]sampling.Pair = undefined;
        if (g.phase == .bet and ((cfg.hedge > 0 and r >= cfg.hedge) or r <= cfg.split_until)) {
            var bets = g.legal(&buf);
            if (r <= cfg.split_until and (cfg.hedge == 0 or r < cfg.hedge)) {
                // Keep a pass and every allocation of the largest affordable
                // set of chips. These use the same two paid masks as the
                // single-colour shortlist and share its track simulations.
                const full = chipMask(bot.allIn(g.w.ps[g.actor].cash, 1), 0);
                var len: usize = 0;
                for (bets) |a| {
                    if (a == 0 or chipMask(a, 0) == full) {
                        bets[len] = a;
                        len += 1;
                    }
                }
                bets = bets[0..len];
            }
            var results: [1296]Stats = undefined;
            ctx.shared(g, seed, n, &storage).wagers(g, seed, n, bets, results[0..bets.len]);
            var high: f64 = -1;
            var best: u16 = 0;
            for (bets, 0..) |a, i| {
                if (results[i].sum > high) {
                    high = results[i].sum;
                    best = a;
                }
            }
            return best;
        }
        if (g.phase == .bet) {
            if (g.w.ps[g.actor].cash < 100) return 0;
            actions = shortlist(g, buf[0..7]);
            base = actions[0];
        } else {
            actions = g.legal(&buf);
            if (actions.len == 1) return actions[0];
            if ((g.phase == .entry or g.phase == .jockey) and cfg.joint > 0 and r >= cfg.joint) {
                const initial = ctx.shared(g, seed, n, &storage);
                base = bot.choose(g, ctx.params);
                var high: f64 = -1;
                var best = base;
                for (actions) |a| {
                    const total = initial.projected(g, a, seed, n);
                    if (total > high or (total == high and a == base)) {
                        high = total;
                        best = a;
                    }
                }
                return best;
            }
            if (g.phase == .manage or (g.phase == .card and (g.card < 20 or g.card > 24)) or g.phase == .sale) {
                ranked = true;
                base = if (use_planner) ctx.race.planner.?.rank(g, actions, &scores) else bot.rank(g, ctx.params, actions, &scores);
                if (neural) {
                    if (cfg.preselect > 0 and cfg.preselect < actions.len) {
                        // Keep the best fast-policy plans before any network
                        // evaluation. Swap scores and actions together.
                        for (0..cfg.preselect) |i| {
                            var best = i;
                            for (i + 1..actions.len) |j| {
                                if (scores[j] > scores[best]) best = j;
                            }
                            std.mem.swap(u16, &actions[i], &actions[best]);
                            std.mem.swap(f32, &scores[i], &scores[best]);
                        }
                        actions = actions[0..cfg.preselect];
                    }
                    if (use_planner) base = bot.rank(g, ctx.params, actions, &scores);
                    ctx.scorePlans(g, actions, &scores);
                }
                const k = if (n == 0) 1 else @min(actions.len, cfg.width);
                if (cfg.screen > 0 and actions.len > k and g.phase == .manage) {
                    // Give every plan a chance, including those missed by
                    // both policies. Shrink the small screen towards the prior.
                    var early = ctx;
                    early.opponent = null;
                    early.cfg.plan = 0;
                    for (actions, 0..) |a, i| {
                        const st = early.evaluate(g, a, t.mix(seed ^ 0xea147), cfg.screen, 1);
                        screen[i] = if (st.failed > 0) -1e30 else scores[i] + 240 * @as(f32, @floatCast(st.sum)) / f(cfg.screen);
                    }
                }
                for (0..k) |i| {
                    var best = i;
                    const broad = cfg.screen > 0 and actions.len > k and g.phase == .manage;
                    const order = if (broad) &screen else &scores;
                    for (i + 1..actions.len) |j| {
                        if (order[j] > order[best]) best = j;
                    }
                    std.mem.swap(u16, &actions[i], &actions[best]);
                    std.mem.swap(f32, &scores[i], &scores[best]);
                    if (broad) std.mem.swap(f32, &screen[i], &screen[best]);
                }
                actions = actions[0..k];
                if (n == 0) return actions[0];
            } else base = bot.choose(g, ctx.params);
        }
        var high: f32 = -1e30;
        var best = base;
        const initial = ctx.shared(g, seed, n, &storage);
        var screen_ctx = initial;
        if (cfg.replies == 1) screen_ctx.opponent = null;
        if (ranked and actions.len > 2 and cfg.refine > 0) screen_ctx.cfg.plan = 0;
        var results: [block]Stats = undefined;
        if (g.phase == .bet) initial.wagers(g, seed, n, actions, results[0..actions.len]);
        for (actions, 0..) |a, i| {
            if (g.phase == .manage and i % block == 0) {
                const end = @min(actions.len, i + block);
                screen_ctx.markets(g, seed, n, actions[i..end], results[0 .. end - i]);
            }
            const stats = if (g.phase == .bet or g.phase == .manage) results[i % block] else screen_ctx.evaluate(g, a, seed, n, 1);
            screen[i] = -1e30;
            if (stats.failed > 0) continue;
            const penalty = if (ranked) cfg.prior * (scores[0] - scores[i]) * 0.001 else 0;
            // The order model predicts a difference, so offset just the
            // keep action. Its weight is expressed in equivalent draws.
            const bias = if (use_order and a == 0) gap * f(prior) else 0;
            const v = (@as(f32, @floatCast(stats.sum)) + bias) / f(n) - penalty;
            screen[i] = v;
            if (v > high or (v == high and a == base)) {
                high = v;
                best = a;
            }
        }
        // Spend fresh streams on the closest contenders. Reusing the
        // first observations reduces variance without treating them as new.
        if (cfg.refine > 0 and ranked and actions.len > 2) {
            if (cfg.halving != 0 and g.phase == .manage)
                return ctx.halve(g, actions, scores[0..actions.len], screen[0..actions.len], seed, n);
            high = -1e30;
            const stream = seed +% t.stride *% n;
            const fresh = ctx.shared(g, stream, cfg.refine, &storage);
            const new_policy = g.phase == .manage and (cfg.plan != 0 or (cfg.replies == 1 and g.idx + 1 < g.w.count));
            const prev_n = if (new_policy) @as(f32, 0) else f(n);
            var remaining: usize = @min(cfg.finalists, actions.len);
            while (remaining > 0) {
                var picks: [block]u16 = undefined;
                var initial_score: [block]f32 = undefined;
                var penalties: [block]f32 = undefined;
                var count: usize = 0;
                for (0..@min(remaining, block)) |j| {
                    var at: usize = 0;
                    for (screen[0..actions.len], 0..) |s, i| {
                        if (s > screen[at]) at = i;
                    }
                    if (screen[at] < -1e20) break;
                    picks[j] = actions[at];
                    initial_score[j] = screen[at];
                    penalties[j] = cfg.prior * (scores[0] - scores[at]) * 0.001;
                    screen[at] = -1e30;
                    count += 1;
                }
                if (count == 0) break;
                remaining -= count;
                if (g.phase == .manage) fresh.markets(g, stream, cfg.refine, picks[0..count], results[0..count]);
                for (picks[0..count], 0..) |a, j| {
                    const extra = if (g.phase == .manage) results[j] else fresh.evaluate(g, a, stream, cfg.refine, 1);
                    if (extra.failed != 0) continue;
                    const v = (initial_score[j] * prev_n + @as(f32, @floatCast(extra.sum)) - penalties[j] * f(cfg.refine)) / (prev_n + f(cfg.refine));
                    if (v > high) {
                        high = v;
                        best = a;
                    }
                }
            }
        }
        return best;
    }
};
pub const Stats = extern struct { sum: f64 = 0, square: f64 = 0, failed: u32 = 0 };
