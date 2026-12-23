//! Shared streaming adapter for the pinned zregex API. Offsets/captures stay
//! borrowed in byte units; z-voca's replacement syntax is emitted directly.
const std = @import("std");
const engine = @import("zregex");
const Allocator = std.mem.Allocator;

pub fn matches(allocator: Allocator, str: []const u8, pattern: []const u8) !bool {
    var re = engine.Regex.compile(allocator, pattern) catch |err| {
        if (err == error.OutOfMemory) return err;
        return false;
    };
    defer re.deinit();
    const match = re.find(str) catch |err| {
        if (err == error.OutOfMemory) return err;
        return false;
    };
    if (match) |m| {
        defer m.deinit();
        return true;
    }
    return false;
}

fn appendReplacement(out: *std.ArrayList(u8), allocator: Allocator, replacement: []const u8, str: []const u8, start: usize, end: usize, slots: []const ?usize) !void {
    var i: usize = 0;
    while (i < replacement.len) {
        if (replacement[i] == '$' and i + 1 < replacement.len) {
            const next = replacement[i + 1];
            if (next == '$') {
                try out.append(allocator, '$');
                i += 2;
                continue;
            }
            if (next == '&' or next == '0') {
                try out.appendSlice(allocator, str[start..end]);
                i += 2;
                continue;
            }
            if (next >= '1' and next <= '9') {
                const group: usize = next - '0';
                if (group * 2 + 1 < slots.len) {
                    if (slots[group * 2]) |from| {
                        if (slots[group * 2 + 1]) |to| try out.appendSlice(allocator, str[from..to]);
                    }
                }
                // The legacy adapter exposes 15 nullable group entries; missing
                // groups therefore expand to empty, including out-of-range $n.
                i += 2;
                continue;
            }
        }
        try out.append(allocator, replacement[i]);
        i += 1;
    }
}

pub fn replace(allocator: Allocator, str: []const u8, pattern: []const u8, replacement: []const u8, all: bool, expand: bool) ![]u8 {
    var re = engine.Regex.compile(allocator, pattern) catch |err| {
        if (err == error.OutOfMemory) return err;
        if (expand) return allocator.dupe(u8, str);
        // Preserve z-string's literal fallback for invalid regex patterns.
        return replaceLiteral(allocator, str, pattern, replacement, all);
    };
    defer re.deinit();
    var scratch = engine.Scratch.init(allocator);
    defer scratch.deinit();
    var stack_slots: [64]?usize = undefined;
    const count = re.slotCount();
    const heap_slots = if (count > stack_slots.len) try allocator.alloc(?usize, count) else null;
    defer if (heap_slots) |slots| allocator.free(slots);
    var slots: engine.MatchSlots = .{ .slots = heap_slots orelse stack_slots[0..count] };
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    try out.ensureTotalCapacity(allocator, str.len);
    var last_end: usize = 0;
    if (all) {
        var iter = re.iterator(.{ .wtf8 = str }, &scratch, &slots, re.limits);
        while (iter.next() catch |err| {
            if (err == error.OutOfMemory) return err;
            return allocator.dupe(u8, str);
        }) |m| {
            try out.appendSlice(allocator, str[last_end..m.start]);
            if (expand) try appendReplacement(&out, allocator, replacement, str, m.start, m.end, m.slots) else try out.appendSlice(allocator, replacement);
            last_end = m.end;
        }
    } else {
        const found = re.execAt(.{ .wtf8 = str }, 0, &scratch, &slots, re.limits) catch |err| {
            if (err == error.OutOfMemory) return err;
            return allocator.dupe(u8, str);
        };
        if (found) {
            const start = slots.slots[0].?;
            const end = slots.slots[1].?;
            try out.appendSlice(allocator, str[0..start]);
            if (expand) try appendReplacement(&out, allocator, replacement, str, start, end, slots.slots) else try out.appendSlice(allocator, replacement);
            last_end = end;
        }
    }
    try out.appendSlice(allocator, str[last_end..]);
    return out.toOwnedSlice(allocator);
}

fn replaceLiteral(allocator: Allocator, str: []const u8, pattern: []const u8, replacement: []const u8, all: bool) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, str, pos, pattern)) |start| {
        try out.appendSlice(allocator, str[pos..start]);
        try out.appendSlice(allocator, replacement);
        pos = start + pattern.len;
        if (!all or pattern.len == 0) break;
    }
    try out.appendSlice(allocator, str[pos..]);
    return out.toOwnedSlice(allocator);
}

