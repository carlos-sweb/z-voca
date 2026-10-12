# z-voca

**z-voca 0.1.0 — a Zig 0.17 port of [voca.js](https://vocajs.com)**

[![Zig Version](https://img.shields.io/badge/zig-0.17-orange.svg)](https://ziglang.org/)
[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[API documentation](https://carlos-sweb.github.io/z-voca/)

[![Status](https://img.shields.io/badge/status-active-green.svg)](#-project-status)

Every function from [voca.js](https://vocajs.com) is implemented, organized into the same categories (Case, Chop, Count, Escape, Format, Index, Manipulate, Query, Split, Strip, Util). z-voca is intentionally a *thin* wrapper — the real string-manipulation engine is [z-string](https://github.com/carlos-sweb/z-string) (backed by [zregex](https://github.com/carlos-sweb/z-regex) for pattern matching); z-voca's own code is argument-shape translation and the voca.js-specific behaviors z-string doesn't have an opinion on (title-casing rules, slugify, latinise, printf-style formatting, etc.).

Strings are UTF-8 throughout. Indices that must match JavaScript semantics (search, index, chop's `slice`/`substring`/`substr`) use UTF-16 code units, same as z-string and real JS; a handful of voca.js-specific operations (`first`, `last`, `reverse`, grapheme functions) count Unicode codepoints instead — see [Known Divergences](#-known-divergences-from-vocajs) for exactly where and why.

## 🎯 Project Goals

- **API Parity**: A Zig-idiomatic equivalent for every voca.js function, grouped into the same categories
- **Thin Wrapper**: Delegate actual string mechanics to z-string wherever it already has an answer; only implement what's genuinely voca.js-specific
- **Correct Unicode Handling**: No broken output on astral codepoints (voca.js itself has bugs here that this port deliberately does not reproduce — see [Known Divergences](#-known-divergences-from-vocajs))
- **Zero Extra Dependencies**: Only z-string and zregex — no `z-array`, no chainable wrapper object

## ✨ Features

Every function below is a real, independently-tested Zig function, cross-checked against voca.js's own documented behavior. 490 tests currently cover this and the [Testing](#-testing) section below.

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

The Zig 0.16 → 0.17 migration addresses three compiler failures documented in the [official 0.17 release notes](https://ziglang.org/download/0.17.0/release-notes.html):

- `Build.args` was removed; the run step now uses [`addPassthruArgs()`](https://ziglang.org/download/0.17.0/release-notes.html#Run-Step-Passthru-Args).
- zregex 0.1.0 used [array multiplication (`**`), replaced by `@splat`](https://ziglang.org/download/0.17.0/release-notes.html#Array-Multiplication-Syntax-Removed); the build now imports v0.9.1.
- `std.meta.fields` is unavailable; formatting now iterates [`@typeInfo(T).@"struct".field_names`](https://ziglang.org/download/0.17.0/release-notes.html#Struct-Of-Arrays-Style-for-codestdlangTypecode).

z-voca requires Zig 0.17.0. It depends on [z-string](https://github.com/carlos-sweb/z-string) v0.5.0 and [zregex](https://github.com/carlos-sweb/z-regex) v0.9.1, pinned by commit and package hash in `build.zig.zon`:

```zig
.dependencies = .{
    .z_string = .{
        .url = "git+https://github.com/carlos-sweb/z-string.git?ref=v0.5.0#3b7b842a11907e54a053c4f56affb6f646b49105",
        .hash = "z_string-0.5.0-_tPTB57OAgD_Ph1h3GgaA_Qv_RT6TbIbY7B39Ryv05AB",
    },
    .zregex = .{
        .url = "https://github.com/carlos-sweb/z-regex/archive/2a48ab64a26ea5dd0a4d9edcfc51c6f76eb44c40.tar.gz",
        .hash = "zregex-0.9.1-c2ExG-nXtQC7-ZMaj_xLvyK4lGk4qSYJIQVlp-umRsBh",
    },
},
```

`build.zig` replaces z-string's `zregex` module import with the directly pinned v0.9.1 module. This preserves z-string v0.5.0's string behavior while replacing its older regex engine, which uses syntax removed in Zig 0.17.

`zig build` fetches it automatically on first run — no manual cloning or sibling checkout required. To move to a different z-string commit:

```bash
zig fetch --save git+https://github.com/carlos-sweb/z-string.git
```

This rewrites the `.z_string` entry in `build.zig.zon` with the new commit's URL and hash.

### Add z-voca to your project

```bash
zig fetch --save 'git+https://github.com/carlos-sweb/z-voca.git?ref=v0.1.0'
```

This adds the dependency to your `build.zig.zon`:

```zig
.{
    .name = .your_project,
    .version = "0.1.0",
    .dependencies = .{
        .z_voca = .{
            .url = "git+https://github.com/carlos-sweb/z-voca.git?ref=v0.1.0",
            .hash = "z_voca-0.1.0-<hash>",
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

**[Browse the Zig API reference](https://carlos-sweb.github.io/z-voca/)** — generated from source with Zig 0.17.0, including signatures, comments, search and source navigation. The site follows `master` and is rebuilt automatically on API changes.

Generate and preview it locally:

```bash
zig build docs
python3 -m http.server 8000 --directory zig-out/docs
```

Open http://localhost:8000/ in a browser. Native autodoc loads its WebAssembly and source archive over HTTP.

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

Performance fixes and before/after measurements are documented in [benchmarks/FIXES.md](benchmarks/FIXES.md). The original audit remains in [benchmarks/PERFORMANCE.md](benchmarks/PERFORMANCE.md).

## 🧪 Testing

```bash
zig build test
```

**Test Coverage:**
- 490 tests across all 11 categories
- Unicode, emoji, and grapheme-cluster handling
- Malformed/truncated UTF-8 edge cases
- A `test "force analyze all modules"` block in `root.zig` guarantees every category module's tests are actually collected (Zig only analyzes code that's referenced, so a silently-unreferenced module would otherwise contribute zero tests without failing the build)

## 🏗️ Architecture

```
z-voca/
├── src/
│   ├── root.zig                  # Public API entry point (re-exports every category)
│   ├── main.zig                  # Example executable (`zig build run`)
│   ├── util.zig                  # Shared UTF-8/grapheme walker, word iterator — see CONTRIBUTING.md
│   ├── regex_util.zig            # Streaming regex adapter with borrowed captures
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
- `lowerCase` and `upperCase` split on word boundaries (ASCII-aware) before joining with spaces, matching voca.js output for inputs like `"BirdFlight"` using a shared iterator over ASCII word boundaries.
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
- **[z-string](https://github.com/carlos-sweb/z-string)** — ECMAScript `String.prototype` implementation in Zig; provides the UTF-8/UTF-16 string mechanics
- **[zregex](https://github.com/carlos-sweb/z-regex)** — Zig regex engine pinned directly by z-voca and shared with z-string

## 📊 Project Status

**Package version:** 0.1.0 (per `build.zig.zon`) — **library `version` string:** `"0.1.0"` (exposed at `z_voca.version`). Requires Zig 0.17.0.

**Coverage:** every function across all 11 voca.js categories (Case, Chop, Count, Escape, Format, Index, Manipulate, Query, Split, Strip, Util) has a Zig implementation. See [Known Divergences](#-known-divergences-from-vocajs) for the handful of places behavior intentionally differs from upstream voca.js.

✅ **Project Status: ACTIVE**

**Dependency Architecture:**
- z-voca depends on z-string and zregex (one-way dependencies)
- z-string uses the same pinned zregex module as z-voca
- No circular dependencies

## 🙏 Acknowledgments

- [voca.js](https://vocajs.com) and its contributors, for the original API this ports
- The z-string and zregex projects, which do the actual string mechanics
- Zig community

---

**Note:** For questions or discussions about the project architecture, please open an issue.
