//! Escape/unescape functions, emulating voca.js's "Escape" chapter.
//! https://vocajs.com/#Escape
//!
//! Provides:
//! - escapeHtml: replace < > & ' " ` with HTML entities
//! - escapeRegExp: escape regex special characters with backslash
//! - unescapeHtml: reverse of escapeHtml, replace entities back to characters

const std = @import("std");
const Allocator = std.mem.Allocator;

/// Escapes HTML special characters in `str`.
/// Replaces `< > & ' " \`` with their HTML entity equivalents:
/// `&lt; &gt; &amp; &#x27; &quot; &#x60;`.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn escapeHtml(allocator: Allocator, str: []const u8) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    for (str) |c| {
        switch (c) {
            '<' => try result.appendSlice(allocator, "&lt;"),
            '>' => try result.appendSlice(allocator, "&gt;"),
            '&' => try result.appendSlice(allocator, "&amp;"),
            '\'' => try result.appendSlice(allocator, "&#x27;"),
            '"' => try result.appendSlice(allocator, "&quot;"),
            '`' => try result.appendSlice(allocator, "&#x60;"),
            else => try result.append(allocator, c),
        }
    }

    return result.toOwnedSlice(allocator);
}

/// Escapes regular expression special characters in `str`.
/// Prepends a backslash to each of: `- [ ] / { } ( ) * + ? . \ ^ $ |`.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn escapeRegExp(allocator: Allocator, str: []const u8) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    for (str) |c| {
        switch (c) {
            '-', '[', ']', '/', '{', '}', '(', ')', '*', '+', '?', '.', '\\', '^', '$', '|' => {
                try result.append(allocator, '\\');
                try result.append(allocator, c);
            },
            else => try result.append(allocator, c),
        }
    }

    return result.toOwnedSlice(allocator);
}

/// Unescapes HTML special characters in `str`.
/// Replaces `&lt; &gt; &amp; &quot; &#x27; &#x60;` back to `< > & ' " \``.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory` if allocation fails.
pub fn unescapeHtml(allocator: Allocator, str: []const u8) ![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(allocator);

    var i: usize = 0;
    while (i < str.len) {
        if (str[i] == '&') {
            if (std.mem.startsWith(u8, str[i..], "&lt;")) {
                try result.append(allocator, '<');
                i += 4;
            } else if (std.mem.startsWith(u8, str[i..], "&gt;")) {
                try result.append(allocator, '>');
                i += 4;
            } else if (std.mem.startsWith(u8, str[i..], "&amp;")) {
                try result.append(allocator, '&');
                i += 5;
            } else if (std.mem.startsWith(u8, str[i..], "&quot;")) {
                try result.append(allocator, '"');
                i += 6;
            } else if (std.mem.startsWith(u8, str[i..], "&#x27;")) {
                try result.append(allocator, '\'');
                i += 6;
            } else if (std.mem.startsWith(u8, str[i..], "&#x60;")) {
                try result.append(allocator, '`');
                i += 6;
            } else {
                try result.append(allocator, str[i]);
                i += 1;
            }
        } else {
            try result.append(allocator, str[i]);
            i += 1;
        }
    }

    return result.toOwnedSlice(allocator);
}

// ============================================================================
// Tests
// ============================================================================

test "escapeHtml - voca.js example" {
    const allocator = std.testing.allocator;

    // v.escapeHtml('<p>wonderful world</p>') → '&lt;p&gt;wonderful world&lt;/p&gt;'
    const result = try escapeHtml(allocator, "<p>wonderful world</p>");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("&lt;p&gt;wonderful world&lt;/p&gt;", result);
}

test "escapeHtml - ampersand" {
    const allocator = std.testing.allocator;

    const result = try escapeHtml(allocator, "Hello & World");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Hello &amp; World", result);
}

test "escapeHtml - all special characters" {
    const allocator = std.testing.allocator;

    const result = try escapeHtml(allocator, "<>&'\"`");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("&lt;&gt;&amp;&#x27;&quot;&#x60;", result);
}