/// Count the same nonempty fragments as splitRegex without allocating them.
pub fn countWords(allocator: Allocator, str: []const u8, pattern: []const u8) !usize {
    var re = engine.Regex.compile(allocator, pattern) catch |err| {
        if (err == error.OutOfMemory) return err;
        return @intFromBool(str.len != 0);
    };
    defer re.deinit();
    var scratch = engine.Scratch.init(allocator);
    defer scratch.deinit();
    var stack_slots: [64]?usize = undefined;
    const n = re.slotCount();
    const heap_slots = if (n > stack_slots.len) try allocator.alloc(?usize, n) else null;
    defer if (heap_slots) |heap| allocator.free(heap);
    var slots: engine.MatchSlots = .{ .slots = heap_slots orelse stack_slots[0..n] };
    var iter = re.iterator(.{ .wtf8 = str }, &scratch, &slots, re.limits);
    var result: usize = 0;
    var last_end: usize = 0;
    while (iter.next() catch |err| {
        if (err == error.OutOfMemory) return err;
        return @intFromBool(str.len != 0);
    }) |m| {
        result += @intFromBool(m.start > last_end);
        last_end = m.end;
    }
    return result + @intFromBool(last_end < str.len);
}

/// Regex-separated nonempty owned words, without materializing matches first.
pub fn words(allocator: Allocator, str: []const u8, pattern: []const u8) ![][]u8 {
    var out: std.ArrayList([]u8) = .empty;
    errdefer {
        for (out.items) |part| allocator.free(part);
        out.deinit(allocator);
    }
    var re = engine.Regex.compile(allocator, pattern) catch |err| {
        if (err == error.OutOfMemory) return err;
        try appendWord(&out, allocator, str);
        return out.toOwnedSlice(allocator);
    };
    defer re.deinit();
    var scratch = engine.Scratch.init(allocator);
    defer scratch.deinit();
    var stack_slots: [64]?usize = undefined;
    const n = re.slotCount();
    const heap_slots = if (n > stack_slots.len) try allocator.alloc(?usize, n) else null;
    defer if (heap_slots) |heap| allocator.free(heap);
    var slots: engine.MatchSlots = .{ .slots = heap_slots orelse stack_slots[0..n] };
    var iter = re.iterator(.{ .wtf8 = str }, &scratch, &slots, re.limits);
    var last_end: usize = 0;
    while (iter.next() catch |err| {
        if (err == error.OutOfMemory) return err;
        for (out.items) |part| allocator.free(part);
        out.clearRetainingCapacity();
        try appendWord(&out, allocator, str);
        return out.toOwnedSlice(allocator);
    }) |m| {
        try appendWord(&out, allocator, str[last_end..m.start]);
        last_end = m.end;
    }
    try appendWord(&out, allocator, str[last_end..]);
    return out.toOwnedSlice(allocator);
}

fn appendWord(out: *std.ArrayList([]u8), allocator: Allocator, word: []const u8) !void {
    if (word.len == 0) return;
    const owned = try allocator.dupe(u8, word);
    errdefer allocator.free(owned);
    try out.append(allocator, owned);
}

test "streaming regex - literal replacement differential including zero width" {
    const a = std.testing.allocator;
    const zstring = @import("zstring");
    const inputs = [_][]const u8{ "", "aaa aba", "a😀éb", "a\x80b", "[abc", "\n<b>text</b>" };
    const patterns = [_][]const u8{ "a", "[a-z]+", "(?=a)", "^", "$", "a*", "(?<=a)b", "(", "[", "<[^>]*>" };
    for (inputs) |str| for (patterns) |pattern| for ([_]bool{ false, true }) |all| {
        const old = if (all) try zstring.ZString.init(str).replaceAllRegex(a, pattern, "X") else try zstring.ZString.init(str).replaceRegex(a, pattern, "X");
        defer a.free(old);
        const new = try replace(a, str, pattern, "X", all, false);
        defer a.free(new);
        try std.testing.expectEqualStrings(old, new);
    };
}

test "streaming regex - captures optional groups dollars and exact offsets" {
    const a = std.testing.allocator;
    const cases = [_]struct { str: []const u8, pat: []const u8, repl: []const u8, all: bool, want: []const u8 }{
        .{ .str = "a😀a", .pat = "(a)", .repl = "$1!", .all = true, .want = "a!😀a!" },
        .{ .str = "aaa", .pat = "(?<=a)(a)", .repl = "$1!", .all = true, .want = "aa!a!" },
        .{ .str = "b", .pat = "(a)?b", .repl = "[$1][$9]$$:$0:$&", .all = false, .want = "[][]$:b:b" },
        .{ .str = "aba", .pat = "(?=a)", .repl = "$0!", .all = true, .want = "!ab!a" },
        .{ .str = "", .pat = "^", .repl = "$$", .all = false, .want = "$" },
        .{ .str = "aaa", .pat = "(", .repl = "$1", .all = true, .want = "aaa" },
    };
    for (cases) |c| {
        const out = try replace(a, c.str, c.pat, c.repl, c.all, true);
        defer a.free(out);
        try std.testing.expectEqualStrings(c.want, out);
    }
    var pattern: std.ArrayList(u8) = .empty;
    defer pattern.deinit(a);
    for (0..36) |_| try pattern.appendSlice(a, "(a)");
    const input: [36]u8 = @splat('a');
    const out = try replace(a, &input, pattern.items, "$9", true, true);
    defer a.free(out);
    try std.testing.expectEqualStrings("a", out);
}

