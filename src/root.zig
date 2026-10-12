//! By convention, root.zig is the root source file when making a package.
const std = @import("std");
const Io = std.Io;

const case = @import("case.zig");
const chop = @import("chop.zig");
const index = @import("index.zig");
const count_mod = @import("count.zig");
const query = @import("query.zig");
const escape = @import("escape.zig");
const strip = @import("strip.zig");
const split_mod = @import("split.zig");
const manipulate = @import("manipulate.zig");
const format = @import("format.zig");
const util = @import("util.zig");

pub const camelCase = case.camelCase;
pub const capitalize = case.capitalize;
pub const decapitalize = case.decapitalize;
pub const kebabCase = case.kebabCase;
pub const lowerCase = case.lowerCase;
pub const snakeCase = case.snakeCase;
pub const swapCase = case.swapCase;
pub const titleCase = case.titleCase;
pub const upperCase = case.upperCase;

pub const charAt = chop.charAt;
pub const first = chop.first;
pub const last = chop.last;
pub const codePointAt = chop.codePointAt;
pub const slice = chop.slice;
pub const substr = chop.substr;
pub const substring = chop.substring;
pub const truncate = chop.truncate;
pub const prune = chop.prune;
pub const graphemeAt = chop.graphemeAt;

pub const indexOf = index.indexOf;
pub const lastIndexOf = index.lastIndexOf;
pub const search = index.search;

pub const count = count_mod.count;
pub const countSubstrings = count_mod.countSubstrings;
pub const countWords = count_mod.countWords;
pub const countWhere = count_mod.countWhere;
pub const countGraphemes = count_mod.countGraphemes;

pub const isAlpha = query.isAlpha;
pub const isAlphaDigit = query.isAlphaDigit;
pub const isBlank = query.isBlank;
pub const isDigit = query.isDigit;
pub const isEmpty = query.isEmpty;
pub const isLowerCase = query.isLowerCase;
pub const isUpperCase = query.isUpperCase;
pub const isNumeric = query.isNumeric;
pub const isString = query.isString;
pub const matches = query.matches;
pub const endsWith = query.endsWith;
pub const includes = query.includes;
pub const startsWith = query.startsWith;

pub const escapeHtml = escape.escapeHtml;
pub const escapeRegExp = escape.escapeRegExp;
pub const unescapeHtml = escape.unescapeHtml;

pub const stripBom = strip.stripBom;
pub const stripTags = strip.stripTags;

pub const chars = split_mod.chars;
pub const codePoints = split_mod.codePoints;
pub const split = split_mod.split;
pub const words = split_mod.words;
pub const graphemes = split_mod.graphemes;
/// Frees a result returned by `chars`, `split`, `words`, or `graphemes`
/// (all `[][]u8`). `codePoints` returns `[]u21` and is freed with a plain
/// `allocator.free` instead.
pub const freeWords = split_mod.freeWords;

pub const insert = manipulate.insert;
pub const splice = manipulate.splice;
pub const reverse = manipulate.reverse;
pub const repeat = manipulate.repeat;
pub const pad = manipulate.pad;
pub const padLeft = manipulate.padLeft;
pub const padRight = manipulate.padRight;
pub const replace = manipulate.replace;
pub const replaceAll = manipulate.replaceAll;
pub const trim = manipulate.trim;
pub const trimLeft = manipulate.trimLeft;
pub const trimRight = manipulate.trimRight;
pub const latinise = manipulate.latinise;
pub const slugify = manipulate.slugify;
pub const tr = manipulate.tr;
pub const wordWrap = manipulate.wordWrap;
pub const reverseGrapheme = manipulate.reverseGrapheme;

pub const sprintf = format.sprintf;
pub const vprintf = format.vprintf;

pub const version = util.version;

// Force analysis of every category module so `zig build test` collects and
// runs each module's `test` blocks. Zig only analyzes the test module's root;
// the lazy re-exports above would otherwise leave every category's tests
// uncollected (yielding a vacuous "0 tests" pass).
test "force analyze all modules" {
    _ = @import("case.zig");
    _ = @import("chop.zig");
    _ = @import("index.zig");
    _ = @import("count.zig");
    _ = @import("query.zig");
    _ = @import("escape.zig");
    _ = @import("strip.zig");
    _ = @import("split.zig");
    _ = @import("manipulate.zig");
    _ = @import("format.zig");
    _ = @import("util.zig");
    _ = @import("unicode_word_tables.zig");
    _ = @import("regex_util.zig");
}

/// Accepting an `Io.Writer` instance is a handy way to write reusable code.
pub fn printAnotherMessage(writer: *Io.Writer) Io.Writer.Error!void {
    try writer.print("Run `zig build test` to run the tests.\n", .{});
}
