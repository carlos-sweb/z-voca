//! String splitting functions, emulating voca.js's "Split" chapter.
//! https://vocajs.com/#Split
//!
//! Provides:
//! - chars: split into individual UTF-8 codepoint sequences
//! - codePoints: return array of Unicode code point values
//! - split: wrap z-string's split.split
//! - words: regex-based word splitting (supports camelCase boundaries)

const std = @import("std");
const Allocator = std.mem.Allocator;
const zstring = @import("zstring");
const util = @import("util.zig");

/// Splits `str` into an array of individual UTF-8 codepoint strings.
/// Each element is an owned slice containing one codepoint's UTF-8 bytes.
/// Invalid UTF-8 bytes are skipped (not included as their own entry).
/// Caller owns the returned outer slice and every string in it.
/// Errors: `OutOfMemory` if allocation fails.
pub fn chars(allocator: Allocator, str: []const u8) ![][]u8 {
    var result: std.ArrayList([]u8) = .empty;
    errdefer {
        for (result.items) |item| allocator.free(item);
        result.deinit(allocator);
    }

    var i: usize = 0;
    while (util.nextCodepoint(str, &i)) |cp| {
        if (!cp.valid) continue;
        const owned = try allocator.dupe(u8, cp.bytes);
        errdefer allocator.free(owned);
        try result.append(allocator, owned);
    }

    return result.toOwnedSlice(allocator);
}

/// Returns an array of Unicode code point values (u21) for each codepoint
/// in the string. Invalid UTF-8 bytes are skipped. Caller owns the returned slice.
/// Errors: `OutOfMemory` if allocation fails.
pub fn codePoints(allocator: Allocator, str: []const u8) ![]u21 {
    var result: std.ArrayList(u21) = .empty;
    errdefer result.deinit(allocator);

    var i: usize = 0;
    while (util.nextCodepoint(str, &i)) |cp| {
        if (!cp.valid) continue;
        try result.append(allocator, cp.cp);
    }

    return result.toOwnedSlice(allocator);
}

/// Splits `str` by `separator` into an array of strings, with optional `limit`.
/// Wraps z-string's split.split directly.
/// Caller owns the returned outer slice and every string in it.
/// Errors: `OutOfMemory` if allocation fails.
pub fn split(allocator: Allocator, str: []const u8, separator: ?[]const u8, limit: ?usize) ![][]u8 {
    return try zstring.split.split(allocator, str, separator, limit);
}

/// Splits `str` into an array of words.
/// If `pattern` is null, uses default word splitting:
///   1. Split on runs of non-alphanumeric characters
///   2. Split each piece on camelCase/acronym boundaries
/// If `pattern` is provided, uses it as a regex separator pattern.
/// Caller owns the returned outer slice and every word in it.
/// Errors: `OutOfMemory` if allocation fails.
pub fn words(allocator: Allocator, str: []const u8, pattern: ?[]const u8) ![][]u8 {
    if (pattern) |pat| {
        return @import("regex_util.zig").words(allocator, str, pat);
    }

    // Default word splitting: separator + boundary patterns (shared with case.zig).
    return util.splitWords(allocator, str);
}

/// Splits `str` into an array of graphemes (base characters plus any
/// following combining marks). Mirrors voca's `graphemes`.
/// Caller owns the returned outer slice and every grapheme in it.
/// Errors: `OutOfMemory` if allocation fails.
pub fn graphemes(allocator: Allocator, str: []const u8) ![][]u8 {
    var result: std.ArrayList([]u8) = .empty;
    errdefer {
        for (result.items) |g| allocator.free(g);
        result.deinit(allocator);
    }

    var idx: usize = 0;
    while (util.nextGrapheme(str, &idx)) |g| {
        const owned = try allocator.dupe(u8, g);
        errdefer allocator.free(owned);
        try result.append(allocator, owned);
    }

    return result.toOwnedSlice(allocator);
}

