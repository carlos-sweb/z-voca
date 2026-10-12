//! Index/search functions, emulating voca.js's "Index" chapter.
//! https://vocajs.com/#Index
//!
//! Provides indexOf, lastIndexOf (substring search via z-string) and
//! search (regex-based search via ZString.searchRegex).
//! All indices are in UTF-16 code units (ECMAScript compatible).

const std = @import("std");
const Allocator = std.mem.Allocator;
const zstring = @import("zstring");

/// Returns the index of the first occurrence of `substr` in `str`,
/// starting at `position` (or 0 if null). Returns -1 if not found.
/// Indices are in UTF-16 code units.
pub fn indexOf(str: []const u8, substr: []const u8, position: ?isize) isize {
    return zstring.search.indexOf(str, substr, position);
}

/// Returns the index of the last occurrence of `substr` in `str`,
/// searching backwards from `position` (or end of string if null).
/// Returns -1 if not found. Indices are in UTF-16 code units.
pub fn lastIndexOf(str: []const u8, substr: []const u8, position: ?isize) isize {
    // Malformed UTF-8 and empty needles retain the dependency's conventions.
    if (substr.len == 0 or !std.unicode.utf8ValidateSlice(str) or !std.unicode.utf8ValidateSlice(substr))
        return zstring.search.lastIndexOf(str, substr, position);
    if (position) |pos| {
        if (pos < 0) return -1;
    }
    const last_start = if (position) |pos|
        zstring.utf16.utf16IndexToByte(str, @intCast(pos)) catch str.len
    else
        str.len;
    // Include a match that starts exactly at the requested position.
    const end = last_start + @min(substr.len, str.len - last_start);
    const byte_index = std.mem.lastIndexOf(u8, str[0..end], substr) orelse return -1;
    return @intCast(zstring.utf16.byteIndexToUtf16(str, byte_index) catch return -1);
}

/// Searches `str` for the first match of the regex `pattern`.
/// Returns the UTF-16 index of the match start, or -1 if not found.
/// Invalid patterns or regex execution failures return -1.
pub fn search(allocator: Allocator, str: []const u8, pattern: []const u8) !isize {
    return zstring.ZString.init(str).searchRegex(allocator, pattern);
}

// ============================================================================
// Tests
// ============================================================================

test "indexOf - voca.js examples" {
    // v.indexOf('morning', 'n') => 3
    try std.testing.expectEqual(@as(isize, 3), indexOf("morning", "n", null));
    // v.indexOf('evening', 'o') => -1
    try std.testing.expectEqual(@as(isize, -1), indexOf("evening", "o", null));
}

test "indexOf - with position" {
    try std.testing.expectEqual(@as(isize, 4), indexOf("hello world", "o", 0));
    try std.testing.expectEqual(@as(isize, 7), indexOf("hello world", "o", 5));
    try std.testing.expectEqual(@as(isize, -1), indexOf("hello world", "o", 8));
}

test "indexOf - empty strings" {
    // Empty search returns 0 (or position clamped to length)
    try std.testing.expectEqual(@as(isize, 0), indexOf("hello", "", null));
    try std.testing.expectEqual(@as(isize, 0), indexOf("", "", null));
    // Empty string, non-empty search => -1
    try std.testing.expectEqual(@as(isize, -1), indexOf("", "a", null));
}

test "indexOf - emoji (UTF-16 indices)" {
    // Emoji above BMP are 2 UTF-16 code units each
    try std.testing.expectEqual(@as(isize, 2), indexOf("😀😃", "😃", null));
    try std.testing.expectEqual(@as(isize, 0), indexOf("😀😃", "😀", null));
    try std.testing.expectEqual(@as(isize, -1), indexOf("😀", "😃", null));
}

test "indexOf - Unicode BMP" {
    // BMP characters are 1 UTF-16 code unit each
    // "café" = c(0) a(1) f(2) é(3)
    try std.testing.expectEqual(@as(isize, 3), indexOf("café", "é", null));
    try std.testing.expectEqual(@as(isize, 0), indexOf("café", "caf", null));
}

test "indexOf - negative position" {
    // Negative position treated as 0
    try std.testing.expectEqual(@as(isize, 0), indexOf("hello", "h", -1));
    try std.testing.expectEqual(@as(isize, 4), indexOf("hello", "o", -5));
}

