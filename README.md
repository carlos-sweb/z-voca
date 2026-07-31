# z-voca

A Zig 0.16 port of the [voca.js](https://vocajs.com) string manipulation library. Every function from voca.js is implemented, organized into the same categories. All regex operations go through [z-string](https://github.com/nicholasgasior/z-string) (backed by z-regex). Strings are UTF-8 throughout; indices that must match JavaScript semantics use UTF-16 code units.

## Usage

```zig
const z_voca = @import("z_voca");
const allocator = std.heap.page_allocator;

const slug = try z_voca.slugify(allocator, "Hello World!");
defer allocator.free(slug);
// "hello-world"
```

## Installation

Add z-voca to your project using `zig fetch`:

```bash
zig fetch --save git+https://github.com/carlos-sweb/z-voca.git#HEAD
```

This will add the dependency to your `build.zig.zon` file.

## Integration

### 1. Configure your `build.zig.zon`

After running `zig fetch`, your `build.zig.zon` will include:

```zig
.{
    .name = .your_project,
    .version = "0.1.0",
    .dependencies = .{
        .z_voca = .{
            .url = "git+https://github.com/carlos-sweb/z-voca.git#<commit-hash>",
            .hash = "z_voca-0.0.0-<hash>",
        },
    },
    .paths = .{
        "build.zig",
        "build.zig.zon",
        "src",
    },
}
```

### 2. Configure your `build.zig`

In your `build.zig`, import the z_voca module:

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Import z_voca dependency
    const z_voca_dep = b.dependency("z_voca", .{
        .target = target,
        .optimize = optimize,
    });

    // Create your executable with z_voca module
    const exe = b.addExecutable(.{
        .name = "your-app",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "z_voca", .module = z_voca_dep.module("z_voca") },
            },
        }),
    });

    b.installArtifact(exe);
}
```

### 3. Use z-voca in your code

In your `src/main.zig`:

```zig
const std = @import("std");
const z_voca = @import("z_voca");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Example: convert string to slug
    const slug = try z_voca.slugify(allocator, "Hello World!");
    defer allocator.free(slug);

    std.debug.print("Slug: {s}\n", .{slug});
    // Output: Slug: hello-world
}
```

## Build and test

```bash
zig build test
```

## Quick Start

Here's a complete minimal example:

```zig
const std = @import("std");
const z_voca = @import("z_voca");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // String manipulation examples
    const camel = try z_voca.camelCase(allocator, "hello world");
    defer allocator.free(camel);

    const words = try z_voca.countWords(allocator, "The quick brown fox", null);

    const padded = try z_voca.padLeft(allocator, "42", 5, "0");
    defer allocator.free(padded);

    std.debug.print("camelCase: {s}\n", .{camel});  // helloWorld
    std.debug.print("Word count: {d}\n", .{words});  // 4
    std.debug.print("Padded: {s}\n", .{padded});     // 00042
}
```

Run with:
```bash
zig build run
```

## API

All allocating functions return `![]u8` (or `![][]u8` / `![]u21`) and must be freed by the caller. Functions that return `bool`, `usize`, or `isize` do not allocate.

### Case

```zig
pub fn camelCase(allocator: Allocator, str: []const u8) ![]u8
pub fn capitalize(allocator: Allocator, str: []const u8, rest_to_lower: bool) ![]u8
pub fn decapitalize(allocator: Allocator, str: []const u8) ![]u8
pub fn kebabCase(allocator: Allocator, str: []const u8) ![]u8
pub fn lowerCase(allocator: Allocator, str: []const u8) ![]u8
pub fn snakeCase(allocator: Allocator, str: []const u8) ![]u8
pub fn swapCase(allocator: Allocator, str: []const u8) ![]u8
pub fn titleCase(allocator: Allocator, str: []const u8, no_split: ?[]const []const u8) ![]u8
pub fn upperCase(allocator: Allocator, str: []const u8) ![]u8
```

### Chop

```zig
pub fn charAt(allocator: Allocator, str: []const u8, index: isize) ![]u8
pub fn codePointAt(str: []const u8, index: isize) ?u21
pub fn first(allocator: Allocator, str: []const u8, length: ?usize) ![]u8
pub fn graphemeAt(allocator: Allocator, str: []const u8, position: ?usize) ![]u8
pub fn last(allocator: Allocator, str: []const u8, length: ?usize) ![]u8
pub fn prune(allocator: Allocator, str: []const u8, length: usize, end: ?[]const u8) ![]u8
pub fn slice(allocator: Allocator, str: []const u8, start: isize, end: ?isize) ![]u8
pub fn substr(allocator: Allocator, str: []const u8, start: isize, length: ?usize) ![]u8
pub fn substring(allocator: Allocator, str: []const u8, start: isize, end: ?isize) ![]u8
pub fn truncate(allocator: Allocator, str: []const u8, length: usize, end: ?[]const u8) ![]u8
```

### Count

```zig
pub fn count(str: []const u8) usize
pub fn countGraphemes(str: []const u8) usize
pub fn countSubstrings(str: []const u8, substring: []const u8) usize
pub fn countWhere(str: []const u8, predicate: *const fn ([]const u8) bool) usize
pub fn countWords(allocator: Allocator, str: []const u8, pattern: ?[]const u8) !usize
```

### Escape

```zig
pub fn escapeHtml(allocator: Allocator, str: []const u8) ![]u8
pub fn escapeRegExp(allocator: Allocator, str: []const u8) ![]u8
pub fn unescapeHtml(allocator: Allocator, str: []const u8) ![]u8
```

### Format

```zig
pub fn sprintf(allocator: Allocator, format: []const u8, args: anytype) FormatError![]u8
pub fn vprintf(allocator: Allocator, format: []const u8, args: anytype) FormatError![]u8
```

### Index

```zig
pub fn indexOf(str: []const u8, substr: []const u8, position: ?isize) isize
pub fn lastIndexOf(str: []const u8, substr: []const u8, position: ?isize) isize
pub fn search(allocator: Allocator, str: []const u8, pattern: []const u8) !isize
```

### Manipulate

```zig
pub fn insert(allocator: Allocator, str: []const u8, toInsert: []const u8, position: usize) ![]u8
pub fn latinise(allocator: Allocator, str: []const u8) ![]u8
pub fn pad(allocator: Allocator, str: []const u8, target_length: usize, padString: ?[]const u8) ![]u8
pub fn padLeft(allocator: Allocator, str: []const u8, target_length: usize, padString: ?[]const u8) ![]u8
pub fn padRight(allocator: Allocator, str: []const u8, target_length: usize, padString: ?[]const u8) ![]u8
pub fn repeat(allocator: Allocator, str: []const u8, count: isize) ![]u8
pub fn replace(allocator: Allocator, str: []const u8, search: []const u8, replacement: []const u8) ![]u8
pub fn replaceAll(allocator: Allocator, str: []const u8, search: []const u8, replacement: []const u8) ![]u8
pub fn reverse(allocator: Allocator, str: []const u8) ![]u8
pub fn reverseGrapheme(allocator: Allocator, str: []const u8) ![]u8
pub fn slugify(allocator: Allocator, str: []const u8) ![]u8
pub fn splice(allocator: Allocator, str: []const u8, start: usize, howMany: ?usize, replacement: ?[]const u8) ![]u8
pub fn tr(allocator: Allocator, str: []const u8, from: []const u8, to: []const u8) ![]u8
pub fn trim(allocator: Allocator, str: []const u8) ![]u8
pub fn trimLeft(allocator: Allocator, str: []const u8) ![]u8
pub fn trimRight(allocator: Allocator, str: []const u8) ![]u8
pub fn wordWrap(allocator: Allocator, str: []const u8, width: ?usize, newline_str: ?[]const u8, cut: ?bool) ![]u8
```

### Query

```zig
pub fn endsWith(str: []const u8, search: []const u8, endPosition: ?isize) bool
pub fn includes(str: []const u8, search: []const u8, position: ?isize) bool
pub fn isAlpha(str: []const u8) bool
pub fn isAlphaDigit(str: []const u8) bool
pub fn isBlank(str: []const u8) bool
pub fn isDigit(str: []const u8) bool
pub fn isEmpty(str: []const u8) bool
pub fn isLowerCase(str: []const u8) bool
pub fn isNumeric(str: []const u8) bool
pub fn isString(str: []const u8) bool
pub fn isUpperCase(str: []const u8) bool
pub fn matches(allocator: Allocator, str: []const u8, pattern: []const u8) !bool
pub fn startsWith(str: []const u8, search: []const u8, position: ?isize) bool
```

### Split

```zig
pub fn chars(allocator: Allocator, str: []const u8) ![][]u8
pub fn codePoints(allocator: Allocator, str: []const u8) ![]u21
pub fn graphemes(allocator: Allocator, str: []const u8) ![][]u8
pub fn split(allocator: Allocator, str: []const u8, separator: ?[]const u8, limit: ?usize) ![][]u8
pub fn words(allocator: Allocator, str: []const u8, pattern: ?[]const u8) ![][]u8
```

### Strip

```zig
pub fn stripBom(allocator: Allocator, str: []const u8) ![]u8
pub fn stripTags(allocator: Allocator, str: []const u8, allowed: ?[]const u8) ![]u8
```

### Util

```zig
pub const version = "0.1.0";
```

## Known divergences from voca.js

- `reverse` reverses by Unicode codepoint, not by UTF-16 code unit. voca.js produces broken output for any string containing astral codepoints; this implementation does not.
- `lowerCase` and `upperCase` split on word boundaries (ASCII-aware) before joining with spaces, matching voca.js output for inputs like `"BirdFlight"` but using a regex-backed splitter rather than voca's internal word tokenizer.
- No `Chain` wrapper API. voca.js's chainable `v(value).camelCase().value()` pattern has no Zig equivalent; call functions directly.
- No `noConflict`. That function exists only to undo global pollution in JS environments and is irrelevant in Zig.
- Case mapping is ASCII-only for `camelCase`, `kebabCase`, `snakeCase`, `lowerCase`, `upperCase`, and `swapCase`. `titleCase` handles Latin-1 and Latin Extended codepoints via z-string's `toLowerCase`/`toUpperCase`. There is no locale-aware case folding (e.g. Turkish dotted/dotless I).
