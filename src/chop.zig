//! String chopping/extraction functions, emulating voca.js's "Chop" chapter.
//! https://vocajs.com/#Chop
//!
//! Wraps z-string's access and transform modules to provide:
//! - charAt: single character at index
//! - first: first N characters
//! - last: last N characters
//! - codePointAt: Unicode code point at index
//! - slice: extract section with negative index support
//! - substr: extract by start + length
//! - substring: extract between indices (swaps if reversed)
//! - truncate: truncate to length with end string
//! - prune: word-aware truncate that doesn't break words

const std = @import("std");
const Allocator = std.mem.Allocator;
const zstring = @import("zstring");
const util = @import("util.zig");

/// Returns the character at the given index.
/// Wraps zstring.access.charAt.
pub fn charAt(allocator: Allocator, str: []const u8, index: isize) ![]u8 {
    return try zstring.access.charAt(allocator, str, index);
}

/// Returns the first `length` characters of the string.
/// If `length` is null, returns the first single character.
/// If `length` exceeds the string length, returns the whole string.
/// Counts Unicode codepoints, not UTF-16 code units.
pub fn first(allocator: Allocator, str: []const u8, length: ?usize) ![]u8 {
    // `length == null` defaults to 1 and flows through the loop below like
    // any other length: with len=1 it decodes exactly one codepoint from
    // the start and stops, which is already O(1). z-string's charAt looks
    // like a shortcut here but isn't one — it always computes the whole
    // string's UTF-16 length internally for its bounds check, turning an
    // O(1) lookup into an O(str.len) one for no benefit. (z-string's
    // slice/substring still can't be used for length > 1: see below.)
    const len = length orelse 1;

    // z-string's slice/substring index by UTF-16 code unit, not by
    // codepoint, so they can't be used here for length > 1 either — a
    // single astral character (e.g. an emoji) is 2 UTF-16 units but 1
    // codepoint, and `length` counts codepoints (voca.js semantics).
    var byte_count: usize = 0;
    var codepoint_count: usize = 0;
    var i: usize = 0;

    while (codepoint_count < len) {
        const cp = util.nextCodepoint(str, &i) orelse break;
        byte_count += cp.bytes.len;
        codepoint_count += 1;
    }

    return allocator.dupe(u8, str[0..byte_count]);
}

/// Returns the byte span of the last codepoint in a non-empty `str`,
/// scanning backward from the end (bounded by at most 4 bytes — no UTF-8
/// sequence is longer than that) instead of forward from the start.
/// Malformed trailing bytes degrade the same way `util.nextCodepoint`
/// treats them when walking forward: each invalid byte is its own 1-byte
/// unit, never grouped with whatever invalid bytes precede it.
fn lastCodepointBytes(str: []const u8) []const u8 {
    var start = str.len - 1;
    var steps_back: usize = 0;
    while (start > 0 and steps_back < 3 and (str[start] & 0xC0) == 0x80) {
        start -= 1;
        steps_back += 1;
    }

    const seq_len = std.unicode.utf8ByteSequenceLength(str[start]) catch {
        return str[str.len - 1 ..];
    };
    if (start + seq_len != str.len) {
        // The lead byte's declared length doesn't land exactly on the end
        // of the string (an orphaned continuation-byte run, or a lead byte
        // whose sequence would overshoot) — not a valid codepoint here.
        return str[str.len - 1 ..];
    }
    _ = std.unicode.utf8Decode(str[start..]) catch {
        return str[str.len - 1 ..];
    };
    return str[start..];
}