/// Frees a slice of strings returned by chars, split, or words.
/// (codePoints returns []u21 and is freed with a plain allocator.free.)
pub const freeWords = util.freeWords;

// ============================================================================
// Tests
// ============================================================================

// ---------------------------------------------------------------------------
// chars tests
// ---------------------------------------------------------------------------

test "chars - voca.js example" {
    const allocator = std.testing.allocator;
    // v.chars('cloud') → ['c', 'l', 'o', 'u', 'd']
    const result = try chars(allocator, "cloud");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 5), result.len);
    try std.testing.expectEqualStrings("c", result[0]);
    try std.testing.expectEqualStrings("l", result[1]);
    try std.testing.expectEqualStrings("o", result[2]);
    try std.testing.expectEqualStrings("u", result[3]);
    try std.testing.expectEqualStrings("d", result[4]);
}

test "chars - hello" {
    const allocator = std.testing.allocator;
    // v.chars('hello') → ['h','e','l','l','o']
    const result = try chars(allocator, "hello");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 5), result.len);
    try std.testing.expectEqualStrings("h", result[0]);
    try std.testing.expectEqualStrings("e", result[1]);
    try std.testing.expectEqualStrings("l", result[2]);
    try std.testing.expectEqualStrings("l", result[3]);
    try std.testing.expectEqualStrings("o", result[4]);
}

test "chars - empty string" {
    const allocator = std.testing.allocator;
    const result = try chars(allocator, "");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 0), result.len);
}

test "chars - emoji" {
    const allocator = std.testing.allocator;
    // 😀 is a single codepoint (4 bytes in UTF-8)
    const result = try chars(allocator, "a😀b");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 3), result.len);
    try std.testing.expectEqualStrings("a", result[0]);
    try std.testing.expectEqualStrings("😀", result[1]);
    try std.testing.expectEqualStrings("b", result[2]);
}

test "chars - Unicode BMP" {
    const allocator = std.testing.allocator;
    // café → c, a, f, é (é is U+00E9, 2 bytes in UTF-8)
    const result = try chars(allocator, "café");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 4), result.len);
    try std.testing.expectEqualStrings("c", result[0]);
    try std.testing.expectEqualStrings("a", result[1]);
    try std.testing.expectEqualStrings("f", result[2]);
    try std.testing.expectEqualStrings("é", result[3]);
}

// ---------------------------------------------------------------------------
// codePoints tests
// ---------------------------------------------------------------------------

test "codePoints - voca.js example" {
    const allocator = std.testing.allocator;
    // v.codePoints('rain') → [114, 97, 105, 110]
    const result = try codePoints(allocator, "rain");
    defer allocator.free(result);
    try std.testing.expectEqual(@as(usize, 4), result.len);
    try std.testing.expectEqual(@as(u21, 114), result[0]); // 'r'
    try std.testing.expectEqual(@as(u21, 97), result[1]); // 'a'
    try std.testing.expectEqual(@as(u21, 105), result[2]); // 'i'
    try std.testing.expectEqual(@as(u21, 110), result[3]); // 'n'
}

test "codePoints - ABC" {
    const allocator = std.testing.allocator;
    // v.codePoints('ABC') → [65, 66, 67]
    const result = try codePoints(allocator, "ABC");
    defer allocator.free(result);
    try std.testing.expectEqual(@as(usize, 3), result.len);
    try std.testing.expectEqual(@as(u21, 65), result[0]);
    try std.testing.expectEqual(@as(u21, 66), result[1]);
    try std.testing.expectEqual(@as(u21, 67), result[2]);
}

