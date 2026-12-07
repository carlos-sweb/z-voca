//! String counting functions, emulating voca.js's "Count" chapter.
//! https://vocajs.com/#Count
//!
//! Wraps z-string's utf16, search, and ZString modules to provide:
//! - count: number of characters (UTF-16 code units, matching JS String.length)
//! - countSubstrings: count non-overlapping occurrences of a substring
//! - countWords: count words by regex separator pattern
//! - countWhere: count codepoints satisfying a predicate

const std = @import("std");
const Allocator = std.mem.Allocator;
const zstring = @import("zstring");
const util = @import("util.zig");

/// Returns the number of characters in the string.
/// Uses UTF-16 code unit count (matching JavaScript's String.length).
/// Wraps zstring.utf16.lengthUtf16.
pub fn count(str: []const u8) usize {
    return zstring.utf16.lengthUtf16(str);
}

/// Counts the number of non-overlapping occurrences of `substring` in `str`.
/// Valid UTF-8 uses a monotonic byte cursor. Invalid input retains z-string
/// indexing semantics through the compatibility path.
pub fn countSubstrings(str: []const u8, substring: []const u8) usize {
    if (substring.len == 0) return 0;

    if (std.unicode.utf8ValidateSlice(str) and std.unicode.utf8ValidateSlice(substring)) {
        var result: usize = 0;
        var pos: usize = 0;
        while (std.mem.indexOfPos(u8, str, pos, substring)) |idx| {
            result += 1;
            pos = idx + substring.len;
        }
        return result;
    }

    var result: usize = 0;
    const sub_utf16_len = zstring.utf16.lengthUtf16(substring);
    var pos: isize = 0;

    while (true) {
        const idx = zstring.search.indexOf(str, substring, pos);
        if (idx < 0) break;
        result += 1;
        pos = idx + @as(isize, @intCast(sub_utf16_len));
    }

    return result;
}

/// Counts the number of words in the string.
/// If `pattern` is null, uses default whitespace separator `\s+`.
/// Streams the same regex separator matches and counts nonempty intervals.
/// Errors: `OutOfMemory` if allocation fails.
pub fn countWords(allocator: Allocator, str: []const u8, pattern: ?[]const u8) !usize {
    return @import("regex_util.zig").countWords(allocator, str, pattern orelse "\\s+");
}

/// Counts characters (UTF-8 codepoints) that satisfy the given predicate.
/// Iterates through UTF-8 codepoints, calling predicate on each as a UTF-8 byte slice.
/// Invalid UTF-8 bytes are skipped (predicate is not called on them).
pub fn countWhere(str: []const u8, predicate: *const fn ([]const u8) bool) usize {
    var result: usize = 0;
    var i: usize = 0;

    while (util.nextCodepoint(str, &i)) |cp| {
        if (!cp.valid) continue;
        if (predicate(cp.bytes)) result += 1;
    }

    return result;
}

/// Context-aware, fallible variant of `countWhere`. Iterates valid UTF-8
/// codepoints in `str` (skipping invalid UTF-8 bytes identically to
/// `countWhere`) and invokes `predicate(ctx, cp_bytes)`.
pub fn countWhereWithCtx(
    str: []const u8,
    ctx: anytype,
    comptime predicate: fn (@TypeOf(ctx), []const u8) anyerror!bool,
) anyerror!usize {
    var result: usize = 0;
    var i: usize = 0;

    while (util.nextCodepoint(str, &i)) |cp| {
        if (!cp.valid) continue;
        if (try predicate(ctx, cp.bytes)) result += 1;
    }

    return result;
}

/// Counts the number of graphemes (base characters plus any following
/// combining marks) in `str`. Mirrors voca's `countGraphemes`.
pub fn countGraphemes(str: []const u8) usize {
    return util.graphemeCount(str);
}

// ============================================================================
// Tests
// ============================================================================

// ---------------------------------------------------------------------------
// count
// ---------------------------------------------------------------------------