/// Returns the last `length` characters of the string.
/// If `length` is null, returns the last single character.
/// If `length` exceeds the string length, returns the whole string.
/// Counts Unicode codepoints, not UTF-16 code units.
pub fn last(allocator: Allocator, str: []const u8, length: ?usize) ![]u8 {
    // No length given = single last character. Unlike `first`, the general
    // loop below can't give us this in O(1): it has to count codepoints
    // forward from the start (O(str.len)) before it knows where the last
    // one begins. zstring's charAt doesn't help either — it always scans
    // the whole string for its own UTF-16 length check.
    //
    // But finding *just* the last codepoint doesn't need a forward scan at
    // all: UTF-8 is self-synchronizing, so walking backward from the end
    // for at most 3 bytes (no UTF-8 sequence is longer than 4) is enough
    // to find where it starts — the same technique `case.zig`'s
    // `decodePrevAt` already uses. That makes this O(1) instead of O(str.len).
    const len = length orelse {
        if (str.len == 0) return allocator.dupe(u8, str);
        return allocator.dupe(u8, lastCodepointBytes(str));
    };

    // General case: same reasoning as in `first` — z-string's slice/
    // substring index by UTF-16 code unit, not by codepoint, so they can't
    // give us "the last N codepoints" directly.
    var total_codepoints: usize = 0;
    var i: usize = 0;
    while (util.nextCodepoint(str, &i)) |_| total_codepoints += 1;

    // If requested length >= total, return whole string
    if (len >= total_codepoints) {
        return allocator.dupe(u8, str);
    }

    // Find the byte position where we should start
    const codepoints_to_skip = total_codepoints - len;
    var skipped: usize = 0;
    var start_byte: usize = 0;
    i = 0;

    while (skipped < codepoints_to_skip) {
        _ = util.nextCodepoint(str, &i) orelse break;
        start_byte = i;
        skipped += 1;
    }

    return allocator.dupe(u8, str[start_byte..]);
}

/// Returns the Unicode code point at the given index.
/// Wraps zstring.access.codePointAt.
pub fn codePointAt(str: []const u8, index: isize) ?u21 {
    return zstring.access.codePointAt(str, index);
}

/// Extracts a section of the string from `start` to `end`.
/// Supports negative indices (count from end).
/// Wraps zstring.transform.slice.
pub fn slice(allocator: Allocator, str: []const u8, start: isize, end: ?isize) ![]u8 {
    return try zstring.transform.slice(allocator, str, start, end);
}

/// Extracts `length` characters starting at `start`.
/// Supports negative start (counts from end).
/// If `length` is null, extracts to the end of the string.
/// Converts to slice semantics: end = start + length.
pub fn substr(allocator: Allocator, str: []const u8, start: isize, length: ?usize) ![]u8 {
    // `start` must be normalized (negative -> counted from the end, then
    // clamped) before adding `length`, otherwise a negative start whose
    // sum with length crosses into non-negative territory desyncs from
    // zstring.transform.slice's own independent normalization of `end`
    // (which does not re-add the string length for non-negative values),
    // producing real_start > real_end and an empty result. See e.g.
    // substr("hello", -4, 4), which must return "ello".
    const utf16_len: isize = @intCast(zstring.utf16.lengthUtf16(str));
    const real_start: isize = if (start < 0) @max(0, utf16_len + start) else @min(start, utf16_len);
    const end: ?isize = if (length) |len|
        real_start + @as(isize, @intCast(len))
    else
        null;
    return try zstring.transform.slice(allocator, str, real_start, end);
}

/// Returns the part of the string between `start` and `end`.
/// Negative indices are treated as 0. If start > end, they are swapped.
/// Wraps zstring.transform.substring.
pub fn substring(allocator: Allocator, str: []const u8, start: isize, end: ?isize) ![]u8 {
    return try zstring.transform.substring(allocator, str, start, end);
}

/// Rounds `byte_pos` down to the nearest UTF-8 codepoint boundary in `str`,
/// so raw byte-offset truncation never splits a multi-byte character.
fn snapDownToCodepointBoundary(str: []const u8, byte_pos: usize) usize {
    var boundary: usize = 0;
    while (boundary < byte_pos and boundary < str.len) {
        var probe = boundary;
        _ = util.nextCodepoint(str, &probe) orelse break;
        if (probe > byte_pos) break;
        boundary = probe;
    }
    return boundary;
}

/// Truncates the string to the specified length, appending an end string if truncated.
/// If `str.len <= length`, returns a copy of `str`.
/// Otherwise, truncates to `length - end.len` (rounded down to a codepoint
/// boundary, so multi-byte characters are never split) and appends `end`.
/// If `end` is as long as or longer than `length`, no text is kept and the
/// result is just `end` (rather than underflowing the truncation budget).
/// Default `end` is "...".
pub fn truncate(allocator: Allocator, str: []const u8, length: usize, end: ?[]const u8) ![]u8 {
    const end_str = end orelse "...";

    if (str.len <= length) {
        return try allocator.dupe(u8, str);
    }

    const budget = if (end_str.len >= length) 0 else length - end_str.len;
    const truncate_at = snapDownToCodepointBoundary(str, budget);
    const result = try allocator.alloc(u8, truncate_at + end_str.len);
    @memcpy(result[0..truncate_at], str[0..truncate_at]);
    @memcpy(result[truncate_at..], end_str);
    return result;
}

