//! Case conversion functions, emulating voca.js's "Case" chapter.
//! https://vocajs.com/#Case
//!
//! camelCase/kebabCase/snakeCase/lowerCase/upperCase share an ASCII word
//! iterator: separators are non-alphanumeric bytes, and camelCase/acronym
//! boundaries follow util.boundary_pattern. Internal word slices are borrowed.
//! titleCase separately matches Latin/Unicode words and preserves separators.

const std = @import("std");
const Allocator = std.mem.Allocator;
const zstring = @import("zstring");
const util = @import("util.zig");
const tables = @import("unicode_word_tables.zig");

// Shared borrowed word boundaries; only the final Case result is allocated.
const WordIterator = util.WordIterator;

fn appendLower(list: *std.ArrayList(u8), allocator: Allocator, word: []const u8) !void {
    for (word) |b| try list.append(allocator, std.ascii.toLower(b));
}

fn appendUpper(list: *std.ArrayList(u8), allocator: Allocator, word: []const u8) !void {
    for (word) |b| try list.append(allocator, std.ascii.toUpper(b));
}

fn appendCapitalized(list: *std.ArrayList(u8), allocator: Allocator, word: []const u8) !void {
    if (word.len == 0) return;
    try list.append(allocator, std.ascii.toUpper(word[0]));
    for (word[1..]) |b| try list.append(allocator, std.ascii.toLower(b));
}

/// Joins words transformed by `writeWord`, separated by `sep` (no separator if `sep` is null).
fn joinWords(
    allocator: Allocator,
    str: []const u8,
    sep: ?u8,
    writeWord: *const fn (*std.ArrayList(u8), Allocator, []const u8) anyerror!void,
) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);
    try result.ensureTotalCapacityPrecise(allocator, wordOutputLength(str, sep));

    var iter: WordIterator = .{ .str = str };
    var idx: usize = 0;
    while (iter.next()) |word| : (idx += 1) {
        if (idx != 0) {
            if (sep) |s| try result.append(allocator, s);
        }
        try writeWord(&result, allocator, word);
    }

    return result.toOwnedSlice(allocator);
}

fn wordOutputLength(str: []const u8, sep: ?u8) usize {
    var iter: WordIterator = .{ .str = str };
    var length: usize = 0;
    var count_words: usize = 0;
    while (iter.next()) |word| {
        length += word.len;
        count_words += 1;
    }
    return length + (if (sep != null and count_words > 0) count_words - 1 else 0);
}

/// Converts `str` to camel case. Caller owns the returned string.
/// Errors: `OutOfMemory` if allocation fails.
pub fn camelCase(allocator: Allocator, str: []const u8) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);
    try result.ensureTotalCapacityPrecise(allocator, wordOutputLength(str, null));
    var iter: WordIterator = .{ .str = str };
    var idx: usize = 0;
    while (iter.next()) |word| : (idx += 1) {
        if (idx == 0) try appendLower(&result, allocator, word) else try appendCapitalized(&result, allocator, word);
    }
    return result.toOwnedSlice(allocator);
}

/// Capitalizes the first character of `str`. If `rest_to_lower` is true, the rest
/// of the string is lower-cased; otherwise it is left untouched.
/// "apple" -> "Apple", capitalize("APPLE", true) -> "Apple".
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn capitalize(allocator: Allocator, str: []const u8, rest_to_lower: bool) ![]u8 {
    if (str.len == 0) return allocator.dupe(u8, str);

    const result = try allocator.dupe(u8, str);
    result[0] = std.ascii.toUpper(result[0]);
    if (rest_to_lower) for (result[1..]) |*b| {
        b.* = std.ascii.toLower(b.*);
    };
    return result;
}

/// Lower-cases the first character of `str`, leaving the rest untouched.
/// "Sun" -> "sun".
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn decapitalize(allocator: Allocator, str: []const u8) ![]u8 {
    if (str.len == 0) return allocator.dupe(u8, str);

    const result = try allocator.dupe(u8, str);
    result[0] = std.ascii.toLower(result[0]);
    return result;
}

