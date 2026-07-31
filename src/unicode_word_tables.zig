//! Unicode character-classification tables backing case.zig's word-matching
//! algorithms (matchLatinWord / matchUnicodeWord, used by titleCase).
//! Ported from voca.js's REGEXP_WORD / REGEXP_LATIN_WORD character classes
//! (see src/helper/reg_exp/const.js upstream). Split out of case.zig so the
//! case-conversion logic isn't buried under ~150 lines of codepoint ranges.

const std = @import("std");

/// ASCII digit, as a codepoint. Delegates to `std.ascii.isDigit` (which
/// takes `u8`) after a range guard, instead of restating the '0'-'9' check.
pub fn isDigit(cp: u21) bool {
    return cp <= std.math.maxInt(u8) and std.ascii.isDigit(@intCast(cp));
}

/// voca.js `dingbatBlock` (matches as single-character words).
pub fn isDingbat(cp: u21) bool {
    return cp >= 0x2700 and cp <= 0x27BF;
}

/// Latin-1 uppercase letters used by voca's word patterns.
pub fn isLatinUpper(cp: u21) bool {
    return (cp >= 'A' and cp <= 'Z') or (cp >= 0xC0 and cp <= 0xD6) or (cp >= 0xD8 and cp <= 0xDE);
}

/// Latin-1 lowercase letters used by voca's word patterns.
pub fn isLatinLower(cp: u21) bool {
    return (cp >= 'a' and cp <= 'z') or (cp >= 0xDF and cp <= 0xF6) or (cp >= 0xF8 and cp <= 0xFF);
}

/// voca.js `upperCaseLetter` (Basic Latin, Latin-1 and Latin Extended-A/B
/// uppercase letters).
pub fn isUnicodeUpper(cp: u21) bool {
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
pub fn isUnicodeLower(cp: u21) bool {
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
pub fn isWordSeparator(cp: u21) bool {
    return switch (cp) {
        0x00...0x2F, 0x3A...0x40, 0x5B...0x60, 0x7B...0xBF => true,
        0xD7, 0xF7 => true,
        0x2000...0x206F => true,
        0x1680, 0x3000, 0xFEFF => true,
        else => false,
    };
}

// ============================================================================
// Tests
// ============================================================================

test "isDigit" {
    try std.testing.expect(isDigit('0'));
    try std.testing.expect(isDigit('9'));
    try std.testing.expect(!isDigit('a'));
}

test "isDingbat" {
    try std.testing.expect(isDingbat(0x2705));
    try std.testing.expect(!isDingbat('a'));
}

test "isLatinUpper / isLatinLower" {
    try std.testing.expect(isLatinUpper('A'));
    try std.testing.expect(isLatinUpper(0xC0)); // À
    try std.testing.expect(!isLatinUpper('a'));

    try std.testing.expect(isLatinLower('a'));
    try std.testing.expect(isLatinLower(0xE9)); // é
    try std.testing.expect(!isLatinLower('A'));
}

test "isUnicodeUpper / isUnicodeLower" {
    try std.testing.expect(isUnicodeUpper('A'));
    try std.testing.expect(isUnicodeUpper(0x0100)); // Ā
    try std.testing.expect(!isUnicodeUpper(0x0101)); // ā

    try std.testing.expect(isUnicodeLower('a'));
    try std.testing.expect(isUnicodeLower(0x0101)); // ā
    try std.testing.expect(!isUnicodeLower(0x0100)); // Ā
}

test "isWordSeparator" {
    try std.testing.expect(isWordSeparator(' '));
    try std.testing.expect(isWordSeparator('-'));
    try std.testing.expect(!isWordSeparator('a'));
    try std.testing.expect(!isWordSeparator('0'));
}