/// Word-aware truncation that doesn't break words.
/// Finds the last complete word that fits within the length budget.
/// If no word fits, falls back to simple truncation at the budget position.
/// Guarantees that the truncated string is no longer than `length`, except
/// when `end` alone is as long as or longer than `length` (then the result
/// is just `end`).
/// Default `end` is "...".
pub fn prune(allocator: Allocator, str: []const u8, length: usize, end: ?[]const u8) ![]u8 {
    const end_str = end orelse "...";

    if (str.len <= length) {
        return try allocator.dupe(u8, str);
    }

    const budget = if (end_str.len >= length) 0 else length - end_str.len;

    // Find the last word that fits within the budget
    // A word is a sequence of alphanumeric characters or underscores
    var truncated_length: usize = 0;
    var i: usize = 0;

    while (i < str.len) {
        // Skip non-word characters
        while (i < str.len and !isWordChar(str[i])) {
            i += 1;
        }

        if (i >= str.len) break;

        // Find the end of this word
        while (i < str.len and isWordChar(str[i])) {
            i += 1;
        }
        const word_end = i;

        // If this word fits within the budget, update truncated_length
        if (word_end <= budget) {
            truncated_length = word_end;
        } else {
            // This word doesn't fit, stop
            break;
        }
    }

    // If no word fits, fall back to simple truncation at the budget position
    // (rounded down to a codepoint boundary, so multi-byte characters are
    // never split).
    if (truncated_length == 0) {
        truncated_length = snapDownToCodepointBoundary(str, budget);
    }

    const result = try allocator.alloc(u8, truncated_length + end_str.len);
    @memcpy(result[0..truncated_length], str[0..truncated_length]);
    @memcpy(result[truncated_length..], end_str);
    return result;
}

/// Returns true if the character is a word character (alphanumeric or underscore)
fn isWordChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or
        (c >= 'A' and c <= 'Z') or
        (c >= '0' and c <= '9') or
        c == '_';
}

/// Returns the grapheme (base character plus any following combining marks)
/// at the given position, or an empty string when out of bounds.
/// Mirrors voca's `graphemeAt` (default position 0 when null).
pub fn graphemeAt(allocator: Allocator, str: []const u8, position: ?usize) ![]u8 {
    const pos = position orelse 0;
    var idx: usize = 0;
    var current: usize = 0;
    while (util.nextGrapheme(str, &idx)) |g| {
        if (current == pos) {
            return allocator.dupe(u8, g);
        }
        current += 1;
    }
    return allocator.dupe(u8, "");
}

// ============================================================================
// Tests
// ============================================================================

test "charAt - basic" {
    const allocator = std.testing.allocator;

    const result = try charAt(allocator, "hello", 1);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("e", result);
}