test "escapeHtml - empty string" {
    const allocator = std.testing.allocator;

    const result = try escapeHtml(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "escapeHtml - no special characters" {
    const allocator = std.testing.allocator;

    const result = try escapeHtml(allocator, "hello world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world", result);
}

test "escapeHtml - mixed content" {
    const allocator = std.testing.allocator;

    const result = try escapeHtml(allocator, "<div class=\"test\">Hello & 'World'</div>");
    defer allocator.free(result);
    try std.testing.expectEqualStrings(
        "&lt;div class=&quot;test&quot;&gt;Hello &amp; &#x27;World&#x27;&lt;/div&gt;",
        result,
    );
}

test "escapeHtml - only less-than" {
    const allocator = std.testing.allocator;

    const result = try escapeHtml(allocator, "a < b");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("a &lt; b", result);
}

test "escapeHtml - only greater-than" {
    const allocator = std.testing.allocator;

    const result = try escapeHtml(allocator, "a > b");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("a &gt; b", result);
}

test "escapeHtml - backtick" {
    const allocator = std.testing.allocator;

    const result = try escapeHtml(allocator, "use `code` here");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("use &#x60;code&#x60; here", result);
}

test "escapeRegExp - voca.js example" {
    const allocator = std.testing.allocator;

    // v.escapeRegExp('(hours)[minutes]{seconds}') → '\(hours\)\[minutes\]\{seconds\}'
    const result = try escapeRegExp(allocator, "(hours)[minutes]{seconds}");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\\(hours\\)\\[minutes\\]\\{seconds\\}", result);
}

test "escapeRegExp - empty string" {
    const allocator = std.testing.allocator;

    const result = try escapeRegExp(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "escapeRegExp - no special characters" {
    const allocator = std.testing.allocator;

    const result = try escapeRegExp(allocator, "hello world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world", result);
}

test "escapeRegExp - all special characters" {
    const allocator = std.testing.allocator;

    const result = try escapeRegExp(allocator, "-[]/{}()*+?.\\^$|");
    defer allocator.free(result);
    try std.testing.expectEqualStrings(
        "\\-\\[\\]\\/\\{\\}\\(\\)\\*\\+\\?\\.\\\\\\^\\$\\|",
        result,
    );
}

test "escapeRegExp - mixed content" {
    const allocator = std.testing.allocator;

    const result = try escapeRegExp(allocator, "price is $10.00 (USD)");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("price is \\$10\\.00 \\(USD\\)", result);
}

test "escapeRegExp - single special char" {
    const allocator = std.testing.allocator;

    const result = try escapeRegExp(allocator, ".");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("\\.", result);
}

test "escapeRegExp - backslash" {
    const allocator = std.testing.allocator;

    const result = try escapeRegExp(allocator, "a\\b");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("a\\\\b", result);
}

test "escapeRegExp - hyphen" {
    const allocator = std.testing.allocator;

    const result = try escapeRegExp(allocator, "a-z");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("a\\-z", result);
}

test "unescapeHtml - voca.js example" {
    const allocator = std.testing.allocator;

    // v.unescapeHtml('&lt;p&gt;wonderful world&lt;/p&gt;') → '<p>wonderful world</p>'
    const result = try unescapeHtml(allocator, "&lt;p&gt;wonderful world&lt;/p&gt;");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("<p>wonderful world</p>", result);
}

test "unescapeHtml - ampersand" {
    const allocator = std.testing.allocator;

    const result = try unescapeHtml(allocator, "Hello &amp; World");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("Hello & World", result);
}

test "unescapeHtml - all entities" {
    const allocator = std.testing.allocator;

    const result = try unescapeHtml(allocator, "&lt;&gt;&amp;&#x27;&quot;&#x60;");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("<>&'\"`", result);
}

test "unescapeHtml - empty string" {
    const allocator = std.testing.allocator;

    const result = try unescapeHtml(allocator, "");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("", result);
}

test "unescapeHtml - no entities" {
    const allocator = std.testing.allocator;

    const result = try unescapeHtml(allocator, "hello world");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("hello world", result);
}

test "unescapeHtml - mixed content" {
    const allocator = std.testing.allocator;

    const result = try unescapeHtml(allocator, "&lt;div class=&quot;test&quot;&gt;Hello &amp; &#x27;World&#x27;&lt;/div&gt;");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("<div class=\"test\">Hello & 'World'</div>", result);
}

test "unescapeHtml - unknown entity left as-is" {
    const allocator = std.testing.allocator;

    const result = try unescapeHtml(allocator, "&unknown;");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("&unknown;", result);
}

test "unescapeHtml - partial entity at end" {
    const allocator = std.testing.allocator;

    const result = try unescapeHtml(allocator, "test&");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("test&", result);
}

test "unescapeHtml - backtick entity" {
    const allocator = std.testing.allocator;

    const result = try unescapeHtml(allocator, "use &#x60;code&#x60; here");
    defer allocator.free(result);
    try std.testing.expectEqualStrings("use `code` here", result);
}

test "escapeHtml and unescapeHtml are inverse operations" {
    const allocator = std.testing.allocator;

    const original = "<div>Hello & 'World' \"test\" `code`</div>";
    const escaped = try escapeHtml(allocator, original);
    defer allocator.free(escaped);
    const unescaped = try unescapeHtml(allocator, escaped);
    defer allocator.free(unescaped);
    try std.testing.expectEqualStrings(original, unescaped);
}
