//! String predicate functions, emulating voca.js's "Query" chapter.
//! https://vocajs.com/#Query
//!
//! Provides boolean checks on string content:
//! - isAlpha: only alphabetic characters (A-Z, a-z)
//! - isAlphaDigit: only alphanumeric characters (A-Z, a-z, 0-9)
//! - isBlank: only whitespace characters
//! - isDigit: only digit characters (0-9)
//! - isEmpty: zero length
//! - isLowerCase: all alphabetic characters are lowercase
//! - isUpperCase: all alphabetic characters are uppercase
//! - isNumeric: valid number representation (integer or float, optional sign)
//! - isString: always true (type system guarantees input is []const u8)

const std = @import("std");
const Allocator = std.mem.Allocator;
const zstring = @import("zstring");

/// Returns true if `str` contains only alphabetic characters (A-Z, a-z).
/// Returns false for empty strings.
pub fn isAlpha(str: []const u8) bool {
    if (str.len == 0) return false;
    for (str) |c| {
        if (!std.ascii.isAlphabetic(c)) return false;
    }
    return true;
}

/// Returns true if `str` contains only alphanumeric characters (A-Z, a-z, 0-9).
/// Returns false for empty strings.
pub fn isAlphaDigit(str: []const u8) bool {
    if (str.len == 0) return false;
    for (str) |c| {
        if (!std.ascii.isAlphanumeric(c)) return false;
    }
    return true;
}

/// Returns true if `str` contains only whitespace characters (space, tab, newline, etc.).
/// Returns true for empty strings (matches voca.js behavior).
pub fn isBlank(str: []const u8) bool {
    for (str) |c| {
        if (!std.ascii.isWhitespace(c)) return false;
    }
    return true;
}

/// Returns true if `str` contains only digit characters (0-9).
/// Returns false for empty strings.
pub fn isDigit(str: []const u8) bool {
    if (str.len == 0) return false;
    for (str) |c| {
        if (!std.ascii.isDigit(c)) return false;
    }
    return true;
}

/// Returns true if `str` has length 0.
pub fn isEmpty(str: []const u8) bool {
    return str.len == 0;
}

/// Returns true if all alphabetic characters in `str` are lowercase.
/// Returns false for empty strings or strings with no alphabetic characters.
pub fn isLowerCase(str: []const u8) bool {
    if (str.len == 0) return false;
    var has_alpha = false;
    for (str) |c| {
        if (std.ascii.isAlphabetic(c)) {
            if (std.ascii.isUpper(c)) return false;
            has_alpha = true;
        }
    }
    return has_alpha;
}

/// Returns true if all alphabetic characters in `str` are uppercase.
/// Returns false for empty strings or strings with no alphabetic characters.
pub fn isUpperCase(str: []const u8) bool {
    if (str.len == 0) return false;
    var has_alpha = false;
    for (str) |c| {
        if (std.ascii.isAlphabetic(c)) {
            if (std.ascii.isLower(c)) return false;
            has_alpha = true;
        }
    }
    return has_alpha;
}

/// Returns true if `str` represents a valid number (integer or float, with optional sign).
/// Handles: "123", "-123", "+123", "123.45", "-123.45", "+123.45"
/// Returns false for empty strings, standalone signs, standalone dots, etc.
pub fn isNumeric(str: []const u8) bool {
    if (str.len == 0) return false;

    var i: usize = 0;

    // Optional sign
    if (str[i] == '+' or str[i] == '-') {
        i += 1;
        if (i >= str.len) return false; // standalone sign
    }

    // Integer part
    var has_digits = false;
    while (i < str.len and std.ascii.isDigit(str[i])) : (i += 1) {
        has_digits = true;
    }

    // Optional decimal part
    if (i < str.len and str[i] == '.') {
        i += 1;
        // Must have at least one digit after decimal point
        var has_decimal_digits = false;
        while (i < str.len and std.ascii.isDigit(str[i])) : (i += 1) {
            has_decimal_digits = true;
        }
        if (!has_decimal_digits) return false;
    }

    // Must have had at least some digits and consumed entire string
    return has_digits and i == str.len;
}

