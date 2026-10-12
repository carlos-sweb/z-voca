const std = @import("std");
const v = @import("z_voca");
const A = std.mem.Allocator;
const Op = enum { camelCase, capitalize, decapitalize, kebabCase, lowerCase, snakeCase, swapCase, titleCase, upperCase, charAt, first, last, codePointAt, slice, substr, substring, truncate, prune, graphemeAt, indexOf, lastIndexOf, search, count, countSubstrings, countWords, countWhere, countGraphemes, isAlpha, isAlphaDigit, isBlank, isDigit, isEmpty, isLowerCase, isUpperCase, isNumeric, isString, matches, endsWith, includes, startsWith, escapeHtml, escapeRegExp, unescapeHtml, stripBom, stripTags, chars, codePoints, split, words, graphemes, insert, splice, reverse, repeat, pad, padLeft, padRight, replace, replaceAll, trim, trimLeft, trimRight, latinise, slugify, tr, wordWrap, reverseGrapheme, sprintf, vprintf, version, lastN, replaceCaptures, replaceAllCaptures, wordsCustom, splitChars };
fn predicate(s: []const u8) bool {
    return s[0] == 'a';
}
fn consumeString(a: A, s: []const u8) usize {
    defer a.free(s);
    return s.len + (if (s.len > 0) @as(usize, s[0]) + s[s.len - 1] else 0);
}
fn consumeWords(a: A, ss: [][]u8) usize {
    defer v.freeWords(a, ss);
    var x: usize = ss.len;
    for (ss) |s| {
        x +%= s.len;
        if (s.len > 0) x +%= s[0];
    }
    return x;
}
noinline fn invoke(op: Op, a: A, s: []const u8) !usize {
    switch (op) {
        .camelCase => {
            return consumeString(a, try v.camelCase(a, s));
        },
        .capitalize => {
            return consumeString(a, try v.capitalize(a, s, true));
        },
        .decapitalize => {
            return consumeString(a, try v.decapitalize(a, s));
        },
        .kebabCase => {
            return consumeString(a, try v.kebabCase(a, s));
        },
        .lowerCase => {
            return consumeString(a, try v.lowerCase(a, s));
        },
        .snakeCase => {
            return consumeString(a, try v.snakeCase(a, s));
        },
        .swapCase => {
            return consumeString(a, try v.swapCase(a, s));
        },
        .titleCase => {
            return consumeString(a, try v.titleCase(a, s, null));
        },
        .upperCase => {
            return consumeString(a, try v.upperCase(a, s));
        },
        .charAt => {
            return consumeString(a, try v.charAt(a, s, 0));
        },
        .first => {
            return consumeString(a, try v.first(a, s, null));
        },
        .last => {
            return consumeString(a, try v.last(a, s, null));
        },
        .codePointAt => {
            return v.codePointAt(s, 0) orelse 0;
        },
        .slice => {
            return consumeString(a, try v.slice(a, s, 0, 8));
        },
        .substr => {
            return consumeString(a, try v.substr(a, s, 0, 8));
        },
        .substring => {
            return consumeString(a, try v.substring(a, s, 0, 8));
        },
        .truncate => {
            return consumeString(a, try v.truncate(a, s, 32, null));
        },
        .prune => {
            return consumeString(a, try v.prune(a, s, 32, null));
        },
        .graphemeAt => {
            return consumeString(a, try v.graphemeAt(a, s, 0));
        },
        .indexOf => {
            return @bitCast(v.indexOf(s, "a", null));
        },
        .lastIndexOf => {
            return @bitCast(v.lastIndexOf(s, "a", null));
        },
        .search => {
            return @bitCast(try v.search(a, s, "[a-z]+"));
        },
        .count => {
            return v.count(s);
        },
        .countSubstrings => {
            return v.countSubstrings(s, "a");
        },
        .countWords => {
            return try v.countWords(a, s, null);
        },
        .countWhere => {
            return v.countWhere(s, predicate);
        },
        .countGraphemes => {
            return v.countGraphemes(s);
        },
        .isAlpha => {
            return @intFromBool(v.isAlpha(s));
        },
        .isAlphaDigit => {
            return @intFromBool(v.isAlphaDigit(s));
        },
        .isBlank => {
            return @intFromBool(v.isBlank(s));
        },
        .isDigit => {
            return @intFromBool(v.isDigit(s));
        },
        .isEmpty => {
            return @intFromBool(v.isEmpty(s));
        },
        .isLowerCase => {
            return @intFromBool(v.isLowerCase(s));
        },
        .isUpperCase => {
            return @intFromBool(v.isUpperCase(s));
        },
        .isNumeric => {
            return @intFromBool(v.isNumeric(s));
        },
        .isString => {
            return @intFromBool(v.isString(s));
        },
        .matches => {
            return @intFromBool(try v.matches(a, s, "[a-z]+"));
        },
        .endsWith => {
            return @intFromBool(v.endsWith(s, " ", null));
        },
        .includes => {
            return @intFromBool(v.includes(s, "a", null));
        },
        .startsWith => {
            return @intFromBool(v.startsWith(s, "a", null));
        },
        .escapeHtml => {
            return consumeString(a, try v.escapeHtml(a, s));
        },
        .escapeRegExp => {
            return consumeString(a, try v.escapeRegExp(a, s));
        },
        .unescapeHtml => {
            return consumeString(a, try v.unescapeHtml(a, s));
        },
        .stripBom => {
            return consumeString(a, try v.stripBom(a, s));
        },
        .stripTags => {
            return consumeString(a, try v.stripTags(a, s, null));
        },
        .chars => {
            return consumeWords(a, try v.chars(a, s));
        },
        .codePoints => {
            const out = try v.codePoints(a, s);
            defer a.free(out);
            return out.len + (if (out.len > 0) @as(usize, out[0]) else 0);
        },
        .split => {
            return consumeWords(a, try v.split(a, s, " ", null));
        },
        .words => {
            return consumeWords(a, try v.words(a, s, null));
        },
        .graphemes => {
            return consumeWords(a, try v.graphemes(a, s));
        },
        .insert => {
            return consumeString(a, try v.insert(a, s, "Z", s.len / 2));
        },
        .splice => {
            return consumeString(a, try v.splice(a, s, 0, 1, "Z"));
        },
        .reverse => {
            return consumeString(a, try v.reverse(a, s));
        },
        .repeat => {
            return consumeString(a, try v.repeat(a, s, 2));
        },
        .pad => {
            return consumeString(a, try v.pad(a, s, s.len + 16, null));
        },
        .padLeft => {
            return consumeString(a, try v.padLeft(a, s, s.len + 16, null));
        },
        .padRight => {
            return consumeString(a, try v.padRight(a, s, s.len + 16, null));
        },
        .replace => {
            return consumeString(a, try v.replace(a, s, "[a-z]+", "X"));
        },
        .replaceAll => {
            return consumeString(a, try v.replaceAll(a, s, "[a-z]+", "X"));
        },
        .trim => {
            return consumeString(a, try v.trim(a, s));
        },
        .trimLeft => {
            return consumeString(a, try v.trimLeft(a, s));
        },
        .trimRight => {
            return consumeString(a, try v.trimRight(a, s));
        },
        .latinise => {
            return consumeString(a, try v.latinise(a, s));
        },
        .slugify => {
            return consumeString(a, try v.slugify(a, s));
        },
        .tr => {
            return consumeString(a, try v.tr(a, s, "abc", "XYZ"));
        },
        .wordWrap => {
            return consumeString(a, try v.wordWrap(a, s, 75, null, null));
        },
        .reverseGrapheme => {
            return consumeString(a, try v.reverseGrapheme(a, s));
        },
        .sprintf => {
            return consumeString(a, try v.sprintf(a, "%s %d %.2f", .{ s, @as(i64, 42), @as(f64, 1.25) }));
        },
        .vprintf => {
            return consumeString(a, try v.vprintf(a, "%s %d %.2f", .{ s, @as(i64, 42), @as(f64, 1.25) }));
        },
        .version => {
            return v.version.len;
        },
        .lastN => {
            return consumeString(a, try v.last(a, s, 8));
        },
        .replaceCaptures => {
            return consumeString(a, try v.replace(a, s, "([a-z]+)", "$1!"));
        },
        .replaceAllCaptures => {
            return consumeString(a, try v.replaceAll(a, s, "(a)", "$1!"));
        },
        .wordsCustom => {
            return consumeWords(a, try v.words(a, s, "\\s+"));
        },
        .splitChars => {
            return consumeWords(a, try v.split(a, s, "", null));
        },
    }
}
const Counter = struct {
    backing: A = std.heap.smp_allocator,
    allocs: usize = 0,
    requested: usize = 0,
    growth: usize = 0,
    live: usize = 0,
    peak: usize = 0,
    fn self(p: *anyopaque) *Counter {
        return @ptrCast(@alignCast(p));
    }
    fn allocator(c: *Counter) A {
        return .{ .ptr = c, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }
    fn alloc(p: *anyopaque, n: usize, al: std.mem.Alignment, ra: usize) ?[*]u8 {
        const c = self(p);
        const ptr = c.backing.rawAlloc(n, al, ra) orelse return null;
        c.allocs += 1;
        c.requested += n;
        c.live += n;
        c.peak = @max(c.peak, c.live);
        return ptr;
    }
    fn adjust(c: *Counter, old: usize, n: usize) void {
        c.live = c.live - old + n;
        c.peak = @max(c.peak, c.live);
    }
    fn resize(p: *anyopaque, m: []u8, al: std.mem.Alignment, n: usize, ra: usize) bool {
        const c = self(p);
        c.growth += 1;
        if (!c.backing.rawResize(m, al, n, ra)) return false;
        c.adjust(m.len, n);
        return true;
    }
    fn remap(p: *anyopaque, m: []u8, al: std.mem.Alignment, n: usize, ra: usize) ?[*]u8 {
        const c = self(p);
        c.growth += 1;
        const ptr = c.backing.rawRemap(m, al, n, ra) orelse return null;
        c.adjust(m.len, n);
        return ptr;
    }
    fn free(p: *anyopaque, m: []u8, al: std.mem.Alignment, ra: usize) void {
        const c = self(p);
        c.live -= m.len;
        c.backing.rawFree(m, al, ra);
    }
};
fn timed(io: std.Io, op: Op, s: []const u8, reps: usize) !u64 {
    const begin = std.Io.Clock.awake.now(io);
    var sum: usize = 0;
    for (0..reps) |_| sum +%= try invoke(op, std.heap.smp_allocator, s);
    std.mem.doNotOptimizeAway(sum);
    return @intCast(begin.durationTo(std.Io.Clock.awake.now(io)).nanoseconds);
}
pub fn main(init: std.process.Init) !void {
    std.debug.print("function,fixture,bytes,ns_per_call,alloc_calls,requested_bytes,peak_live_bytes,resize_remap_attempts,repetitions\n", .{});
    const fixtures = [_][]const u8{ "aBirdXMLHttp cat dog 123 <b>&amp;</b> ", "aCafé😀 man\u{0303}ana <b>日本</b> ", "aaaaaaaaaaaaaaaa" };
    for (fixtures, 0..) |pattern, fixture| {
        for ([_]usize{ 64, 1024, 8192 }) |target| {
            const s = try std.heap.smp_allocator.alloc(u8, (target / pattern.len + 1) * pattern.len);
            defer std.heap.smp_allocator.free(s);
            for (0..s.len / pattern.len) |i| @memcpy(s[i * pattern.len ..][0..pattern.len], pattern);
            for (std.enums.values(Op)) |op| {
                var c: Counter = .{};
                std.mem.doNotOptimizeAway(try invoke(op, c.allocator(), s));
                if (c.live != 0) return error.LeakedMemory;
                const warm = @max(try timed(init.io, op, s, 1), 1);
                const reps: usize = @intCast(@min(128, @max(1, 1_000_000 / warm)));
                var samples: [5]u64 = undefined;
                for (&samples) |*sample| sample.* = try timed(init.io, op, s, reps);
                std.mem.sort(u64, &samples, {}, std.sort.asc(u64));
                std.debug.print("{s},{s},{d},{d},{d},{d},{d},{d},{d}\n", .{ @tagName(op), ([_][]const u8{ "ascii", "unicode", "dense" })[fixture], s.len, samples[2] / reps, c.allocs, c.requested, c.peak, c.growth, reps });
            }
        }
    }
}
