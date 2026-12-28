// One pre-draw snapshot per race and game. Keep them within this process.
// Train from the last race backwards, averaging independent race outcomes
// with frozen estimators for the following races.
const e = @import("game.zig");
const t = e.t;
const value = @import("value.zig");
const policy = @import("policy.zig");
const check = @import("checklist.zig");
const search = @import("search.zig");
const bi = @import("bi.zig");
pub const Snapshot = struct {
    game: e.Game,
    action: u16,
    us: u8,
    stream: u64,
};

pub fn capture(seed: u64, exploration: u8, base: search.Context, nets: *const [9]value.Net, opponent: ?*const bi.Bundle, records: *[9]Snapshot, x: *[9]value.X, old: *[9]value.V, final: *value.V, projected: ?*[9]value.X) void {
    var g = e.Game.init(seed);
    var rng = t.mix(seed ^ 0xf1df284f9);
    // The bank sentinel marks symmetric self-play with no distinguished seat.
    const us: u8 = if (opponent == null and base.cfg.checklist != 2) t.bank else @intCast(t.index(&rng, 3));
    var context = base;
    while (!g.terminal()) {
        const r = g.w.race;
        context.net = &nets[@min(8, r - 1)];
        if (g.phase == .manage and g.idx == 0) {
            x[r - 2] = value.field(&g.w, us);
            if (projected) |rows| rows[r - 2] = value.projected(&g.w, us, context.params, null);
            const old_x = if (context.cfg.features >= 2) x[r - 2] else value.encode(&g.w);
            old[r - 2] = nets[r - 2].evaluate(&old_x, &g.w, us, .{ 0, 0 }, value.Mixing.fromFeatures(context.cfg.features));
        }
        var a: u16 = undefined;
        if (us != t.bank and g.actor != us) {
            a = if (g.phase == .manage and opponent != null) opponent.?.choose(&g) else check.choose(&g);
        } else if (g.phase == .manage and t.index(&rng, 100) < exploration) {
            var buf: e.Menu = undefined;
            const legal = g.legal(&buf);
            a = legal[t.index(&rng, @intCast(legal.len))];
        } else a = context.choose(&g);
        // A cancellation ends the race at the last registration. Otherwise
        // overwrite this temporary checkpoint just before the first draw.
        if (r >= 2 and (g.phase == .entry or g.phase == .insurance) and g.idx + 1 == g.w.count) {
            records[r - 2] = .{ .game = g, .action = a, .us = us, .stream = t.mix(seed ^ (0x4ab452 + @as(u64, r) * 100003)) };
            records[r - 2].game.seed = 0;
        }
        g.apply(a);
    }
    const sc = g.w.score();
    for (t.seats) |p| final[p] = if (g.phase == .done) policy.f(sc.utility[p]) / 6 else -1;
}

pub fn target(s: *const Snapshot, params: *const policy.Params, next: *const value.Net, draws: u32, mixing: value.Mixing) value.V {
    return estimate(s, params, next, draws, mixing, null);
}

// Keep the policy deciding how to play this race frozen while training
// the network that values the following market. Specialize the fast path
// so ordinary actor rollouts still fuse order and fall into the track loop.
pub fn estimate(s: *const Snapshot, params: *const policy.Params, next: *const value.Net, draws: u32, mixing: value.Mixing, collector: anytype) value.V {
    var sum = value.V{ 0, 0, 0 };
    var count: u32 = 0;
    const r = s.game.w.race;
    const front: u8 = if (s.us == t.bank) 7 else @intCast(t.bit(s.us));
    for (0..draws) |i| {
        var g = s.game;
        g.seed = t.mix(s.stream +% t.stride *% i);
        if (@TypeOf(collector) == @TypeOf(null)) {
            g.applyRollout(s.action, front);
            while (!g.terminal() and g.w.race == r) g.applyRollout(if (s.us == t.bank or g.actor == s.us) policy.choose(&g, params) else check.choose(&g), front);
        } else {
            g.apply(s.action);
            while (!g.terminal() and g.w.race == r) {
                const focal = s.us == t.bank or g.actor == s.us;
                g.apply(if (focal) collector.choose(&g) else check.choose(&g));
            }
        }
        if (g.phase == .frontier) continue;
        count += 1;
        if (g.phase == .done) {
            const sc = g.w.score();
            for (t.seats) |p| sum[p] += policy.f(sc.utility[p]) / 6;
        } else {
            const x = value.field(&g.w, s.us);
            const v = next.evaluate(&x, &g.w, s.us, .{ 0, 0 }, mixing);
            for (t.seats) |p| sum[p] += v[p];
        }
        if (s.game.phase == .entry) break;
    }
    for (t.seats) |p| sum[p] = if (count == 0) -1 else sum[p] / policy.f(count);
    return sum;
}
