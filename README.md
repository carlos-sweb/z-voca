# z-voca

**A Zig 0.16 port of [voca.js](https://vocajs.com)**

[![Zig Version](https://img.shields.io/badge/zig-0.16-orange.svg)](https://ziglang.org/)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Status](https://img.shields.io/badge/status-active-green.svg)](#-project-status)

Every function from [voca.js](https://vocajs.com) is implemented, organized into the same categories (Case, Chop, Count, Escape, Format, Index, Manipulate, Query, Split, Strip, Util). z-voca is intentionally a *thin* wrapper — the real string-manipulation engine is [z-string](https://github.com/carlos-sweb/z-string) (backed by [zregex](https://github.com/carlos-sweb/z-regex) for pattern matching); z-voca's own code is argument-shape translation and the voca.js-specific behaviors z-string doesn't have an opinion on (title-casing rules, slugify, latinise, printf-style formatting, etc.).

Strings are UTF-8 throughout. Indices that must match JavaScript semantics (search, index, chop's `slice`/`substring`/`substr`) use UTF-16 code units, same as z-string and real JS; a handful of voca.js-specific operations (`first`, `last`, `reverse`, grapheme functions) count Unicode codepoints instead — see [Known Divergences](#-known-divergences-from-vocajs) for exactly where and why.

## 🎯 Project Goals

- **API Parity**: A Zig-idiomatic equivalent for every voca.js function, grouped into the same categories
- **Thin Wrapper**: Delegate actual string mechanics to z-string wherever it already has an answer; only implement what's genuinely voca.js-specific
- **Correct Unicode Handling**: No broken output on astral codepoints (voca.js itself has bugs here that this port deliberately does not reproduce — see [Known Divergences](#-known-divergences-from-vocajs))
- **Zero Extra Dependencies**: Only z-string (and, through it, zregex) — no `z-array`, no chainable wrapper object

## ✨ Features

Every function below is a real, independently-tested Zig function, cross-checked against voca.js's own documented behavior. 479 tests currently cover this and the [Testing](#-testing) section below.

#### Case (9 functions)
- `camelCase(str)` — "bird flight" → "birdFlight"
- `capitalize(str, restToLower)` — "apple" → "Apple"
- `decapitalize(str)` — "Sun" → "sun"
- `kebabCase(str)` — "bird flight" → "bird-flight"
- `lowerCase(str)` — "BirdFlight" → "bird flight"
- `snakeCase(str)` — "bird flight" → "bird_flight"
- `swapCase(str)` — "Green" → "gREEN"
- `titleCase(str, noSplit?)` — "bird-flight" → "Bird-Flight"
- `upperCase(str)` — "BirdFlight" → "BIRD FLIGHT"

#### Chop (10 functions)
- `charAt(index)` — character at index (wraps z-string's `charAt`)
- `codePointAt(index)` — Unicode code point at index (wraps z-string's `codePointAt`)
- `first(length?)` — first N *codepoints* (not UTF-16 units — see [Known Divergences](#-known-divergences-from-vocajs))
- `last(length?)` — last N codepoints, same codepoint-counting note as `first`
- `graphemeAt(position?)` — the grapheme (base character + combining marks) at `position`
- `slice(start, end?)` — extract a range, negative indices count from the end (wraps z-string's `slice`)
- `substr(start, length?)` — extract `length` characters starting at `start`
- `substring(start, end?)` — like `slice`, but negatives clamp to 0 and `start > end` swaps
- `truncate(length, end?)` — hard-truncate to `length`, appending `end` (default `"..."`), never splitting a multi-byte character
- `prune(length, end?)` — word-aware truncation: finds the last complete word that fits the budget

#### Count (5 functions)
- `count(str)` — UTF-16 code unit length (matches JS's `String.length`)
- `countGraphemes(str)` — number of graphemes
- `countSubstrings(str, substring)` — non-overlapping occurrences of `substring`
- `countWhere(str, predicate)` — codepoints satisfying `predicate`
- `countWords(str, pattern?)` — word count, default separator `\s+` if `pattern` is null

#### Escape (3 functions)
- `escapeHtml(str)` — `< > & ' " \`` → HTML entities
- `escapeRegExp(str)` — backslash-escapes regex metacharacters
- `unescapeHtml(str)` — the inverse of `escapeHtml`

#### Format (2 functions)
- `sprintf(format, args)` — printf-style formatting from a Zig tuple
- `vprintf(format, args)` — alias of `sprintf` (voca.js distinguishes an explicit-array variant; Zig's `anytype` tuple makes both identical)

#### Index (3 functions)
- `indexOf(str, substr, position?)` — first occurrence, UTF-16 indices, -1 if not found
- `lastIndexOf(str, substr, position?)` — last occurrence, searching backward
- `search(str, pattern)` — first regex match, UTF-16 index or -1

#### Manipulate (17 functions)
- `insert(str, toInsert, position)` — insert at a byte position
- `splice(str, start, howMany?, replacement?)` — remove `howMany` characters at `start`, then insert `replacement`
- `reverse(str)` — reverse by Unicode codepoint (see [Known Divergences](#-known-divergences-from-vocajs) — this is where z-voca deliberately fixes a voca.js bug)
- `reverseGrapheme(str)` — reverse by grapheme instead of raw codepoint
- `repeat(str, count)` — repeat `str` `count` times (wraps z-string's `repeat`)
- `pad(str, targetLength, padString?)` — pad both sides to `targetLength` UTF-16 units
- `padLeft(str, targetLength, padString?)` / `padRight(...)` — pad one side only (wraps z-string's `padStart`/`padEnd`)
- `replace(str, search, replacement)` / `replaceAll(...)` — regex-or-literal replace with `$1`-`$9`/`$0`/`$&`/`$$` expansion
- `trim(str)` / `trimLeft(str)` / `trimRight(str)` — whitespace trimming (wraps z-string's `trimming` module)
- `latinise(str)` — strip diacritics from Latin/Cyrillic characters down to ASCII
- `slugify(str)` — latinise → lowercase → hyphenate → collapse/trim hyphens
- `tr(str, from, to)` — transliterate codepoints in `from` to the corresponding ones in `to`
- `wordWrap(str, width?, newline?, cut?)` — wrap at word boundaries (default width 75, newline `"\n"`)

#### Query (13 functions)
- `isAlpha(str)` / `isAlphaDigit(str)` / `isDigit(str)` / `isNumeric(str)` — ASCII character-class predicates
- `isBlank(str)` — whitespace-only (true for empty strings, matching voca.js)
- `isEmpty(str)` — length 0
- `isLowerCase(str)` / `isUpperCase(str)` — every alphabetic character is one case
- `isString(str)` — always `true` in Zig (the type system already guarantees `[]const u8`; kept for API parity)
- `matches(str, pattern)` — regex `pattern` matches anywhere in `str`
- `endsWith(str, search, endPosition?)` / `includes(str, search, position?)` / `startsWith(str, search, position?)` — UTF-16-indexed substring queries (wrap z-string's `search` module)

#### Split (5 functions + 1 helper)
- `chars(str)` — array of individual UTF-8 codepoint strings
- `codePoints(str)` — array of `u21` code point values
- `graphemes(str)` — array of grapheme strings
- `split(str, separator?, limit?)` — literal-separator split (wraps z-string's `split` directly)
- `words(str, pattern?)` — word split: non-alphanumeric runs, then camelCase/acronym boundaries, unless `pattern` overrides with a regex
- `freeWords(allocator, words)` — frees a `words()`/`split()` result (the outer slice and every element)

#### Strip (2 functions)
- `stripBom(str)` — remove a leading UTF-8 BOM
- `stripTags(str, allowed?)` — remove all HTML tags (`allowed` is reserved, currently ignored)

#### Util
- `version` — the library's own version string (`"0.1.0"`, mirroring voca.js's `v.version`; distinct from the package version in `build.zig.zon`, see [Project Status](#-project-status))

## 📦 Installation

### Dependencies

z-voca depends on [z-string](https://github.com/carlos-sweb/z-string) (which in turn depends on [zregex](https://github.com/carlos-sweb/z-regex)), pinned as a git dependency in `build.zig.zon`:

```zig
.dependencies = .{
    .z_string = .{
        .url = "git+https://github.com/carlos-sweb/z-string.git#<commit>",
        .hash = "z_string-...",
    },
},
```

`zig build` fetches it automatically on first run — no manual cloning or sibling checkout required. To move to a different z-string commit:

```bash
zig fetch --save git+https://github.com/carlos-sweb/z-string.git
```

This rewrites the `.z_string` entry in `build.zig.zon` with the new commit's URL and hash.

### Add z-voca to your project

```bash
zig fetch --save git+https://github.com/carlos-sweb/z-voca.git#HEAD
```

This adds the dependency to your `build.zig.zon`:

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

Then in your `build.zig`, import the module:

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const z_voca_dep = b.dependency("z_voca", .{
        .target = target,
        .optimize = optimize,
    });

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

### Manual Installation

```bash
git clone https://github.com/carlos-sweb/z-voca.git
cd z-voca
zig build test
```

## ⚠️ Error Handling

Every allocating function returns an error union (`![]u8`, `![][]u8`, `![]u21`, ...) and must be freed by the caller. Non-allocating functions (`bool`, `usize`, `isize`, `?u21` queries) do not need a `defer`.

```zig
// ✅ Proper error handling
const slug = try z_voca.slugify(allocator, "Hello World!");
defer allocator.free(slug);

// ✅ Handle specific errors
const result = z_voca.repeat(allocator, "ab", -1) catch |err| {
    std.log.err("Failed: {}", .{err});
    return err;
};

// ✅ Array results need both the outer slice and every element freed
const parts = try z_voca.words(allocator, "The quick brown fox", null);
defer z_voca.freeWords(allocator, parts);
```

## 🚀 Quick Start

```zig
const std = @import("std");
const z_voca = @import("z_voca");

pub fn main() !void {
    var gpa = std.heap.DebugAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const slug = try z_voca.slugify(allocator, "Hello World!");
    defer allocator.free(slug);
    std.debug.print("Slug: {s}\n", .{slug}); // "hello-world"

    const camel = try z_voca.camelCase(allocator, "hello world");
    defer allocator.free(camel);
    std.debug.print("camelCase: {s}\n", .{camel}); // "helloWorld"

    const words = try z_voca.countWords(allocator, "The quick brown fox", null);
    std.debug.print("Word count: {d}\n", .{words}); // 4

    const padded = try z_voca.padLeft(allocator, "42", 5, "0");
    defer allocator.free(padded);
    std.debug.print("Padded: {s}\n", .{padded}); // "00042"
}
```

Run with:
```bash
zig build run
```

## 📚 Documentation

### Key Concepts

#### UTF-16 vs. Codepoint Indexing

z-voca isn't uniformly one or the other — it matches whichever convention the *specific* voca.js function actually needs:

- Functions with a direct ECMAScript equivalent (`indexOf`, `search`, `chop.slice`/`substring`/`substr`) index in **UTF-16 code units**, delegating straight to z-string, same as real JS.
- voca.js-only functions with no JS spec counterpart (`chop.first`/`last`, `count`, `reverse`, the grapheme functions) count **Unicode codepoints** — there's no JS behavior to match, and codepoints are the more useful unit for these.

See [Known Divergences](#-known-divergences-from-vocajs) for the two places this distinction actually changes observable output compared to upstream voca.js.

#### Memory Ownership

Single-string results follow the same pattern as z-string:

```zig
const upper = try z_voca.upperCase(allocator, str);
defer allocator.free(upper);
```

Array results (`chars`, `codePoints`, `graphemes`, `split`, `words`) own both the outer slice and every element inside it. `freeWords` is a generic `[][]u8` free (despite the name) and works for all of the string-array results, not just `words()`:

```zig
const parts = try z_voca.split(allocator, "a,b,c", ",", null);
defer z_voca.freeWords(allocator, parts);

const w = try z_voca.words(allocator, "HelloWorld", null);
defer z_voca.freeWords(allocator, w);
```

`codePoints` returns `![]u21` — a plain slice with no per-element ownership, just `allocator.free(...)` the one slice.

#### Malformed UTF-8

Every codepoint-walking function in this library (shared through `util.nextCodepoint`/`util.decodeAt`) degrades gracefully on invalid or truncated UTF-8 instead of crashing or reading out of bounds: the offending byte is treated as its own single invalid unit. See [CONTRIBUTING.md](CONTRIBUTING.md) for the exact contract expected of new codepoint-walking code.

## 🧪 Testing

```bash
zig build test
```

**Test Coverage:**
- 479 tests across all 11 categories
- Unicode, emoji, and grapheme-cluster handling
- Malformed/truncated UTF-8 edge cases
- A `test "force analyze all modules"` block in `root.zig` guarantees every category module's tests are actually collected (Zig only analyzes code that's referenced, so a silently-unreferenced module would otherwise contribute zero tests without failing the build)

CI (`.github/workflows/ci.yml`) runs `zig fmt --check`, `zig build test`, and `zig build` on every push and pull request.

## 🏗️ Architecture

```
z-voca/
├── src/
│   ├── root.zig                  # Public API entry point (re-exports every category)
│   ├── main.zig                  # Example executable (`zig build run`)
│   ├── util.zig                  # Shared UTF-8/grapheme walker, word splitter — see CONTRIBUTING.md
│   ├── unicode_word_tables.zig   # Unicode letter/digit/word-separator tables backing case.zig
│   ├── case.zig                  # camelCase, kebabCase, snakeCase, titleCase, ...
│   ├── chop.zig                  # charAt, slice, substr, truncate, prune, graphemeAt, ...
│   ├── count.zig                 # count, countWords, countGraphemes, ...
│   ├── escape.zig                # escapeHtml, escapeRegExp, unescapeHtml
│   ├── format.zig                # sprintf, vprintf
│   ├── index.zig                 # indexOf, lastIndexOf, search
│   ├── manipulate.zig            # insert, splice, reverse, pad*, replace*, tr, slugify, wordWrap, ...
│   ├── query.zig                 # isAlpha, isDigit, isBlank, matches, endsWith, includes, ...
│   ├── split.zig                 # chars, codePoints, graphemes, split, words
│   └── strip.zig                 # stripBom, stripTags
└── build.zig.zon                 # Depends on z-string (pinned by commit)
```

z-voca has no `core/` layer of its own — the UTF-8 ↔ UTF-16 machinery lives in z-string; `util.zig` only holds what's genuinely specific to this port (grapheme segmentation, the default word-splitting heuristic, the shared codepoint-walk helper). See [CONTRIBUTING.md](CONTRIBUTING.md) for the checklist to follow before adding new code here instead of reusing z-string or `std`.

## ⚠️ Known Divergences from voca.js

- `reverse` reverses by Unicode codepoint, not by UTF-16 code unit. voca.js produces broken output for any string containing astral codepoints; this implementation does not.
- `lowerCase` and `upperCase` split on word boundaries (ASCII-aware) before joining with spaces, matching voca.js output for inputs like `"BirdFlight"` but using a regex-backed splitter rather than voca's internal word tokenizer.
- No `Chain` wrapper API. voca.js's chainable `v(value).camelCase().value()` pattern has no Zig equivalent; call functions directly.
- No `noConflict`. That function exists only to undo global pollution in JS environments and is irrelevant in Zig.
- Case mapping is ASCII-only for `camelCase`, `kebabCase`, `snakeCase`, `lowerCase`, `upperCase`, and `swapCase`. `titleCase` handles Latin-1 and Latin Extended codepoints via z-string's `toLowerCase`/`toUpperCase`. There is no locale-aware case folding (e.g. Turkish dotted/dotless I).

## 🤝 Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the full guide — in short: check z-string's public API and `std` before writing new UTF-8-handling code by hand, put anything more than one category needs into `util.zig`, and run `zig build test` + `zig fmt src/` before committing.

```bash
git clone https://github.com/carlos-sweb/z-voca.git
cd z-voca
zig build test
```

## 📄 License

MIT License — see [LICENSE](LICENSE) for details.

## 🔗 Related Projects

- **[voca.js](https://vocajs.com)** — the original JavaScript library this is a port of
- **[z-string](https://github.com/carlos-sweb/z-string)** — ECMAScript `String.prototype` implementation in Zig; z-voca's only dependency, does all the actual UTF-8/UTF-16 string mechanics
- **[zregex](https://github.com/carlos-sweb/z-regex)** — Zig regex engine; z-string's dependency, used transitively for every `*Regex`/pattern-based z-voca function

## 📊 Project Status

**Package version:** 0.0.0 (per `build.zig.zon`) — **library `version` string:** `"0.1.0"` (the voca.js-parity constant exposed at `z_voca.version`; the two are tracked independently and are not expected to match).

**Coverage:** every function across all 11 voca.js categories (Case, Chop, Count, Escape, Format, Index, Manipulate, Query, Split, Strip, Util) has a Zig implementation. See [Known Divergences](#-known-divergences-from-vocajs) for the handful of places behavior intentionally differs from upstream voca.js.

✅ **Project Status: ACTIVE**

**Dependency Architecture:**
- z-voca depends on z-string (one-way dependency)
- z-string depends on zregex (one-way dependency)
- No circular dependencies

## 🙏 Acknowledgments

- [voca.js](https://vocajs.com) and its contributors, for the original API this ports
- The z-string and zregex projects, which do the actual string mechanics
- Zig community

---

**Note:** For questions or discussions about the project architecture, please open an issue.