test "charAt - empty string" {
    const allocator = std.testing.allocator;

    const result = try charAt(allocator, "", 0);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "charAt - emoji" {
    const allocator = std.testing.allocator;

    const result = try charAt(allocator, "😀", 0);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀", result);
}

test "first - single char (null length)" {
    const allocator = std.testing.allocator;

    // v.first('helicopter') → 'h'
    const result = try first(allocator, "helicopter", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("h", result);
}

test "first - N chars" {
    const allocator = std.testing.allocator;

    // v.first('vehicle', 2) → 've'
    const result = try first(allocator, "vehicle", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("ve", result);
}

test "first - length exceeds string" {
    const allocator = std.testing.allocator;

    // v.first('car', 5) → 'car'
    const result = try first(allocator, "car", 5);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("car", result);
}

test "first - empty string" {
    const allocator = std.testing.allocator;

    const result = try first(allocator, "", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "first - emoji" {
    const allocator = std.testing.allocator;

    const result = try first(allocator, "😀😃😎", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀😃", result);
}

test "last - single char (null length)" {
    const allocator = std.testing.allocator;

    // v.last('helicopter') → 'r'
    const result = try last(allocator, "helicopter", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("r", result);
}

test "last - N chars" {
    const allocator = std.testing.allocator;

    // v.last('vehicle', 2) → 'le'
    const result = try last(allocator, "vehicle", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("le", result);
}

test "last - length exceeds string" {
    const allocator = std.testing.allocator;

    // v.last('car', 5) → 'car'
    const result = try last(allocator, "car", 5);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("car", result);
}

test "last - empty string" {
    const allocator = std.testing.allocator;

    const result = try last(allocator, "", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "last - emoji" {
    const allocator = std.testing.allocator;

    const result = try last(allocator, "😀😃😎", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😃😎", result);
}

test "last - emoji, null length (backward scan finds the full astral char)" {
    const allocator = std.testing.allocator;

    // Last codepoint is astral (4 UTF-8 bytes); the backward scan must
    // walk all the way to its lead byte, not stop partway through it.
    const result = try last(allocator, "😀😃😎", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😎", result);
}

test "last - null length matches the general loop on a run of invalid trailing bytes" {
    const allocator = std.testing.allocator;

    // "a" followed by three orphan continuation bytes (no valid lead byte
    // precedes them). Both the backward scan and a forward walk treat each
    // invalid byte as its own 1-byte unit, so the last one is just itself.
    const result = try last(allocator, "a\x80\x80\x80", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\x80", result);
}

test "codePointAt - basic" {
    // v.codePointAt('rain', 1) → 97
    try std.testing.expectEqual(@as(?u21, 97), codePointAt("rain", 1));
}

test "codePointAt - out of bounds" {
    try std.testing.expectEqual(@as(?u21, null), codePointAt("hello", 10));
}

test "codePointAt - negative index" {
    try std.testing.expectEqual(@as(?u21, null), codePointAt("hello", -1));
}

test "codePointAt - emoji" {
    // 😀 is U+1F600
    try std.testing.expectEqual(@as(?u21, 0x1F600), codePointAt("😀", 0));
}

test "codePointAt - Unicode BMP" {
    // 'é' is U+00E9
    try std.testing.expectEqual(@as(?u21, 0x00E9), codePointAt("café", 3));
}

test "slice - from index to end" {
    const allocator = std.testing.allocator;

    // v.slice('miami', 1) → 'iami'
    const result = try slice(allocator, "miami", 1, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("iami", result);
}

test "slice - negative start" {
    const allocator = std.testing.allocator;

    // v.slice('florida', -4) → 'rida'
    const result = try slice(allocator, "florida", -4, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("rida", result);
}

test "slice - start and end" {
    const allocator = std.testing.allocator;

    // v.slice('florida', 1, 4) → 'lor'
    const result = try slice(allocator, "florida", 1, 4);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("lor", result);
}

test "slice - empty string" {
    const allocator = std.testing.allocator;

    const result = try slice(allocator, "", 0, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "slice - emoji" {
    const allocator = std.testing.allocator;

    const result = try slice(allocator, "a😀b", 1, 3);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀", result);
}

test "substr - from index to end" {
    const allocator = std.testing.allocator;

    // v.substr('infinite loop', 9) → 'loop'
    const result = try substr(allocator, "infinite loop", 9, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("loop", result);
}

test "substr - start and length" {
    const allocator = std.testing.allocator;

    // v.substr('dreams', 2, 2) → 'ea'
    const result = try substr(allocator, "dreams", 2, 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("ea", result);
}

test "substr - negative start" {
    const allocator = std.testing.allocator;

    // "hello" with start=-3, length=2 → "ll"
    const result = try substr(allocator, "hello", -3, 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("ll", result);
}

test "substr - length exceeds bounds" {
    const allocator = std.testing.allocator;

    // "hello" with start=3, length=100 → "lo"
    const result = try substr(allocator, "hello", 3, 100);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("lo", result);
}

test "substr - empty string" {
    const allocator = std.testing.allocator;

    const result = try substr(allocator, "", 0, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "substr - negative start plus length crossing into non-negative territory" {
    const allocator = std.testing.allocator;

    // "hello" has length 5, so start=-4 normalizes to 1. Previously the
    // raw (unnormalized) start=-4 was added to length=4 to compute
    // end=0, which zstring.transform.slice normalizes independently
    // (without re-adding the string length since 0 is non-negative),
    // producing real_start=1 > real_end=0 and an empty result instead
    // of "ello".
    const result = try substr(allocator, "hello", -4, 4);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("ello", result);
}

test "substring - from index to end" {
    const allocator = std.testing.allocator;

    // v.substring('beach', 1) → 'each'
    const result = try substring(allocator, "beach", 1, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("each", result);
}

test "substring - start and end" {
    const allocator = std.testing.allocator;

    // v.substring('ocean', 1, 3) → 'ce' (positions 1 and 2, exclusive of 3)
    const result = try substring(allocator, "ocean", 1, 3);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("ce", result);
}

test "substring - negative treated as 0" {
    const allocator = std.testing.allocator;

    const result = try substring(allocator, "hello", -2, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "substring - swapped indices" {
    const allocator = std.testing.allocator;

    // substring(3, 1) swaps to (1, 3)
    const result = try substring(allocator, "hello", 3, 1);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("el", result);
}

test "substring - empty string" {
    const allocator = std.testing.allocator;

    const result = try substring(allocator, "", 0, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "substring - emoji" {
    const allocator = std.testing.allocator;

    const result = try substring(allocator, "a😀b", 1, 3);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀", result);
}

// ============================================================================
// truncate tests
// ============================================================================

test "truncate - basic truncation with default end" {
    const allocator = std.testing.allocator;

    // v.truncate('Once upon a time', 7) → 'Once...'
    const result = try truncate(allocator, "Once upon a time", 7, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Once...", result);
}

test "truncate - custom end string" {
    const allocator = std.testing.allocator;

    // v.truncate('Good day, Little Red Riding Hood', 14, ' (...)') → 'Good day (...)'
    const result = try truncate(allocator, "Good day, Little Red Riding Hood", 14, " (...)");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Good day (...)", result);
}

test "truncate - string shorter than length" {
    const allocator = std.testing.allocator;

    // v.truncate('Once upon', 10) → 'Once upon'
    const result = try truncate(allocator, "Once upon", 10, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Once upon", result);
}

test "truncate - string exactly at length" {
    const allocator = std.testing.allocator;

    const result = try truncate(allocator, "hello", 5, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "truncate - empty string" {
    const allocator = std.testing.allocator;

    const result = try truncate(allocator, "", 5, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "truncate - emoji string shorter than length" {
    const allocator = std.testing.allocator;

    const result = try truncate(allocator, "😀😃", 10, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀😃", result);
}

// ============================================================================
// prune tests
// ============================================================================

test "prune - basic word-aware truncation" {
    const allocator = std.testing.allocator;

    // v.prune('Once upon a time', 7) → 'Once...'
    const result = try prune(allocator, "Once upon a time", 7, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Once...", result);
}

test "prune - custom end string" {
    const allocator = std.testing.allocator;

    // v.prune('Good day, Little Red Riding Hood', 16, ' (more)') → 'Good day (more)'
    const result = try prune(allocator, "Good day, Little Red Riding Hood", 16, " (more)");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Good day (more)", result);
}

test "prune - string shorter than length" {
    const allocator = std.testing.allocator;

    // v.prune('Once upon', 10) → 'Once upon'
    const result = try prune(allocator, "Once upon", 10, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Once upon", result);
}

test "prune - string exactly at length" {
    const allocator = std.testing.allocator;

    const result = try prune(allocator, "hello", 5, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "prune - empty string" {
    const allocator = std.testing.allocator;

    const result = try prune(allocator, "", 5, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "prune - no whitespace before cut point falls back to truncate" {
    const allocator = std.testing.allocator;

    // "abcdefghij" with length=5, end="..." → truncate_at=2, no space before pos 2
    // Falls back to truncate: "ab..."
    const result = try prune(allocator, "abcdefghij", 5, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("ab...", result);
}

test "prune - emoji string shorter than length" {
    const allocator = std.testing.allocator;

    const result = try prune(allocator, "😀😃", 10, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀😃", result);
}

// ---------------------------------------------------------------------------
// graphemeAt
// ---------------------------------------------------------------------------

test "graphemeAt - basic" {
    const allocator = std.testing.allocator;

    // v.graphemeAt('rain', 0) → 'r'
    const result = try graphemeAt(allocator, "rain", 0);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("r", result);
}

test "graphemeAt - combining mark attaches to base" {
    const allocator = std.testing.allocator;

    // v.graphemeAt('man\u0303ana', 2) → 'n\u0303'
    const result = try graphemeAt(allocator, "man\u{0303}ana", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("n\u{0303}", result);
}

test "graphemeAt - precomposed with enclosing mark" {
    const allocator = std.testing.allocator;

    // v.graphemeAt('\u00E9\u20DD', 0) → '\u00E9\u20DD'
    const result = try graphemeAt(allocator, "\u{00E9}\u{20DD}", 0);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\u{00E9}\u{20DD}", result);
}

test "graphemeAt - surrogate pair" {
    const allocator = std.testing.allocator;

    // v.graphemeAt('\uD835\uDC00\uD835\uDC01', 1) → '\uD835\uDC01'
    const result = try graphemeAt(allocator, "\u{1D400}\u{1D401}", 1);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\u{1D401}", result);
}

test "graphemeAt - combining sequence" {
    const allocator = std.testing.allocator;

    // v.graphemeAt('cafe\u0301', 3) → 'e\u0301'
    const result = try graphemeAt(allocator, "cafe\u{0301}", 3);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("e\u{0301}", result);
}

test "graphemeAt - multiple combining marks" {
    const allocator = std.testing.allocator;

    // v.graphemeAt('foo\u0303\u035C\u035D\u035Ebar', 2) → 'o\u0303\u035C\u035D\u035E'
    const result = try graphemeAt(allocator, "foo\u{0303}\u{035C}\u{035D}\u{035E}bar", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("o\u{0303}\u{035C}\u{035D}\u{035E}", result);
}

test "graphemeAt - astral with combining marks" {
    const allocator = std.testing.allocator;

    // v.graphemeAt('foo\uD834\uDF06\u0303\u035C\u035D\u035Ebar', 3) → '\uD834\uDF06\u0303\u035C\u035D\u035E'
    const result = try graphemeAt(allocator, "foo\u{1D306}\u{0303}\u{035C}\u{035D}\u{035E}bar", 3);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\u{1D306}\u{0303}\u{035C}\u{035D}\u{035E}", result);
}

test "graphemeAt - truncated tail astral with marks" {
    const allocator = std.testing.allocator;

    // v.graphemeAt('foo\uD834\uDF06\u0303\u035C\u035D\u035Ebar\uD834\uDF06\u0303\u035C\u035D', 7)
    //   → '\uD834\uDF06\u0303\u035C\u035D'
    const result = try graphemeAt(allocator, "foo\u{1D306}\u{0303}\u{035C}\u{035D}\u{035E}bar\u{1D306}\u{0303}\u{035C}\u{035D}", 7);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\u{1D306}\u{0303}\u{035C}\u{035D}", result);
}

test "graphemeAt - out of bounds returns empty" {
    const allocator = std.testing.allocator;

    const result = try graphemeAt(allocator, "rain", 10);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "graphemeAt - default position 0" {
    const allocator = std.testing.allocator;

    const result = try graphemeAt(allocator, "rain", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("r", result);
}

test "graphemeAt - empty string" {
    const allocator = std.testing.allocator;

    const result = try graphemeAt(allocator, "", 0);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

// ---------------------------------------------------------------------------
// invalid UTF-8 / codepoint-boundary safety
// ---------------------------------------------------------------------------

test "first - invalid UTF-8 byte is kept as its own unit" {
    const allocator = std.testing.allocator;

    // 'a', then a lone continuation byte (invalid on its own), then 'b'.
    const result = try first(allocator, "a\x80b", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("a\x80", result);
}

test "last - invalid UTF-8 byte is kept as its own unit" {
    const allocator = std.testing.allocator;

    const result = try last(allocator, "a\x80b", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\x80b", result);
}

test "truncate - never splits a multi-byte character" {
    const allocator = std.testing.allocator;

    // "café" = c,a,f,é (é is 2 bytes: 0xC3 0xA9). Byte offset 4 lands mid-é;
    // with a codepoint-safe truncation point it must round down to 3.
    const result = try truncate(allocator, "café", 4, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("caf", result);
    try std.testing.expect(std.unicode.utf8ValidateSlice(result));
}

test "truncate - end string longer than length does not overflow" {
    const allocator = std.testing.allocator;

    // Previously: `length - end.len` underflowed (usize) and panicked.
    const result = try truncate(allocator, "hello world", 2, "(more)");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("(more)", result);
}

test "prune - end string longer than length does not overflow" {
    const allocator = std.testing.allocator;

    const result = try prune(allocator, "hello world", 2, "(more)");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("(more)", result);
}