test "lastIndexOf - voca.js examples" {
    // v.lastIndexOf('morning', 'n') => 5
    try std.testing.expectEqual(@as(isize, 5), lastIndexOf("morning", "n", null));
    // v.lastIndexOf('evening', 'o') => -1
    try std.testing.expectEqual(@as(isize, -1), lastIndexOf("evening", "o", null));
}

test "lastIndexOf - multiple occurrences" {
    // "hello world hello" - last "hello" at index 12
    try std.testing.expectEqual(@as(isize, 12), lastIndexOf("hello world hello", "hello", null));
    // Last 'o' at index 16
    try std.testing.expectEqual(@as(isize, 16), lastIndexOf("hello world hello", "o", null));
}

test "lastIndexOf - with position" {
    try std.testing.expectEqual(@as(isize, 0), lastIndexOf("hello world hello", "hello", 10));
    try std.testing.expectEqual(@as(isize, 4), lastIndexOf("hello world hello", "o", 6));
    try std.testing.expectEqual(@as(isize, 7), lastIndexOf("hello world hello", "o", 7));
}

test "lastIndexOf - empty strings" {
    // Empty search returns string length (or position clamped)
    try std.testing.expectEqual(@as(isize, 5), lastIndexOf("hello", "", null));
    try std.testing.expectEqual(@as(isize, 0), lastIndexOf("", "", null));
    // Empty string, non-empty search => -1
    try std.testing.expectEqual(@as(isize, -1), lastIndexOf("", "a", null));
}

test "lastIndexOf - emoji (UTF-16 indices)" {
    // "😀😃😀" - last 😃 at UTF-16 index 2
    try std.testing.expectEqual(@as(isize, 2), lastIndexOf("😀😃😀", "😃", null));
    try std.testing.expectEqual(@as(isize, -1), lastIndexOf("😀", "😃", null));
}

test "lastIndexOf - Unicode BMP" {
    // "café" - é at index 3
    try std.testing.expectEqual(@as(isize, 3), lastIndexOf("café", "é", null));
}

test "search - voca.js examples" {
    const allocator = std.testing.allocator;

    // v.search('morning', /rn/) => 2
    try std.testing.expectEqual(@as(isize, 2), try search(allocator, "morning", "rn"));
    // v.search('evening', /\d/) => -1
    try std.testing.expectEqual(@as(isize, -1), try search(allocator, "evening", "\\d"));
}

test "search - regex patterns" {
    const allocator = std.testing.allocator;

    // Match digits
    try std.testing.expectEqual(@as(isize, 8), try search(allocator, "Price: $100", "\\d+"));
    // Match word boundary
    try std.testing.expectEqual(@as(isize, 6), try search(allocator, "hello world", "wo"));
    // No match
    try std.testing.expectEqual(@as(isize, -1), try search(allocator, "hello", "\\d+"));
}

test "search - empty strings" {
    const allocator = std.testing.allocator;

    // Empty pattern matches at start
    try std.testing.expectEqual(@as(isize, 0), try search(allocator, "hello", ""));
    // Empty string, non-empty pattern => -1
    try std.testing.expectEqual(@as(isize, -1), try search(allocator, "", "\\w+"));
}

test "search - emoji" {
    const allocator = std.testing.allocator;

    // Emoji match - 😀 is at UTF-16 index 0
    try std.testing.expectEqual(@as(isize, 0), try search(allocator, "😀hello", "😀"));
    // Match after emoji - hello starts at UTF-16 index 2 (emoji = 2 code units)
    try std.testing.expectEqual(@as(isize, 2), try search(allocator, "😀hello", "hello"));
}

test "search - Unicode BMP" {
    const allocator = std.testing.allocator;

    // BMP character match
    try std.testing.expectEqual(@as(isize, 3), try search(allocator, "café", "é"));
}

test "lastIndexOf - differential UTF16 positions overlaps and malformed input" {
    const inputs = [_][]const u8{ "", "aaaa", "a😀a😀b", "éé café", "日本a日本", "a\x80b", "\xc3" };
    const needles = [_][]const u8{ "", "a", "aa", "😀", "é", "日本", "not-present", "\x80" };
    for (inputs) |str| for (needles) |needle| {
        try std.testing.expectEqual(zstring.search.lastIndexOf(str, needle, null), lastIndexOf(str, needle, null));
        var position: isize = -2;
        while (position < 16) : (position += 1) {
            try std.testing.expectEqual(zstring.search.lastIndexOf(str, needle, position), lastIndexOf(str, needle, position));
        }
    };
}