test "codePoints - emoji" {
    const allocator = std.testing.allocator;
    // v.codePoints('😀 smile') → [128512, 32, 115, 109, 105, 108, 101]
    const result = try codePoints(allocator, "😀 smile");
    defer allocator.free(result);
    try std.testing.expectEqual(@as(usize, 7), result.len);
    try std.testing.expectEqual(@as(u21, 0x1F600), result[0]); // 😀
    try std.testing.expectEqual(@as(u21, 32), result[1]); // ' '
    try std.testing.expectEqual(@as(u21, 115), result[2]); // 's'
    try std.testing.expectEqual(@as(u21, 109), result[3]); // 'm'
    try std.testing.expectEqual(@as(u21, 105), result[4]); // 'i'
    try std.testing.expectEqual(@as(u21, 108), result[5]); // 'l'
    try std.testing.expectEqual(@as(u21, 101), result[6]); // 'e'
}

test "codePoints - empty string" {
    const allocator = std.testing.allocator;
    const result = try codePoints(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqual(@as(usize, 0), result.len);
}

test "codePoints - Unicode BMP" {
    const allocator = std.testing.allocator;
    // é is U+00E9 = 233
    const result = try codePoints(allocator, "é");
    defer allocator.free(result);
    try std.testing.expectEqual(@as(usize, 1), result.len);
    try std.testing.expectEqual(@as(u21, 0x00E9), result[0]);
}

// ---------------------------------------------------------------------------
// split tests
// ---------------------------------------------------------------------------

test "split - voca.js example" {
    const allocator = std.testing.allocator;
    // v.split('a,b,c', ',') → ['a', 'b', 'c']
    const result = try split(allocator, "a,b,c", ",", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 3), result.len);
    try std.testing.expectEqualStrings("a", result[0]);
    try std.testing.expectEqualStrings("b", result[1]);
    try std.testing.expectEqualStrings("c", result[2]);
}

test "split - voca.js space example" {
    const allocator = std.testing.allocator;
    // v.split('rage against the dying of the light', ' ')
    // → ['rage', 'against', 'the', 'dying', 'of', 'the', 'light']
    const result = try split(allocator, "rage against the dying of the light", " ", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 7), result.len);
    try std.testing.expectEqualStrings("rage", result[0]);
    try std.testing.expectEqualStrings("against", result[1]);
    try std.testing.expectEqualStrings("the", result[2]);
    try std.testing.expectEqualStrings("dying", result[3]);
    try std.testing.expectEqualStrings("of", result[4]);
    try std.testing.expectEqualStrings("the", result[5]);
    try std.testing.expectEqualStrings("light", result[6]);
}

test "split - with limit" {
    const allocator = std.testing.allocator;
    const result = try split(allocator, "a,b,c,d", ",", 2);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 2), result.len);
    try std.testing.expectEqualStrings("a", result[0]);
    try std.testing.expectEqualStrings("b", result[1]);
}

test "split - empty separator" {
    const allocator = std.testing.allocator;
    // v.split('hello', '') → ['h', 'e', 'l', 'l', 'o']
    const result = try split(allocator, "hello", "", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 5), result.len);
    try std.testing.expectEqualStrings("h", result[0]);
    try std.testing.expectEqualStrings("o", result[4]);
}

test "split - null separator" {
    const allocator = std.testing.allocator;
    const result = try split(allocator, "hello", null, null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 1), result.len);
    try std.testing.expectEqualStrings("hello", result[0]);
}

test "split - empty string" {
    const allocator = std.testing.allocator;
    const result = try split(allocator, "", ",", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 1), result.len);
    try std.testing.expectEqualStrings("", result[0]);
}

test "split - emoji" {
    const allocator = std.testing.allocator;
    // ECMA-262 / z-string: split("") splits by UTF-16 code units (WTF-8 surrogate halves)
    const result = try split(allocator, "a😀b", "", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 4), result.len);
    try std.testing.expectEqualStrings("a", result[0]);
    try std.testing.expectEqualStrings("\xED\xA0\xBD", result[1]);
    try std.testing.expectEqualStrings("\xED\xB8\x80", result[2]);
    try std.testing.expectEqualStrings("b", result[3]);
}

// ---------------------------------------------------------------------------
// words tests
// ---------------------------------------------------------------------------

