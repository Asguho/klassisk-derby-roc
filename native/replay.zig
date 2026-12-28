// Reuse physical movement between management alternatives with an
// identical race field, ordering policy and sample stream. A card's cost,
// its legal choices, the insurance and the final payout are still evaluated
// on each independent balance sheet by the ordinary game rules.
const std = @import("std");
const e = @import("game.zig");
const Game = e.Game;
const Frame = struct { tr: e.track.Track, live: u32, seed: u64, steps: u16 };
pub const History = struct {
    const capacity = 16;
    frames: [capacity]Frame = undefined,
    len: usize = 0,
    pub fn compatible(a: *const Game, b: *const Game) bool {
        // At the last insurance decision all tracks are freshly initialized.
        // Keep within the unseen red cards. Known returns can depend on the
        // players' card choices, so their order need not match across plans.
        return a.phase == .insurance and b.phase == .insurance and
            a.red.unknown >= capacity and a.red.mask == b.red.mask and
            a.tr.n == b.tr.n and
            std.mem.eql(u8, std.mem.sliceAsBytes(a.tr.field()), std.mem.sliceAsBytes(b.tr.field()));
    }

    pub const Cursor = struct {
        history: *History,
        out: u8,
        at: usize = 0,

        fn eliminated(g: *const Game) u8 {
            var result: u8 = 0;
            inline for (e.t.seats) |p| if (g.w.ps[p].out) {
                result |= 1 << p;
            };
            return result;
        }
        pub fn init(history: *History, g: *const Game) Cursor {
            return .{ .history = history, .out = eliminated(g) };
        }
        pub fn forward(c: *Cursor, g: *Game) void {
            if (c.at >= c.history.len) return;
            if (c.out != eliminated(g)) {
                // A forced liquidation can withdraw runners mid-race.
                // Everything after that point must use the live track.
                c.at = capacity;
                return;
            }
            const f = &c.history.frames[c.at];
            g.tr = f.tr;
            g.live = f.live;
            g.seed = f.seed;
            g.steps = f.steps;
        }
        pub fn record(c: *Cursor, g: *const Game) void {
            if (c.at == capacity) return;
            if (c.at == c.history.len) {
                if (c.out != eliminated(g)) {
                    c.at = capacity;
                    return;
                }
                c.history.frames[c.at] = .{ .tr = g.tr, .live = g.live, .seed = g.seed, .steps = g.steps };
                c.history.len += 1;
            }
            c.at += 1;
        }
    };
};

test "race replay preserves independent card choices, withdrawals, and continuation streams" {
    const check = @import("checklist.zig");
    var eliminations: usize = 0;
    var different: usize = 0;
    var max_frames: usize = 0;
    for (0..640) |i| {
        var base = Game.init(i);
        // Keep only the three live runners as assets. A claim against a
        // player who exhausted their credit may force a withdrawal.
        while (base.phase != .insurance or base.idx != 2) base.apply(check.choose(&base));
        var trace = History{};
        for (0..3) |case| {
            var start = base;
            if (case == 1) {
                for (&start.w.ps) |*p| {
                    p.cash = 0;
                    p.row = 14;
                    p.insured = false;
                }
            } else if (case == 2) {
                start.w.ps[0].cash += 80000;
                start.w.owner[24] = 0;
                start.w.ps[0].row = 0;
                start.w.owner[22] = 2;
            }
            try std.testing.expect(History.compatible(&base, &start));
            var plain = start;
            var replayed = start;
            const front: u8 = @intCast(i % 8);
            var cursor = History.Cursor.init(&trace, &replayed);
            var a: u16 = 0;
            while (true) {
                plain.applyRollout(a, front);
                replayed.advance(a, front, &cursor);
                try std.testing.expectEqual(plain.phase, replayed.phase);
                try std.testing.expectEqual(plain.seed, replayed.seed);
                try std.testing.expectEqual(plain.steps, replayed.steps);
                try std.testing.expectEqual(plain.live, replayed.live);
                try std.testing.expectEqual(plain.actor, replayed.actor);
                try std.testing.expectEqual(plain.card, replayed.card);
                try std.testing.expectEqualDeep(plain.w, replayed.w);
                try std.testing.expectEqualDeep(plain.recap, replayed.recap);
                if (plain.terminal() or plain.w.race != base.w.race) break;
                a = check.choose(&plain);
                try std.testing.expectEqual(a, check.choose(&replayed));
            }
            if (case == 1 and plain.w.count != 3) eliminations += 1;
            if (case == 2 and plain.w.ps[0].cash != start.w.ps[0].cash) different += 1;
            max_frames = @max(max_frames, trace.len);
        }
    }
    try std.testing.expect(eliminations > 0 and different > 0 and max_frames > 3);
}