/// Converts `str` to kebab case: "bird flight" -> "bird-flight", "BirdFlight" -> "bird-flight".
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn kebabCase(allocator: Allocator, str: []const u8) ![]u8 {
    return joinWords(allocator, str, '-', appendLower);
}

/// Converts `str` to lower case as space separated words: "BirdFlight" -> "bird flight".
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn lowerCase(allocator: Allocator, str: []const u8) ![]u8 {
    return joinWords(allocator, str, ' ', appendLower);
}

/// Converts `str` to snake case: "bird flight" -> "bird_flight", "BirdFlight" -> "bird_flight".
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn snakeCase(allocator: Allocator, str: []const u8) ![]u8 {
    return joinWords(allocator, str, '_', appendLower);
}

/// Swaps the case of every ASCII letter in `str`: "Green" -> "gREEN".
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn swapCase(allocator: Allocator, str: []const u8) ![]u8 {
    const result = try allocator.dupe(u8, str);
    for (result) |*b| {
        b.* = if (std.ascii.isUpper(b.*)) std.ascii.toLower(b.*) else if (std.ascii.isLower(b.*)) std.ascii.toUpper(b.*) else b.*;
    }
    return result;
}

// ============================================================================
// titleCase word matching: port of voca.js titleCase(), which uses
// REGEXP_WORD / REGEXP_LATIN_WORD to match words as runs of letters/digits
// (diacritical marks attach to letters in the Unicode pattern) while every
// other character is a separator that is copied through verbatim. Each word is
// capitalized (first letter upper, rest lower, as voca's capitalize(word, true));
// a word whose immediately preceding character is listed in `no_split` is left
// lower-cased instead.
// ============================================================================

const Decoded = struct { cp: u21, len: usize, start: usize };

/// Decodes the codepoint at byte position `pos`. Returns null on invalid or
/// truncated UTF-8.
fn decodeAt(str: []const u8, pos: usize) ?Decoded {
    const seq_len = std.unicode.utf8ByteSequenceLength(str[pos]) catch return null;
    if (pos + seq_len > str.len) return null;
    const cp = std.unicode.utf8Decode(str[pos .. pos + seq_len]) catch return null;
    return .{ .cp = cp, .len = seq_len, .start = pos };
}

/// Decodes the codepoint immediately before byte position `pos`.
fn decodePrevAt(str: []const u8, pos: usize) ?Decoded {
    if (pos == 0 or pos > str.len) return null;
    var end = pos;
    while (end > 0 and (str[end - 1] & 0xC0) == 0x80) end -= 1;
    if (end == 0) return null;
    const start = end - 1;
    const seq_len = std.unicode.utf8ByteSequenceLength(str[start]) catch return null;
    if (start + seq_len != pos) return null;
    const cp = std.unicode.utf8Decode(str[start..pos]) catch return null;
    return .{ .cp = cp, .len = seq_len, .start = start };
}

/// voca.js `diacriticalMark` (combining marks attached to letters) — same
/// ranges as `util.isCombiningMark`, which backs the grapheme-segmentation
/// helpers (nextGrapheme/graphemeAt/countGraphemes/reverseGrapheme).
const isDiacriticalMark = util.isCombiningMark;

const isDigit = tables.isDigit;
const isDingbat = tables.isDingbat;
const isLatinUpper = tables.isLatinUpper;
const isLatinLower = tables.isLatinLower;
const isUnicodeUpper = tables.isUnicodeUpper;
const isUnicodeLower = tables.isUnicodeLower;
const isWordSeparator = tables.isWordSeparator;

/// voca.js `REGEXP_EXTENDED_ASCII`: every codepoint is in \x01-\xFF.
fn isExtendedAscii(str: []const u8) bool {
    var i: usize = 0;
    while (i < str.len) {
        const d = decodeAt(str, i) orelse return false;
        if (d.cp == 0 or d.cp > 0xFF) return false;
        i += d.len;
    }
    return true;
}

