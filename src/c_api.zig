//! Zero-libc agnostic C-ABI v1 for `libzvoca` (matches `include/zvoca.h` 1:1).
//!
//! Exports pure `zvoca_*` symbols with 0 module-level `var` and 0 `threadlocal`.
//! Any C, Rust, Python, Zig, or runtime host can link `libzvoca.a` / `libzvoca.so`.
const std = @import("std");
const zvoca = @import("root.zig");
const zstring = @import("zstring");

const alloc = std.heap.smp_allocator;

pub const ZVocaStr = extern struct {
    ptr: ?[*]const u8,
    len: usize,
};

pub const ZVocaStrList = extern struct {
    items: ?[*]const ZVocaStr,
    len: usize,
};

pub const ZVocaU32List = extern struct {
    items: ?[*]const u32,
    len: usize,
};

pub const ZVocaFormatArg = extern struct {
    kind: u32,
    str_ptr: ?[*]const u8,
    str_len: usize,
    int_val: i64,
    float_val: f64,
    bool_val: bool,
};

pub const ZVocaPredFn = *const fn (
    user_ctx: ?*anyopaque,
    cp_ptr: [*]const u8,
    cp_len: usize,
    out_abort: *bool,
) callconv(.c) bool;

pub const ZVOCA_ERR_OK: u32 = 0;
pub const ZVOCA_ERR_OUT_OF_MEMORY: u32 = 1;
pub const ZVOCA_ERR_INVALID_COUNT: u32 = 2;
pub const ZVOCA_ERR_INVALID_FORMAT: u32 = 3;
pub const ZVOCA_ERR_UNKNOWN_CONVERSION: u32 = 4;
pub const ZVOCA_ERR_NOT_ENOUGH_ARGS: u32 = 5;
pub const ZVOCA_ERR_INVALID_WIDTH: u32 = 6;
pub const ZVOCA_ERR_INVALID_ARG_TYPE: u32 = 7;
pub const ZVOCA_ERR_INVALID_CODEPOINT: u32 = 8;
pub const ZVOCA_ERR_OVERFLOW: u32 = 9;

const ZVOCA_ARG_STRING: u32 = 0;
const ZVOCA_ARG_INTEGER: u32 = 1;
const ZVOCA_ARG_FLOAT: u32 = 2;
const ZVOCA_ARG_BOOL: u32 = 3;

// Static non-NULL sentinels distinguish valid empty results from OOM (NULL, 0).
const empty_str_sentinel: [1]u8 = .{0};
const empty_str: ZVocaStr = .{ .ptr = &empty_str_sentinel, .len = 0 };
const null_str: ZVocaStr = .{ .ptr = null, .len = 0 };

const empty_str_list_sentinel: [1]ZVocaStr = .{empty_str};
const empty_str_list: ZVocaStrList = .{ .items = &empty_str_list_sentinel, .len = 0 };
const null_str_list: ZVocaStrList = .{ .items = null, .len = 0 };

const empty_u32_list_sentinel: [1]u32 = .{0};
const empty_u32_list: ZVocaU32List = .{ .items = &empty_u32_list_sentinel, .len = 0 };
const null_u32_list: ZVocaU32List = .{ .items = null, .len = 0 };

inline fn reqSlice(ptr: ?[*]const u8, len: usize) []const u8 {
    const p = ptr orelse return "";
    return p[0..len];
}

inline fn optSlice(ptr: ?[*]const u8, len: usize) ?[]const u8 {
    const p = ptr orelse return null;
    return p[0..len];
}

inline fn setErr(out_err: ?*u32, code: u32) void {
    if (out_err) |e| e.* = code;
}

inline fn clampIsize(v: i64) isize {
    return @intCast(std.math.clamp(v, std.math.minInt(isize), std.math.maxInt(isize)));
}

inline fn fromOwnedSlice(slice: []const u8) ZVocaStr {
    if (slice.len == 0) {
        alloc.free(slice);
        return empty_str;
    }
    return .{ .ptr = slice.ptr, .len = slice.len };
}

fn fromOwnedStrList(raw: [][]u8) ZVocaStrList {
    if (raw.len == 0) {
        zvoca.freeWords(alloc, raw);
        return empty_str_list;
    }
    const out = alloc.alloc(ZVocaStr, raw.len) catch {
        zvoca.freeWords(alloc, raw);
        return null_str_list;
    };
    for (raw, 0..) |s, i| {
        out[i] = fromOwnedSlice(s);
    }
    alloc.free(raw);
    return .{ .items = out.ptr, .len = out.len };
}

