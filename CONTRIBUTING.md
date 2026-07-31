# Contributing to z-voca

## Before writing a new function or helper

z-voca exists specifically to wrap [z-string](https://github.com/carlos-sweb/z-string) (and, through it, [z-regex](https://github.com/carlos-sweb/z-regex)) with voca.js's API. Its own code should be the *thin* layer: argument shape translation, UTF-16-vs-codepoint semantics, and the voca.js-specific behaviors z-string doesn't have an opinion on (title-casing rules, slugify, latinise, printf-style formatting, etc.).

Before implementing something by hand, check — in this order — whether it already exists:

1. **z-string's public API** (`zstring.access`, `zstring.search`, `zstring.transform`, `zstring.padding`, `zstring.trimming`, `zstring.split`, `zstring.case`, `zstring.utility`, or a `ZString` method). If z-string already does it, call it — don't reimplement it, even partially.
2. **Zig's `std`**, especially `std.ascii` (character predicates: `isDigit`, `isAlphabetic`, `isUpper`, `isLower`, `isWhitespace`, `isAlphanumeric`, `toUpper`, `toLower`) and `std.unicode` (`utf8ByteSequenceLength`, `utf8Decode`, `utf8Encode`). A one-line wrapper around one of these is fine and often necessary (e.g. a whole-string `isDigit` built on the per-byte `std.ascii.isDigit`) — a byte-for-byte reimplementation of the same logic under a different name is not.
3. **`util.zig`** in this repo. It's the intended home for anything more than one category-module needs — the shared UTF-8 codepoint walker (`util.nextCodepoint`/`util.decodeAt`), the shared default word-splitter (`util.splitWords`), and the grapheme-segmentation helpers all live there specifically so Case, Split, Chop, Count, and Manipulate don't each grow their own copy.

If you're about to write a loop that manually calls `std.unicode.utf8ByteSequenceLength` to walk codepoints, or a function whose name matches something in `std.ascii`, stop and check `util.zig` and `std` first. Two independent copies of the same bit-shifting UTF-8 decoder (or the same regex-pattern constant) is exactly the kind of thing that's easy for an LLM-assisted change to introduce without noticing, since each copy compiles and passes its own local tests — it only shows up on a cross-file review.

## Workflow

- Run `zig build test` before committing — the whole point of a wrapper library is that its own logic is small enough that 100% passing is a real signal, not just a big number.
- Run `zig fmt src/` before committing. `zig fmt --check src/` is part of CI (see `.github/workflows/ci.yml`) and will fail the build otherwise.
- If you add a new top-level module under `src/`, add it to the `test "force analyze all modules"` block in `root.zig`. Zig only analyzes (and therefore only collects test blocks from) code that's actually referenced; a module that's re-exported but never `_ = @import(...)`-ed there will silently contribute zero tests to the suite instead of failing the build.
- Malformed/incomplete UTF-8 input reaching a codepoint-walking function is expected to degrade gracefully (treat the offending byte(s) as a single invalid unit, `cp = 0xFFFD`) rather than crash or read out of bounds. `util.zig`'s `decodeAt`/`nextCodepoint` tests document the exact contract; if you add a new caller with different needs (e.g. "skip invalid bytes" vs "keep them"), add a test for that choice at the call site.