/// True if the codepoint `cp` (as UTF-8) is listed in `no_split`.
fn containsNoSplit(no_split: []const []const u8, cp: u21) bool {
    var buf: [4]u8 = undefined;
    const len = std.unicode.utf8Encode(cp, &buf) catch return false;
    for (no_split) |entry| {
        if (std.mem.eql(u8, entry, buf[0..len])) return true;
    }
    return false;
}

/// Port of voca.js `capitalize(word, true)`: the whole word is lower-cased and
/// its first character is upper-cased.
fn capitalizeWord(allocator: Allocator, word: []const u8) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    const first = decodeAt(word, 0) orelse return allocator.dupe(u8, word);

    const upper_first = try zstring.case.toUpperCase(allocator, word[0..first.len]);
    defer allocator.free(upper_first);
    try result.appendSlice(allocator, upper_first);

    if (first.len < word.len) {
        const lower_rest = try zstring.case.toLowerCase(allocator, word[first.len..]);
        defer allocator.free(lower_rest);
        try result.appendSlice(allocator, lower_rest);
    }

    return result.toOwnedSlice(allocator);
}

fn charIsLatinLower(str: []const u8, pos: usize) bool {
    if (pos >= str.len) return false;
    const d = decodeAt(str, pos) orelse return false;
    return isLatinLower(d.cp);
}

fn charIsUnicodeLower(str: []const u8, pos: usize) bool {
    if (pos >= str.len) return false;
    const d = decodeAt(str, pos) orelse return false;
    return isUnicodeLower(d.cp);
}

/// Matches a word at `pos` with voca's REGEXP_LATIN_WORD. Returns the byte
/// offset just past the word, or null when `pos` is a separator.
fn matchLatinWord(str: []const u8, pos: usize) ?usize {
    const first = decodeAt(str, pos) orelse return null;
    const cp0 = first.cp;

    if (isLatinLower(cp0)) {
        var j = pos + first.len;
        while (j < str.len) {
            const d = decodeAt(str, j) orelse break;
            if (!isLatinLower(d.cp)) break;
            j += d.len;
        }
        return j;
    }

    if (isLatinUpper(cp0)) {
        const after_upper = pos + first.len;
        if (after_upper < str.len) {
            if (decodeAt(str, after_upper)) |d| {
                if (isLatinLower(d.cp)) {
                    var j = after_upper + d.len;
                    while (j < str.len) {
                        const nd = decodeAt(str, j) orelse break;
                        if (!isLatinLower(nd.cp)) break;
                        j += nd.len;
                    }
                    return j;
                }
            }
        }
        var run_end = after_upper;
        while (run_end < str.len) {
            const d = decodeAt(str, run_end) orelse break;
            if (!isLatinUpper(d.cp)) break;
            run_end += d.len;
        }
        if (!charIsLatinLower(str, run_end)) return run_end;
        var boundary = run_end;
        if (boundary > pos) {
            if (decodePrevAt(str, boundary)) |prev| boundary = prev.start;
        }
        return boundary;
    }

    if (isDigit(cp0)) {
        var j = pos + first.len;
        while (j < str.len) {
            const d = decodeAt(str, j) orelse break;
            if (!isDigit(d.cp)) break;
            j += d.len;
        }
        return j;
    }

    return null;
}