test "count - voca.js example: 'rain'" {
    // v.count('rain') → 4
    try std.testing.expectEqual(@as(usize, 4), count("rain"));
}

test "count - empty string" {
    try std.testing.expectEqual(@as(usize, 0), count(""));
}

test "count - single character" {
    try std.testing.expectEqual(@as(usize, 1), count("a"));
}

test "count - emoji (surrogate pair in UTF-16)" {
    // 😀 is above BMP → 2 UTF-16 code units
    try std.testing.expectEqual(@as(usize, 2), count("😀"));
}

test "count - multiple emoji" {
    // 😀😃 → 2 + 2 = 4 UTF-16 code units
    try std.testing.expectEqual(@as(usize, 4), count("😀😃"));
}

test "count - Unicode BMP characters" {
    // café → c(1) + a(1) + f(1) + é(1) = 4 UTF-16 code units
    try std.testing.expectEqual(@as(usize, 4), count("café"));
}

test "count - CJK characters" {
    // 你好 → 2 BMP characters = 2 UTF-16 code units
    try std.testing.expectEqual(@as(usize, 2), count("你好"));
}

test "count - mixed ASCII and emoji" {
    // hello😀 → 5 + 2 = 7 UTF-16 code units
    try std.testing.expectEqual(@as(usize, 7), count("hello😀"));
}

// ---------------------------------------------------------------------------
// countSubstrings
// ---------------------------------------------------------------------------

test "countSubstrings - voca.js example" {
    // v.countSubstrings('bad boys, bad boys whatcha gonna do?', 'boys') → 2
    try std.testing.expectEqual(
        @as(usize, 2),
        countSubstrings("bad boys, bad boys whatcha gonna do?", "boys"),
    );
}

test "countSubstrings - not found" {
    try std.testing.expectEqual(@as(usize, 0), countSubstrings("hello", "xyz"));
}

test "countSubstrings - empty string" {
    try std.testing.expectEqual(@as(usize, 0), countSubstrings("", "hello"));
}

test "countSubstrings - empty substring" {
    try std.testing.expectEqual(@as(usize, 0), countSubstrings("hello", ""));
}

test "countSubstrings - single occurrence" {
    try std.testing.expectEqual(@as(usize, 1), countSubstrings("hello world", "world"));
}

test "countSubstrings - overlapping potential" {
    // "aaa" with "aa" → non-overlapping: 1 (finds at 0, next search from 2, no more)
    try std.testing.expectEqual(@as(usize, 1), countSubstrings("aaa", "aa"));
}

test "countSubstrings - multiple occurrences" {
    try std.testing.expectEqual(@as(usize, 3), countSubstrings("abcabcabc", "abc"));
}

test "countSubstrings - emoji substring" {
    // 3 occurrences: leading, middle, trailing 😀 (matches voca.js split-based count)
    try std.testing.expectEqual(@as(usize, 3), countSubstrings("😀hello😀world😀", "😀"));
}

test "countSubstrings - Unicode BMP substring" {
    try std.testing.expectEqual(@as(usize, 2), countSubstrings("café au café", "café"));
}

// ---------------------------------------------------------------------------
// countWords
// ---------------------------------------------------------------------------

test "countWords - voca.js example" {
    const allocator = std.testing.allocator;
    // v.countWords('gravity can cross dimensions') → 4
    try std.testing.expectEqual(@as(usize, 4), try countWords(allocator, "gravity can cross dimensions", null));
}

test "countWords - empty string" {
    const allocator = std.testing.allocator;
    try std.testing.expectEqual(@as(usize, 0), try countWords(allocator, "", null));
}

test "countWords - single word" {
    const allocator = std.testing.allocator;
    try std.testing.expectEqual(@as(usize, 1), try countWords(allocator, "hello", null));
}