fn fromOwnedCodePoints(raw: []u21) ZVocaU32List {
    defer alloc.free(raw);
    if (raw.len == 0) return empty_u32_list;
    const out = alloc.alloc(u32, raw.len) catch return null_u32_list;
    for (raw, 0..) |cp, i| out[i] = cp;
    return .{ .items = out.ptr, .len = out.len };
}

fn mapFormatError(err: zvoca.FormatError) u32 {
    return switch (err) {
        error.OutOfMemory => ZVOCA_ERR_OUT_OF_MEMORY,
        error.InvalidFormatString => ZVOCA_ERR_INVALID_FORMAT,
        error.UnknownConversion => ZVOCA_ERR_UNKNOWN_CONVERSION,
        error.NotEnoughArguments => ZVOCA_ERR_NOT_ENOUGH_ARGS,
        error.InvalidWidth => ZVOCA_ERR_INVALID_WIDTH,
        error.InvalidArgumentType => ZVOCA_ERR_INVALID_ARG_TYPE,
        error.InvalidCodepoint, error.InvalidCharacter, error.Utf8CannotEncodeSurrogateHalf, error.CodepointTooLarge => ZVOCA_ERR_INVALID_CODEPOINT,
        error.Overflow, error.BufferTooSmall => ZVOCA_ERR_OVERFLOW,
    };
}

// ============================================================================
// Lifecycle & ABI
// ============================================================================

export fn zvoca_abi_version() callconv(.c) u32 {
    return 1;
}

export fn zvoca_version() callconv(.c) [*:0]const u8 {
    return zvoca.version;
}

export fn zvoca_str_free(s: ZVocaStr) callconv(.c) void {
    const p = s.ptr orelse return;
    if (s.len == 0 or p == &empty_str_sentinel) return;
    alloc.free(p[0..s.len]);
}

export fn zvoca_str_list_free(list: ZVocaStrList) callconv(.c) void {
    const items = list.items orelse return;
    if (list.len == 0 or items == &empty_str_list_sentinel) return;
    for (items[0..list.len]) |s| {
        zvoca_str_free(s);
    }
    alloc.free(items[0..list.len]);
}

export fn zvoca_u32_list_free(list: ZVocaU32List) callconv(.c) void {
    const items = list.items orelse return;
    if (list.len == 0 or items == &empty_u32_list_sentinel) return;
    alloc.free(items[0..list.len]);
}

// ============================================================================
// Case (9)
// ============================================================================