test "words - voca.js example" {
    const allocator = std.testing.allocator;
    // v.words('welcome to Earth') → ['welcome', 'to', 'Earth']
    const result = try words(allocator, "welcome to Earth", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 3), result.len);
    try std.testing.expectEqualStrings("welcome", result[0]);
    try std.testing.expectEqualStrings("to", result[1]);
    try std.testing.expectEqualStrings("Earth", result[2]);
}

test "words - voca.js gravity" {
    const allocator = std.testing.allocator;
    // v.words('gravity can cross dimensions') → ['gravity', 'can', 'cross', 'dimensions']
    const result = try words(allocator, "gravity can cross dimensions", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 4), result.len);
    try std.testing.expectEqualStrings("gravity", result[0]);
    try std.testing.expectEqualStrings("can", result[1]);
    try std.testing.expectEqualStrings("cross", result[2]);
    try std.testing.expectEqualStrings("dimensions", result[3]);
}

test "words - camelCase" {
    const allocator = std.testing.allocator;
    // v.words('GravityCanCrossDimensions') → ['Gravity', 'Can', 'Cross', 'Dimensions']
    const result = try words(allocator, "GravityCanCrossDimensions", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 4), result.len);
    try std.testing.expectEqualStrings("Gravity", result[0]);
    try std.testing.expectEqualStrings("Can", result[1]);
    try std.testing.expectEqualStrings("Cross", result[2]);
    try std.testing.expectEqualStrings("Dimensions", result[3]);
}

test "words - with separators" {
    const allocator = std.testing.allocator;
    // v.words('Gravity - can cross dimensions!') → ['Gravity', 'can', 'cross', 'dimensions']
    const result = try words(allocator, "Gravity - can cross dimensions!", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 4), result.len);
    try std.testing.expectEqualStrings("Gravity", result[0]);
    try std.testing.expectEqualStrings("can", result[1]);
    try std.testing.expectEqualStrings("cross", result[2]);
    try std.testing.expectEqualStrings("dimensions", result[3]);
}

test "words - empty string" {
    const allocator = std.testing.allocator;
    const result = try words(allocator, "", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 0), result.len);
}

test "words - custom pattern" {
    const allocator = std.testing.allocator;
    // Split by whitespace regex
    const result = try words(allocator, "hello  world", "\\s+");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 2), result.len);
    try std.testing.expectEqualStrings("hello", result[0]);
    try std.testing.expectEqualStrings("world", result[1]);
}

test "words - Unicode BMP" {
    const allocator = std.testing.allocator;
    // café: 'c','a','f' are ASCII but 'é' is not → separator pattern splits it
    // "hello café world" → "hello", "caf", "world" (é treated as separator)
    const result = try words(allocator, "hello café world", null);
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 3), result.len);
    try std.testing.expectEqualStrings("hello", result[0]);
    try std.testing.expectEqualStrings("caf", result[1]);
    try std.testing.expectEqualStrings("world", result[2]);
}

// ---------------------------------------------------------------------------
// graphemes
// ---------------------------------------------------------------------------

test "graphemes - combining mark attaches to base" {
    const allocator = std.testing.allocator;

    // v.graphemes('man\u0303ana') → ['m','a','n\u0303','a','n','a']
    const result = try graphemes(allocator, "man\u{0303}ana");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 6), result.len);
    try std.testing.expectEqualStrings("m", result[0]);
    try std.testing.expectEqualStrings("a", result[1]);
    try std.testing.expectEqualStrings("n\u{0303}", result[2]);
    try std.testing.expectEqualStrings("a", result[3]);
    try std.testing.expectEqualStrings("n", result[4]);
    try std.testing.expectEqualStrings("a", result[5]);
}

test "graphemes - precomposed with enclosing mark" {
    const allocator = std.testing.allocator;

    // v.graphemes('\u00E9\u20DD') → ['\u00E9\u20DD']
    const result = try graphemes(allocator, "\u{00E9}\u{20DD}");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 1), result.len);
    try std.testing.expectEqualStrings("\u{00E9}\u{20DD}", result[0]);
}