test "countWords - multiple spaces" {
    const allocator = std.testing.allocator;
    // "  hello   world  " → 2 words (leading/trailing/multiple spaces filtered)
    try std.testing.expectEqual(@as(usize, 2), try countWords(allocator, "  hello   world  ", null));
}

test "countWords - custom separator pattern" {
    const allocator = std.testing.allocator;
    // Split by comma
    try std.testing.expectEqual(@as(usize, 3), try countWords(allocator, "a,b,c", ","));
}

test "countWords - tabs and newlines" {
    const allocator = std.testing.allocator;
    // "hello\tworld\nfoo" → 3 words
    try std.testing.expectEqual(@as(usize, 3), try countWords(allocator, "hello\tworld\nfoo", null));
}

test "countWords - Unicode words" {
    const allocator = std.testing.allocator;
    // "café au lait" → 3 words
    try std.testing.expectEqual(@as(usize, 3), try countWords(allocator, "café au lait", null));
}

// ---------------------------------------------------------------------------
// countWhere
// ---------------------------------------------------------------------------

/// Test predicate: returns true if the codepoint is an ASCII alphabetic character.
fn isAsciiAlpha(cp: []const u8) bool {
    if (cp.len == 1) {
        return std.ascii.isAlphabetic(cp[0]);
    }
    return false;
}

/// Test predicate: returns true if the codepoint is an ASCII digit.
fn isAsciiDigit(cp: []const u8) bool {
    if (cp.len == 1) {
        return std.ascii.isDigit(cp[0]);
    }
    return false;
}

/// Test predicate: returns true if the codepoint is an ASCII whitespace character.
fn isAsciiWhitespace(cp: []const u8) bool {
    if (cp.len == 1) {
        return std.ascii.isWhitespace(cp[0]);
    }
    return false;
}

test "countWhere - voca.js example: countWhere('hola!', isAlpha)" {
    // v.countWhere('hola!', v.isAlpha) → 4
    try std.testing.expectEqual(@as(usize, 4), countWhere("hola!", isAsciiAlpha));
}

test "countWhere - empty string" {
    try std.testing.expectEqual(@as(usize, 0), countWhere("", isAsciiAlpha));
}

test "countWhere - all match" {
    try std.testing.expectEqual(@as(usize, 5), countWhere("hello", isAsciiAlpha));
}

test "countWhere - none match" {
    try std.testing.expectEqual(@as(usize, 0), countWhere("12345", isAsciiAlpha));
}

test "countWhere - digits" {
    // Count digits in "abc123def45"
    try std.testing.expectEqual(@as(usize, 5), countWhere("abc123def45", isAsciiDigit));
}

test "countWhere - whitespace" {
    // Count whitespace in "hello world foo"
    try std.testing.expectEqual(@as(usize, 2), countWhere("hello world foo", isAsciiWhitespace));
}

test "countWhere - emoji not alpha" {
    // Emoji are not ASCII alpha
    try std.testing.expectEqual(@as(usize, 0), countWhere("😀😃", isAsciiAlpha));
}

test "countWhere - mixed content" {
    // "a1b2c3" → 3 alpha (a, b, c), 3 digits (1, 2, 3)
    try std.testing.expectEqual(@as(usize, 3), countWhere("a1b2c3", isAsciiAlpha));
    try std.testing.expectEqual(@as(usize, 3), countWhere("a1b2c3", isAsciiDigit));
}

test "countWhere - Unicode BMP characters" {
    // 'é' is multi-byte UTF-8 (2 bytes), not ASCII → not alpha by our predicate
    try std.testing.expectEqual(@as(usize, 0), countWhere("é", isAsciiAlpha));
}

// ---------------------------------------------------------------------------
// countGraphemes
// ---------------------------------------------------------------------------

test "countGraphemes - basic" {
    // v.countGraphemes('rain') → 4
    try std.testing.expectEqual(@as(usize, 4), countGraphemes("rain"));
}

test "countGraphemes - empty string" {
    try std.testing.expectEqual(@as(usize, 0), countGraphemes(""));
}