export fn zvoca_camel_case(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.camelCase(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_capitalize(s: ?[*]const u8, len: usize, rest_to_lower: bool) callconv(.c) ZVocaStr {
    const out = zvoca.capitalize(alloc, reqSlice(s, len), rest_to_lower) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_decapitalize(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.decapitalize(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_kebab_case(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.kebabCase(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_lower_case(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.lowerCase(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_snake_case(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.snakeCase(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_swap_case(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.swapCase(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_title_case(
    s: ?[*]const u8,
    len: usize,
    no_split_items: ?[*]const ZVocaStr,
    no_split_len: usize,
) callconv(.c) ZVocaStr {
    var stack_ns: [32][]const u8 = undefined;
    var heap_ns: ?[][]const u8 = null;
    defer if (heap_ns) |h| alloc.free(h);

    const no_split: ?[]const []const u8 = if (no_split_items) |items| blk: {
        if (no_split_len == 0) break :blk &.{};
        const buf: [][]const u8 = if (no_split_len <= stack_ns.len)
            stack_ns[0..no_split_len]
        else blk2: {
            const h = alloc.alloc([]const u8, no_split_len) catch return null_str;
            heap_ns = h;
            break :blk2 h;
        };
        for (items[0..no_split_len], 0..) |it, i| {
            buf[i] = reqSlice(it.ptr, it.len);
        }
        break :blk buf;
    } else null;

    const out = zvoca.titleCase(alloc, reqSlice(s, len), no_split) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_upper_case(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.upperCase(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

// ============================================================================
// Chop (10)
// ============================================================================

export fn zvoca_char_at(s: ?[*]const u8, len: usize, pos: i64) callconv(.c) ZVocaStr {
    const out = zvoca.charAt(alloc, reqSlice(s, len), clampIsize(pos)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_code_point_at(s: ?[*]const u8, len: usize, pos: i64, out_cp: ?*u32) callconv(.c) bool {
    const cp = zvoca.codePointAt(reqSlice(s, len), clampIsize(pos)) orelse return false;
    if (out_cp) |dst| dst.* = cp;
    return true;
}

export fn zvoca_first(s: ?[*]const u8, len: usize, has_n: bool, n: usize) callconv(.c) ZVocaStr {
    const out = zvoca.first(alloc, reqSlice(s, len), if (has_n) n else null) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_grapheme_at(s: ?[*]const u8, len: usize, has_pos: bool, pos: usize) callconv(.c) ZVocaStr {
    const out = zvoca.graphemeAt(alloc, reqSlice(s, len), if (has_pos) pos else null) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_last(s: ?[*]const u8, len: usize, has_n: bool, n: usize) callconv(.c) ZVocaStr {
    const out = zvoca.last(alloc, reqSlice(s, len), if (has_n) n else null) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_prune(s: ?[*]const u8, len: usize, max_len: usize, end_ptr: ?[*]const u8, end_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.prune(alloc, reqSlice(s, len), max_len, optSlice(end_ptr, end_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_slice(s: ?[*]const u8, len: usize, start: i64, has_end: bool, end: i64) callconv(.c) ZVocaStr {
    const out = zvoca.slice(alloc, reqSlice(s, len), clampIsize(start), if (has_end) clampIsize(end) else null) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_substr(s: ?[*]const u8, len: usize, start: i64, has_len: bool, sub_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.substr(alloc, reqSlice(s, len), clampIsize(start), if (has_len) sub_len else null) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_substring(s: ?[*]const u8, len: usize, start: i64, has_end: bool, end: i64) callconv(.c) ZVocaStr {
    const out = zvoca.substring(alloc, reqSlice(s, len), clampIsize(start), if (has_end) clampIsize(end) else null) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_truncate(s: ?[*]const u8, len: usize, max_len: usize, end_ptr: ?[*]const u8, end_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.truncate(alloc, reqSlice(s, len), max_len, optSlice(end_ptr, end_len)) catch return null_str;
    return fromOwnedSlice(out);
}

// ============================================================================
// Count (5)
// ============================================================================

export fn zvoca_count(s: ?[*]const u8, len: usize) callconv(.c) usize {
    return zvoca.count(reqSlice(s, len));
}

export fn zvoca_count_graphemes(s: ?[*]const u8, len: usize) callconv(.c) usize {
    return zvoca.countGraphemes(reqSlice(s, len));
}

export fn zvoca_count_substrings(s: ?[*]const u8, len: usize, sub: ?[*]const u8, sub_len: usize) callconv(.c) usize {
    return zvoca.countSubstrings(reqSlice(s, len), reqSlice(sub, sub_len));
}

export fn zvoca_count_where(
    s: ?[*]const u8,
    len: usize,
    pred: ?ZVocaPredFn,
    user_ctx: ?*anyopaque,
    out_aborted: ?*bool,
) callconv(.c) usize {
    if (out_aborted) |a| a.* = false;
    const cb = pred orelse return 0;

    const PredAdapter = struct {
        cb: ZVocaPredFn,
        user_ctx: ?*anyopaque,
        aborted: bool = false,

        fn invoke(self: *@This(), cp_bytes: []const u8) anyerror!bool {
            var abort_flag = false;
            const res = self.cb(self.user_ctx, cp_bytes.ptr, cp_bytes.len, &abort_flag);
            if (abort_flag) {
                self.aborted = true;
                return error.Aborted;
            }
            return res;
        }
    };

    var adapter: PredAdapter = .{ .cb = cb, .user_ctx = user_ctx };
    const total = zvoca.countWhereWithCtx(reqSlice(s, len), &adapter, PredAdapter.invoke) catch {
        if (out_aborted) |a| a.* = adapter.aborted;
        return 0;
    };
    return total;
}

export fn zvoca_count_words(s: ?[*]const u8, len: usize, pat_ptr: ?[*]const u8, pat_len: usize, out_err: ?*u32) callconv(.c) usize {
    setErr(out_err, ZVOCA_ERR_OK);
    return zvoca.countWords(alloc, reqSlice(s, len), optSlice(pat_ptr, pat_len)) catch {
        setErr(out_err, ZVOCA_ERR_OUT_OF_MEMORY);
        return 0;
    };
}

// ============================================================================
// Escape (3)
// ============================================================================

export fn zvoca_escape_html(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.escapeHtml(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_escape_regexp(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.escapeRegExp(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_unescape_html(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.unescapeHtml(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

// ============================================================================
// Format
// ============================================================================

export fn zvoca_sprintf(
    fmt: ?[*]const u8,
    fmt_len: usize,
    args: ?[*]const ZVocaFormatArg,
    argc: usize,
    out_err: ?*u32,
) callconv(.c) ZVocaStr {
    setErr(out_err, ZVOCA_ERR_OK);

    var stack_args: [32]zvoca.FormatArg = undefined;
    var heap_args: ?[]zvoca.FormatArg = null;
    defer if (heap_args) |h| alloc.free(h);

    const fargs: []zvoca.FormatArg = if (argc == 0)
        &.{}
    else blk: {
        const raw = args orelse {
            setErr(out_err, ZVOCA_ERR_NOT_ENOUGH_ARGS);
            return null_str;
        };
        const buf: []zvoca.FormatArg = if (argc <= stack_args.len)
            stack_args[0..argc]
        else blk2: {
            const h = alloc.alloc(zvoca.FormatArg, argc) catch {
                setErr(out_err, ZVOCA_ERR_OUT_OF_MEMORY);
                return null_str;
            };
            heap_args = h;
            break :blk2 h;
        };
        for (raw[0..argc], 0..) |a, i| {
            buf[i] = switch (a.kind) {
                ZVOCA_ARG_STRING => .{ .string = reqSlice(a.str_ptr, a.str_len) },
                ZVOCA_ARG_INTEGER => .{ .integer = a.int_val },
                ZVOCA_ARG_FLOAT => .{ .float = a.float_val },
                ZVOCA_ARG_BOOL => .{ .boolean = a.bool_val },
                else => {
                    setErr(out_err, ZVOCA_ERR_INVALID_ARG_TYPE);
                    return null_str;
                },
            };
        }
        break :blk buf;
    };

    const out = zvoca.sprintfSlice(alloc, reqSlice(fmt, fmt_len), fargs) catch |err| {
        setErr(out_err, mapFormatError(err));
        return null_str;
    };
    return fromOwnedSlice(out);
}

// ============================================================================
// Index (3)
// ============================================================================

export fn zvoca_index_of(s: ?[*]const u8, len: usize, sub: ?[*]const u8, sub_len: usize, has_pos: bool, pos: i64) callconv(.c) i64 {
    return @intCast(zvoca.indexOf(reqSlice(s, len), reqSlice(sub, sub_len), if (has_pos) clampIsize(pos) else null));
}

export fn zvoca_last_index_of(s: ?[*]const u8, len: usize, sub: ?[*]const u8, sub_len: usize, has_pos: bool, pos: i64) callconv(.c) i64 {
    return @intCast(zvoca.lastIndexOf(reqSlice(s, len), reqSlice(sub, sub_len), if (has_pos) clampIsize(pos) else null));
}

export fn zvoca_search(s: ?[*]const u8, len: usize, pat: ?[*]const u8, pat_len: usize, out_err: ?*u32) callconv(.c) i64 {
    setErr(out_err, ZVOCA_ERR_OK);
    const res = zvoca.search(alloc, reqSlice(s, len), reqSlice(pat, pat_len)) catch {
        setErr(out_err, ZVOCA_ERR_OUT_OF_MEMORY);
        return -1;
    };
    return @intCast(res);
}

// ============================================================================
// Manipulate (17)
// ============================================================================

export fn zvoca_insert(s: ?[*]const u8, len: usize, to_ins: ?[*]const u8, to_ins_len: usize, pos: usize) callconv(.c) ZVocaStr {
    const out = zvoca.insert(alloc, reqSlice(s, len), reqSlice(to_ins, to_ins_len), pos) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_latinise(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.latinise(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_pad(s: ?[*]const u8, len: usize, target_len: usize, pad_ptr: ?[*]const u8, pad_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.pad(alloc, reqSlice(s, len), target_len, optSlice(pad_ptr, pad_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_pad_left(s: ?[*]const u8, len: usize, target_len: usize, pad_ptr: ?[*]const u8, pad_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.padLeft(alloc, reqSlice(s, len), target_len, optSlice(pad_ptr, pad_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_pad_right(s: ?[*]const u8, len: usize, target_len: usize, pad_ptr: ?[*]const u8, pad_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.padRight(alloc, reqSlice(s, len), target_len, optSlice(pad_ptr, pad_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_repeat(s: ?[*]const u8, len: usize, times: i64, out_err: ?*u32) callconv(.c) ZVocaStr {
    setErr(out_err, ZVOCA_ERR_OK);
    if (times < 0) {
        setErr(out_err, ZVOCA_ERR_INVALID_COUNT);
        return null_str;
    }
    const out = zvoca.repeat(alloc, reqSlice(s, len), clampIsize(times)) catch |err| {
        setErr(out_err, switch (err) {
            error.InvalidCount => ZVOCA_ERR_INVALID_COUNT,
            error.OutOfMemory => ZVOCA_ERR_OUT_OF_MEMORY,
        });
        return null_str;
    };
    return fromOwnedSlice(out);
}

export fn zvoca_replace(s: ?[*]const u8, len: usize, pat: ?[*]const u8, pat_len: usize, repl: ?[*]const u8, repl_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.replace(alloc, reqSlice(s, len), reqSlice(pat, pat_len), reqSlice(repl, repl_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_replace_all(s: ?[*]const u8, len: usize, pat: ?[*]const u8, pat_len: usize, repl: ?[*]const u8, repl_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.replaceAll(alloc, reqSlice(s, len), reqSlice(pat, pat_len), reqSlice(repl, repl_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_reverse(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.reverse(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_reverse_grapheme(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.reverseGrapheme(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_slugify(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.slugify(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_splice(
    s: ?[*]const u8,
    len: usize,
    start: usize,
    has_del: bool,
    del_count: usize,
    repl_ptr: ?[*]const u8,
    repl_len: usize,
) callconv(.c) ZVocaStr {
    const out = zvoca.splice(
        alloc,
        reqSlice(s, len),
        start,
        if (has_del) del_count else null,
        optSlice(repl_ptr, repl_len),
    ) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_tr(s: ?[*]const u8, len: usize, from: ?[*]const u8, from_len: usize, to: ?[*]const u8, to_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.tr(alloc, reqSlice(s, len), reqSlice(from, from_len), reqSlice(to, to_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_trim(s: ?[*]const u8, len: usize, ws_ptr: ?[*]const u8, ws_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.trimChars(alloc, reqSlice(s, len), optSlice(ws_ptr, ws_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_trim_left(s: ?[*]const u8, len: usize, ws_ptr: ?[*]const u8, ws_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.trimLeftChars(alloc, reqSlice(s, len), optSlice(ws_ptr, ws_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_trim_right(s: ?[*]const u8, len: usize, ws_ptr: ?[*]const u8, ws_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.trimRightChars(alloc, reqSlice(s, len), optSlice(ws_ptr, ws_len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_word_wrap(
    s: ?[*]const u8,
    len: usize,
    has_width: bool,
    width: usize,
    nl_ptr: ?[*]const u8,
    nl_len: usize,
    has_cut: bool,
    cut: bool,
) callconv(.c) ZVocaStr {
    const out = zvoca.wordWrap(
        alloc,
        reqSlice(s, len),
        if (has_width) width else null,
        optSlice(nl_ptr, nl_len),
        if (has_cut) cut else null,
    ) catch return null_str;
    return fromOwnedSlice(out);
}

// ============================================================================
// Query (12)
// ============================================================================

export fn zvoca_ends_with(s: ?[*]const u8, len: usize, end: ?[*]const u8, end_len: usize, has_pos: bool, pos: i64) callconv(.c) bool {
    return zvoca.endsWith(reqSlice(s, len), reqSlice(end, end_len), if (has_pos) clampIsize(pos) else null);
}

export fn zvoca_includes(s: ?[*]const u8, len: usize, sub: ?[*]const u8, sub_len: usize, has_pos: bool, pos: i64) callconv(.c) bool {
    return zvoca.includes(reqSlice(s, len), reqSlice(sub, sub_len), if (has_pos) clampIsize(pos) else null);
}

export fn zvoca_is_alpha(s: ?[*]const u8, len: usize) callconv(.c) bool {
    return zvoca.isAlpha(reqSlice(s, len));
}

export fn zvoca_is_alpha_digit(s: ?[*]const u8, len: usize) callconv(.c) bool {
    return zvoca.isAlphaDigit(reqSlice(s, len));
}

export fn zvoca_is_blank(s: ?[*]const u8, len: usize) callconv(.c) bool {
    return zvoca.isBlank(reqSlice(s, len));
}

export fn zvoca_is_digit(s: ?[*]const u8, len: usize) callconv(.c) bool {
    return zvoca.isDigit(reqSlice(s, len));
}

export fn zvoca_is_empty(s: ?[*]const u8, len: usize) callconv(.c) bool {
    return zvoca.isEmpty(reqSlice(s, len));
}

export fn zvoca_is_lower_case(s: ?[*]const u8, len: usize) callconv(.c) bool {
    return zvoca.isLowerCase(reqSlice(s, len));
}

export fn zvoca_is_numeric(s: ?[*]const u8, len: usize) callconv(.c) bool {
    return zvoca.isNumeric(reqSlice(s, len));
}

export fn zvoca_is_upper_case(s: ?[*]const u8, len: usize) callconv(.c) bool {
    return zvoca.isUpperCase(reqSlice(s, len));
}

export fn zvoca_matches(s: ?[*]const u8, len: usize, pat: ?[*]const u8, pat_len: usize, out_err: ?*u32) callconv(.c) bool {
    setErr(out_err, ZVOCA_ERR_OK);
    return zvoca.matches(alloc, reqSlice(s, len), reqSlice(pat, pat_len)) catch {
        setErr(out_err, ZVOCA_ERR_OUT_OF_MEMORY);
        return false;
    };
}

export fn zvoca_starts_with(s: ?[*]const u8, len: usize, prefix: ?[*]const u8, prefix_len: usize, has_pos: bool, pos: i64) callconv(.c) bool {
    return zvoca.startsWith(reqSlice(s, len), reqSlice(prefix, prefix_len), if (has_pos) clampIsize(pos) else null);
}

// ============================================================================
// Split (6)
// ============================================================================

export fn zvoca_chars(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStrList {
    const raw = zvoca.chars(alloc, reqSlice(s, len)) catch return null_str_list;
    return fromOwnedStrList(raw);
}

export fn zvoca_code_points(s: ?[*]const u8, len: usize) callconv(.c) ZVocaU32List {
    const raw = zvoca.codePoints(alloc, reqSlice(s, len)) catch return null_u32_list;
    return fromOwnedCodePoints(raw);
}

export fn zvoca_graphemes(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStrList {
    const raw = zvoca.graphemes(alloc, reqSlice(s, len)) catch return null_str_list;
    return fromOwnedStrList(raw);
}

export fn zvoca_split(
    s: ?[*]const u8,
    len: usize,
    sep_ptr: ?[*]const u8,
    sep_len: usize,
    has_limit: bool,
    limit: usize,
) callconv(.c) ZVocaStrList {
    const raw = zvoca.split(alloc, reqSlice(s, len), optSlice(sep_ptr, sep_len), if (has_limit) limit else null) catch return null_str_list;
    return fromOwnedStrList(raw);
}

export fn zvoca_split_regex(
    s: ?[*]const u8,
    len: usize,
    pat: ?[*]const u8,
    pat_len: usize,
    has_limit: bool,
    limit: usize,
) callconv(.c) ZVocaStrList {
    const raw = zstring.ZString.init(reqSlice(s, len)).splitRegex(
        alloc,
        reqSlice(pat, pat_len),
        if (has_limit) limit else null,
    ) catch return null_str_list;
    return fromOwnedStrList(raw);
}

export fn zvoca_words(s: ?[*]const u8, len: usize, pat_ptr: ?[*]const u8, pat_len: usize) callconv(.c) ZVocaStrList {
    const raw = zvoca.words(alloc, reqSlice(s, len), optSlice(pat_ptr, pat_len)) catch return null_str_list;
    return fromOwnedStrList(raw);
}

// ============================================================================
// Strip (2)
// ============================================================================

export fn zvoca_strip_bom(s: ?[*]const u8, len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.stripBom(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

export fn zvoca_strip_tags(s: ?[*]const u8, len: usize, allowed_ptr: ?[*]const u8, allowed_len: usize) callconv(.c) ZVocaStr {
    const out = zvoca.stripTags(alloc, reqSlice(s, len), optSlice(allowed_ptr, allowed_len)) catch return null_str;
    return fromOwnedSlice(out);
}
