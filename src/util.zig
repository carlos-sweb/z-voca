//! Utility constants, emulating voca.js's "Util" chapter.
//! https://vocajs.com/#Util
//!
//! Provides:
//! - version: the library version string
//!
//! Also hosts the shared grapheme-segmentation helpers powering the grapheme
//! functions: graphemeAt (Chop), countGraphemes (Count), reverseGrapheme
//! (Manipulate) and graphemes (Split); the shared UTF-8 codepoint-walking
//! primitive (`decodeAt`/`nextCodepoint`) used throughout the library instead
//! of ad hoc `utf8ByteSequenceLength` loops; and the shared default
//! word-splitting algorithm (`splitWords`) used by both Case
//! (camelCase/kebabCase/snakeCase/lowerCase/upperCase) and Split (`words`).
//!
//! Note: voca.js also ships `noConflict`, a global-collision-avoidance
//! utility for the JS environment. It has no Zig equivalent and is
//! explicitly out of scope (see plan).

const std = @import("std");
const Allocator = std.mem.Allocator;

/// The z-voca library version, mirroring voca.js's `v.version` semantics.
pub const version = "0.4.0";

// ============================================================================
// Shared default word splitting
// ============================================================================
//
// WordIterator recognizes the same ASCII separators and camelCase/acronym
// boundaries as these reference patterns, without invoking a regex engine.
// Case consumes borrowed slices; public words() duplicates each result once.

/// Matches any run of characters that aren't ASCII letters/digits, e.g. spaces,
/// hyphens, underscores: the "bird flight" / "bird-flight" / "bird_flight" separators.
pub const separator_pattern = "[^A-Za-z0-9]+";

/// Zero-width boundary between a lowercase-letter/digit and a following upper-case
/// letter ("bird|Flight"), or between an upper-case letter and the start of a
/// Capitalized word inside an acronym run ("XML|Http").
pub const boundary_pattern = "(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])";

/// Borrowed words with the same ASCII separator and acronym rules as the
/// separator_pattern/boundary_pattern pair. Does not allocate or compile regex.
pub const WordIterator = struct {
    str: []const u8,
    pos: usize = 0,

    pub fn next(self: *WordIterator) ?[]const u8 {
        while (self.pos < self.str.len and !std.ascii.isAlphanumeric(self.str[self.pos])) self.pos += 1;
        if (self.pos == self.str.len) return null;
        const start = self.pos;
        self.pos += 1;
        while (self.pos < self.str.len and std.ascii.isAlphanumeric(self.str[self.pos])) {
            const prev = self.str[self.pos - 1];
            const curr = self.str[self.pos];
            if (std.ascii.isUpper(curr) and
                (std.ascii.isLower(prev) or std.ascii.isDigit(prev) or
                    (std.ascii.isUpper(prev) and self.pos + 1 < self.str.len and std.ascii.isLower(self.str[self.pos + 1])))) break;
            self.pos += 1;
        }
        return self.str[start..self.pos];
    }
};

pub fn splitWords(allocator: Allocator, str: []const u8) ![][]u8 {
    var words: std.ArrayList([]u8) = .empty;
    errdefer {
        for (words.items) |w| allocator.free(w);
        words.deinit(allocator);
    }
    var iter: WordIterator = .{ .str = str };
    while (iter.next()) |word| {
        const owned = try allocator.dupe(u8, word);
        errdefer allocator.free(owned);
        try words.append(allocator, owned);
    }
    return words.toOwnedSlice(allocator);
}

/// Frees a slice of owned words as returned by `splitWords`.
pub fn freeWords(allocator: Allocator, words: [][]u8) void {
    for (words) |w| allocator.free(w);
    allocator.free(words);
}

// ============================================================================
// Grapheme segmentation
// ============================================================================
//
// voca.js does not implement the full Unicode UAX #29 grapheme cluster
// segmentation. Its grapheme functions are built on a single regex
// (REGEXP_UNICODE_CHARACTER, see src/helper/reg_exp/const.js) that defines
// one grapheme as:
//   - a "base" codepoint — any codepoint that is not a combining mark
//     (including astral codepoints, which are surrogate pairs in UTF-16) —
//     followed by all immediately-consecutive combining marks, or
//   - a lone combining mark with no preceding base, or
//   - a single newline character (\n, \r, U+2028, U+2029).
// The helpers below replicate that model exactly so that every grapheme*
// function behaves identically to voca.js.

/// Returns true if `cp` is a combining (diacritical) mark, matching voca.js's
/// `diacriticalMark` ranges: U+0300–U+036F, U+1AB0–U+1AFF, U+1DC0–U+1DFF,
/// U+20D0–U+20FF, U+FE20–U+FE2F.
pub fn isCombiningMark(cp: u21) bool {
    return (cp >= 0x0300 and cp <= 0x036F) or
        (cp >= 0x1AB0 and cp <= 0x1AFF) or
        (cp >= 0x1DC0 and cp <= 0x1DFF) or
        (cp >= 0x20D0 and cp <= 0x20FF) or
        (cp >= 0xFE20 and cp <= 0xFE2F);
}