/// Always returns true. In Zig, the type system guarantees the input is []const u8.
pub fn isString(_: []const u8) bool {
    return true;
}

/// Returns true if the regex `pattern` matches anywhere in `str`.
/// Uses the regex engine directly, without copying the match or captures.
/// The caller supplies an allocator for compilation and matching scratch.
/// Errors: `OutOfMemory` if allocation fails.
pub fn matches(allocator: Allocator, str: []const u8, pattern: []const u8) !bool {
    return @import("regex_util.zig").matches(allocator, str, pattern);
}

/// Returns true if `str` ends with `search`, optionally treating `str` as if
/// it were only `endPosition` UTF-16 code units long.
/// Wraps z-string's search.endsWith.
pub fn endsWith(str: []const u8, search: []const u8, endPosition: ?isize) bool {
    if (endPosition == null and std.unicode.utf8ValidateSlice(str) and std.unicode.utf8ValidateSlice(search))
        return std.mem.endsWith(u8, str, search);
    return zstring.search.endsWith(str, search, endPosition);
}

/// Returns true if `str` contains `search`, starting the search at `position`
/// (or 0 if null). Indices are in UTF-16 code units.
/// Wraps z-string's search.includes.
pub fn includes(str: []const u8, search: []const u8, position: ?isize) bool {
    if ((position == null or position.? <= 0) and std.unicode.utf8ValidateSlice(str) and std.unicode.utf8ValidateSlice(search))
        return std.mem.indexOf(u8, str, search) != null;
    return zstring.search.includes(str, search, position);
}

/// Returns true if `str` starts with `search`, optionally starting at `position`
/// (or 0 if null). Indices are in UTF-16 code units.
/// Wraps z-string's search.startsWith.
pub fn startsWith(str: []const u8, search: []const u8, position: ?isize) bool {
    if (position == null or position.? <= 0) return std.mem.startsWith(u8, str, search);
    return zstring.search.startsWith(str, search, position);
}

// ============================================================================
// Tests
// ============================================================================

// --- isAlpha tests ---

test "isAlpha - basic alphabetic string" {
    // v.isAlpha('jhn') → true
    try std.testing.expect(isAlpha("jhn"));
}

test "isAlpha - string with space" {
    // v.isAlpha('two words') → false
    try std.testing.expect(!isAlpha("two words"));
}

test "isAlpha - empty string" {
    try std.testing.expect(!isAlpha(""));
}

test "isAlpha - string with digits" {
    try std.testing.expect(!isAlpha("abc123"));
}

test "isAlpha - string with special characters" {
    try std.testing.expect(!isAlpha("hello!"));
}

test "isAlpha - uppercase letters" {
    try std.testing.expect(isAlpha("HELLO"));
}

test "isAlpha - mixed case" {
    try std.testing.expect(isAlpha("HeLLo"));
}

test "isAlpha - emoji" {
    try std.testing.expect(!isAlpha("😀"));
}

test "isAlpha - Unicode BMP" {
    // Non-ASCII Unicode letters (e.g., accented chars) are not ASCII alpha
    try std.testing.expect(!isAlpha("café"));
}

// --- isAlphaDigit tests ---

test "isAlphaDigit - basic alphanumeric" {
    // v.isAlphaDigit('jhn12') → true
    try std.testing.expect(isAlphaDigit("jhn12"));
}

test "isAlphaDigit - string with space" {
    // v.isAlphaDigit('two words') → false
    try std.testing.expect(!isAlphaDigit("two words"));
}

test "isAlphaDigit - empty string" {
    try std.testing.expect(!isAlphaDigit(""));
}

test "isAlphaDigit - only letters" {
    try std.testing.expect(isAlphaDigit("hello"));
}

test "isAlphaDigit - only digits" {
    try std.testing.expect(isAlphaDigit("12345"));
}

test "isAlphaDigit - string with special characters" {
    try std.testing.expect(!isAlphaDigit("abc-123"));
}

