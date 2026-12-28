// TrainingPlay.next skips menus with only one option. Management uses
// two consecutive menus, and the red permission and its trade are separate.
const e = @import("game.zig");
const Game = e.Game;
const Menu = e.Menu;

pub fn nested(g: *const Game) bool {
    return g.phase == .card and (g.card == 10 or g.card == 25 or g.card == 29);
}
pub fn menu(g: *const Game, buf: *Menu) []u16 {
    buf[0] = 0;
    if (g.phase == .manage) {
        const choices = g.w.legal(g.actor, 15 ^ g.used, 0, false);
        for (choices.slice(), 1..) |a, i| buf[i] = a;
        return buf[0 .. 1 + choices.n];
    }
    if (!nested(g)) return g.legal(buf);
    const flags: u8 = switch (g.card) {
        10 => 15,
        25 => if (g.w.ps[g.actor].row < 12) 1 else 0,
        else => 8,
    };
    const choices = g.w.legal(g.actor, flags, g.live, false);
    if (!g.special) {
        buf[1] = 1;
        return buf[0..if (choices.n > 0) @as(usize, 2) else 1];
    }
    for (choices.slice(), 0..) |a, i| buf[i] = a;
    return buf[0..choices.n];
}
pub fn apply(g: *Game, a: u16) void {
    if (g.phase == .manage and g.used == 0 and a != 0) {
        g.w.act(g.actor, @intCast(a));
        g.used = e.m.category(@intCast(a));
    } else if (nested(g) and !g.special and a != 0) {
        g.special = true;
    } else g.apply(a);
}

// Return the number of answers consumed. A short count means unexpected
// end of game or an illegal index. Never continue from a rejected answer.
pub fn reach(g: *Game, answers: [*]const u16, count: usize) usize {
    var i: usize = 0;
    var buf: Menu = undefined;
    while (!g.terminal()) {
        const choices = menu(g, &buf);
        if (choices.len == 1) {
            apply(g, choices[0]);
        } else {
            if (i == count or answers[i] >= choices.len) break;
            apply(g, choices[answers[i]]);
            i += 1;
        }
    }
    return i;
}

// Translate one canonical native action to at most two physical answers.
// Native plans remove duplicate successor states, while the trainer keeps
// each physical share and star card as a separate slot.
pub fn translate(root: *const Game, a: u16, answers: *[2]u16) usize {
    const std = @import("std");
    var buf: Menu = undefined;
    if (std.mem.indexOfScalar(u16, root.legal(&buf), a) == null) return 3;
    var g = root.*;
    var n: usize = 0;
    const split = g.phase == .manage and g.used == 0;
    const trade = nested(&g) and !g.special;
    const sequence = if (trade) [2]u16{ @intFromBool(a != 0), a } else [2]u16{ a & 255, a >> 8 };
    const parts: usize = if (a != 0 and (split or trade)) 2 else 1;
    for (sequence[0..parts]) |part| {
        const code = if (split or trade) part else a;
        const choices = menu(&g, &buf);
        const j = std.mem.indexOfScalar(u16, choices, code) orelse return 3;
        if (choices.len > 1) {
            answers[n] = @intCast(j);
            n += 1;
        }
        apply(&g, code);
    }
    return n;
}