/// Matches a word at `pos` with voca's REGEXP_WORD. Returns the byte offset
/// just past the word, or null when `pos` is a separator.
fn matchUnicodeWord(str: []const u8, pos: usize) ?usize {
    const first = decodeAt(str, pos) orelse return null;
    const cp0 = first.cp;

    if (isUnicodeLower(cp0)) {
        var j = pos + first.len;
        while (j < str.len) {
            const d = decodeAt(str, j) orelse break;
            if (isDiacriticalMark(d.cp)) {
                j += d.len;
                continue;
            }
            if (!isUnicodeLower(d.cp)) break;
            j += d.len;
        }
        return j;
    }

    if (isUnicodeUpper(cp0)) {
        var after_upper = pos + first.len;
        while (after_upper < str.len) {
            const d = decodeAt(str, after_upper) orelse break;
            if (!isDiacriticalMark(d.cp)) break;
            after_upper += d.len;
        }
        if (after_upper < str.len) {
            if (decodeAt(str, after_upper)) |d| {
                if (isUnicodeLower(d.cp)) {
                    var j = after_upper + d.len;
                    while (j < str.len) {
                        const nd = decodeAt(str, j) orelse break;
                        if (isDiacriticalMark(nd.cp)) {
                            j += nd.len;
                            continue;
                        }
                        if (!isUnicodeLower(nd.cp)) break;
                        j += nd.len;
                    }
                    return j;
                }
            }
        }
        var run_end = after_upper;
        while (run_end < str.len) {
            const d = decodeAt(str, run_end) orelse break;
            if (!isUnicodeUpper(d.cp)) break;
            run_end += d.len;
            while (run_end < str.len) {
                const nd = decodeAt(str, run_end) orelse break;
                if (!isDiacriticalMark(nd.cp)) break;
                run_end += nd.len;
            }
        }
        if (!charIsUnicodeLower(str, run_end)) return run_end;
        // The character after the run is a lower letter, so the greedy
        // upper-run fails the `(?!...)` lookahead. Backtrack like a JS regex
        // engine: drop exactly one character from the end of the run -- a
        // trailing diacritical mark if present, otherwise the last upper
        // letter. The lookahead then sees that dropped character (a mark or
        // an upper letter), which is not a lower letter, and the match
        // succeeds.
        if (run_end > pos) {
            if (decodePrevAt(str, run_end)) |prev| return prev.start;
        }
        return run_end;
    }

    if (isDigit(cp0)) {
        var j = pos + first.len;
        while (j < str.len) {
            const d = decodeAt(str, j) orelse break;
            if (!isDigit(d.cp)) break;
            j += d.len;
        }
        return j;
    }

    if (isDingbat(cp0)) {
        return pos + first.len;
    }

    if (!isWordSeparator(cp0)) {
        var j = pos + first.len;
        while (j < str.len) {
            const d = decodeAt(str, j) orelse break;
            if (isWordSeparator(d.cp)) break;
            j += d.len;
        }
        return j;
    }

    return null;
}

/// Converts `str` to title case following voca.js: words are matched as runs
/// of letters/digits (separators are preserved verbatim) and each word is
/// capitalized (first letter upper, rest lower). A word whose immediately
/// preceding character is listed in `no_split` is left lower-cased instead:
/// "bird-flight" -> "Bird-Flight", "-BIRD-FLIGHT-" -> "-Bird-Flight-",
/// titleCase("jean-luc is good-looking", &.{"-"}) -> "Jean-luc Is Good-looking".
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn titleCase(allocator: Allocator, str: []const u8, no_split: ?[]const []const u8) ![]u8 {
    const ns = no_split orelse &.{};

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    const extended_ascii = isExtendedAscii(str);
    var pos: usize = 0;
    while (pos < str.len) {
        const end = if (extended_ascii)
            matchLatinWord(str, pos)
        else
            matchUnicodeWord(str, pos);

        if (end) |word_end| {
            const word = str[pos..word_end];
            if (pos > 0) {
                if (decodePrevAt(str, pos)) |prev| {
                    if (containsNoSplit(ns, prev.cp)) {
                        const lower = try zstring.case.toLowerCase(allocator, word);
                        defer allocator.free(lower);
                        try result.appendSlice(allocator, lower);
                        pos = word_end;
                        continue;
                    }
                }
            }
            const cap = try capitalizeWord(allocator, word);
            defer allocator.free(cap);
            try result.appendSlice(allocator, cap);
            pos = word_end;
        } else {
            // Separator: copy one character through verbatim.
            if (decodeAt(str, pos)) |d| {
                try result.appendSlice(allocator, str[pos .. pos + d.len]);
                pos += d.len;
            } else {
                try result.append(allocator, str[pos]);
                pos += 1;
            }
        }
    }

    return result.toOwnedSlice(allocator);
}