test "isAlphaDigit - emoji" {
    try std.testing.expect(!isAlphaDigit("hello😀"));
}

test "isAlphaDigit - Unicode BMP" {
    try std.testing.expect(!isAlphaDigit("café123"));
}

// --- isBlank tests ---

test "isBlank - whitespace characters" {
    // v.isBlank(' \t\n') → true
    try std.testing.expect(isBlank(" \t\n"));
}

test "isBlank - empty string" {
    // v.isBlank('') → true
    try std.testing.expect(isBlank(""));
}

test "isBlank - non-blank string" {
    // v.isBlank('hello') → false
    try std.testing.expect(!isBlank("hello"));
}

test "isBlank - only spaces" {
    try std.testing.expect(isBlank("   "));
}

test "isBlank - only tabs" {
    try std.testing.expect(isBlank("\t\t"));
}

test "isBlank - only newlines" {
    try std.testing.expect(isBlank("\n\n"));
}

test "isBlank - mixed whitespace" {
    try std.testing.expect(isBlank(" \t\n\r "));
}

test "isBlank - string with visible chars" {
    try std.testing.expect(!isBlank(" a "));
}

// --- isDigit tests ---

test "isDigit - basic digits" {
    // v.isDigit('35') → true
    try std.testing.expect(isDigit("35"));
}

test "isDigit - string with letter" {
    // v.isDigit('12a') → false
    try std.testing.expect(!isDigit("12a"));
}

test "isDigit - empty string" {
    try std.testing.expect(!isDigit(""));
}

test "isDigit - single digit" {
    try std.testing.expect(isDigit("5"));
}

test "isDigit - multiple digits" {
    try std.testing.expect(isDigit("0123456789"));
}

test "isDigit - string with space" {
    try std.testing.expect(!isDigit("12 34"));
}

test "isDigit - negative number" {
    try std.testing.expect(!isDigit("-123"));
}

test "isDigit - float" {
    try std.testing.expect(!isDigit("12.34"));
}

test "isDigit - emoji" {
    try std.testing.expect(!isDigit("😀"));
}

// --- isEmpty tests ---

test "isEmpty - empty string" {
    // v.isEmpty('') → true
    try std.testing.expect(isEmpty(""));
}

test "isEmpty - space" {
    // v.isEmpty(' ') → false
    try std.testing.expect(!isEmpty(" "));
}

test "isEmpty - non-empty string" {
    try std.testing.expect(!isEmpty("hello"));
}

test "isEmpty - single character" {
    try std.testing.expect(!isEmpty("a"));
}

// --- isLowerCase tests ---

test "isLowerCase - lowercase string" {
    // v.isLowerCase('hello') → true
    try std.testing.expect(isLowerCase("hello"));
}

test "isLowerCase - mixed case" {
    // v.isLowerCase('Hello') → false
    try std.testing.expect(!isLowerCase("Hello"));
}

test "isLowerCase - empty string" {
    try std.testing.expect(!isLowerCase(""));
}

test "isLowerCase - all uppercase" {
    try std.testing.expect(!isLowerCase("HELLO"));
}

test "isLowerCase - with digits" {
    // Digits are not alphabetic, but there are lowercase letters
    try std.testing.expect(isLowerCase("hello123"));
}

test "isLowerCase - only digits" {
    // No alphabetic characters
    try std.testing.expect(!isLowerCase("123"));
}

test "isLowerCase - with spaces" {
    try std.testing.expect(isLowerCase("hello world"));
}

test "isLowerCase - emoji" {
    // Emoji are not alphabetic
    try std.testing.expect(!isLowerCase("😀"));
}

// --- isUpperCase tests ---

test "isUpperCase - uppercase string" {
    // v.isUpperCase('HELLO') → true
    try std.testing.expect(isUpperCase("HELLO"));
}

test "isUpperCase - mixed case" {
    // v.isUpperCase('Hello') → false
    try std.testing.expect(!isUpperCase("Hello"));
}

test "isUpperCase - empty string" {
    try std.testing.expect(!isUpperCase(""));
}

