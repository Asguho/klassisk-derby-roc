// Latin hypercube sampling of a pair of finite decks. Each column gives
// the rank of the next unseen physical card in each rollout. A fresh random
// offset and shuffle for every column preserve uniform ranks even when n
// is not divisible by the number of cards. Never reorder known returns.
const e = @import("game.zig");
const t = e.t;
const std = @import("std");

pub const capacity = 512;
pub const Pair = struct {
    blue: t.Deck,
    red: t.Deck,

    pub fn install(d: *const Pair, g: *e.Game) void {
        g.tr.deck = d.blue;
        g.red = d.red;
    }
};

pub fn allocate(streams: []Pair, root: *const e.Game, seed: u64) void {
    var rng = t.mix(seed ^ 0x7e913ff742);
    var ranks: [capacity]u8 = undefined;
    for (streams) |*s| s.* = .{ .blue = root.tr.deck, .red = root.red };
    inline for (.{ "blue", "red" }) |name| {
        const unknown = @field(streams[0], name).unknown;
        var k = unknown;
        while (k > 0) : (k -= 1) {
            var rank: u8 = @intCast(t.index(&rng, k));
            for (0..streams.len) |i| {
                const j = t.index(&rng, @intCast(i + 1));
                if (j != i) ranks[i] = ranks[j];
                ranks[j] = rank;
                rank += 1;
                if (rank == k) rank = 0;
            }
            for (streams, 0..) |*s, i| {
                const d = &@field(s, name);
                const c = d.take(ranks[i]);
                d.bottom[(d.head -% k) & 31] = c;
            }
        }
        for (streams) |*s| @field(s, name).head -%= unknown;
    }
}

test "balanced streams preserve duplicates and known returns" {
    var g = e.Game.init(42);
    const held = g.red.take(6);
    g.red.release(held);
    var streams: [58]Pair = undefined;
    allocate(&streams, &g, 7845);
    var counts = [_]usize{0} ** 30;
    for (&streams) |*pair| {
        var seed: u64 = 0;
        var copies = [_]i32{0} ** 30;
        for (t.red) |card| copies[card] += 1;
        for (0..30) |i| {
            const c = pair.red.draw(&seed);
            if (i == 0) counts[c] += 1;
            if (i == 29) try std.testing.expectEqual(held, c);
            copies[c] -= 1;
        }
        for (copies) |n| try std.testing.expectEqual(0, n);
    }
    try std.testing.expectEqual(6, counts[10]);
    try std.testing.expectEqual(2, counts[2]);
    try std.testing.expectEqual(0, counts[7]);
}
