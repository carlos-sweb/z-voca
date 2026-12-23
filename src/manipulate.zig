//! String manipulation functions, emulating voca.js's "Manipulate" chapter.
//! https://vocajs.com/#Manipulate
//!
//! Wraps z-string's transform/padding modules and provides:
//! - insert: insert a string at a byte position
//! - splice: remove characters from a position, insert replacement
//! - reverse: reverse string by UTF-8 codepoints (not bytes)
//! - repeat: repeat a string N times
//! - pad: center-pad a string to a target length
//! - padLeft: left-pad a string to a target length (wraps z-string padStart)
//! - padRight: right-pad a string to a target length (wraps z-string padEnd)
//! - replace: replace first occurrence of a search string (supports regex)
//! - replaceAll: replace all occurrences of a search string (supports regex)
//! - trim: remove whitespace from both ends (wraps z-string trimming.trim)
//! - trimLeft: remove whitespace from the start (wraps z-string trimming.trimStart)
//! - trimRight: remove whitespace from the end (wraps z-string trimming.trimEnd)
//! - latinise: remove diacritics from Latin/Cyrillic characters, replacing with ASCII
//! - slugify: convert a string to a URL-friendly slug
//! - tr: character transliteration (map codepoints from→to)
//! - wordWrap: line breaking at width with optional cut-long-words

const std = @import("std");
const Allocator = std.mem.Allocator;
const zstring = @import("zstring");
const util = @import("util.zig");
const regex = @import("regex_util.zig");

/// Inserts `toInsert` into `str` at the given byte `position`.
/// Result: str[0..position] + toInsert + str[position..]
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` or `Overflow` when the output size cannot fit usize.
pub fn insert(allocator: Allocator, str: []const u8, toInsert: []const u8, position: usize) ![]u8 {
    // Clamp position to string length
    const pos = @min(position, str.len);

    const before = str[0..pos];
    const after = str[pos..];

    const prefix_len = try std.math.add(usize, before.len, toInsert.len);
    const total_len = try std.math.add(usize, prefix_len, after.len);
    const result = try allocator.alloc(u8, total_len);
    @memcpy(result[0..before.len], before);
    @memcpy(result[before.len..prefix_len], toInsert);
    @memcpy(result[prefix_len..], after);
    return result;
}

/// Removes `howMany` characters starting at byte `start`, then inserts `replacement`.
/// `start` is a byte index. `howMany` is a character (codepoint) count.
/// If `howMany` is null, removes to the end of the string.
/// If `replacement` is null, no characters are inserted.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` or `Overflow` when the output size cannot fit usize.
pub fn splice(allocator: Allocator, str: []const u8, start: usize, howMany: ?usize, replacement: ?[]const u8) ![]u8 {
    // Clamp start to string length
    const s = @min(start, str.len);

    // Calculate the byte position after removing `howMany` codepoints from `s`
    var end_byte: usize = s;
    if (howMany) |count| {
        var chars_removed: usize = 0;
        while (chars_removed < count) {
            _ = util.nextCodepoint(str, &end_byte) orelse break;
            chars_removed += 1;
        }
    } else {
        // null howMany = remove to end
        end_byte = str.len;
    }

    const before = str[0..s];
    const after = str[end_byte..];
    const repl = replacement orelse "";

    const prefix_len = try std.math.add(usize, before.len, repl.len);
    const total_len = try std.math.add(usize, prefix_len, after.len);
    const result = try allocator.alloc(u8, total_len);
    @memcpy(result[0..before.len], before);
    @memcpy(result[before.len..prefix_len], repl);
    @memcpy(result[prefix_len..], after);
    return result;
}

/// Reverses the string by UTF-8 codepoints (not bytes).
/// Multi-byte codepoints are preserved intact.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn reverse(allocator: Allocator, str: []const u8) ![]u8 {
    if (str.len == 0) return allocator.dupe(u8, str);

    const result = try allocator.alloc(u8, str.len);
    var write_pos = str.len;
    var i: usize = 0;
    while (util.nextCodepoint(str, &i)) |cp| {
        write_pos -= cp.bytes.len;
        @memcpy(result[write_pos..][0..cp.bytes.len], cp.bytes);
    }
    return result;
}

/// Repeats `str` the given number of times.
/// Wraps zstring.transform.repeat.
/// Negative count returns an error.
/// The returned string must be freed by the caller.
/// Errors: `InvalidCount` for negative counts; `OutOfMemory` for allocation
/// failure or output-size overflow.
pub fn repeat(allocator: Allocator, str: []const u8, count: isize) ![]u8 {
    return try zstring.transform.repeat(allocator, str, count);
}

/// Pads `str` on both sides to reach `target_length` (measured in UTF-16 code units, matching voca.js).
/// The `padString` is applied cyclically. If null, defaults to space.
/// Left side gets `(target - len) / 2` padding units; right side gets the remainder.
/// If `str` is already at or beyond `target_length`, returns a copy unchanged.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn pad(allocator: Allocator, str: []const u8, target_length: usize, padString: ?[]const u8) ![]u8 {
    const str_len = zstring.utf16.lengthUtf16(str);

    if (str_len >= target_length) {
        return allocator.dupe(u8, str);
    }

    const pad_str = padString orelse " ";
    if (pad_str.len == 0) {
        return allocator.dupe(u8, str);
    }

    const total_pad = target_length - str_len;
    const left_pad_len: usize = total_pad / 2;
    const right_pad_len: usize = total_pad - left_pad_len;

    // Build left padding using padStart on empty string
    const left_pad = try zstring.padding.padStart(allocator, "", @intCast(left_pad_len), pad_str);
    defer allocator.free(left_pad);

    // Build right padding using padEnd on empty string
    const right_pad = try zstring.padding.padEnd(allocator, "", @intCast(right_pad_len), pad_str);
    defer allocator.free(right_pad);

    // Concatenate: left_pad + str + right_pad
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    try result.appendSlice(allocator, left_pad);
    try result.appendSlice(allocator, str);
    try result.appendSlice(allocator, right_pad);

    return result.toOwnedSlice(allocator);
}

/// Pads the start of `str` with `padString` to reach `target_length` (UTF-16 code units).
/// Wraps zstring.padding.padStart.
/// If null padString, defaults to space.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn padLeft(allocator: Allocator, str: []const u8, target_length: usize, padString: ?[]const u8) ![]u8 {
    return try zstring.padding.padStart(allocator, str, @intCast(target_length), padString);
}

/// Pads the end of `str` with `padString` to reach `target_length` (UTF-16 code units).
/// Wraps zstring.padding.padEnd.
/// If null padString, defaults to space.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn padRight(allocator: Allocator, str: []const u8, target_length: usize, padString: ?[]const u8) ![]u8 {
    return try zstring.padding.padEnd(allocator, str, @intCast(target_length), padString);
}

/// Replaces the first occurrence of `search` in `str` with `replacement`.
/// Uses the shared streaming regex adapter, with the legacy literal fallback.
/// Supports $n expansion in replacement: $1-$9 (capture groups), $0/$& (full match), $$ (literal $).
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn replace(allocator: Allocator, str: []const u8, search: []const u8, replacement: []const u8) ![]const u8 {
    return regex.replace(allocator, str, search, replacement, false, std.mem.indexOfScalar(u8, replacement, '$') != null);
}

/// Replaces all occurrences of `search` in `str` with `replacement`.
/// Streams regex matches and writes the final result without copying captures.
/// Supports $n expansion in replacement: $1-$9 (capture groups), $0/$& (full match), $$ (literal $).
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn replaceAll(allocator: Allocator, str: []const u8, search: []const u8, replacement: []const u8) ![]const u8 {
    // Special case: empty search pattern
    // JS semantics: empty string matches between every character AND at the end
    // Node: "hello".replaceAll("", "xyz") → "xyzhxyzexyzlxyzlxyzoxyz"
    if (search.len == 0) {
        var result: std.ArrayList(u8) = .empty;
        errdefer result.deinit(allocator);

        // Insert replacement before each UTF-8 codepoint and at the end
        var i: usize = 0;
        while (util.nextCodepoint(str, &i)) |cp| {
            try result.appendSlice(allocator, replacement);
            try result.appendSlice(allocator, cp.bytes);
        }
        try result.appendSlice(allocator, replacement);

        return result.toOwnedSlice(allocator);
    }

    return regex.replace(allocator, str, search, replacement, true, std.mem.indexOfScalar(u8, replacement, '$') != null);
}

