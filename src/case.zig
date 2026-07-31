//! Case conversion functions, emulating voca.js's "Case" chapter.
//! https://vocajs.com/#Case
//!
//! Word splitting (used by camelCase/kebabCase/snakeCase/lowerCase/upperCase/titleCase)
//! is ASCII-aware only and is built on zstring's regex-backed `ZString.splitRegex`
//! (itself backed by z-regex), in two passes: first breaking on any run of
//! non-alphanumeric separators, then breaking each piece on camelCase/acronym
//! boundaries via zero-width lookaround ("birdFlight" -> "bird", "Flight";
//! "XMLHttp" -> "XML", "Http"). Non-ASCII letters are treated as opaque bytes,
//! matching the ASCII-first scope of zstring's own case functions.

const std = @import("std");
const Allocator = std.mem.Allocator;
const zstring = @import("zstring");

/// Matches any run of characters that aren't ASCII letters/digits, e.g. spaces,
/// hyphens, underscores: the "bird flight" / "bird-flight" / "bird_flight" separators.
const separator_pattern = "[^A-Za-z0-9]+";

/// Zero-width boundary between a lowercase-letter/digit and a following upper-case
/// letter ("bird|Flight"), or between an upper-case letter and the start of a
/// Capitalized word inside an acronym run ("XML|Http").
const boundary_pattern = "(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])";

/// Splits `str` into owned word slices. Caller owns the returned outer slice
/// and every word in it; free both with `freeWords`.
fn splitWords(allocator: Allocator, str: []const u8) ![][]u8 {
    const rough = try zstring.ZString.init(str).splitRegex(allocator, separator_pattern, null);
    defer zstring.split.freeSplitResult(allocator, rough);

    var words: std.ArrayList([]u8) = .empty;
    errdefer {
        for (words.items) |w| allocator.free(w);
        words.deinit(allocator);
    }

    for (rough) |piece| {
        if (piece.len == 0) continue;

        const sub = try zstring.ZString.init(piece).splitRegex(allocator, boundary_pattern, null);
        defer zstring.split.freeSplitResult(allocator, sub);

        for (sub) |word| {
            if (word.len == 0) continue;
            try words.append(allocator, try allocator.dupe(u8, word));
        }
    }

    return words.toOwnedSlice(allocator);
}

fn freeWords(allocator: Allocator, words: [][]u8) void {
    for (words) |w| allocator.free(w);
    allocator.free(words);
}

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
    words: [][]u8,
    sep: ?u8,
    writeWord: *const fn (*std.ArrayList(u8), Allocator, []const u8) anyerror!void,
) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    for (words, 0..) |word, idx| {
        if (idx != 0) {
            if (sep) |s| try result.append(allocator, s);
        }
        try writeWord(&result, allocator, word);
    }

    return result.toOwnedSlice(allocator);
}

/// Converts `str` to camel case: "bird flight" -> "birdFlight", "BirdFlight" -> "birdFlight".
/// The returned string must be freed by the caller.
pub fn camelCase(allocator: Allocator, str: []const u8) ![]u8 {
    const words = try splitWords(allocator, str);
    defer freeWords(allocator, words);

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    for (words, 0..) |word, idx| {
        if (idx == 0) {
            try appendLower(&result, allocator, word);
        } else {
            try appendCapitalized(&result, allocator, word);
        }
    }

    return result.toOwnedSlice(allocator);
}

/// Capitalizes the first character of `str`. If `rest_to_lower` is true, the rest
/// of the string is lower-cased; otherwise it is left untouched.
/// "apple" -> "Apple", capitalize("APPLE", true) -> "Apple".
/// The returned string must be freed by the caller.
pub fn capitalize(allocator: Allocator, str: []const u8, rest_to_lower: bool) ![]u8 {
    if (str.len == 0) return allocator.dupe(u8, str);

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    try result.append(allocator, std.ascii.toUpper(str[0]));
    if (rest_to_lower) {
        for (str[1..]) |b| try result.append(allocator, std.ascii.toLower(b));
    } else {
        try result.appendSlice(allocator, str[1..]);
    }

    return result.toOwnedSlice(allocator);
}