test "countGraphemes - precomposed with enclosing mark" {
    // v.countGraphemes('\u00E9\u20DD') → 1
    try std.testing.expectEqual(@as(usize, 1), countGraphemes("\u{00E9}\u{20DD}"));
}

test "countGraphemes - surrogate pairs" {
    // v.countGraphemes('\uD835\uDC00\uD835\uDC01') → 2
    try std.testing.expectEqual(@as(usize, 2), countGraphemes("\u{1D400}\u{1D401}"));
}

test "countGraphemes - combining mark attaches to base" {
    // v.countGraphemes('man\u0303ana') → 6
    try std.testing.expectEqual(@as(usize, 6), countGraphemes("man\u{0303}ana"));
}

test "countGraphemes - decomposed accent" {
    // v.countGraphemes('cafe\u0301') → 4
    try std.testing.expectEqual(@as(usize, 4), countGraphemes("cafe\u{0301}"));
}

test "countGraphemes - multiple combining marks" {
    // v.countGraphemes('foo\u0303\u035C\u035D\u035Ebar') → 6
    try std.testing.expectEqual(@as(usize, 6), countGraphemes("foo\u{0303}\u{035C}\u{035D}\u{035E}bar"));
}

test "countGraphemes - astral with combining marks" {
    // v.countGraphemes('foo\uD834\uDF06\u0303\u035C\u035D\u035Ebar') → 7
    try std.testing.expectEqual(@as(usize, 7), countGraphemes("foo\u{1D306}\u{0303}\u{035C}\u{035D}\u{035E}bar"));
}

// ---------------------------------------------------------------------------
// countWhere - invalid UTF-8
// ---------------------------------------------------------------------------

test "countWhere - invalid UTF-8 byte is skipped, predicate not called on it" {
    // "a\x80b" with isAsciiAlpha: 'a' and 'b' match, the invalid byte is
    // never passed to the predicate at all (not just "doesn't match").
    try std.testing.expectEqual(@as(usize, 2), countWhere("a\x80b", isAsciiAlpha));
}

test "countWhereWithCtx - stateful context and error propagation" {
    const Ctx = struct {
        target: []const u8,
        calls: usize = 0,
        fail_on: ?[]const u8 = null,

        fn check(self: *@This(), ch: []const u8) anyerror!bool {
            self.calls += 1;
            if (self.fail_on) |bad| {
                if (std.mem.eql(u8, ch, bad)) return error.TestStopped;
            }
            return std.mem.eql(u8, ch, self.target);
        }
    };

    var ctx = Ctx{ .target = "é" };
    const matched = try countWhereWithCtx("café \x80 été", &ctx, Ctx.check);
    try std.testing.expectEqual(@as(usize, 3), matched);
    try std.testing.expectEqual(@as(usize, 9), ctx.calls); // skips invalid \x80

    var err_ctx = Ctx{ .target = "a", .fail_on = "!" };
    try std.testing.expectError(error.TestStopped, countWhereWithCtx("abc!def", &err_ctx, Ctx.check));
}

fn referenceCountSubstrings(str: []const u8, needle: []const u8) usize {
    if (needle.len == 0) return 0;
    var count_matches: usize = 0;
    var pos: isize = 0;
    while (true) {
        const found = zstring.search.indexOf(str, needle, pos);
        if (found < 0) return count_matches;
        count_matches += 1;
        pos = found + @as(isize, @intCast(zstring.utf16.lengthUtf16(needle)));
    }
}

test "countSubstrings - differential dense Unicode and empty needles" {
    const inputs = [_][]const u8{ "", "aaaa", "a😀a😀b", "éé café", "日本a日本", "a\x80a", "a\xc3" };
    const needles = [_][]const u8{ "", "a", "aa", "😀", "é", "日本", "absent" };
    for (inputs) |str| for (needles) |needle|
        try std.testing.expectEqual(referenceCountSubstrings(str, needle), countSubstrings(str, needle));
}
