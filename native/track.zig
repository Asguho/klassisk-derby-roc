const std = @import("std");
const t = @import("tables.zig");
const blueFields = [4][6]u8{ .{ 2, 6, 12, 17, 22, 27 }, .{ 2, 6, 14, 19, 25, 31 }, .{ 2, 6, 16, 21, 28, 35 }, .{ 2, 6, 18, 23, 31, 39 } };
const redFields = [4][6]u8{ .{ 4, 9, 14, 19, 25, 29 }, .{ 4, 10, 16, 21, 29, 33 }, .{ 4, 11, 18, 23, 33, 37 }, .{ 4, 12, 20, 25, 37, 41 } };
const Square = struct { edge: u16, blue: bool = false, red: bool = false };
// 60 units per field exactly represents all half-bend subdivisions.
const board = blk: {
    @setEvalBranchQuota(10000);
    var b: [4][45]Square = undefined;
    for (0..4) |l| {
        const half = l + 2;
        const bend = 2 * half + 1;
        for (0..33 + 4 * l) |p| {
            var e: usize = undefined;
            if (p <= 6) e = p * 60 else if (p > 14 + 2 * bend) e = (p - 2 * bend + 10) * 60 else if (p > 6 + bend and p <= 14 + bend) e = (p + 5 - bend) * 60 else {
                const first = p <= 6 + bend;
                const at = if (first) p - 6 else p - 14 - bend;
                e = @as(usize, if (first) 360 else 1140) + (if (at <= half) at * 120 / half else 180 + (at - half - 1) * 120 / half);
            }
            b[l][p] = .{ .edge = @intCast(e) };
        }
        for (blueFields[l]) |p| b[l][p].blue = true;
        for (redFields[l]) |p| b[l][p].red = true;
    }
    break :blk b;
};
pub const Runner = packed struct(u64) {
    id: u8,
    owner: u8,
    pos: u8 = 0,
    last: u8 = 0,
    skip: u8 = 0,
    wait: u8 = 0,
    star: bool = false,
    steady: bool = false,
    out: bool = false,
    padding: u13 = 0,
    pub fn goal(r: Runner) u8 {
        return 32 + 4 * (r.id / 5);
    }
    pub fn edge(r: Runner) u16 {
        return board[r.id / 5][r.pos].edge;
    }
    fn score(r: Runner) i32 {
        return if (r.wait == 15) -2000 + @as(i32, r.edge()) else r.edge();
    }
};
pub const Event = enum { turn, order, blue, red, fall, lame, won, abandoned };
pub const Track = struct {
    rs: [6]Runner = undefined,
    n: u8 = 0,
    cursor: u8 = 0,
    round: u16 = 0,
    deck: t.Deck = t.Deck.init(.galop),
    event: Event = .turn,
    stretch: bool = false,
    waiting: u8 = 0,
    pub fn cur(s: *Track) *Runner {
        return &s.rs[s.cursor];
    }
    pub fn field(s: *const Track) []const Runner {
        return s.rs[0..s.n];
    }
    pub fn placing(s: *const Track, out: *[6]Runner) []Runner {
        var n: usize = 0;
        for (s.field()) |r| {
            if (r.out) continue;
            var i = n;
            while (i > 0 and out[i - 1].score() < r.score()) : (i -= 1) out[i] = out[i - 1];
            out[i] = r;
            n += 1;
        }
        return out[0..n];
    }
    pub fn odds(placed: []const Runner) i32 {
        if (placed.len < 2) return 0;
        return switch (placed[1].goal() - placed[1].pos) {
            1 => 20,
            2 => 10,
            3 => 5,
            4 => 4,
            5 => 3,
            6 => 2,
            else => 0,
        };
    }
    fn behind(s: *const Track, r: Runner) u8 {
        var n: u8 = 0;
        for (s.field()) |q| {
            if (!q.out and q.edge() < r.edge()) n += 1;
        }
        return n;
    }
    fn refresh(s: *Track) void {
        if (s.waiting == 0) return;
        for (s.rs[0..s.n]) |*r| {
            if (r.wait == 0) continue;
            if (s.behind(r.*) < (if (r.wait == 15) @as(u8, 1) else r.wait)) {
                s.deck.release(if (r.wait == 15) 15 else 19);
                r.wait = 0;
                s.waiting -= 1;
            }
        }
    }
    pub fn withdraw(s: *Track, p: u8) void {
        for (s.rs[0..s.n]) |*r| {
            if (r.out or r.owner != p) continue;
            if (r.steady) s.deck.release(9);
            if (r.skip > 1) s.deck.release(r.skip);
            if (r.wait != 0) {
                s.deck.release(if (r.wait == 15) 15 else 19);
                s.waiting -= 1;
            }
            r.wait = 0;
            r.out = true;
        }
        s.refresh();
    }
    pub fn next(s: *Track) void {
        if (s.event == .red or s.event == .lame or s.cur().out) {
            for (s.field()) |r| {
                if (!r.out) break;
            } else {
                s.event = .abandoned;
                return;
            }
        }
        s.forward();
    }
    // A normal landing, wait or skipped turn cannot eliminate this horse.
    // Only next() needs to check whether the field has disappeared.
    inline fn forward(s: *Track) void {
        s.cursor += 1;
        if (s.cursor == s.n) {
            s.cursor = 0;
            s.round += 1;
        }
        s.event = .turn;
    }
    inline fn land(s: *Track, steps: u8) void {
        const r = s.cur();
        r.last = @min(steps, r.goal() - r.pos);
        r.pos += r.last;
        s.refresh();
        const square = board[r.id / 5][r.pos];
        if (r.pos == r.goal()) s.event = .won else if (square.red) s.event = .red else if (square.blue and !r.steady) {
            s.event = .blue;
            s.stretch = false;
        } else s.forward();
    }
    fn printed(s: *Track) u8 {
        return t.program[s.cur().id][s.round % 12];
    }
    fn distance(s: *Track) u8 {
        return if (s.cur().steady) 4 else s.printed();
    }
    pub inline fn turn(s: *Track, ordered: bool) void {
        const r = s.cur();
        if (r.out) return s.next();
        if (!ordered and s.cursor + 1 < s.n) {
            const q = s.rs[s.cursor + 1];
            if (!q.out and q.owner == r.owner) {
                s.event = .order;
                return;
            }
        }
        if (r.wait != 0) return s.forward();
        if (r.skip != 0) {
            if (r.skip > 1) s.deck.release(r.skip);
            r.skip = 0;
            return s.forward();
        }
        if (r.pos + @max(s.distance(), s.printed()) >= r.goal()) {
            s.event = .blue;
            s.stretch = true;
        } else s.land(s.distance());
    }
    pub fn order(s: *Track, swap: bool) void {
        if (swap) std.mem.swap(Runner, s.cur(), &s.rs[s.cursor + 1]);
        s.turn(true);
    }
    fn ordinary(s: *Track) void {
        if (s.stretch) s.land(s.distance()) else s.next();
    }
    pub fn fall(s: *Track, accept: bool) void {
        if (accept and s.behind(s.cur().*) != 0) {
            s.cur().wait = 15;
            s.waiting += 1;
            s.next();
        } else {
            s.deck.release(15);
            s.ordinary();
        }
    }
    pub fn blue(s: *Track, seed: *u64) void {
        const c = s.deck.draw(seed);
        s.resolve(c);
    }
    pub fn resolve(s: *Track, c: u8) void {
        const r = s.cur();
        const line = s.stretch;
        if (c != 9 and c != 15 and !(c == 12 and !line) and !(c == 19 and !line)) s.deck.release(c);
        switch (c) {
            1, 6, 7, 17 => {
                const bonus: u8 = switch (c) {
                    1 => 2,
                    6 => 4,
                    7 => 5,
                    else => 1,
                };
                s.land(bonus + if (line) s.distance() else @as(u8, 0));
            },
            8 => if (line) s.land(@min(2, s.distance())) else s.next(),
            9 => {
                r.steady = true;
                if (line) s.land(@min(4, s.printed())) else s.next();
            },
            10, 16, 19 => {
                if (c == 19 and !line) {
                    r.wait = s.behind(r.*);
                    if (r.wait == 0) s.deck.release(19) else s.waiting += 1;
                    return s.next();
                }
                var leader = s.cursor;
                for (s.field(), 0..) |q, i| {
                    if (!q.out and (q.edge() > s.rs[leader].edge() or (q.edge() == s.rs[leader].edge() and i < leader))) leader = @intCast(i);
                }
                if (line) {
                    if (c == 19 and leader == s.cursor) return s.next();
                    return s.land(r.goal() - r.pos);
                }
                if (leader == s.cursor) return s.next();
                if (c == 10) return s.land(r.last);
                var p = r.pos;
                while (board[r.id / 5][p + 1].edge < s.rs[leader].edge()) p += 1;
                if (p == r.pos) return s.next();
                s.land(p - r.pos);
            },
            11 => s.next(),
            12 => {
                if (!line) r.skip = c;
                s.next();
            },
            15 => if (r.star) {
                s.event = .fall;
            } else s.fall(true),
            18, 20 => {
                if (c == 18 and (!line or r.star)) return s.ordinary();
                if (r.steady) s.deck.release(9);
                r.out = true;
                s.refresh();
                if (c == 20) s.event = .lame else s.next();
            },
            else => unreachable,
        }
    }
};