/// A single decoded UTF-8 codepoint together with its source bytes.
/// `valid` is false when the byte(s) at this position were not valid UTF-8;
/// in that case `bytes` is a single byte and `cp` is the U+FFFD placeholder.
pub const Codepoint = struct { cp: u21, bytes: []const u8, valid: bool };

/// Decodes the codepoint starting at `str[pos]`. Never fails: malformed
/// UTF-8 is reported as a single invalid byte (`valid = false`, `cp = U+FFFD`)
/// rather than propagating an error, so callers can always make progress.
///
/// This is the single shared primitive for walking UTF-8 codepoint-by-codepoint;
/// prefer it (or `nextCodepoint`) over hand-rolled `utf8ByteSequenceLength`
/// loops elsewhere in this codebase.
pub fn decodeAt(str: []const u8, pos: usize) Codepoint {
    const seq_len = std.unicode.utf8ByteSequenceLength(str[pos]) catch {
        return .{ .cp = 0xFFFD, .bytes = str[pos .. pos + 1], .valid = false };
    };
    if (pos + seq_len > str.len) {
        // Truncated sequence at the end of the string: `utf8Decode` trusts
        // the length of the slice it's given rather than cross-checking it
        // against the lead byte's declared length, so a short slice here
        // must be rejected before calling it, not passed through.
        return .{ .cp = 0xFFFD, .bytes = str[pos..str.len], .valid = false };
    }
    const bytes = str[pos .. pos + seq_len];
    const cp = std.unicode.utf8Decode(bytes) catch {
        return .{ .cp = 0xFFFD, .bytes = str[pos .. pos + 1], .valid = false };
    };
    return .{ .cp = cp, .bytes = bytes, .valid = true };
}

/// Returns the codepoint starting at `*index` and advances `*index` past it.
/// Returns null once `*index` reaches the end of `str`.
pub fn nextCodepoint(str: []const u8, index: *usize) ?Codepoint {
    if (index.* >= str.len) return null;
    const result = decodeAt(str, index.*);
    index.* += result.bytes.len;
    return result;
}

/// Returns the grapheme starting at `*index` (a slice of `str`) and advances
/// `*index` past it. Returns null when `*index` reaches the end of `str`.
/// Grapheme model: base codepoint + all following combining marks; a lone
/// combining mark is its own grapheme (see module docs).
pub fn nextGrapheme(str: []const u8, index: *usize) ?[]const u8 {
    if (index.* >= str.len) return null;

    const start = index.*;
    const head = decodeAt(str, start);
    var end = start + head.bytes.len;

    if (!isCombiningMark(head.cp)) {
        while (end < str.len) {
            const next = decodeAt(str, end);
            if (!isCombiningMark(next.cp)) break;
            end += next.bytes.len;
        }
    }

    index.* = end;
    return str[start..end];
}

/// Counts the graphemes in `str` (voca.js model).
pub fn graphemeCount(str: []const u8) usize {
    var count: usize = 0;
    var i: usize = 0;
    while (nextGrapheme(str, &i)) |_| count += 1;
    return count;
}

// ============================================================================
// Tests
// ============================================================================

test "version - non-empty string" {
    try std.testing.expect(version.len > 0);
}

test "version - matches semver shape" {
    // Simple sanity check: major.minor.patch
    var parts = std.mem.splitScalar(u8, version, '.');
    var count: usize = 0;
    while (parts.next()) |part| {
        try std.testing.expect(part.len > 0);
        count += 1;
    }
    try std.testing.expectEqual(@as(usize, 3), count);
}

test "isCombiningMark - known ranges" {
    try std.testing.expect(isCombiningMark(0x0301)); // combining acute
    try std.testing.expect(isCombiningMark(0x036F));
    try std.testing.expect(isCombiningMark(0x1AB0));
    try std.testing.expect(isCombiningMark(0x1DC0));
    try std.testing.expect(isCombiningMark(0x20DD)); // combining enclosing circle
    try std.testing.expect(isCombiningMark(0xFE2F));
    try std.testing.expect(!isCombiningMark('a'));
    try std.testing.expect(!isCombiningMark(0x00E9)); // é (precomposed)
    try std.testing.expect(!isCombiningMark(0x1F600)); // 😀
    try std.testing.expect(!isCombiningMark(0x200D)); // ZWJ is a base, not a mark
}

test "graphemeCount - helper sanity" {
    try std.testing.expectEqual(@as(usize, 4), graphemeCount("rain"));
    try std.testing.expectEqual(@as(usize, 6), graphemeCount("man\u{0303}ana"));
}