/// Converts `str` to upper case as space separated words: "BirdFlight" -> "BIRD FLIGHT".
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn upperCase(allocator: Allocator, str: []const u8) ![]u8 {
    return joinWords(allocator, str, ' ', appendUpper);
}

// ============================================================================
// Tests
// ============================================================================

test "camelCase" {
    const allocator = std.testing.allocator;

    const r1 = try camelCase(allocator, "bird flight");
    defer allocator.free(r1);
    try std.testing.expectEqualStrings("birdFlight", r1);

    const r2 = try camelCase(allocator, "BirdFlight");
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("birdFlight", r2);

    const r3 = try camelCase(allocator, "-BIRD-FLIGHT-");
    defer allocator.free(r3);
    try std.testing.expectEqualStrings("birdFlight", r3);
}

test "capitalize" {
    const allocator = std.testing.allocator;

    const r1 = try capitalize(allocator, "apple", false);
    defer allocator.free(r1);
    try std.testing.expectEqualStrings("Apple", r1);

    const r2 = try capitalize(allocator, "APPLE", true);
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("Apple", r2);
}

test "decapitalize" {
    const allocator = std.testing.allocator;

    const r = try decapitalize(allocator, "Sun");
    defer allocator.free(r);
    try std.testing.expectEqualStrings("sun", r);
}

test "kebabCase" {
    const allocator = std.testing.allocator;

    const r1 = try kebabCase(allocator, "bird flight");
    defer allocator.free(r1);
    try std.testing.expectEqualStrings("bird-flight", r1);

    const r2 = try kebabCase(allocator, "BirdFlight");
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("bird-flight", r2);
}

test "lowerCase" {
    const allocator = std.testing.allocator;

    const r1 = try lowerCase(allocator, "BirdFlight");
    defer allocator.free(r1);
    try std.testing.expectEqualStrings("bird flight", r1);

    const r2 = try lowerCase(allocator, "bird-flight");
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("bird flight", r2);
}

test "snakeCase" {
    const allocator = std.testing.allocator;

    const r1 = try snakeCase(allocator, "bird flight");
    defer allocator.free(r1);
    try std.testing.expectEqualStrings("bird_flight", r1);

    const r2 = try snakeCase(allocator, "BirdFlight");
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("bird_flight", r2);
}

test "swapCase" {
    const allocator = std.testing.allocator;

    const r = try swapCase(allocator, "Green");
    defer allocator.free(r);
    try std.testing.expectEqualStrings("gREEN", r);
}