test "isUpperCase - all lowercase" {
    try std.testing.expect(!isUpperCase("hello"));
}

test "isUpperCase - with digits" {
    try std.testing.expect(isUpperCase("HELLO123"));
}

test "isUpperCase - only digits" {
    try std.testing.expect(!isUpperCase("123"));
}

test "isUpperCase - with spaces" {
    try std.testing.expect(isUpperCase("HELLO WORLD"));
}

test "isUpperCase - emoji" {
    try std.testing.expect(!isUpperCase("😀"));
}

// --- isNumeric tests ---

test "isNumeric - integer" {
    // v.isNumeric('123') → true
    try std.testing.expect(isNumeric("123"));
}

test "isNumeric - negative float" {
    // v.isNumeric('-123.45') → true
    try std.testing.expect(isNumeric("-123.45"));
}

test "isNumeric - non-numeric" {
    // v.isNumeric('abc') → false
    try std.testing.expect(!isNumeric("abc"));
}

test "isNumeric - empty string" {
    try std.testing.expect(!isNumeric(""));
}

test "isNumeric - positive integer with sign" {
    try std.testing.expect(isNumeric("+123"));
}

test "isNumeric - negative integer" {
    try std.testing.expect(isNumeric("-123"));
}

test "isNumeric - positive float" {
    try std.testing.expect(isNumeric("123.45"));
}

test "isNumeric - zero" {
    try std.testing.expect(isNumeric("0"));
}

test "isNumeric - standalone sign" {
    try std.testing.expect(!isNumeric("-"));
    try std.testing.expect(!isNumeric("+"));
}

test "isNumeric - standalone dot" {
    try std.testing.expect(!isNumeric("."));
}

test "isNumeric - dot without integer part" {
    try std.testing.expect(!isNumeric(".45"));
}

test "isNumeric - integer with trailing dot" {
    try std.testing.expect(!isNumeric("123."));
}

test "isNumeric - multiple dots" {
    try std.testing.expect(!isNumeric("12.34.56"));
}

test "isNumeric - string with letters" {
    try std.testing.expect(!isNumeric("123abc"));
}

test "isNumeric - string with space" {
    try std.testing.expect(!isNumeric("12 34"));
}

// --- isString tests ---

test "isString - basic string" {
    // v.isString('hello') → true
    try std.testing.expect(isString("hello"));
}

test "isString - empty string" {
    try std.testing.expect(isString(""));
}

test "isString - emoji" {
    try std.testing.expect(isString("😀"));
}

test "isString - numbers as string" {
    try std.testing.expect(isString("123"));
}

// --- matches tests ---

test "matches - voca.js examples" {
    const allocator = std.testing.allocator;

    // v.matches('Hello', '^[A-Z]') → true
    try std.testing.expect(try matches(allocator, "Hello", "^[A-Z]"));
    // v.matches('Hello', '^[a-z]') → false
    try std.testing.expect(!try matches(allocator, "Hello", "^[a-z]"));
}

test "matches - regex patterns" {
    const allocator = std.testing.allocator;

    // Match digits anywhere
    try std.testing.expect(try matches(allocator, "Price: $100", "\\d+"));
    // No digits
    try std.testing.expect(!try matches(allocator, "hello", "\\d+"));
    // Match word characters
    try std.testing.expect(try matches(allocator, "hello world", "\\w+"));
}

test "matches - empty strings" {
    const allocator = std.testing.allocator;

    // Empty pattern matches anything (matches empty string at start)
    try std.testing.expect(try matches(allocator, "hello", ""));
    // Empty string, non-empty pattern => false
    try std.testing.expect(!try matches(allocator, "", "\\w+"));
    // Both empty => true (empty pattern matches empty string)
    try std.testing.expect(try matches(allocator, "", ""));
}

test "matches - emoji" {
    const allocator = std.testing.allocator;

    // Match emoji literally
    try std.testing.expect(try matches(allocator, "hello 😀 world", "😀"));
    // No emoji
    try std.testing.expect(!try matches(allocator, "hello world", "😀"));
}