test "streaming words and countWords - differential separator patterns" {
    const a = std.testing.allocator;
    const zstring = @import("zstring");

    // On valid UTF-8 with non-capturing patterns, words/countWords agree with
    // zstring.splitRegex (filtering empty fragments). Note that zstring.splitRegex
    // uses CompiledRegex.split (ECMA-262), which rejects invalid UTF-8 via
    // PreparedSubject and emits capturing groups into the result array.
    for ([_][]const u8{ "", " a  b ", "a😀éb", "a,b,c" }) |str|
        for ([_][]const u8{ "\\s+", ",", "(?=a)", "(" }) |pattern| {
            const old = try zstring.ZString.init(str).splitRegex(a, pattern, null);
            defer zstring.split.freeSplitResult(a, old);
            const new = try words(a, str, pattern);
            defer @import("util.zig").freeWords(a, new);
            var expected_count: usize = 0;
            for (old) |part| {
                if (part.len == 0) continue;
                try std.testing.expectEqualStrings(part, new[expected_count]);
                expected_count += 1;
            }
            try std.testing.expectEqual(expected_count, new.len);
            try std.testing.expectEqual(expected_count, try countWords(a, str, pattern));
        };

    // Invalid UTF-8, capturing separator groups, and nullable patterns: words and
    // countWords remain mutually consistent and never drop/corrupt raw bytes.
    for ([_][]const u8{ "", " a  b ", "a😀éb", "a\x80b", "a,b,c" }) |str|
        for ([_][]const u8{ "\\s+", ",", "(?=a)", "a*", "(", "(,)" }) |pattern| {
            const new = try words(a, str, pattern);
            defer @import("util.zig").freeWords(a, new);
            try std.testing.expectEqual(new.len, try countWords(a, str, pattern));
        };

    // Explicit checks for capturing separator and invalid UTF-8
    const cap_words = try words(a, "a,b,c", "(,)");
    defer @import("util.zig").freeWords(a, cap_words);
    try std.testing.expectEqual(@as(usize, 3), cap_words.len);
    try std.testing.expectEqualStrings("a", cap_words[0]);
    try std.testing.expectEqualStrings("b", cap_words[1]);
    try std.testing.expectEqualStrings("c", cap_words[2]);

    const invalid_words_star = try words(a, "a\x80b", "a*");
    defer @import("util.zig").freeWords(a, invalid_words_star);
    try std.testing.expectEqual(@as(usize, 2), invalid_words_star.len);
    try std.testing.expectEqualStrings("\x80", invalid_words_star[0]);
    try std.testing.expectEqualStrings("b", invalid_words_star[1]);

    const invalid_words_plus = try words(a, "a\x80b", "a+");
    defer @import("util.zig").freeWords(a, invalid_words_plus);
    try std.testing.expectEqual(@as(usize, 1), invalid_words_plus.len);
    try std.testing.expectEqualStrings("\x80b", invalid_words_plus[0]);
}

fn allocationRegex(a: Allocator, operation: u8) !void {
    switch (operation) {
        0 => {
            const out = try replace(a, "a😀ab", "(a)(b)?", "$2$1!", true, true);
            defer a.free(out);
        },
        1 => {
            const out = try replace(a, "ab", "(a)", "$1!", false, true);
            defer a.free(out);
        },
        2 => {
            const out = try words(a, " a b c ", "\\s+");
            defer @import("util.zig").freeWords(a, out);
        },
        3 => {
            _ = try countWords(a, " a b c ", "\\s+");
        },
        else => {
            _ = try matches(a, "ab", "(a)");
        },
    }
}

test "streaming regex - every allocation failure cleans up" {
    // Resizing depends on allocator address reuse. As in zregex's own failure
    // tests, disable it so every failure index names the same allocation.
    var backing = std.testing.FailingAllocator.init(std.testing.allocator, .{ .resize_fail_index = 0 });
    for (0..5) |operation| {
        std.testing.checkAllAllocationFailures(backing.allocator(), allocationRegex, .{@as(u8, @intCast(operation))}) catch |err| {
            std.debug.print("allocation test operation {d}: {t}\n", .{ operation, err });
            return err;
        };
    }
}