test "titleCase" {
    const allocator = std.testing.allocator;

    const cases = [_]struct {
        input: []const u8,
        no_split: []const []const u8,
        want: []const u8,
    }{
        // Basic title casing (voca test/case/title_case.js)
        .{ .input = "hello world", .no_split = &.{}, .want = "Hello World" },
        .{ .input = "Hello world", .no_split = &.{}, .want = "Hello World" },
        .{ .input = "hello World", .no_split = &.{}, .want = "Hello World" },
        .{ .input = "Hello World", .no_split = &.{}, .want = "Hello World" },
        .{ .input = "HELLO WORLD", .no_split = &.{}, .want = "Hello World" },
        .{ .input = "bird", .no_split = &.{}, .want = "Bird" },
        .{ .input = "BIRD", .no_split = &.{}, .want = "Bird" },
        .{ .input = "bird-flight", .no_split = &.{}, .want = "Bird-Flight" },
        .{ .input = "bird flight", .no_split = &.{}, .want = "Bird Flight" },
        .{ .input = "san diego zoo safari park", .no_split = &.{}, .want = "San Diego Zoo Safari Park" },
        .{ .input = "Who wants to try next?", .no_split = &.{}, .want = "Who Wants To Try Next?" },
        .{ .input = "WHO WANTS TO TRY NEXT?", .no_split = &.{}, .want = "Who Wants To Try Next?" },
        .{ .input = "-BIRD-FLIGHT-", .no_split = &.{}, .want = "-Bird-Flight-" },
        .{ .input = "__BIRD___FLIGHT___", .no_split = &.{}, .want = "__Bird___Flight___" },
        .{ .input = "Restless flycatcher", .no_split = &.{}, .want = "Restless Flycatcher" },
        .{ .input = "XMLHttpRequest", .no_split = &.{}, .want = "XmlHttpRequest" },
        .{ .input = "weight of up to 12 kg", .no_split = &.{}, .want = "Weight Of Up To 12 Kg" },
        .{ .input = "/home/dmitri/projects/voca", .no_split = &.{}, .want = "/Home/Dmitri/Projects/Voca" },
        .{ .input = "****", .no_split = &.{}, .want = "****" },
        .{ .input = "-----", .no_split = &.{}, .want = "-----" },
        .{ .input = "     ", .no_split = &.{}, .want = "     " },
        .{ .input = "\n\n\n\n   ***\t\t", .no_split = &.{}, .want = "\n\n\n\n   ***\t\t" },
        .{ .input = "", .no_split = &.{}, .want = "" },
        // Non-latin strings
        .{ .input = "zborul păsării", .no_split = &.{}, .want = "Zborul Păsării" },
        .{ .input = "полет птицы", .no_split = &.{}, .want = "Полет Птицы" },
        .{ .input = "fuerza de sustentación", .no_split = &.{}, .want = "Fuerza De Sustentación" },
        .{ .input = "skrzydło ptaka składa się", .no_split = &.{}, .want = "Skrzydło Ptaka Składa Się" },
        // no_split: words preceded by a listed character stay lower-cased
        .{ .input = "jean-luc is good-looking", .no_split = &.{"-"}, .want = "Jean-luc Is Good-looking" },
        .{ .input = "Un·e déput·é·e", .no_split = &.{"·"}, .want = "Un·e Déput·é·e" },
        .{ .input = "Who*wants to-try*next?", .no_split = &.{ "-", "*" }, .want = "Who*wants To-try*next?" },
        .{ .input = "WHO*WANTS*TO*TRY*NEXT?", .no_split = &.{"*"}, .want = "Who*wants*to*try*next?" },
        .{ .input = "Well, congratulations! You got yourself caught! Now what's the next step in your master plan?", .no_split = &.{"'"}, .want = "Well, Congratulations! You Got Yourself Caught! Now What's The Next Step In Your Master Plan?" },
        // Numbers are left unchanged
        .{ .input = "8965", .no_split = &.{}, .want = "8965" },
    };

    for (cases) |c| {
        const r = try titleCase(allocator, c.input, c.no_split);
        defer allocator.free(r);
        try std.testing.expectEqualStrings(c.want, r);
    }
}

test "upperCase" {
    const allocator = std.testing.allocator;

    const r1 = try upperCase(allocator, "bird");
    defer allocator.free(r1);
    try std.testing.expectEqualStrings("BIRD", r1);

    const r2 = try upperCase(allocator, "BirdFlight");
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("BIRD FLIGHT", r2);
}

test "empty string handling" {
    const allocator = std.testing.allocator;

    const r1 = try camelCase(allocator, "");
    defer allocator.free(r1);
    try std.testing.expectEqualStrings("", r1);

    const r2 = try kebabCase(allocator, "");
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("", r2);
}

fn allocationCase(allocator: Allocator, operation: u8) !void {
    const result = switch (operation) {
        0 => try camelCase(allocator, "XMLHttp BirdFlight 123ABC"),
        1 => try kebabCase(allocator, "XMLHttp BirdFlight 123ABC"),
        2 => try titleCase(allocator, "jean-luc café 日本", &.{"-"}),
        3 => try capitalize(allocator, "hello", true),
        4 => try decapitalize(allocator, "Hello"),
        else => try swapCase(allocator, "Hello"),
    };
    defer allocator.free(result);
}

test "case conversions - every allocation failure cleans up" {
    for (0..6) |op| try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationCase, .{@as(u8, @intCast(op))});
}
