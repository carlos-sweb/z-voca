//! z-run Plugin C-ABI v1 adapter for `z-voca`.
//!
//! Exports `zrun_plugin_voca_init(engine)` so any host linked against
//! `libzrun-core.a` can link `libzvoca.a` and expose the native `Voca` global.
const std = @import("std");
const Allocator = std.mem.Allocator;
const zvoca = @import("root.zig");

pub const ZRunEngine = opaque {};
pub const ZRunValue = u64;
pub const ZRunNativeFn = *const fn (
    engine: *ZRunEngine,
    user_ctx: ?*anyopaque,
    this_val: ZRunValue,
    args: [*]const ZRunValue,
    argc: usize,
) callconv(.c) ZRunValue;

extern fn zrun_abi_version() callconv(.c) u32;
extern fn zrun_new_function(engine: *ZRunEngine, name_ptr: [*]const u8, name_len: usize, arity: u16, fn_ptr: ZRunNativeFn, user_ctx: ?*anyopaque) callconv(.c) ZRunValue;
extern fn zrun_define_global(engine: *ZRunEngine, name_ptr: [*]const u8, name_len: usize, val: ZRunValue) callconv(.c) c_int;

extern fn zrun_val_undefined() callconv(.c) ZRunValue;
extern fn zrun_val_bool(b: bool) callconv(.c) ZRunValue;
extern fn zrun_val_number(n: f64) callconv(.c) ZRunValue;
extern fn zrun_val_is_number(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_as_number(v: ZRunValue) callconv(.c) f64;
extern fn zrun_val_is_bool(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_as_bool(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_undefined(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_null(v: ZRunValue) callconv(.c) bool;

extern fn zrun_string_slice(v: ZRunValue, out_len: *usize) callconv(.c) ?[*]const u8;
extern fn zrun_new_string(engine: *ZRunEngine, ptr: [*]const u8, len: usize) callconv(.c) ZRunValue;
extern fn zrun_new_object(engine: *ZRunEngine) callconv(.c) ZRunValue;
extern fn zrun_set_prop(engine: *ZRunEngine, obj: ZRunValue, key_ptr: [*]const u8, key_len: usize, val: ZRunValue) callconv(.c) c_int;
extern fn zrun_new_array(engine: *ZRunEngine) callconv(.c) ZRunValue;
extern fn zrun_array_push(engine: *ZRunEngine, arr: ZRunValue, val: ZRunValue) callconv(.c) c_int;
extern fn zrun_throw_error(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;

inline fn argAt(args: [*]const ZRunValue, argc: usize, idx: usize) ZRunValue {
    return if (idx < argc) args[idx] else zrun_val_undefined();
}

inline fn asStr(v: ZRunValue) []const u8 {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return "";
    var len: usize = 0;
    const ptr = zrun_string_slice(v, &len) orelse return "";
    return ptr[0..len];
}

inline fn asOptStr(v: ZRunValue) ?[]const u8 {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return null;
    var len: usize = 0;
    const ptr = zrun_string_slice(v, &len) orelse return null;
    return ptr[0..len];
}

inline fn asUsize(v: ZRunValue, default_val: usize) usize {
    if (!zrun_val_is_number(v)) return default_val;
    const n = zrun_val_as_number(v);
    if (std.math.isNan(n) or n <= 0) return 0;
    return @intFromFloat(@trunc(n));
}

fn wrapUnaryStr(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
            defer arena.deinit();
            const out = func(arena.allocator(), asStr(argAt(args, argc, 0))) catch {
                return zrun_throw_error(engine, "Voca: out of memory", 19);
            };
            return zrun_new_string(engine, out.ptr, out.len);
        }
    }.call;
}

fn wrapUnaryBool(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(_: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            return zrun_val_bool(func(asStr(argAt(args, argc, 0))));
        }
    }.call;
}

fn wrapUnaryCount(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(_: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            return zrun_val_number(@floatFromInt(func(asStr(argAt(args, argc, 0)))));
        }
    }.call;
}

fn wrapUnaryStrArray(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
            defer arena.deinit();
            const items = func(arena.allocator(), asStr(argAt(args, argc, 0))) catch {
                return zrun_throw_error(engine, "Voca: out of memory", 19);
            };
            const arr = zrun_new_array(engine);
            for (items) |s| {
                _ = zrun_array_push(engine, arr, zrun_new_string(engine, s.ptr, s.len));
            }
            return arr;
        }
    }.call;
}

fn wrapPad(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
            defer arena.deinit();
            const out = func(
                arena.allocator(),
                asStr(argAt(args, argc, 0)),
                asUsize(argAt(args, argc, 1), 0),
                asOptStr(argAt(args, argc, 2)),
            ) catch {
                return zrun_throw_error(engine, "Voca: out of memory", 19);
            };
            return zrun_new_string(engine, out.ptr, out.len);
        }
    }.call;
}

fn wrapTrim(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
            defer arena.deinit();
            const out = func(
                arena.allocator(),
                asStr(argAt(args, argc, 0)),
                asOptStr(argAt(args, argc, 1)),
            ) catch {
                return zrun_throw_error(engine, "Voca: out of memory", 19);
            };
            return zrun_new_string(engine, out.ptr, out.len);
        }
    }.call;
}

fn vocaCapitalize(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer arena.deinit();
    const rest_lower = if (zrun_val_is_bool(argAt(args, argc, 1))) zrun_val_as_bool(argAt(args, argc, 1)) else false;
    const out = zvoca.capitalize(arena.allocator(), asStr(argAt(args, argc, 0)), rest_lower) catch {
        return zrun_throw_error(engine, "Voca.capitalize: out of memory", 30);
    };
    return zrun_new_string(engine, out.ptr, out.len);
}