/// Lower-cases the first character of `str`, leaving the rest untouched.
/// "Sun" -> "sun".
/// The returned string must be freed by the caller.
pub fn decapitalize(allocator: Allocator, str: []const u8) ![]u8 {
    if (str.len == 0) return allocator.dupe(u8, str);

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    try result.append(allocator, std.ascii.toLower(str[0]));
    try result.appendSlice(allocator, str[1..]);

    return result.toOwnedSlice(allocator);
}

/// Converts `str` to kebab case: "bird flight" -> "bird-flight", "BirdFlight" -> "bird-flight".
/// The returned string must be freed by the caller.
pub fn kebabCase(allocator: Allocator, str: []const u8) ![]u8 {
    const words = try splitWords(allocator, str);
    defer freeWords(allocator, words);
    return joinWords(allocator, words, '-', appendLower);
}

/// Converts `str` to lower case as space separated words: "BirdFlight" -> "bird flight".
/// The returned string must be freed by the caller.
pub fn lowerCase(allocator: Allocator, str: []const u8) ![]u8 {
    const words = try splitWords(allocator, str);
    defer freeWords(allocator, words);
    return joinWords(allocator, words, ' ', appendLower);
}

/// Converts `str` to snake case: "bird flight" -> "bird_flight", "BirdFlight" -> "bird_flight".
/// The returned string must be freed by the caller.
pub fn snakeCase(allocator: Allocator, str: []const u8) ![]u8 {
    const words = try splitWords(allocator, str);
    defer freeWords(allocator, words);
    return joinWords(allocator, words, '_', appendLower);
}

/// Swaps the case of every ASCII letter in `str`: "Green" -> "gREEN".
/// The returned string must be freed by the caller.
pub fn swapCase(allocator: Allocator, str: []const u8) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    for (str) |b| {
        if (std.ascii.isUpper(b)) {
            try result.append(allocator, std.ascii.toLower(b));
        } else if (std.ascii.isLower(b)) {
            try result.append(allocator, std.ascii.toUpper(b));
        } else {
            try result.append(allocator, b);
        }
    }

    return result.toOwnedSlice(allocator);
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

fn isDigit(cp: u21) bool {
    return cp >= '0' and cp <= '9';
}

/// voca.js `diacriticalMark` (combining marks attached to letters).
fn isDiacriticalMark(cp: u21) bool {
    return switch (cp) {
        0x0300...0x036F, 0x1AB0...0x1AFF, 0x1DC0...0x1DFF, 0x20D0...0x20FF, 0xFE20...0xFE2F => true,
        else => false,
    };
}

/// voca.js `dingbatBlock` (matches as single-character words).
fn isDingbat(cp: u21) bool {
    return cp >= 0x2700 and cp <= 0x27BF;
}

/// Latin-1 uppercase letters used by voca's word patterns.
fn isLatinUpper(cp: u21) bool {
    return (cp >= 'A' and cp <= 'Z') or (cp >= 0xC0 and cp <= 0xD6) or (cp >= 0xD8 and cp <= 0xDE);
}

/// Latin-1 lowercase letters used by voca's word patterns.
fn isLatinLower(cp: u21) bool {
    return (cp >= 'a' and cp <= 'z') or (cp >= 0xDF and cp <= 0xF6) or (cp >= 0xF8 and cp <= 0xFF);
}

