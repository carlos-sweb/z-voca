//! String stripping functions, emulating voca.js's "Strip" chapter.
//! https://vocajs.com/#Strip
//!
//! Provides:
//! - stripBom: remove UTF-8 BOM (byte order mark) from start of string
//! - stripTags: remove HTML tags from string using regex

const std = @import("std");
const Allocator = std.mem.Allocator;
const regex = @import("regex_util.zig");

/// UTF-8 BOM bytes (U+FEFF encoded in UTF-8).
const utf8_bom = [_]u8{ 0xEF, 0xBB, 0xBF };

/// Removes the UTF-8 BOM (byte order mark) from the beginning of `str`.
/// If `str` does not start with a BOM, returns a copy of `str`.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn stripBom(allocator: Allocator, str: []const u8) ![]u8 {
    if (str.len >= 3 and
        str[0] == utf8_bom[0] and
        str[1] == utf8_bom[1] and
        str[2] == utf8_bom[2])
    {
        return allocator.dupe(u8, str[3..]);
    }
    return allocator.dupe(u8, str);
}

/// Removes all HTML tags from `str`.
/// The optional `allowed` parameter is reserved for future enhancement
/// (specifying tags that should not be removed) and is currently ignored.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn stripTags(allocator: Allocator, str: []const u8, allowed: ?[]const u8) ![]const u8 {
    _ = allowed; // reserved for future use
    if (std.mem.indexOfScalar(u8, str, '<') == null) return allocator.dupe(u8, str);
    return regex.replace(allocator, str, "<[^>]*>", "", true, false);
}

// ============================================================================
// Tests
// ============================================================================

test "stripBom - removes UTF-8 BOM" {
    const allocator = std.testing.allocator;

    // v.stripBom('\uFEFFhello') → 'hello'
    const input = "\xEF\xBB\xBF" ++ "hello";
    const result = try stripBom(allocator, input);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "stripBom - no BOM present" {
    const allocator = std.testing.allocator;

    // v.stripBom('hello') → 'hello'
    const result = try stripBom(allocator, "hello");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "stripBom - empty string" {
    const allocator = std.testing.allocator;

    const result = try stripBom(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "stripBom - only BOM" {
    const allocator = std.testing.allocator;

    const input = "\xEF\xBB\xBF";
    const result = try stripBom(allocator, input);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "stripBom - BOM with unicode content" {
    const allocator = std.testing.allocator;

    const input = "\xEF\xBB\xBF" ++ "café";
    const result = try stripBom(allocator, input);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("café", result);
}

test "stripBom - partial BOM bytes not stripped" {
    const allocator = std.testing.allocator;

    // Only first two BOM bytes — should NOT be stripped
    const input = "\xEF\xBB" ++ "hello";
    const result = try stripBom(allocator, input);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\xEF\xBB" ++ "hello", result);
}

test "stripTags - removes simple tags" {
    const allocator = std.testing.allocator;

    // v.stripTags('<p>hello</p>') → 'hello'
    const result = try stripTags(allocator, "<p>hello</p>", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}

test "stripTags - removes nested tags" {
    const allocator = std.testing.allocator;

    // v.stripTags('<div>hello <span>world</span></div>') → 'hello world'
    const result = try stripTags(allocator, "<div>hello <span>world</span></div>", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world", result);
}

test "stripTags - no tags present" {
    const allocator = std.testing.allocator;

    // v.stripTags('no tags here') → 'no tags here'
    const result = try stripTags(allocator, "no tags here", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("no tags here", result);
}

test "stripTags - empty string" {
    const allocator = std.testing.allocator;

    const result = try stripTags(allocator, "", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "stripTags - multiple tags" {
    const allocator = std.testing.allocator;

    const result = try stripTags(allocator, "<b>bold</b> and <i>italic</i>", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("bold and italic", result);
}

test "stripTags - self-closing tags" {
    const allocator = std.testing.allocator;

    const result = try stripTags(allocator, "line1<br/>line2<hr />line3", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("line1line2line3", result);
}

test "stripTags - tags with attributes" {
    const allocator = std.testing.allocator;

    const result = try stripTags(allocator, "<a href=\"url\">link</a>", null);
    defer allocator.free(result);
    try std.testing.expectEqualStrings("link", result);
}

test "stripTags - allowed parameter ignored" {
    const allocator = std.testing.allocator;

    // The allowed parameter is reserved for future use; currently all tags are stripped.
    const result = try stripTags(allocator, "<p>hello</p>", "p");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello", result);
}
