const std = @import("std");

const Buffer = extern struct { bytes: [*]u8, capacity: usize, length: usize };
const Allocation = extern struct { start: [*]u8, size: usize, used: usize };
const allocator = std.heap.wasm_allocator;
extern "env" fn panic(ptr: [*]const u8, length: usize) noreturn;
extern fn roc_handle(source: Buffer, mode: u32) Buffer;

fn header(ptr: [*]u8) *Allocation {
    return @ptrFromInt(@intFromPtr(ptr) - @sizeOf(Allocation));
}

export fn roc_alloc(length: usize, alignment: usize) [*]u8 {
    const align_to = @max(@alignOf(Allocation), alignment);
    const storage = allocator.alloc(u8, length + align_to + @sizeOf(Allocation)) catch @trap();
    const address = std.mem.alignForward(usize, @intFromPtr(storage.ptr) + @sizeOf(Allocation), align_to);
    const ptr: [*]u8 = @ptrFromInt(address);
    header(ptr).* = .{ .start = storage.ptr, .size = storage.len, .used = length };
    return ptr;
}

export fn roc_dealloc(ptr: [*]u8, _: usize) void {
    const h = header(ptr).*;
    allocator.free(h.start[0..h.size]);
}

export fn roc_realloc(ptr: [*]u8, length: usize, alignment: usize) [*]u8 {
    const fresh = roc_alloc(length, alignment);
    const copied = @min(header(ptr).used, length);
    @memcpy(fresh[0..copied], ptr[0..copied]);
    roc_dealloc(ptr, alignment);
    return fresh;
}

export fn roc_crashed(ptr: [*]const u8, len: usize) noreturn {
    panic(ptr, len);
}
export fn roc_expect_failed(ptr: [*]const u8, len: usize) noreturn {
    panic(ptr, len);
}
export fn roc_dbg(_: [*]const u8, _: usize) void {}

var input: ?[]u8 = null;
var output: Buffer = undefined;

export fn input_alloc(length: usize) [*]u8 {
    // Read-only Roc buffer: a zero refcount directly before its first byte.
    if (input != null or length > 16 * 1024 * 1024) @trap();
    const raw = roc_alloc(length + @sizeOf(usize), @alignOf(usize));
    @memset(raw[0..@sizeOf(usize)], 0);
    input = raw[@sizeOf(usize)..][0..length];
    return input.?.ptr;
}

export fn evaluate(mode: u32, length: usize) [*]const u8 {
    const s = input orelse @trap();
    if (s.len != length) @trap();
    output = roc_handle(.{ .bytes = s.ptr, .capacity = s.len << 1, .length = s.len }, mode);
    if (output.length >> 31 == 1) return @ptrCast(&output);
    return output.bytes;
}

export fn result_len() usize {
    if (output.length >> 31 == 1) return (output.length >> 24) & 127;
    return output.length;
}
