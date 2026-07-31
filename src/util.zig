//! Utility constants, emulating voca.js's "Util" chapter.
//! https://vocajs.com/#Util
//!
//! Provides:
//! - version: the library version string
//!
//! Also hosts the shared grapheme-segmentation helpers powering the grapheme
//! functions: graphemeAt (Chop), countGraphemes (Count), reverseGrapheme
//! (Manipulate) and graphemes (Split).
//!
//! Note: voca.js also ships `noConflict`, a global-collision-avoidance
//! utility for the JS environment. It has no Zig equivalent and is
//! explicitly out of scope (see plan).

const std = @import("std");

/// The z-voca library version, mirroring voca.js's `v.version` semantics.
pub const version = "0.1.0";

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

/// Decodes the UTF-8 codepoint starting at `str[start]`.
/// Invalid sequences are treated as a single byte with value U+FFFD.
fn decodeAt(str: []const u8, start: usize) struct { cp: u21, len: usize } {
    const seq_len = std.unicode.utf8ByteSequenceLength(str[start]) catch 1;
    const end = @min(start + seq_len, str.len);
    return .{
        .cp = std.unicode.utf8Decode(str[start..end]) catch 0xFFFD,
        .len = end - start,
    };
}

/// Returns the grapheme starting at `*index` (a slice of `str`) and advances
/// `*index` past it. Returns null when `*index` reaches the end of `str`.
/// Grapheme model: base codepoint + all following combining marks; a lone
/// combining mark is its own grapheme (see module docs).
pub fn nextGrapheme(str: []const u8, index: *usize) ?[]const u8 {
    if (index.* >= str.len) return null;

    const start = index.*;
    const head = decodeAt(str, start);
    var end = start + head.len;

    if (!isCombiningMark(head.cp)) {
        while (end < str.len) {
            const next = decodeAt(str, end);
            if (!isCombiningMark(next.cp)) break;
            end += next.len;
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