// ---------------------------------------------------------------------------
// decodeAt / nextCodepoint - invalid UTF-8 handling
// ---------------------------------------------------------------------------
// This is the single shared primitive every codepoint-walking function in
// the library goes through (chop.first/last/truncate/prune, split.chars/
// codePoints, count.countWhere, manipulate.reverse/splice/tr/latinise), so
// its malformed-input contract is pinned down here once.

test "decodeAt - lone continuation byte is invalid" {
    const cp = decodeAt("\x80", 0);
    try std.testing.expect(!cp.valid);
    try std.testing.expectEqual(@as(u21, 0xFFFD), cp.cp);
    try std.testing.expectEqualSlices(u8, "\x80", cp.bytes);
}

test "decodeAt - truncated multi-byte sequence at end of string is invalid" {
    // 0xC3 is a valid 2-byte lead, but the string ends right after it.
    const cp = decodeAt("ab\xC3", 2);
    try std.testing.expect(!cp.valid);
    try std.testing.expectEqual(@as(usize, 1), cp.bytes.len);
}

test "decodeAt - valid multi-byte codepoint" {
    const cp = decodeAt("café", 1); // 'a'
    try std.testing.expect(cp.valid);
    try std.testing.expectEqual(@as(u21, 'a'), cp.cp);
}

test "nextCodepoint - advances past an invalid byte instead of getting stuck" {
    var i: usize = 0;
    var seen: usize = 0;
    var saw_invalid = false;
    while (nextCodepoint("a\x80b", &i)) |cp| {
        seen += 1;
        if (!cp.valid) saw_invalid = true;
    }
    try std.testing.expectEqual(@as(usize, 3), seen); // 'a', the invalid byte, 'b'
    try std.testing.expect(saw_invalid);
    try std.testing.expectEqual(@as(usize, 3), i); // fully consumed, no infinite loop
}

test "nextCodepoint - malformed multi-byte lead emits 1 byte without swallowing valid ASCII" {
    var i: usize = 0;
    const first = nextCodepoint("\xC3a", &i).?;
    try std.testing.expect(!first.valid);
    try std.testing.expectEqual(@as(u21, 0xFFFD), first.cp);
    try std.testing.expectEqualSlices(u8, "\xC3", first.bytes);
    try std.testing.expectEqual(@as(usize, 1), i);

    const second = nextCodepoint("\xC3a", &i).?;
    try std.testing.expect(second.valid);
    try std.testing.expectEqual(@as(u21, 'a'), second.cp);
    try std.testing.expectEqualSlices(u8, "a", second.bytes);
    try std.testing.expectEqual(@as(usize, 2), i);

    try std.testing.expect(nextCodepoint("\xC3a", &i) == null);
}

// Differential reference for the old two-pass regex word splitter.
fn referenceWords(allocator: Allocator, str: []const u8) ![][]u8 {
    const regex_util = @import("regex_util.zig");
    const rough = try regex_util.words(allocator, str, separator_pattern);
    defer freeWords(allocator, rough);
    var out: std.ArrayList([]u8) = .empty;
    errdefer {
        for (out.items) |w| allocator.free(w);
        out.deinit(allocator);
    }
    for (rough) |piece| {
        if (piece.len == 0) continue;
        const sub = try regex_util.words(allocator, piece, boundary_pattern);
        defer freeWords(allocator, sub);
        for (sub) |word| {
            if (word.len == 0) continue;
            const owned = try allocator.dupe(u8, word);
            errdefer allocator.free(owned);
            try out.append(allocator, owned);
        }
    }
    return out.toOwnedSlice(allocator);
}

test "word iterator - differential acronym digit separator and invalid bytes" {
    const a = std.testing.allocator;
    const tokens = [_][]const u8{ "a", "B", "CD", "Xy", "1", "_", "-", "é", "😀", "\x80", "\xc3", "\x00" };
    var seed: u64 = 1;
    for (0..160) |_| {
        var bytes: std.ArrayList(u8) = .empty;
        defer bytes.deinit(a);
        for (0..10) |_| {
            seed = seed *% 6364136223846793005 +% 1;
            try bytes.appendSlice(a, tokens[(seed >> 32) % tokens.len]);
        }
        const old = try referenceWords(a, bytes.items);
        defer freeWords(a, old);
        const new = try splitWords(a, bytes.items);
        defer freeWords(a, new);
        try std.testing.expectEqual(old.len, new.len);
        for (old, new) |x, y| try std.testing.expectEqualStrings(x, y);
    }
}

fn allocationWords(a: Allocator) !void {
    const words = try splitWords(a, "XMLHttp BirdFlight 123ABC");
    defer freeWords(a, words);
}

test "word iterator - every allocation failure cleans up" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationWords, .{});
}