fn vocaRepeat(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer arena.deinit();
    const times: isize = @intCast(asUsize(argAt(args, argc, 1), 1));
    const out = zvoca.repeat(arena.allocator(), asStr(argAt(args, argc, 0)), times) catch {
        return zrun_throw_error(engine, "Voca.repeat: error", 18);
    };
    return zrun_new_string(engine, out.ptr, out.len);
}

fn vocaWords(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer arena.deinit();
    const items = zvoca.words(arena.allocator(), asStr(argAt(args, argc, 0)), asOptStr(argAt(args, argc, 1))) catch {
        return zrun_throw_error(engine, "Voca.words: error", 17);
    };
    const arr = zrun_new_array(engine);
    for (items) |w| {
        _ = zrun_array_push(engine, arr, zrun_new_string(engine, w.ptr, w.len));
    }
    return arr;
}

const Entry = struct {
    name: []const u8,
    arity: u16,
    fn_ptr: ZRunNativeFn,
};

const entries = [_]Entry{
    // Case
    .{ .name = "camelCase", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.camelCase) },
    .{ .name = "capitalize", .arity = 2, .fn_ptr = vocaCapitalize },
    .{ .name = "decapitalize", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.decapitalize) },
    .{ .name = "kebabCase", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.kebabCase) },
    .{ .name = "lowerCase", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.lowerCase) },
    .{ .name = "snakeCase", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.snakeCase) },
    .{ .name = "swapCase", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.swapCase) },
    .{ .name = "upperCase", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.upperCase) },
    // Count
    .{ .name = "count", .arity = 1, .fn_ptr = wrapUnaryCount(zvoca.count) },
    .{ .name = "countGraphemes", .arity = 1, .fn_ptr = wrapUnaryCount(zvoca.countGraphemes) },
    // Escape
    .{ .name = "escapeHtml", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.escapeHtml) },
    .{ .name = "escapeRegExp", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.escapeRegExp) },
    .{ .name = "unescapeHtml", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.unescapeHtml) },
    // Manipulate
    .{ .name = "latinise", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.latinise) },
    .{ .name = "pad", .arity = 3, .fn_ptr = wrapPad(zvoca.pad) },
    .{ .name = "padLeft", .arity = 3, .fn_ptr = wrapPad(zvoca.padLeft) },
    .{ .name = "padRight", .arity = 3, .fn_ptr = wrapPad(zvoca.padRight) },
    .{ .name = "repeat", .arity = 2, .fn_ptr = vocaRepeat },
    .{ .name = "reverse", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.reverse) },
    .{ .name = "reverseGrapheme", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.reverseGrapheme) },
    .{ .name = "slugify", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.slugify) },
    .{ .name = "trim", .arity = 2, .fn_ptr = wrapTrim(zvoca.trimChars) },
    .{ .name = "trimLeft", .arity = 2, .fn_ptr = wrapTrim(zvoca.trimLeftChars) },
    .{ .name = "trimRight", .arity = 2, .fn_ptr = wrapTrim(zvoca.trimRightChars) },
    // Query
    .{ .name = "isAlpha", .arity = 1, .fn_ptr = wrapUnaryBool(zvoca.isAlpha) },
    .{ .name = "isAlphaDigit", .arity = 1, .fn_ptr = wrapUnaryBool(zvoca.isAlphaDigit) },
    .{ .name = "isBlank", .arity = 1, .fn_ptr = wrapUnaryBool(zvoca.isBlank) },
    .{ .name = "isDigit", .arity = 1, .fn_ptr = wrapUnaryBool(zvoca.isDigit) },
    .{ .name = "isEmpty", .arity = 1, .fn_ptr = wrapUnaryBool(zvoca.isEmpty) },
    .{ .name = "isLowerCase", .arity = 1, .fn_ptr = wrapUnaryBool(zvoca.isLowerCase) },
    .{ .name = "isNumeric", .arity = 1, .fn_ptr = wrapUnaryBool(zvoca.isNumeric) },
    .{ .name = "isUpperCase", .arity = 1, .fn_ptr = wrapUnaryBool(zvoca.isUpperCase) },
    // Split & Strip
    .{ .name = "chars", .arity = 1, .fn_ptr = wrapUnaryStrArray(zvoca.chars) },
    .{ .name = "graphemes", .arity = 1, .fn_ptr = wrapUnaryStrArray(zvoca.graphemes) },
    .{ .name = "words", .arity = 2, .fn_ptr = vocaWords },
    .{ .name = "stripBom", .arity = 1, .fn_ptr = wrapUnaryStr(zvoca.stripBom) },
};

/// Plugin entry point: registers `globalThis.Voca` on `engine`.
pub export fn zrun_plugin_voca_init(engine: *ZRunEngine) callconv(.c) c_int {
    if (zrun_abi_version() != 1) return -1;

    const voca_obj = zrun_new_object(engine);
    const ver = zrun_new_string(engine, zvoca.version.ptr, zvoca.version.len);
    if (zrun_set_prop(engine, voca_obj, "version", 7, ver) != 0) return 1;

    for (entries) |e| {
        const f = zrun_new_function(engine, e.name.ptr, e.name.len, e.arity, e.fn_ptr, null);
        if (zrun_set_prop(engine, voca_obj, e.name.ptr, e.name.len, f) != 0) return 1;
    }

    return zrun_define_global(engine, "Voca", 4, voca_obj);
}