test "graphemes - surrogate pairs" {
    const allocator = std.testing.allocator;

    // v.graphemes('\uD835\uDC00\uD835\uDC01') → ['\uD835\uDC00','\uD835\uDC01']
    const result = try graphemes(allocator, "\u{1D400}\u{1D401}");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 2), result.len);
    try std.testing.expectEqualStrings("\u{1D400}", result[0]);
    try std.testing.expectEqualStrings("\u{1D401}", result[1]);
}

test "graphemes - decomposed accent" {
    const allocator = std.testing.allocator;

    // v.graphemes('cafe\u0301') → ['c','a','f','e\u0301']
    const result = try graphemes(allocator, "cafe\u{0301}");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 4), result.len);
    try std.testing.expectEqualStrings("c", result[0]);
    try std.testing.expectEqualStrings("a", result[1]);
    try std.testing.expectEqualStrings("f", result[2]);
    try std.testing.expectEqualStrings("e\u{0301}", result[3]);
}

test "graphemes - multiple combining marks" {
    const allocator = std.testing.allocator;

    // v.graphemes('foo\u0303\u035C\u035D\u035Ebar') → ['f','o','o\u0303\u035C\u035D\u035E','b','a','r']
    const result = try graphemes(allocator, "foo\u{0303}\u{035C}\u{035D}\u{035E}bar");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 6), result.len);
    try std.testing.expectEqualStrings("f", result[0]);
    try std.testing.expectEqualStrings("o", result[1]);
    try std.testing.expectEqualStrings("o\u{0303}\u{035C}\u{035D}\u{035E}", result[2]);
    try std.testing.expectEqualStrings("b", result[3]);
    try std.testing.expectEqualStrings("a", result[4]);
    try std.testing.expectEqualStrings("r", result[5]);
}

test "graphemes - astral with combining marks" {
    const allocator = std.testing.allocator;

    // v.graphemes('foo\uD834\uDF06\u0303\u035C\u035D\u035Ebar')
    //   → ['f','o','o','\uD834\uDF06\u0303\u035C\u035D\u035E','b','a','r']
    const result = try graphemes(allocator, "foo\u{1D306}\u{0303}\u{035C}\u{035D}\u{035E}bar");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 7), result.len);
    try std.testing.expectEqualStrings("f", result[0]);
    try std.testing.expectEqualStrings("o", result[1]);
    try std.testing.expectEqualStrings("o", result[2]);
    try std.testing.expectEqualStrings("\u{1D306}\u{0303}\u{035C}\u{035D}\u{035E}", result[3]);
    try std.testing.expectEqualStrings("b", result[4]);
    try std.testing.expectEqualStrings("a", result[5]);
    try std.testing.expectEqualStrings("r", result[6]);
}

test "graphemes - empty string" {
    const allocator = std.testing.allocator;

    const result = try graphemes(allocator, "");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 0), result.len);
}

// ---------------------------------------------------------------------------
// invalid UTF-8
// ---------------------------------------------------------------------------

test "chars - invalid UTF-8 byte is skipped, not included as its own entry" {
    const allocator = std.testing.allocator;

    const result = try chars(allocator, "a\x80b");
    defer freeWords(allocator, result);
    try std.testing.expectEqual(@as(usize, 2), result.len);
    try std.testing.expectEqualStrings("a", result[0]);
    try std.testing.expectEqualStrings("b", result[1]);
}

test "codePoints - invalid UTF-8 byte is skipped" {
    const allocator = std.testing.allocator;

    const result = try codePoints(allocator, "a\x80b");
    defer allocator.free(result);
    try std.testing.expectEqual(@as(usize, 2), result.len);
    try std.testing.expectEqual(@as(u21, 'a'), result[0]);
    try std.testing.expectEqual(@as(u21, 'b'), result[1]);
}