/// voca.js `upperCaseLetter` (Basic Latin, Latin-1 and Latin Extended-A/B
/// uppercase letters).
fn isUnicodeUpper(cp: u21) bool {
    return switch (cp) {
        'A'...'Z', 0xC0...0xD6, 0xD8...0xDE => true,
        0x0100...0x0136 => cp % 2 == 0,
        0x0139...0x0147 => cp % 2 == 1,
        0x014A...0x0178 => cp % 2 == 0,
        0x0179, 0x017B, 0x017D => true,
        0x0181, 0x0182, 0x0184, 0x0186, 0x0187 => true,
        0x0189...0x018B, 0x018E...0x0191 => true,
        0x0193, 0x0194, 0x0196...0x0198, 0x019C, 0x019D, 0x019F => true,
        0x01A0, 0x01A2, 0x01A4, 0x01A6, 0x01A7, 0x01A9 => true,
        0x01AC, 0x01AE, 0x01AF, 0x01B1...0x01B3, 0x01B5, 0x01B7, 0x01B8 => true,
        0x01BC, 0x01C4, 0x01C5, 0x01C7, 0x01C8, 0x01CA, 0x01CB => true,
        0x01CD...0x01DB => cp % 2 == 1,
        0x01DE...0x01EE => cp % 2 == 0,
        0x01F1, 0x01F2, 0x01F4, 0x01F6...0x01F8, 0x01FA, 0x01FC, 0x01FE => true,
        0x0200...0x0232 => cp % 2 == 0,
        0x023A, 0x023B, 0x023D, 0x023E, 0x0241 => true,
        0x0243...0x0246, 0x0248, 0x024A, 0x024C, 0x024E => true,
        else => false,
    };
}

/// voca.js `lowerCaseLetter` (Basic Latin, Latin-1 and Latin Extended-A/B
/// lowercase letters).
fn isUnicodeLower(cp: u21) bool {
    return switch (cp) {
        'a'...'z', 0xB5, 0xDF...0xF6, 0xF8...0xFF => true,
        0x0101...0x0137 => cp % 2 == 1,
        0x0138 => true,
        0x013A...0x0148 => cp % 2 == 0,
        0x0149 => true,
        0x014B...0x0177 => cp % 2 == 1,
        0x017A, 0x017C, 0x017E...0x0180 => true,
        0x0183, 0x0185, 0x0188, 0x018C, 0x018D, 0x0192, 0x0195, 0x0199...0x019B, 0x019E => true,
        0x01A1, 0x01A3, 0x01A5, 0x01A8, 0x01AA, 0x01AB, 0x01AD, 0x01B0, 0x01B4, 0x01B6 => true,
        0x01B9, 0x01BA, 0x01BD...0x01BF, 0x01C6, 0x01C9, 0x01CC => true,
        0x01CE...0x01DC => cp % 2 == 0,
        0x01DD, 0x01DF...0x01EF => cp % 2 == 1,
        0x01F0, 0x01F3, 0x01F5, 0x01F9...0x01FF => cp % 2 == 1,
        0x0201...0x021F => cp % 2 == 1,
        0x0221, 0x0223...0x0231 => cp % 2 == 1,
        0x0233...0x0239, 0x023C, 0x023F, 0x0240, 0x0242 => true,
        0x0247, 0x0249, 0x024B, 0x024D, 0x024F => true,
        else => false,
    };
}

/// Characters that separate words in voca's REGEXP_WORD (nonCharacter +
/// General Punctuation + whitespace).
fn isWordSeparator(cp: u21) bool {
    return switch (cp) {
        0x00...0x2F, 0x3A...0x40, 0x5B...0x60, 0x7B...0xBF => true,
        0xD7, 0xF7 => true,
        0x2000...0x206F => true,
        0x1680, 0x3000, 0xFEFF => true,
        else => false,
    };
}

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
pub fn titleCase(allocator: Allocator, str: []const u8, no_split: ?[]const []const u8) ![]u8 {
    const ns = no_split orelse &.{};

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    var pos: usize = 0;
    while (pos < str.len) {
        const end = if (isExtendedAscii(str))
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
pub fn upperCase(allocator: Allocator, str: []const u8) ![]u8 {
    const words = try splitWords(allocator, str);
    defer freeWords(allocator, words);
    return joinWords(allocator, words, ' ', appendUpper);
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