/// Removes whitespace from both ends of `str`.
/// Wraps zstring.trimming.trim.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn trim(allocator: Allocator, str: []const u8) ![]u8 {
    return try zstring.trimming.trim(allocator, str);
}

/// Removes whitespace from the beginning of `str`.
/// Wraps zstring.trimming.trimStart.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn trimLeft(allocator: Allocator, str: []const u8) ![]u8 {
    return try zstring.trimming.trimStart(allocator, str);
}

/// Removes whitespace from the end of `str`.
/// Wraps zstring.trimming.trimEnd.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn trimRight(allocator: Allocator, str: []const u8) ![]u8 {
    return try zstring.trimming.trimEnd(allocator, str);
}

fn containsCodepoint(haystack: []const u8, needle: []const u8) bool {
    var i: usize = 0;
    while (util.nextCodepoint(haystack, &i)) |cp| {
        if (std.mem.eql(u8, cp.bytes, needle)) return true;
    }
    return false;
}

/// Removes characters in `chars` from both ends of `str` (matching voca.js's
/// `v.trim(str, whitespace)`). If `chars` is null, trims default whitespace;
/// if `chars` is empty, returns a copy of `str` unchanged.
pub fn trimChars(allocator: Allocator, str: []const u8, chars: ?[]const u8) ![]u8 {
    const ws = chars orelse return trim(allocator, str);
    if (ws.len == 0 or str.len == 0) return allocator.dupe(u8, str);

    var start: usize = 0;
    while (start < str.len) {
        const next_pos = start;
        var cur = next_pos;
        const cp = util.nextCodepoint(str, &cur) orelse break;
        if (!containsCodepoint(ws, cp.bytes)) break;
        start = cur;
    }

    var end: usize = str.len;
    var scan: usize = start;
    var last_non_match_end: usize = start;
    while (util.nextCodepoint(str, &scan)) |cp| {
        if (!containsCodepoint(ws, cp.bytes)) last_non_match_end = scan;
    }
    end = last_non_match_end;

    return allocator.dupe(u8, str[start..end]);
}

/// Removes characters in `chars` from the start of `str` (matching voca.js's
/// `v.trimLeft(str, whitespace)`). If `chars` is null, trims default whitespace.
pub fn trimLeftChars(allocator: Allocator, str: []const u8, chars: ?[]const u8) ![]u8 {
    const ws = chars orelse return trimLeft(allocator, str);
    if (ws.len == 0 or str.len == 0) return allocator.dupe(u8, str);

    var start: usize = 0;
    while (start < str.len) {
        var cur = start;
        const cp = util.nextCodepoint(str, &cur) orelse break;
        if (!containsCodepoint(ws, cp.bytes)) break;
        start = cur;
    }
    return allocator.dupe(u8, str[start..]);
}

/// Removes characters in `chars` from the end of `str` (matching voca.js's
/// `v.trimRight(str, whitespace)`). If `chars` is null, trims default whitespace.
pub fn trimRightChars(allocator: Allocator, str: []const u8, chars: ?[]const u8) ![]u8 {
    const ws = chars orelse return trimRight(allocator, str);
    if (ws.len == 0 or str.len == 0) return allocator.dupe(u8, str);

    var scan: usize = 0;
    var last_non_match_end: usize = 0;
    while (util.nextCodepoint(str, &scan)) |cp| {
        if (!containsCodepoint(ws, cp.bytes)) last_non_match_end = scan;
    }
    return allocator.dupe(u8, str[0..last_non_match_end]);
}

/// Transliterates characters in `str` by mapping each codepoint in `from` to the
/// corresponding codepoint in `to`. If `from` has more codepoints than `to`, the
/// extra codepoints in `from` are deleted (mapped to empty string).
/// Characters not found in `from` are passed through unchanged.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn tr(allocator: Allocator, str: []const u8, from: []const u8, to: []const u8) ![]u8 {
    // Parse `from` into codepoint byte slices
    var from_cps: std.ArrayList([]const u8) = .empty;
    defer from_cps.deinit(allocator);

    var i: usize = 0;
    while (util.nextCodepoint(from, &i)) |cp| {
        try from_cps.append(allocator, cp.bytes);
    }

    // Parse `to` into codepoint byte slices
    var to_cps: std.ArrayList([]const u8) = .empty;
    defer to_cps.deinit(allocator);

    i = 0;
    while (util.nextCodepoint(to, &i)) |cp| {
        try to_cps.append(allocator, cp.bytes);
    }

    // Build result by iterating codepoints in str
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    i = 0;
    while (util.nextCodepoint(str, &i)) |decoded| {
        const cp = decoded.bytes;

        // Search for this codepoint in `from`
        var found: bool = false;
        for (0..from_cps.items.len) |j| {
            if (std.mem.eql(u8, cp, from_cps.items[j])) {
                // If j < to_cps.len, replace with to[j]; otherwise delete (append nothing)
                if (j < to_cps.items.len) {
                    try result.appendSlice(allocator, to_cps.items[j]);
                }
                // If j >= to_cps.len, the char is deleted (append nothing)
                found = true;
                break;
            }
        }

        if (!found) {
            try result.appendSlice(allocator, cp);
        }
    }

    return result.toOwnedSlice(allocator);
}

/// Wraps `str` to a given `width` by inserting `newline` at word boundaries.
/// If `cut` is true, words longer than `width` are broken at the width boundary.
/// Default width: 75, default newline: "\n", default cut: false.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn wordWrap(allocator: Allocator, str: []const u8, width: ?usize, newline_str: ?[]const u8, cut: ?bool) ![]u8 {
    const w = width orelse 75;
    const nl = newline_str orelse "\n";
    const should_cut = cut orelse false;

    if (str.len == 0 or w == 0) {
        return allocator.dupe(u8, str);
    }

    // Split by whitespace into words
    var words: std.ArrayList([]const u8) = .empty;
    defer words.deinit(allocator);

    var i: usize = 0;
    while (i < str.len) {
        // Skip whitespace
        while (i < str.len and std.ascii.isWhitespace(str[i])) {
            i += 1;
        }
        if (i >= str.len) break;

        // Find end of word
        const start = i;
        while (i < str.len and !std.ascii.isWhitespace(str[i])) {
            i += 1;
        }
        try words.append(allocator, str[start..i]);
    }

    if (words.items.len == 0) {
        return allocator.dupe(u8, str);
    }

    // Build wrapped output
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    var line_len: usize = 0;
    var first_on_line: bool = true;

    for (words.items) |word| {
        if (should_cut and word.len > w) {
            // Flush current line before cutting
            if (!first_on_line) {
                try result.appendSlice(allocator, nl);
                first_on_line = true;
                line_len = 0;
            }

            // Emit chunks cut strictly on UTF-8 codepoint boundaries, always
            // advancing by at least one codepoint to avoid infinite loops if a
            // single codepoint occupies more bytes than `w`.
            var remaining = word;
            while (remaining.len > w) {
                var cut_at: usize = 0;
                while (cut_at < remaining.len) {
                    var next_pos = cut_at;
                    _ = util.nextCodepoint(remaining, &next_pos) orelse break;
                    if (next_pos > w and cut_at > 0) break;
                    cut_at = next_pos;
                    if (cut_at >= w) break;
                }
                try result.appendSlice(allocator, remaining[0..cut_at]);
                remaining = remaining[cut_at..];
                if (remaining.len > 0) {
                    try result.appendSlice(allocator, nl);
                } else {
                    line_len = cut_at;
                    first_on_line = false;
                }
            }
            // Emit leftover (fits within width)
            if (remaining.len > 0) {
                try result.appendSlice(allocator, remaining);
                line_len = remaining.len;
                first_on_line = false;
            }
        } else {
            // Normal word: start new line if it doesn't fit
            if (!first_on_line and line_len + 1 + word.len > w) {
                try result.appendSlice(allocator, nl);
                first_on_line = true;
                line_len = 0;
            }

            if (first_on_line) {
                try result.appendSlice(allocator, word);
                line_len = word.len;
                first_on_line = false;
            } else {
                try result.appendSlice(allocator, " ");
                try result.appendSlice(allocator, word);
                line_len += 1 + word.len;
            }
        }
    }

    return result.toOwnedSlice(allocator);
}

/// Reverses the graphemes (base characters plus any following combining
/// marks) in `str`. Mirrors voca's `reverseGrapheme`.
/// Errors: `OutOfMemory` if allocation fails.
pub fn reverseGrapheme(allocator: Allocator, str: []const u8) ![]u8 {
    const result = try allocator.alloc(u8, str.len);
    var write_pos = str.len;
    var idx: usize = 0;
    while (util.nextGrapheme(str, &idx)) |g| {
        write_pos -= g.len;
        @memcpy(result[write_pos..][0..g.len], g);
    }
    return result;
}