test "matches - Unicode BMP" {
    const allocator = std.testing.allocator;

    // Match BMP character
    try std.testing.expect(try matches(allocator, "café", "é"));
    // No match
    try std.testing.expect(!try matches(allocator, "café", "ñ"));
}

// --- endsWith tests ---

test "endsWith - voca.js examples" {
    // v.endsWith('hello world', 'world') → true
    try std.testing.expect(endsWith("hello world", "world", null));
    // v.endsWith('hello world', 'hello') → false
    try std.testing.expect(!endsWith("hello world", "hello", null));
}

test "endsWith - with end position" {
    // Treat "hello world" as "hello" (5 UTF-16 code units), then check endsWith "hello"
    try std.testing.expect(endsWith("hello world", "hello", 5));
    // Same truncation, "world" should not match
    try std.testing.expect(!endsWith("hello world", "world", 5));
}

test "endsWith - empty strings" {
    // Empty search always returns true
    try std.testing.expect(endsWith("hello", "", null));
    // Both empty
    try std.testing.expect(endsWith("", "", null));
    // Non-empty search on empty string
    try std.testing.expect(!endsWith("", "a", null));
}

test "endsWith - emoji" {
    try std.testing.expect(endsWith("hello😀", "😀", null));
    try std.testing.expect(!endsWith("hello😀", "hello", null));
}

test "endsWith - Unicode BMP" {
    try std.testing.expect(endsWith("café", "é", null));
    try std.testing.expect(!endsWith("café", "f", null));
}

// --- includes tests ---

test "includes - voca.js examples" {
    // v.includes('hello world', 'world') → true
    try std.testing.expect(includes("hello world", "world", null));
    // v.includes('hello world', 'xyz') → false
    try std.testing.expect(!includes("hello world", "xyz", null));
}

test "includes - with position" {
    // "world" found starting from position 0
    try std.testing.expect(includes("hello world", "world", 0));
    // "hello" not found starting from position 1 (it's before position 1)
    try std.testing.expect(!includes("hello world", "hello", 1));
    // "world" found starting from position 6
    try std.testing.expect(includes("hello world", "world", 6));
}

test "includes - empty strings" {
    // Empty search always found
    try std.testing.expect(includes("hello", "", null));
    try std.testing.expect(includes("", "", null));
    // Non-empty search on empty string
    try std.testing.expect(!includes("", "a", null));
}

test "includes - emoji" {
    try std.testing.expect(includes("hello 😀 world", "😀", null));
    try std.testing.expect(!includes("hello", "😀", null));
}

test "includes - Unicode BMP" {
    try std.testing.expect(includes("café", "fé", null));
    try std.testing.expect(!includes("café", "ñ", null));
}

// --- startsWith tests ---

test "startsWith - voca.js examples" {
    // v.startsWith('hello world', 'hello') → true
    try std.testing.expect(startsWith("hello world", "hello", null));
    // v.startsWith('hello world', 'world') → false
    try std.testing.expect(!startsWith("hello world", "world", null));
}

test "startsWith - with position" {
    // "world" starts at position 6
    try std.testing.expect(startsWith("hello world", "world", 6));
    // "hello" does not start at position 1
    try std.testing.expect(!startsWith("hello world", "hello", 1));
}

test "startsWith - empty strings" {
    // Empty search always returns true
    try std.testing.expect(startsWith("hello", "", null));
    try std.testing.expect(startsWith("", "", null));
    // Non-empty search on empty string
    try std.testing.expect(!startsWith("", "a", null));
}

test "startsWith - emoji" {
    try std.testing.expect(startsWith("😀hello", "😀", null));
    try std.testing.expect(!startsWith("😀hello", "hello", null));
    // "hello" starts at UTF-16 index 2 (emoji = 2 code units)
    try std.testing.expect(startsWith("😀hello", "hello", 2));
}

test "startsWith - Unicode BMP" {
    try std.testing.expect(startsWith("café", "caf", null));
    try std.testing.expect(!startsWith("café", "fé", null));
}