// ============================================================================
// Tests
// ============================================================================

test "insert - basic" {
    const allocator = std.testing.allocator;

    // v.insert('ct', 'a', 1) → 'cat'
    const result = try insert(allocator, "ct", "a", 1);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("cat", result);
}

test "insert - at end" {
    const allocator = std.testing.allocator;

    // v.insert('sunny', ' day', 5) → 'sunny day'
    const result = try insert(allocator, "sunny", " day", 5);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("sunny day", result);
}

test "insert - at beginning" {
    const allocator = std.testing.allocator;

    const result = try insert(allocator, "world", "hello ", 0);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world", result);
}

test "insert - empty string" {
    const allocator = std.testing.allocator;

    const result = try insert(allocator, "", "hello", 0);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "insert - empty toInsert" {
    const allocator = std.testing.allocator;

    const result = try insert(allocator, "hello", "", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "insert - position beyond string length" {
    const allocator = std.testing.allocator;

    // Position clamped to string length
    const result = try insert(allocator, "hi", "!", 100);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hi!", result);
}

test "insert - emoji" {
    const allocator = std.testing.allocator;

    // Insert after the emoji (4 bytes)
    const result = try insert(allocator, "😀world", "hello", 4);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀helloworld", result);
}

test "insert - Unicode BMP" {
    const allocator = std.testing.allocator;

    // 'é' is 2 bytes in UTF-8, "café" is 5 bytes total
    // Insert at byte position 5 (after é)
    const result = try insert(allocator, "café", "!", 5);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("café!", result);
}

// ============================================================================
// splice tests
// ============================================================================

test "splice - basic replacement" {
    const allocator = std.testing.allocator;

    // v.splice('hello world', 0, 5, 'goodbye') → 'goodbye world'
    const result = try splice(allocator, "hello world", 0, 5, "goodbye");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("goodbye world", result);
}

test "splice - remove only (no replacement)" {
    const allocator = std.testing.allocator;

    const result = try splice(allocator, "hello world", 5, 6, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "splice - insert only (howMany=0)" {
    const allocator = std.testing.allocator;

    const result = try splice(allocator, "hello", 5, 0, " world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world", result);
}

test "splice - null howMany removes to end" {
    const allocator = std.testing.allocator;

    const result = try splice(allocator, "hello world", 5, null, " Zig");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello Zig", result);
}

test "splice - empty string" {
    const allocator = std.testing.allocator;

    const result = try splice(allocator, "", 0, 0, "hello");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "splice - start beyond string length" {
    const allocator = std.testing.allocator;

    const result = try splice(allocator, "hi", 100, 5, "!");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hi!", result);
}

test "splice - emoji (multi-byte codepoints)" {
    const allocator = std.testing.allocator;

    // "😀ab" has 3 codepoints: 😀 (4 bytes), a (1 byte), b (1 byte)
    // Remove 1 codepoint (😀) from position 0, insert "X"
    const result = try splice(allocator, "😀ab", 0, 1, "X");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Xab", result);
}

test "splice - Unicode BMP" {
    const allocator = std.testing.allocator;

    // "café" has 4 codepoints: c, a, f, é (2 bytes)
    // Remove 1 codepoint (é) from position 3, insert "E"
    const result = try splice(allocator, "café", 3, 1, "E");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("cafE", result);
}

// ============================================================================
// reverse tests
// ============================================================================

test "reverse - basic" {
    const allocator = std.testing.allocator;

    // v.reverse('hello') → 'olleh'
    const result = try reverse(allocator, "hello");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("olleh", result);
}

test "reverse - empty string" {
    const allocator = std.testing.allocator;

    const result = try reverse(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "reverse - single character" {
    const allocator = std.testing.allocator;

    const result = try reverse(allocator, "a");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("a", result);
}

test "reverse - emoji (codepoints preserved)" {
    const allocator = std.testing.allocator;

    // v.reverse('😀ab') → 'ba😀'
    const result = try reverse(allocator, "😀ab");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("ba😀", result);
}

test "reverse - multiple emoji" {
    const allocator = std.testing.allocator;

    const result = try reverse(allocator, "😀😃😎");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😎😃😀", result);
}

test "reverse - Unicode BMP" {
    const allocator = std.testing.allocator;

    // "café" reversed → "éfac"
    const result = try reverse(allocator, "café");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("éfac", result);
}

test "reverse - CJK characters" {
    const allocator = std.testing.allocator;

    // "你好世界" reversed → "界世好你"
    const result = try reverse(allocator, "你好世界");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("界世好你", result);
}

test "reverse - mixed ASCII and multi-byte" {
    const allocator = std.testing.allocator;

    // "a😀bé" reversed → "éb😀a"
    const result = try reverse(allocator, "a😀bé");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("éb😀a", result);
}

// ============================================================================
// repeat tests
// ============================================================================

test "repeat - basic" {
    const allocator = std.testing.allocator;

    // v.repeat('w', 3) → 'www'
    const result = try repeat(allocator, "w", 3);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("www", result);
}

test "repeat - zero count" {
    const allocator = std.testing.allocator;

    // v.repeat('world', 0) → ''
    const result = try repeat(allocator, "world", 0);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "repeat - one count" {
    const allocator = std.testing.allocator;

    const result = try repeat(allocator, "hello", 1);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "repeat - empty string" {
    const allocator = std.testing.allocator;

    const result = try repeat(allocator, "", 5);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "repeat - negative count returns error" {
    const allocator = std.testing.allocator;

    try std.testing.expectError(error.InvalidCount, repeat(allocator, "hello", -1));
}

test "repeat - emoji" {
    const allocator = std.testing.allocator;

    const result = try repeat(allocator, "😀", 3);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀😀😀", result);
}

test "repeat - Unicode BMP" {
    const allocator = std.testing.allocator;

    const result = try repeat(allocator, "é", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("éé", result);
}

test "repeat - multi-char string" {
    const allocator = std.testing.allocator;

    // v.repeat('abc', 2) → 'abcabc'
    const result = try repeat(allocator, "abc", 2);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("abcabc", result);
}

// ============================================================================
// pad tests
// ============================================================================

test "pad - basic with default space" {
    const allocator = std.testing.allocator;

    // v.pad('dog', 5) → ' dog '
    const result = try pad(allocator, "dog", 5, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings(" dog ", result);
}

test "pad - single-char pad string" {
    const allocator = std.testing.allocator;

    // v.pad('bird', 6, '-') → '-bird-'
    const result = try pad(allocator, "bird", 6, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("-bird-", result);
}

test "pad - multi-char pad string" {
    const allocator = std.testing.allocator;

    // v.pad('cat', 6, '-=') → '-cat-='
    // str_len=3, total_pad=3, left=1, right=2
    // left: '-' (1 unit from '-='), right: '-=' (2 units from '-=')
    const result = try pad(allocator, "cat", 6, "-=");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("-cat-=", result);
}

test "pad - already long enough" {
    const allocator = std.testing.allocator;

    // String longer than target → returned unchanged
    const result = try pad(allocator, "hello", 3, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "pad - exact target length" {
    const allocator = std.testing.allocator;

    const result = try pad(allocator, "abc", 3, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("abc", result);
}

test "pad - empty string" {
    const allocator = std.testing.allocator;

    // v.pad('', 3, 'x') → 'xxx'
    // str_len=0, total_pad=3, left=1, right=2
    // left: 'x', right: 'xx' → 'xxx'
    const result = try pad(allocator, "", 3, "x");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("xxx", result);
}

test "pad - empty pad string" {
    const allocator = std.testing.allocator;

    // Empty pad string → return copy unchanged
    const result = try pad(allocator, "dog", 5, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("dog", result);
}

test "pad - emoji" {
    const allocator = std.testing.allocator;

    // '😀' is 2 UTF-16 code units (surrogate pair)
    // pad('😀', 4, '-') → str_len=2, total_pad=2, left=1, right=1
    // Result: '-' + '😀' + '-'
    const result = try pad(allocator, "😀", 4, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("-😀-", result);
}

test "pad - odd padding (right gets extra)" {
    const allocator = std.testing.allocator;

    // 'ab' (len=2), target=5, total_pad=3, left=1, right=2
    // pad string 'xy': left='x', right='xy'
    // Result: 'x' + 'ab' + 'xy' = 'xabxy'
    const result = try pad(allocator, "ab", 5, "xy");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("xabxy", result);
}

// ============================================================================
// padLeft tests
// ============================================================================

test "padLeft - basic with default space" {
    const allocator = std.testing.allocator;

    // v.padLeft('dog', 5) → '  dog'
    const result = try padLeft(allocator, "dog", 5, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("  dog", result);
}

test "padLeft - single-char pad string" {
    const allocator = std.testing.allocator;

    // v.padLeft('bird', 6, '-') → '--bird'
    const result = try padLeft(allocator, "bird", 6, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("--bird", result);
}

test "padLeft - multi-char pad string" {
    const allocator = std.testing.allocator;

    // v.padLeft('cat', 6, '-=') → '-=-cat'
    const result = try padLeft(allocator, "cat", 6, "-=");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("-=-cat", result);
}

test "padLeft - already long enough" {
    const allocator = std.testing.allocator;

    const result = try padLeft(allocator, "hello", 3, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "padLeft - empty string" {
    const allocator = std.testing.allocator;

    // padLeft('', 3, 'x') → 'xxx'
    const result = try padLeft(allocator, "", 3, "x");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("xxx", result);
}

test "padLeft - emoji" {
    const allocator = std.testing.allocator;

    // '😀' is 2 UTF-16 code units
    // padLeft('😀', 4, '-') → '--😀' (need 2 more UTF-16 units)
    const result = try padLeft(allocator, "😀", 4, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("--😀", result);
}

// ============================================================================
// padRight tests
// ============================================================================

test "padRight - basic with default space" {
    const allocator = std.testing.allocator;

    // v.padRight('dog', 5) → 'dog  '
    const result = try padRight(allocator, "dog", 5, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("dog  ", result);
}

test "padRight - single-char pad string" {
    const allocator = std.testing.allocator;

    // v.padRight('bird', 6, '-') → 'bird--'
    const result = try padRight(allocator, "bird", 6, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("bird--", result);
}

test "padRight - multi-char pad string" {
    const allocator = std.testing.allocator;

    // v.padRight('cat', 6, '-=') → 'cat-=-'
    const result = try padRight(allocator, "cat", 6, "-=");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("cat-=-", result);
}

test "padRight - already long enough" {
    const allocator = std.testing.allocator;

    const result = try padRight(allocator, "hello", 3, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "padRight - empty string" {
    const allocator = std.testing.allocator;

    // padRight('', 3, 'x') → 'xxx'
    const result = try padRight(allocator, "", 3, "x");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("xxx", result);
}

test "padRight - emoji" {
    const allocator = std.testing.allocator;

    // '😀' is 2 UTF-16 code units
    // padRight('😀', 4, '-') → '😀--' (need 2 more UTF-16 units)
    const result = try padRight(allocator, "😀", 4, "-");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("😀--", result);
}

// ============================================================================
// latinise
// ============================================================================

const DiacriticEntry = struct {
    cp: u21,
    repl: []const u8,
};

/// Sorted mapping table for diacritic → ASCII replacement.
/// Covers Latin-1 Supplement (U+00C0–U+00FF), Latin Extended-A (U+0100–U+017F),
/// and Cyrillic (U+0401–U+0451).
const diacritic_map = [_]DiacriticEntry{
    // Latin-1 Supplement (U+00C0–U+00FF)
    .{ .cp = 0x00C0, .repl = "A" }, // À
    .{ .cp = 0x00C1, .repl = "A" }, // Á
    .{ .cp = 0x00C2, .repl = "A" }, // Â
    .{ .cp = 0x00C3, .repl = "A" }, // Ã
    .{ .cp = 0x00C4, .repl = "A" }, // Ä
    .{ .cp = 0x00C5, .repl = "A" }, // Å
    .{ .cp = 0x00C6, .repl = "AE" }, // Æ
    .{ .cp = 0x00C7, .repl = "C" }, // Ç
    .{ .cp = 0x00C8, .repl = "E" }, // È
    .{ .cp = 0x00C9, .repl = "E" }, // É
    .{ .cp = 0x00CA, .repl = "E" }, // Ê
    .{ .cp = 0x00CB, .repl = "E" }, // Ë
    .{ .cp = 0x00CC, .repl = "I" }, // Ì
    .{ .cp = 0x00CD, .repl = "I" }, // Í
    .{ .cp = 0x00CE, .repl = "I" }, // Î
    .{ .cp = 0x00CF, .repl = "I" }, // Ï
    .{ .cp = 0x00D0, .repl = "D" }, // Ð
    .{ .cp = 0x00D1, .repl = "N" }, // Ñ
    .{ .cp = 0x00D2, .repl = "O" }, // Ò
    .{ .cp = 0x00D3, .repl = "O" }, // Ó
    .{ .cp = 0x00D4, .repl = "O" }, // Ô
    .{ .cp = 0x00D5, .repl = "O" }, // Õ
    .{ .cp = 0x00D6, .repl = "O" }, // Ö
    .{ .cp = 0x00D8, .repl = "O" }, // Ø
    .{ .cp = 0x00D9, .repl = "U" }, // Ù
    .{ .cp = 0x00DA, .repl = "U" }, // Ú
    .{ .cp = 0x00DB, .repl = "U" }, // Û
    .{ .cp = 0x00DC, .repl = "U" }, // Ü
    .{ .cp = 0x00DD, .repl = "Y" }, // Ý
    .{ .cp = 0x00DE, .repl = "Th" }, // Þ
    .{ .cp = 0x00DF, .repl = "ss" }, // ß
    .{ .cp = 0x00E0, .repl = "a" }, // à
    .{ .cp = 0x00E1, .repl = "a" }, // á
    .{ .cp = 0x00E2, .repl = "a" }, // â
    .{ .cp = 0x00E3, .repl = "a" }, // ã
    .{ .cp = 0x00E4, .repl = "a" }, // ä
    .{ .cp = 0x00E5, .repl = "a" }, // å
    .{ .cp = 0x00E6, .repl = "ae" }, // æ
    .{ .cp = 0x00E7, .repl = "c" }, // ç
    .{ .cp = 0x00E8, .repl = "e" }, // è
    .{ .cp = 0x00E9, .repl = "e" }, // é
    .{ .cp = 0x00EA, .repl = "e" }, // ê
    .{ .cp = 0x00EB, .repl = "e" }, // ë
    .{ .cp = 0x00EC, .repl = "i" }, // ì
    .{ .cp = 0x00ED, .repl = "i" }, // í
    .{ .cp = 0x00EE, .repl = "i" }, // î
    .{ .cp = 0x00EF, .repl = "i" }, // ï
    .{ .cp = 0x00F0, .repl = "d" }, // ð
    .{ .cp = 0x00F1, .repl = "n" }, // ñ
    .{ .cp = 0x00F2, .repl = "o" }, // ò
    .{ .cp = 0x00F3, .repl = "o" }, // ó
    .{ .cp = 0x00F4, .repl = "o" }, // ô
    .{ .cp = 0x00F5, .repl = "o" }, // õ
    .{ .cp = 0x00F6, .repl = "o" }, // ö
    .{ .cp = 0x00F8, .repl = "o" }, // ø
    .{ .cp = 0x00F9, .repl = "u" }, // ù
    .{ .cp = 0x00FA, .repl = "u" }, // ú
    .{ .cp = 0x00FB, .repl = "u" }, // û
    .{ .cp = 0x00FC, .repl = "u" }, // ü
    .{ .cp = 0x00FD, .repl = "y" }, // ý
    .{ .cp = 0x00FE, .repl = "th" }, // þ
    .{ .cp = 0x00FF, .repl = "y" }, // ÿ
    // Latin Extended-A (U+0100–U+017F)
    .{ .cp = 0x0100, .repl = "A" }, // Ā
    .{ .cp = 0x0101, .repl = "a" }, // ā
    .{ .cp = 0x0102, .repl = "A" }, // Ă
    .{ .cp = 0x0103, .repl = "a" }, // ă
    .{ .cp = 0x0104, .repl = "A" }, // Ą
    .{ .cp = 0x0105, .repl = "a" }, // ą
    .{ .cp = 0x0106, .repl = "C" }, // Ć
    .{ .cp = 0x0107, .repl = "c" }, // ć
    .{ .cp = 0x0108, .repl = "C" }, // Ĉ
    .{ .cp = 0x0109, .repl = "c" }, // ĉ
    .{ .cp = 0x010A, .repl = "C" }, // Ċ
    .{ .cp = 0x010B, .repl = "c" }, // ċ
    .{ .cp = 0x010C, .repl = "C" }, // Č
    .{ .cp = 0x010D, .repl = "c" }, // č
    .{ .cp = 0x010E, .repl = "D" }, // Ď
    .{ .cp = 0x010F, .repl = "d" }, // ď
    .{ .cp = 0x0110, .repl = "D" }, // Đ
    .{ .cp = 0x0111, .repl = "d" }, // đ
    .{ .cp = 0x0112, .repl = "E" }, // Ē
    .{ .cp = 0x0113, .repl = "e" }, // ē
    .{ .cp = 0x0114, .repl = "E" }, // Ĕ
    .{ .cp = 0x0115, .repl = "e" }, // ĕ
    .{ .cp = 0x0116, .repl = "E" }, // Ė
    .{ .cp = 0x0117, .repl = "e" }, // ė
    .{ .cp = 0x0118, .repl = "E" }, // Ę
    .{ .cp = 0x0119, .repl = "e" }, // ę
    .{ .cp = 0x011A, .repl = "E" }, // Ě
    .{ .cp = 0x011B, .repl = "e" }, // ě
    .{ .cp = 0x011C, .repl = "G" }, // Ĝ
    .{ .cp = 0x011D, .repl = "g" }, // ĝ
    .{ .cp = 0x011E, .repl = "G" }, // Ğ
    .{ .cp = 0x011F, .repl = "g" }, // ğ
    .{ .cp = 0x0120, .repl = "G" }, // Ġ
    .{ .cp = 0x0121, .repl = "g" }, // ġ
    .{ .cp = 0x0122, .repl = "G" }, // Ģ
    .{ .cp = 0x0123, .repl = "g" }, // ģ
    .{ .cp = 0x0124, .repl = "H" }, // Ĥ
    .{ .cp = 0x0125, .repl = "h" }, // ĥ
    .{ .cp = 0x0126, .repl = "H" }, // Ħ
    .{ .cp = 0x0127, .repl = "h" }, // ħ
    .{ .cp = 0x0128, .repl = "I" }, // Ĩ
    .{ .cp = 0x0129, .repl = "i" }, // ĩ
    .{ .cp = 0x012A, .repl = "I" }, // Ī
    .{ .cp = 0x012B, .repl = "i" }, // ī
    .{ .cp = 0x012C, .repl = "I" }, // Ĭ
    .{ .cp = 0x012D, .repl = "i" }, // ĭ
    .{ .cp = 0x012E, .repl = "I" }, // Į
    .{ .cp = 0x012F, .repl = "i" }, // į
    .{ .cp = 0x0130, .repl = "I" }, // İ
    .{ .cp = 0x0131, .repl = "i" }, // ı
    .{ .cp = 0x0134, .repl = "J" }, // Ĵ
    .{ .cp = 0x0135, .repl = "j" }, // ĵ
    .{ .cp = 0x0136, .repl = "K" }, // Ķ
    .{ .cp = 0x0137, .repl = "k" }, // ķ
    .{ .cp = 0x0139, .repl = "L" }, // Ĺ
    .{ .cp = 0x013A, .repl = "l" }, // ĺ
    .{ .cp = 0x013B, .repl = "L" }, // Ļ
    .{ .cp = 0x013C, .repl = "l" }, // ļ
    .{ .cp = 0x013D, .repl = "L" }, // Ľ
    .{ .cp = 0x013E, .repl = "l" }, // ľ
    .{ .cp = 0x0141, .repl = "L" }, // Ł
    .{ .cp = 0x0142, .repl = "l" }, // ł
    .{ .cp = 0x0143, .repl = "N" }, // Ń
    .{ .cp = 0x0144, .repl = "n" }, // ń
    .{ .cp = 0x0145, .repl = "N" }, // Ņ
    .{ .cp = 0x0146, .repl = "n" }, // ņ
    .{ .cp = 0x0147, .repl = "N" }, // Ň
    .{ .cp = 0x0148, .repl = "n" }, // ň
    .{ .cp = 0x014A, .repl = "N" }, // Ŋ
    .{ .cp = 0x014B, .repl = "n" }, // ŋ
    .{ .cp = 0x014C, .repl = "O" }, // Ō
    .{ .cp = 0x014D, .repl = "o" }, // ō
    .{ .cp = 0x014E, .repl = "O" }, // Ŏ
    .{ .cp = 0x014F, .repl = "o" }, // ŏ
    .{ .cp = 0x0150, .repl = "O" }, // Ő
    .{ .cp = 0x0151, .repl = "o" }, // ő
    .{ .cp = 0x0152, .repl = "OE" }, // Œ
    .{ .cp = 0x0153, .repl = "oe" }, // œ
    .{ .cp = 0x0154, .repl = "R" }, // Ŕ
    .{ .cp = 0x0155, .repl = "r" }, // ŕ
    .{ .cp = 0x0156, .repl = "R" }, // Ŗ
    .{ .cp = 0x0157, .repl = "r" }, // ŗ
    .{ .cp = 0x0158, .repl = "R" }, // Ř
    .{ .cp = 0x0159, .repl = "r" }, // ř
    .{ .cp = 0x015A, .repl = "S" }, // Ś
    .{ .cp = 0x015B, .repl = "s" }, // ś
    .{ .cp = 0x015C, .repl = "S" }, // Ŝ
    .{ .cp = 0x015D, .repl = "s" }, // ŝ
    .{ .cp = 0x015E, .repl = "S" }, // Ş
    .{ .cp = 0x015F, .repl = "s" }, // ş
    .{ .cp = 0x0160, .repl = "S" }, // Š
    .{ .cp = 0x0161, .repl = "s" }, // š
    .{ .cp = 0x0162, .repl = "T" }, // Ţ
    .{ .cp = 0x0163, .repl = "t" }, // ţ
    .{ .cp = 0x0164, .repl = "T" }, // Ť
    .{ .cp = 0x0165, .repl = "t" }, // ť
    .{ .cp = 0x0166, .repl = "T" }, // Ŧ
    .{ .cp = 0x0167, .repl = "t" }, // ŧ
    .{ .cp = 0x0168, .repl = "U" }, // Ũ
    .{ .cp = 0x0169, .repl = "u" }, // ũ
    .{ .cp = 0x016A, .repl = "U" }, // Ū
    .{ .cp = 0x016B, .repl = "u" }, // ū
    .{ .cp = 0x016C, .repl = "U" }, // Ŭ
    .{ .cp = 0x016D, .repl = "u" }, // ŭ
    .{ .cp = 0x016E, .repl = "U" }, // Ů
    .{ .cp = 0x016F, .repl = "u" }, // ů
    .{ .cp = 0x0170, .repl = "U" }, // Ű
    .{ .cp = 0x0171, .repl = "u" }, // ű
    .{ .cp = 0x0172, .repl = "U" }, // Ų
    .{ .cp = 0x0173, .repl = "u" }, // ų
    .{ .cp = 0x0174, .repl = "W" }, // Ŵ
    .{ .cp = 0x0175, .repl = "w" }, // ŵ
    .{ .cp = 0x0176, .repl = "Y" }, // Ŷ
    .{ .cp = 0x0177, .repl = "y" }, // ŷ
    .{ .cp = 0x0178, .repl = "Y" }, // Ÿ
    .{ .cp = 0x0179, .repl = "Z" }, // Ź
    .{ .cp = 0x017A, .repl = "z" }, // ź
    .{ .cp = 0x017B, .repl = "Z" }, // Ż
    .{ .cp = 0x017C, .repl = "z" }, // ż
    .{ .cp = 0x017D, .repl = "Z" }, // Ž
    .{ .cp = 0x017E, .repl = "z" }, // ž
    // Cyrillic (U+0401, U+0410–U+044F, U+0451)
    .{ .cp = 0x0401, .repl = "Yo" }, // Ё
    .{ .cp = 0x0410, .repl = "A" }, // А
    .{ .cp = 0x0411, .repl = "B" }, // Б
    .{ .cp = 0x0412, .repl = "V" }, // В
    .{ .cp = 0x0413, .repl = "G" }, // Г
    .{ .cp = 0x0414, .repl = "D" }, // Д
    .{ .cp = 0x0415, .repl = "E" }, // Е
    .{ .cp = 0x0416, .repl = "Zh" }, // Ж
    .{ .cp = 0x0417, .repl = "Z" }, // З
    .{ .cp = 0x0418, .repl = "I" }, // И
    .{ .cp = 0x0419, .repl = "Y" }, // Й
    .{ .cp = 0x041A, .repl = "K" }, // К
    .{ .cp = 0x041B, .repl = "L" }, // Л
    .{ .cp = 0x041C, .repl = "M" }, // М
    .{ .cp = 0x041D, .repl = "N" }, // Н
    .{ .cp = 0x041E, .repl = "O" }, // О
    .{ .cp = 0x041F, .repl = "P" }, // П
    .{ .cp = 0x0420, .repl = "R" }, // Р
    .{ .cp = 0x0421, .repl = "S" }, // С
    .{ .cp = 0x0422, .repl = "T" }, // Т
    .{ .cp = 0x0423, .repl = "U" }, // У
    .{ .cp = 0x0424, .repl = "F" }, // Ф
    .{ .cp = 0x0425, .repl = "Kh" }, // Х
    .{ .cp = 0x0426, .repl = "Ts" }, // Ц
    .{ .cp = 0x0427, .repl = "Ch" }, // Ч
    .{ .cp = 0x0428, .repl = "Sh" }, // Ш
    .{ .cp = 0x0429, .repl = "Shch" }, // Щ
    .{ .cp = 0x042A, .repl = "" }, // Ъ
    .{ .cp = 0x042B, .repl = "Y" }, // Ы
    .{ .cp = 0x042C, .repl = "" }, // Ь
    .{ .cp = 0x042D, .repl = "E" }, // Э
    .{ .cp = 0x042E, .repl = "Yu" }, // Ю
    .{ .cp = 0x042F, .repl = "Ya" }, // Я
    .{ .cp = 0x0430, .repl = "a" }, // а
    .{ .cp = 0x0431, .repl = "b" }, // б
    .{ .cp = 0x0432, .repl = "v" }, // в
    .{ .cp = 0x0433, .repl = "g" }, // г
    .{ .cp = 0x0434, .repl = "d" }, // д
    .{ .cp = 0x0435, .repl = "e" }, // е
    .{ .cp = 0x0436, .repl = "zh" }, // ж
    .{ .cp = 0x0437, .repl = "z" }, // з
    .{ .cp = 0x0438, .repl = "i" }, // и
    .{ .cp = 0x0439, .repl = "y" }, // й
    .{ .cp = 0x043A, .repl = "k" }, // к
    .{ .cp = 0x043B, .repl = "l" }, // л
    .{ .cp = 0x043C, .repl = "m" }, // м
    .{ .cp = 0x043D, .repl = "n" }, // н
    .{ .cp = 0x043E, .repl = "o" }, // о
    .{ .cp = 0x043F, .repl = "p" }, // п
    .{ .cp = 0x0440, .repl = "r" }, // р
    .{ .cp = 0x0441, .repl = "s" }, // с
    .{ .cp = 0x0442, .repl = "t" }, // т
    .{ .cp = 0x0443, .repl = "u" }, // у
    .{ .cp = 0x0444, .repl = "f" }, // ф
    .{ .cp = 0x0445, .repl = "kh" }, // х
    .{ .cp = 0x0446, .repl = "ts" }, // ц
    .{ .cp = 0x0447, .repl = "ch" }, // ч
    .{ .cp = 0x0448, .repl = "sh" }, // ш
    .{ .cp = 0x0449, .repl = "shch" }, // щ
    .{ .cp = 0x044A, .repl = "" }, // ъ
    .{ .cp = 0x044B, .repl = "y" }, // ы
    .{ .cp = 0x044C, .repl = "" }, // ь
    .{ .cp = 0x044D, .repl = "e" }, // э
    .{ .cp = 0x044E, .repl = "yu" }, // ю
    .{ .cp = 0x044F, .repl = "ya" }, // я
    .{ .cp = 0x0451, .repl = "yo" }, // ё
};

/// Binary search for a codepoint in the diacritic mapping table.
fn lookupDiacritic(cp: u21) ?[]const u8 {
    var lo: usize = 0;
    var hi: usize = diacritic_map.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const entry = diacritic_map[mid];
        if (entry.cp == cp) return entry.repl;
        if (entry.cp < cp) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return null;
}

/// Removes diacritics (accents) from Latin and Cyrillic characters,
/// replacing them with their base ASCII equivalents.
/// Characters not in the mapping table are passed through unchanged.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn latinise(allocator: Allocator, str: []const u8) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    var i: usize = 0;
    while (util.nextCodepoint(str, &i)) |cp| {
        if (lookupDiacritic(cp.cp)) |replacement| {
            try result.appendSlice(allocator, replacement);
        } else {
            try result.appendSlice(allocator, cp.bytes);
        }
    }

    return result.toOwnedSlice(allocator);
}

// ============================================================================
// slugify
// ============================================================================

/// Converts a string to a URL-friendly slug.
/// Steps: latinise → lowercase → replace non-alphanumeric with hyphens
/// → collapse multiple hyphens → trim leading/trailing hyphens.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn slugify(allocator: Allocator, str: []const u8) ![]u8 {
    const latinised = try latinise(allocator, str);
    defer allocator.free(latinised);

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    var prev_hyphen: bool = true; // true at start to skip leading hyphens

    for (latinised) |c| {
        if (std.ascii.isAlphanumeric(c)) {
            try result.append(allocator, std.ascii.toLower(c));
            prev_hyphen = false;
        } else {
            if (!prev_hyphen) {
                try result.append(allocator, '-');
                prev_hyphen = true;
            }
        }
    }

    // Trim trailing hyphen
    if (result.items.len > 0 and result.items[result.items.len - 1] == '-') {
        result.items.len -= 1;
    }

    return result.toOwnedSlice(allocator);
}

// ============================================================================
// latinise tests
// ============================================================================

test "latinise - empty string" {
    const allocator = std.testing.allocator;

    const result = try latinise(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "latinise - café → cafe" {
    const allocator = std.testing.allocator;

    // v.latinise('café') → 'cafe'
    const result = try latinise(allocator, "café");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("cafe", result);
}

test "latinise - août → aout" {
    const allocator = std.testing.allocator;

    // v.latinise('août') → 'aout'
    const result = try latinise(allocator, "août");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("aout", result);
}

test "latinise - Cyrillic passthrough" {
    const allocator = std.testing.allocator;

    // v.latinise('как прекрасен этот мир') → 'kak prekrasen etot mir'
    const result = try latinise(allocator, "как прекрасен этот мир");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("kak prekrasen etot mir", result);
}

test "latinise - already ASCII" {
    const allocator = std.testing.allocator;

    const result = try latinise(allocator, "hello world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world", result);
}

test "latinise - mixed accented characters" {
    const allocator = std.testing.allocator;

    // naïve → naive, Ñ → N, ü → u
    const result = try latinise(allocator, "naïve résumé");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("naive resume", result);
}

test "latinise - German ß → ss" {
    const allocator = std.testing.allocator;

    const result = try latinise(allocator, "Straße");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Strasse", result);
}

test "latinise - Latin Extended-A (Polish)" {
    const allocator = std.testing.allocator;

    // Łódź → Lodz
    const result = try latinise(allocator, "Łódź");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Lodz", result);
}

test "latinise - French ligature œ → oe" {
    const allocator = std.testing.allocator;

    const result = try latinise(allocator, "cœur");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("coeur", result);
}

// ============================================================================
// slugify tests
// ============================================================================

test "slugify - basic" {
    const allocator = std.testing.allocator;

    // v.slugify('What a wonderful world') → 'what-a-wonderful-world'
    const result = try slugify(allocator, "What a wonderful world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("what-a-wonderful-world", result);
}

test "slugify - accented characters" {
    const allocator = std.testing.allocator;

    // v.slugify('caffé latté') → 'caffe-latte'
    const result = try slugify(allocator, "caffé latté");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("caffe-latte", result);
}

test "slugify - empty string" {
    const allocator = std.testing.allocator;

    const result = try slugify(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "slugify - multiple spaces collapse" {
    const allocator = std.testing.allocator;

    const result = try slugify(allocator, "hello   world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello-world", result);
}

test "slugify - special characters" {
    const allocator = std.testing.allocator;

    const result = try slugify(allocator, "hello!@#world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello-world", result);
}

test "slugify - leading and trailing spaces" {
    const allocator = std.testing.allocator;

    const result = try slugify(allocator, "  hello  ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "slugify - already a slug" {
    const allocator = std.testing.allocator;

    const result = try slugify(allocator, "hello-world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello-world", result);
}

test "slugify - uppercase to lowercase" {
    const allocator = std.testing.allocator;

    const result = try slugify(allocator, "Hello WORLD");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello-world", result);
}

test "slugify - mixed diacritics and special chars" {
    const allocator = std.testing.allocator;

    const result = try slugify(allocator, "Über cool! Straße");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("uber-cool-strasse", result);
}

// ============================================================================
// replace tests
// ============================================================================

test "replace - basic literal" {
    const allocator = std.testing.allocator;

    // v.replace('swan', 'wa', 'u') → 'sun'
    const result = try replace(allocator, "swan", "wa", "u");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("sun", result);
}

test "replace - regex pattern" {
    const allocator = std.testing.allocator;

    // v.replace('domestic duck', /domestic\s/, '') → 'duck'
    const result = try replace(allocator, "domestic duck", "domestic\\s", "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("duck", result);
}

test "replace - only first occurrence" {
    const allocator = std.testing.allocator;

    // replace only replaces the first match
    const result = try replace(allocator, "hello world hello", "hello", "hi");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hi world hello", result);
}

test "replace - no match" {
    const allocator = std.testing.allocator;

    // No match → returns copy of original
    const result = try replace(allocator, "hello", "xyz", "abc");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "replace - empty search" {
    const allocator = std.testing.allocator;

    // JS semantics: empty string matches at position 0, replacement is inserted at start
    // Node: "hello".replace("", "xyz") → "xyzhello"
    const result = try replace(allocator, "hello", "", "xyz");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("xyzhello", result);
}

test "replace - empty string" {
    const allocator = std.testing.allocator;

    const result = try replace(allocator, "", "a", "b");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "replace - empty replacement" {
    const allocator = std.testing.allocator;

    // Replacing with empty string effectively removes the match
    const result = try replace(allocator, "hello world", "world", "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello ", result);
}

test "replace - regex with capture group" {
    const allocator = std.testing.allocator;

    // Regex pattern with two capture groups: swap two words
    // JS: "John Smith".replace(/(John) (Smith)/, "$2 $1") → "Smith John"
    const result = try replace(allocator, "John Smith", "(John) (Smith)", "$2 $1");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Smith John", result);
}

// ============================================================================
// replaceAll tests
// ============================================================================

test "replaceAll - basic literal" {
    const allocator = std.testing.allocator;

    // v.replaceAll('hello world hello', 'hello', 'hi') → 'hi world hi'
    const result = try replaceAll(allocator, "hello world hello", "hello", "hi");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hi world hi", result);
}

test "replaceAll - multiple occurrences" {
    const allocator = std.testing.allocator;

    // v.replaceAll('test test test', 'test', 'TEST') → 'TEST TEST TEST'
    const result = try replaceAll(allocator, "test test test", "test", "TEST");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("TEST TEST TEST", result);
}

test "replaceAll - regex pattern" {
    const allocator = std.testing.allocator;

    // Replace all digits with '#'
    const result = try replaceAll(allocator, "abc123def456", "\\d", "#");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("abc###def###", result);
}

test "replaceAll - no match" {
    const allocator = std.testing.allocator;

    const result = try replaceAll(allocator, "hello", "xyz", "abc");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "replaceAll - empty search" {
    const allocator = std.testing.allocator;

    // JS semantics: empty string matches between every character
    // Node: "hello".replaceAll("", "xyz") → "xyzhxyzexyzlxyzlxyzoxyz"
    const result = try replaceAll(allocator, "hello", "", "xyz");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("xyzhxyzexyzlxyzlxyzoxyz", result);
}

test "replaceAll - empty string" {
    const allocator = std.testing.allocator;

    const result = try replaceAll(allocator, "", "a", "b");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "replaceAll - empty replacement" {
    const allocator = std.testing.allocator;

    // Removing all spaces
    const result = try replaceAll(allocator, "h e l l o", " ", "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "replaceAll - regex with whitespace class" {
    const allocator = std.testing.allocator;

    // Replace all whitespace with single space
    const result = try replaceAll(allocator, "hello   world\tfoo", "\\s+", " ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world foo", result);
}

// ============================================================================
// trim tests
// ============================================================================

test "trim - basic" {
    const allocator = std.testing.allocator;

    // v.trim('  hello  ') → 'hello'
    const result = try trim(allocator, "  hello  ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "trim - tabs and newlines" {
    const allocator = std.testing.allocator;

    // v.trim('\t\nhello\r\n') → 'hello'
    const result = try trim(allocator, "\t\nhello\r\n");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "trim - empty string" {
    const allocator = std.testing.allocator;

    const result = try trim(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "trim - all whitespace" {
    const allocator = std.testing.allocator;

    const result = try trim(allocator, "   ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "trim - no whitespace" {
    const allocator = std.testing.allocator;

    const result = try trim(allocator, "hello");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "trim - Unicode whitespace (NBSP)" {
    const allocator = std.testing.allocator;

    // U+00A0 is NBSP (No-Break Space)
    const result = try trim(allocator, "\u{00A0}hello\u{00A0}");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "trim - preserves internal whitespace" {
    const allocator = std.testing.allocator;

    const result = try trim(allocator, "  hello world  ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world", result);
}

// ============================================================================
// trimLeft tests
// ============================================================================

test "trimLeft - basic" {
    const allocator = std.testing.allocator;

    // v.trimLeft('  hello  ') → 'hello  '
    const result = try trimLeft(allocator, "  hello  ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello  ", result);
}

test "trimLeft - tabs and newlines" {
    const allocator = std.testing.allocator;

    // v.trimLeft('\t\nhello') → 'hello'
    const result = try trimLeft(allocator, "\t\nhello");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "trimLeft - empty string" {
    const allocator = std.testing.allocator;

    const result = try trimLeft(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "trimLeft - all whitespace" {
    const allocator = std.testing.allocator;

    const result = try trimLeft(allocator, "   ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "trimLeft - no leading whitespace" {
    const allocator = std.testing.allocator;

    const result = try trimLeft(allocator, "hello");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "trimLeft - Unicode whitespace (NBSP)" {
    const allocator = std.testing.allocator;

    const result = try trimLeft(allocator, "\u{00A0}hello");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

// ============================================================================
// trimRight tests
// ============================================================================

test "trimRight - basic" {
    const allocator = std.testing.allocator;

    // v.trimRight('  hello  ') → '  hello'
    const result = try trimRight(allocator, "  hello  ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("  hello", result);
}

test "trimRight - tabs and newlines" {
    const allocator = std.testing.allocator;

    // v.trimRight('hello\t\n') → 'hello'
    const result = try trimRight(allocator, "hello\t\n");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "trimRight - empty string" {
    const allocator = std.testing.allocator;

    const result = try trimRight(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "trimRight - all whitespace" {
    const allocator = std.testing.allocator;

    const result = try trimRight(allocator, "   ");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "trimRight - no trailing whitespace" {
    const allocator = std.testing.allocator;

    const result = try trimRight(allocator, "hello");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "trimRight - Unicode whitespace (NBSP)" {
    const allocator = std.testing.allocator;

    const result = try trimRight(allocator, "hello\u{00A0}");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

// ============================================================================
// tr tests
// ============================================================================

test "tr - basic character mapping" {
    const allocator = std.testing.allocator;

    // v.tr('hello', 'el', 'ip') → 'hippo'
    const result = try tr(allocator, "hello", "el", "ip");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hippo", result);
}

test "tr - Unicode BMP characters" {
    const allocator = std.testing.allocator;

    // v.tr('légèreté', 'éè', 'ee') → 'legerete'
    const result = try tr(allocator, "légèreté", "éè", "ee");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("legerete", result);
}

test "tr - empty string" {
    const allocator = std.testing.allocator;

    const result = try tr(allocator, "", "abc", "xyz");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "tr - empty from/to" {
    const allocator = std.testing.allocator;

    // No mapping → returns copy unchanged
    const result = try tr(allocator, "hello", "", "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "tr - different length from/to (truncated)" {
    const allocator = std.testing.allocator;

    // from has 3 codepoints, to has 2 → only first 2 mappings apply
    // a→x, b→y, c is not mapped
    const result = try tr(allocator, "abcdef", "abc", "xy");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("xydef", result);
}

test "tr - no matching characters" {
    const allocator = std.testing.allocator;

    const result = try tr(allocator, "hello", "xyz", "abc");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "tr - all characters match" {
    const allocator = std.testing.allocator;

    const result = try tr(allocator, "abc", "abc", "xyz");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("xyz", result);
}

test "tr - emoji (multi-byte codepoints)" {
    const allocator = std.testing.allocator;

    // Map 😀 → 😎
    const result = try tr(allocator, "hello 😀 world", "😀", "😎");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello 😎 world", result);
}

test "tr - multiple mappings with repeated chars" {
    const allocator = std.testing.allocator;

    // a→1, b→2, c→3
    const result = try tr(allocator, "aabbcc", "abc", "123");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("112233", result);
}

// ============================================================================
// wordWrap tests
// ============================================================================

test "wordWrap - basic wrapping" {
    const allocator = std.testing.allocator;

    // v.wordWrap('Hello world', { width: 5 }) → 'Hello\nworld'
    const result = try wordWrap(allocator, "Hello world", 5, null, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Hello\nworld", result);
}

test "wordWrap - multiple words" {
    const allocator = std.testing.allocator;

    // v.wordWrap('The quick brown fox', 10) → 'The quick\nbrown fox'
    const result = try wordWrap(allocator, "The quick brown fox", 10, null, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("The quick\nbrown fox", result);
}

test "wordWrap - cut long words" {
    const allocator = std.testing.allocator;

    // v.wordWrap('Wonderful world', { width: 5, cut: true }) → 'Wonde\nrful\nworld'
    const result = try wordWrap(allocator, "Wonderful world", 5, null, true);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Wonde\nrful\nworld", result);
}

test "wordWrap - empty string" {
    const allocator = std.testing.allocator;

    const result = try wordWrap(allocator, "", 10, null, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "wordWrap - default width (75)" {
    const allocator = std.testing.allocator;

    // Short string fits within default width
    const result = try wordWrap(allocator, "Hello world", null, null, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Hello world", result);
}

test "wordWrap - custom newline" {
    const allocator = std.testing.allocator;

    const result = try wordWrap(allocator, "Hello world", 5, "<br/>", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Hello<br/>world", result);
}

test "wordWrap - word longer than width without cut" {
    const allocator = std.testing.allocator;

    // "Wonderful" is 9 chars > 5, but cut=false → word stays intact on its own line
    const result = try wordWrap(allocator, "Hello Wonderful world", 5, null, false);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Hello\nWonderful\nworld", result);
}

test "wordWrap - single word fits" {
    const allocator = std.testing.allocator;

    const result = try wordWrap(allocator, "Hello", 10, null, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Hello", result);
}

test "wordWrap - single word exceeds width without cut" {
    const allocator = std.testing.allocator;

    // Word longer than width, cut=false → word on its own line
    const result = try wordWrap(allocator, "Wonderful", 5, null, false);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Wonderful", result);
}

test "wordWrap - multiple spaces between words" {
    const allocator = std.testing.allocator;

    // Multiple spaces are collapsed (split by whitespace)
    const result = try wordWrap(allocator, "Hello   world", 20, null, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Hello world", result);
}

test "wordWrap - cut with exact multiple" {
    const allocator = std.testing.allocator;

    // "abcdefgh" (8 chars) with width=4, cut=true → "abcd\nefgh"
    const result = try wordWrap(allocator, "abcdefgh", 4, null, true);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("abcd\nefgh", result);
}

test "wordWrap - whitespace-only string" {
    const allocator = std.testing.allocator;

    // No words → return copy of original
    const result = try wordWrap(allocator, "   ", 5, null, null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("   ", result);
}

// ---------------------------------------------------------------------------
// reverseGrapheme
// ---------------------------------------------------------------------------

test "reverseGrapheme - combining mark stays attached" {
    const allocator = std.testing.allocator;

    // v.reverseGrapheme('man\u0303ana') → 'anan\u0303am'
    const result = try reverseGrapheme(allocator, "man\u{0303}ana");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("anan\u{0303}am", result);
}

test "reverseGrapheme - multiple combining marks" {
    const allocator = std.testing.allocator;

    // v.reverseGrapheme('foo\u0303\u035C\u035D\u035Ebar') → 'rabo\u0303\u035C\u035D\u035Eof'
    const result = try reverseGrapheme(allocator, "foo\u{0303}\u{035C}\u{035D}\u{035E}bar");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("rabo\u{0303}\u{035C}\u{035D}\u{035E}of", result);
}

test "reverseGrapheme - astral with combining marks" {
    const allocator = std.testing.allocator;

    // v.reverseGrapheme('foo\uD834\uDF06\u0303\u035C\u035D\u035Ebar')
    //   → 'rab\uD834\uDF06\u0303\u035C\u035D\u035Eoof'
    const result = try reverseGrapheme(allocator, "foo\u{1D306}\u{0303}\u{035C}\u{035D}\u{035E}bar");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("rab\u{1D306}\u{0303}\u{035C}\u{035D}\u{035E}oof", result);
}

test "reverseGrapheme - newline and tab" {
    const allocator = std.testing.allocator;

    // v.reverseGrapheme('\n\t') → '\t\n'
    const result = try reverseGrapheme(allocator, "\n\t");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\t\n", result);
}

test "reverseGrapheme - empty string" {
    const allocator = std.testing.allocator;

    const result = try reverseGrapheme(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

// ---------------------------------------------------------------------------
// invalid UTF-8
// ---------------------------------------------------------------------------

test "reverse - invalid UTF-8 byte is kept as its own unit" {
    const allocator = std.testing.allocator;

    const result = try reverse(allocator, "a\x80b");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("b\x80a", result);
}

test "splice - invalid UTF-8 byte counts as one removed character" {
    const allocator = std.testing.allocator;

    const result = try splice(allocator, "a\x80b", 1, 1, "X");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("aXb", result);
}

test "tr - invalid UTF-8 byte can be matched and replaced like any other unit" {
    const allocator = std.testing.allocator;

    const result = try tr(allocator, "a\x80b", "\x80", "X");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("aXb", result);
}

test "latinise - invalid UTF-8 byte passes through unchanged" {
    const allocator = std.testing.allocator;

    const result = try latinise(allocator, "a\x80b");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("a\x80b", result);
}

fn allocationTransforms(a: Allocator, operation: u8) !void {
    const result = switch (operation) {
        0 => try reverse(a, "a😀b\xc3"),
        1 => try reverseGrapheme(a, "man\u{0303}ana😀"),
        2 => try tr(a, "banana", "an", "AN"),
        3 => try wordWrap(a, "one two three four", 5, null, null),
        4 => try insert(a, "one two", "X", 3),
        else => try splice(a, "one two", 3, 2, "X"),
    };
    defer a.free(result);
}

test "transforms - every allocation failure cleans up" {
    for (0..6) |op| try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationTransforms, .{@as(u8, @intCast(op))});
}

test "trimChars / trimLeftChars / trimRightChars - custom ASCII and Unicode sets" {
    const allocator = std.testing.allocator;

    const a = try trimChars(allocator, "---hello---", "-");
    defer allocator.free(a);
    try std.testing.expectEqualStrings("hello", a);

    const b = try trimLeftChars(allocator, "_-_abc_-_", "_-");
    defer allocator.free(b);
    try std.testing.expectEqualStrings("abc_-_", b);

    const c = try trimRightChars(allocator, "_-_abc_-_", "_-");
    defer allocator.free(c);
    try std.testing.expectEqualStrings("_-_abc", c);

    const u = try trimChars(allocator, "😀😀café😀", "😀");
    defer allocator.free(u);
    try std.testing.expectEqualStrings("café", u);

    const empty_ws = try trimChars(allocator, "  hi  ", "");
    defer allocator.free(empty_ws);
    try std.testing.expectEqualStrings("  hi  ", empty_ws);

    const def_ws = try trimChars(allocator, "  hi  ", null);
    defer allocator.free(def_ws);
    try std.testing.expectEqualStrings("hi", def_ws);
}

test "replaceAll - empty search preserves multi-byte UTF-8 codepoints" {
    const allocator = std.testing.allocator;

    const r = try replaceAll(allocator, "café😀", "", "-");
    defer allocator.free(r);
    try std.testing.expect(std.unicode.utf8ValidateSlice(r));
    try std.testing.expectEqualStrings("-c-a-f-é-😀-", r);
}

test "wordWrap - cut=true never splits multi-byte UTF-8 codepoints and terminates when cp > width" {
    const allocator = std.testing.allocator;

    const wrapped = try wordWrap(allocator, "cafécafé", 4, null, true);
    defer allocator.free(wrapped);
    try std.testing.expect(std.unicode.utf8ValidateSlice(wrapped));
    try std.testing.expectEqualStrings("caf\néca\nfé", wrapped);

    // Single codepoint wider than width (emoji = 4 bytes > width 2): must not loop infinitely
    const emoji_wrap = try wordWrap(allocator, "😀😀", 2, null, true);
    defer allocator.free(emoji_wrap);
    try std.testing.expect(std.unicode.utf8ValidateSlice(emoji_wrap));
    try std.testing.expectEqualStrings("😀\n😀", emoji_wrap);
}
