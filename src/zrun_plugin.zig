//! z-run Plugin C-ABI adapter for `z-voca` (100% parity with z-interpreter).
//!
//! Exports `zrun_plugin_voca_init(engine)` so any host linked against
//! `libzrun-core.a` or `libzrun-core.so` can link `libzvoca.a` / `libzvoca.so`
//! and expose the complete `Voca` global (all 67 methods across all 10 chapters
//! of voca.js + `Voca.version` + `Voca.chain(subject)` with `.value()` & `.thru()`).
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
extern fn zrun_get_global(engine: *ZRunEngine, name_ptr: [*]const u8, name_len: usize) callconv(.c) ZRunValue;
extern fn zrun_set_prototype(engine: *ZRunEngine, obj: ZRunValue, proto: ZRunValue) callconv(.c) c_int;
extern fn zrun_call(engine: *ZRunEngine, fn_val: ZRunValue, this_val: ZRunValue, args: ?[*]const ZRunValue, argc: usize) callconv(.c) ZRunValue;

extern fn zrun_val_undefined() callconv(.c) ZRunValue;
extern fn zrun_val_bool(b: bool) callconv(.c) ZRunValue;
extern fn zrun_val_number(n: f64) callconv(.c) ZRunValue;
extern fn zrun_val_is_undefined(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_null(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_bool(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_as_bool(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_number(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_as_number(v: ZRunValue) callconv(.c) f64;
extern fn zrun_val_is_string(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_object(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_array(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_function(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_regex(v: ZRunValue) callconv(.c) bool;
extern fn zrun_regex_source(engine: *ZRunEngine, v: ZRunValue, out_len: *usize) callconv(.c) ?[*]const u8;
extern fn zrun_to_string(engine: *ZRunEngine, v: ZRunValue) callconv(.c) ZRunValue;
extern fn zrun_to_number(engine: *ZRunEngine, v: ZRunValue) callconv(.c) f64;
extern fn zrun_to_bool(v: ZRunValue) callconv(.c) bool;
extern fn zrun_has_exception(engine: *ZRunEngine) callconv(.c) bool;

extern fn zrun_new_object(engine: *ZRunEngine) callconv(.c) ZRunValue;
extern fn zrun_set_prop(engine: *ZRunEngine, obj: ZRunValue, key_ptr: [*]const u8, key_len: usize, val: ZRunValue) callconv(.c) c_int;
extern fn zrun_get_prop(engine: *ZRunEngine, obj: ZRunValue, key_ptr: [*]const u8, key_len: usize) callconv(.c) ZRunValue;
extern fn zrun_object_keys(engine: *ZRunEngine, obj: ZRunValue) callconv(.c) ZRunValue;
extern fn zrun_new_array(engine: *ZRunEngine) callconv(.c) ZRunValue;
extern fn zrun_array_len(arr: ZRunValue) callconv(.c) usize;
extern fn zrun_array_get(arr: ZRunValue, index: usize) callconv(.c) ZRunValue;
extern fn zrun_array_push(engine: *ZRunEngine, arr: ZRunValue, val: ZRunValue) callconv(.c) c_int;

extern fn zrun_string_slice(v: ZRunValue, out_len: *usize) callconv(.c) ?[*]const u8;
extern fn zrun_new_string(engine: *ZRunEngine, ptr: [*]const u8, len: usize) callconv(.c) ZRunValue;
extern fn zrun_throw_type_error(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;
extern fn zrun_throw_range_error(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;

const KEY_CHAIN_PROTO = "\x00voca_chain_proto";
const KEY_CHAIN_VAL = "\x00voca_val";

inline fn argAt(args: [*]const ZRunValue, argc: usize, i: usize) ZRunValue {
    return if (i < argc) args[i] else zrun_val_undefined();
}

inline fn asString(v: ZRunValue) ?[]const u8 {
    var len: usize = 0;
    const ptr = zrun_string_slice(v, &len) orelse return null;
    return ptr[0..len];
}

inline fn newStr(engine: *ZRunEngine, s: []const u8) ZRunValue {
    return zrun_new_string(engine, s.ptr, s.len);
}

inline fn setProp(engine: *ZRunEngine, obj: ZRunValue, key: []const u8, val: ZRunValue) void {
    _ = zrun_set_prop(engine, obj, key.ptr, key.len, val);
}

inline fn getProp(engine: *ZRunEngine, obj: ZRunValue, key: []const u8) ZRunValue {
    return zrun_get_prop(engine, obj, key.ptr, key.len);
}

inline fn throwType(engine: *ZRunEngine, msg: []const u8) ZRunValue {
    return zrun_throw_type_error(engine, msg.ptr, msg.len);
}

inline fn throwRange(engine: *ZRunEngine, msg: []const u8) ZRunValue {
    return zrun_throw_range_error(engine, msg.ptr, msg.len);
}

fn toVocaStr(engine: *ZRunEngine, v: ZRunValue) ?[]const u8 {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return "";
    if (zrun_val_is_string(v)) return asString(v) orelse "";
    const sv = zrun_to_string(engine, v);
    if (zrun_has_exception(engine)) return null;
    return asString(sv) orelse "";
}

fn toOptVocaStr(engine: *ZRunEngine, v: ZRunValue) error{Exception}!?[]const u8 {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return null;
    return toVocaStr(engine, v) orelse return error.Exception;
}

fn toPatternStr(engine: *ZRunEngine, v: ZRunValue) ?[]const u8 {
    if (zrun_val_is_regex(v)) {
        var len: usize = 0;
        const ptr = zrun_regex_source(engine, v, &len) orelse return "";
        return ptr[0..len];
    }
    return toVocaStr(engine, v);
}

fn toOptPatternStr(engine: *ZRunEngine, v: ZRunValue) error{Exception}!?[]const u8 {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return null;
    return toPatternStr(engine, v) orelse return error.Exception;
}

fn toIsize(engine: *ZRunEngine, v: ZRunValue, default_val: isize) ?isize {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return default_val;
    const n = zrun_to_number(engine, v);
    if (zrun_has_exception(engine)) return null;
    if (std.math.isNan(n)) return default_val;
    if (n >= @as(f64, @floatFromInt(std.math.maxInt(isize) / 2))) return std.math.maxInt(isize) / 2;
    if (n <= @as(f64, @floatFromInt(std.math.minInt(isize) / 2))) return std.math.minInt(isize) / 2;
    return @intFromFloat(@trunc(n));
}

fn toOptIsize(engine: *ZRunEngine, v: ZRunValue) error{Exception}!?isize {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return null;
    return toIsize(engine, v, 0) orelse return error.Exception;
}

fn toUsize(engine: *ZRunEngine, v: ZRunValue, default_val: usize) ?usize {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return default_val;
    const n = zrun_to_number(engine, v);
    if (zrun_has_exception(engine)) return null;
    if (std.math.isNan(n) or n <= 0) return 0;
    if (n >= @as(f64, @floatFromInt(std.math.maxInt(usize) / 2))) return std.math.maxInt(usize) / 2;
    return @intFromFloat(@trunc(n));
}

fn toOptUsize(engine: *ZRunEngine, v: ZRunValue) error{Exception}!?usize {
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return null;
    return toUsize(engine, v, 0) orelse return error.Exception;
}

fn ownedSliceToJSArray(engine: *ZRunEngine, items: [][]u8) ZRunValue {
    const arr = zrun_new_array(engine);
    for (items) |s| _ = zrun_array_push(engine, arr, newStr(engine, s));
    return arr;
}

// ============================================================================
// Generic wrappers
// ============================================================================

fn wrapUnaryStr(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
            var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
            defer scratch.deinit();
            const out = func(scratch.allocator(), s) catch return zrun_val_undefined();
            return newStr(engine, out);
        }
    }.call;
}

fn wrapUnaryBool(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
            return zrun_val_bool(func(s));
        }
    }.call;
}

fn wrapUnaryCount(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
            return zrun_val_number(@floatFromInt(func(s)));
        }
    }.call;
}

fn wrapUnaryStrArray(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
            var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
            defer scratch.deinit();
            const items = func(scratch.allocator(), s) catch return zrun_val_undefined();
            return ownedSliceToJSArray(engine, items);
        }
    }.call;
}

fn wrapPad(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
            const target_len = toUsize(engine, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
            const pad_str = toOptVocaStr(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
            var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
            defer scratch.deinit();
            const out = func(scratch.allocator(), s, target_len, pad_str) catch return zrun_val_undefined();
            return newStr(engine, out);
        }
    }.call;
}

fn wrapTrim(comptime func: anytype) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
            const ws = toOptVocaStr(engine, argAt(args, argc, 1)) catch return zrun_val_undefined();
            var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
            defer scratch.deinit();
            const out = func(scratch.allocator(), s, ws) catch return zrun_val_undefined();
            return newStr(engine, out);
        }
    }.call;
}

// ============================================================================
// Chaining (`Voca.chain(subject)`)
// ============================================================================

fn getChainProto(engine: *ZRunEngine, hint_obj: ZRunValue) ?ZRunValue {
    if (zrun_val_is_object(hint_obj)) {
        const p = getProp(engine, hint_obj, KEY_CHAIN_PROTO);
        if (zrun_val_is_object(p)) return p;
    }
    const voca_obj = zrun_get_global(engine, "Voca", 4);
    if (zrun_val_is_object(voca_obj)) {
        const p = getProp(engine, voca_obj, KEY_CHAIN_PROTO);
        if (zrun_val_is_object(p)) return p;
    }
    _ = throwType(engine, "Voca chain prototype unavailable");
    return null;
}

fn newChainObject(engine: *ZRunEngine, proto: ZRunValue, val: ZRunValue) ZRunValue {
    const obj = zrun_new_object(engine);
    _ = zrun_set_prototype(engine, obj, proto);
    setProp(engine, obj, KEY_CHAIN_PROTO, proto);
    setProp(engine, obj, KEY_CHAIN_VAL, val);
    return obj;
}

fn requireChainValue(engine: *ZRunEngine, this_val: ZRunValue) ?ZRunValue {
    if (!zrun_val_is_object(this_val)) {
        _ = throwType(engine, "Method called on incompatible VocaChain receiver");
        return null;
    }
    const v = getProp(engine, this_val, KEY_CHAIN_VAL);
    // Note: chained value itself can be undefined, so check KEY_CHAIN_PROTO as brand
    if (!zrun_val_is_object(getProp(engine, this_val, KEY_CHAIN_PROTO))) {
        _ = throwType(engine, "Method called on incompatible VocaChain receiver");
        return null;
    }
    return v;
}

fn vocaChainFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const proto = getChainProto(engine, this_val) orelse return zrun_val_undefined();
    return newChainObject(engine, proto, argAt(args, argc, 0));
}

fn chainValueFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, _: [*]const ZRunValue, _: usize) callconv(.c) ZRunValue {
    return requireChainValue(engine, this_val) orelse zrun_val_undefined();
}

fn chainThruFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const cur = requireChainValue(engine, this_val) orelse return zrun_val_undefined();
    const proto = getChainProto(engine, this_val) orelse return zrun_val_undefined();
    const fn_val = argAt(args, argc, 0);
    if (!zrun_val_is_function(fn_val)) return throwType(engine, "Voca.chain().thru expects a function");
    const call_args = [_]ZRunValue{cur};
    const next_val = zrun_call(engine, fn_val, zrun_val_undefined(), &call_args, 1);
    if (zrun_has_exception(engine)) return zrun_val_undefined();
    return newChainObject(engine, proto, next_val);
}

fn makeChainMethod(comptime target: ZRunNativeFn) ZRunNativeFn {
    return struct {
        fn call(engine: *ZRunEngine, user_ctx: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
            const cur = requireChainValue(engine, this_val) orelse return zrun_val_undefined();
            const proto = getChainProto(engine, this_val) orelse return zrun_val_undefined();
            const gpa = std.heap.smp_allocator;
            const fwd = gpa.alloc(ZRunValue, argc + 1) catch return zrun_val_undefined();
            defer gpa.free(fwd);
            fwd[0] = cur;
            for (0..argc) |i| fwd[i + 1] = args[i];
            const res = target(engine, user_ctx, zrun_val_undefined(), fwd.ptr, fwd.len);
            if (zrun_has_exception(engine)) return zrun_val_undefined();
            return newChainObject(engine, proto, res);
        }
    }.call;
}

// ============================================================================
// Case
// ============================================================================

fn vocaCapitalize(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const rest_lower = zrun_to_bool(argAt(args, argc, 1));
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.capitalize(scratch.allocator(), s, rest_lower) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaTitleCase(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const ns_val = argAt(args, argc, 1);
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    var no_split: ?[]const []const u8 = null;
    if (!zrun_val_is_undefined(ns_val) and !zrun_val_is_null(ns_val)) {
        if (!zrun_val_is_array(ns_val)) return throwType(engine, "titleCase noSplit must be an array of strings");
        const len = zrun_array_len(ns_val);
        const list = aa.alloc([]const u8, len) catch return zrun_val_undefined();
        for (0..len) |i| {
            const el = toVocaStr(engine, zrun_array_get(ns_val, i)) orelse return zrun_val_undefined();
            list[i] = aa.dupe(u8, el) catch return zrun_val_undefined();
        }
        no_split = list;
    }
    const out = zvoca.titleCase(aa, s, no_split) catch return zrun_val_undefined();
    return newStr(engine, out);
}

// ============================================================================
// Chop
// ============================================================================

fn vocaCharAt(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pos = toIsize(engine, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.charAt(scratch.allocator(), s, pos) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaCodePointAt(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pos = toIsize(engine, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
    const cp = zvoca.codePointAt(s, pos) orelse return zrun_val_undefined();
    return zrun_val_number(@floatFromInt(cp));
}

fn vocaFirst(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const len = toOptUsize(engine, argAt(args, argc, 1)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.first(scratch.allocator(), s, len) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaLast(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const len = toOptUsize(engine, argAt(args, argc, 1)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.last(scratch.allocator(), s, len) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaGraphemeAt(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pos = toOptUsize(engine, argAt(args, argc, 1)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.graphemeAt(scratch.allocator(), s, pos) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaSlice(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const start = toIsize(engine, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
    const end = toOptIsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.slice(scratch.allocator(), s, start, end) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaSubstr(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const start = toIsize(engine, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
    const len = toOptUsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.substr(scratch.allocator(), s, start, len) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaSubstring(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const start = toIsize(engine, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
    const end = toOptIsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.substring(scratch.allocator(), s, start, end) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaTruncate(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const len = toUsize(engine, argAt(args, argc, 1), s.len) orelse return zrun_val_undefined();
    const end_str = toOptVocaStr(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.truncate(scratch.allocator(), s, len, end_str) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaPrune(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const len = toUsize(engine, argAt(args, argc, 1), s.len) orelse return zrun_val_undefined();
    const end_str = toOptVocaStr(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.prune(scratch.allocator(), s, len, end_str) catch return zrun_val_undefined();
    return newStr(engine, out);
}

// ============================================================================
// Count
// ============================================================================

fn vocaCountSubstrings(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const sub = toVocaStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    return zrun_val_number(@floatFromInt(zvoca.countSubstrings(s, sub)));
}

fn vocaCountWords(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pat = toOptPatternStr(engine, argAt(args, argc, 1)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const total = zvoca.countWords(scratch.allocator(), s, pat) catch return zrun_val_undefined();
    return zrun_val_number(@floatFromInt(total));
}

fn vocaCountWhere(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pred = argAt(args, argc, 1);
    if (!zrun_val_is_function(pred)) return throwType(engine, "Voca.countWhere predicate must be a function");
    const this_arg = argAt(args, argc, 2);

    const PredCtx = struct {
        eng: *ZRunEngine,
        fn_val: ZRunValue,
        this_val: ZRunValue,

        fn invoke(c: *@This(), cp_bytes: []const u8) anyerror!bool {
            const ch_js = newStr(c.eng, cp_bytes);
            const call_args = [_]ZRunValue{ch_js};
            const r = zrun_call(c.eng, c.fn_val, c.this_val, &call_args, 1);
            if (zrun_has_exception(c.eng)) return error.JsThrow;
            return zrun_to_bool(r);
        }
    };

    var pctx = PredCtx{ .eng = engine, .fn_val = pred, .this_val = this_arg };
    const total = zvoca.countWhereWithCtx(s, &pctx, PredCtx.invoke) catch return zrun_val_undefined();
    return zrun_val_number(@floatFromInt(total));
}

// ============================================================================
// Format
// ============================================================================

fn jsToFormatArg(engine: *ZRunEngine, aa: Allocator, v: ZRunValue) ?zvoca.FormatArg {
    if (zrun_val_is_bool(v)) return .{ .boolean = zrun_val_as_bool(v) };
    if (zrun_val_is_number(v)) {
        const n = zrun_val_as_number(v);
        if (std.math.isFinite(n) and @trunc(n) == n and n >= -9007199254740991.0 and n <= 9007199254740991.0) {
            return .{ .integer = @intFromFloat(n) };
        }
        return .{ .float = n };
    }
    const s = toVocaStr(engine, v) orelse return null;
    return .{ .string = aa.dupe(u8, s) catch return null };
}

fn formatWithSlice(engine: *ZRunEngine, aa: Allocator, fmt_str: []const u8, fargs: []const zvoca.FormatArg) ZRunValue {
    const out = zvoca.sprintfSlice(aa, fmt_str, fargs) catch {
        return throwRange(engine, "Voca format error");
    };
    return newStr(engine, out);
}

fn vocaSprintf(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const fmt_str = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const n_rest = if (argc > 1) argc - 1 else 0;
    const fargs = aa.alloc(zvoca.FormatArg, n_rest) catch return zrun_val_undefined();
    for (0..n_rest) |i| {
        fargs[i] = jsToFormatArg(engine, aa, args[i + 1]) orelse return zrun_val_undefined();
    }
    return formatWithSlice(engine, aa, fmt_str, fargs);
}

fn vocaVprintf(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const fmt_str = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const list_v = argAt(args, argc, 1);
    if (zrun_val_is_undefined(list_v) or zrun_val_is_null(list_v)) {
        return formatWithSlice(engine, aa, fmt_str, &.{});
    }
    if (!zrun_val_is_array(list_v)) return throwType(engine, "Voca.vprintf replacements must be an array");
    const len = zrun_array_len(list_v);
    const fargs = aa.alloc(zvoca.FormatArg, len) catch return zrun_val_undefined();
    for (0..len) |i| {
        fargs[i] = jsToFormatArg(engine, aa, zrun_array_get(list_v, i)) orelse return zrun_val_undefined();
    }
    return formatWithSlice(engine, aa, fmt_str, fargs);
}

// ============================================================================
// Index
// ============================================================================

fn vocaIndexOf(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const sub = toVocaStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    const pos = toOptIsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    return zrun_val_number(@floatFromInt(zvoca.indexOf(s, sub, pos)));
}

fn vocaLastIndexOf(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const sub = toVocaStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    const pos = toOptIsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    return zrun_val_number(@floatFromInt(zvoca.lastIndexOf(s, sub, pos)));
}

fn vocaSearch(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pat = toPatternStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const idx = zvoca.search(scratch.allocator(), s, pat) catch return zrun_val_undefined();
    return zrun_val_number(@floatFromInt(idx));
}

// ============================================================================
// Manipulate
// ============================================================================

fn vocaInsert(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const to_ins = toVocaStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    const pos = toUsize(engine, argAt(args, argc, 2), 0) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.insert(scratch.allocator(), s, to_ins, pos) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaRepeat(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const times = toIsize(engine, argAt(args, argc, 1), 1) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.repeat(scratch.allocator(), s, times) catch {
        return throwRange(engine, "Voca.repeat count must be non-negative");
    };
    return newStr(engine, out);
}

fn vocaReplace(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pat = toPatternStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    const repl = toVocaStr(engine, argAt(args, argc, 2)) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.replace(scratch.allocator(), s, pat, repl) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaReplaceAll(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pat = toPatternStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    const repl = toVocaStr(engine, argAt(args, argc, 2)) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.replaceAll(scratch.allocator(), s, pat, repl) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaSplice(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const start = toUsize(engine, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
    const del_count = toOptUsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    const repl = toOptVocaStr(engine, argAt(args, argc, 3)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const out = zvoca.splice(scratch.allocator(), s, start, del_count, repl) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaTr(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const from_v = argAt(args, argc, 1);

    if (zrun_val_is_object(from_v)) {
        const keys_arr = zrun_object_keys(engine, from_v);
        const klen = zrun_array_len(keys_arr);
        const Pair = struct { k: []const u8, v: []const u8 };
        var pairs: std.ArrayList(Pair) = .empty;
        for (0..klen) |i| {
            const k = asString(zrun_array_get(keys_arr, i)) orelse continue;
            if (k.len == 0) continue;
            const val_s = toVocaStr(engine, getProp(engine, from_v, k)) orelse return zrun_val_undefined();
            pairs.append(aa, .{
                .k = aa.dupe(u8, k) catch return zrun_val_undefined(),
                .v = aa.dupe(u8, val_s) catch return zrun_val_undefined(),
            }) catch return zrun_val_undefined();
        }
        std.mem.sort(Pair, pairs.items, {}, struct {
            fn gt(_: void, a: Pair, b: Pair) bool {
                return a.k.len > b.k.len;
            }
        }.gt);
        var out: std.ArrayList(u8) = .empty;
        var pos: usize = 0;
        while (pos < s.len) {
            var matched = false;
            for (pairs.items) |p| {
                if (std.mem.startsWith(u8, s[pos..], p.k)) {
                    out.appendSlice(aa, p.v) catch return zrun_val_undefined();
                    pos += p.k.len;
                    matched = true;
                    break;
                }
            }
            if (!matched) {
                out.append(aa, s[pos]) catch return zrun_val_undefined();
                pos += 1;
            }
        }
        return newStr(engine, out.items);
    }

    const from_s = toVocaStr(engine, from_v) orelse return zrun_val_undefined();
    const to_s = toVocaStr(engine, argAt(args, argc, 2)) orelse return zrun_val_undefined();
    const out = zvoca.tr(aa, s, from_s, to_s) catch return zrun_val_undefined();
    return newStr(engine, out);
}

fn vocaWordWrap(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    var width: ?usize = null;
    var newline_str: ?[]const u8 = null;
    var cut: ?bool = null;

    const second = argAt(args, argc, 1);
    if (zrun_val_is_object(second)) {
        width = toOptUsize(engine, getProp(engine, second, "width")) catch return zrun_val_undefined();
        newline_str = toOptVocaStr(engine, getProp(engine, second, "newLine")) catch return zrun_val_undefined();
        const cut_v = getProp(engine, second, "cut");
        if (!zrun_val_is_undefined(cut_v) and !zrun_val_is_null(cut_v)) cut = zrun_to_bool(cut_v);
    } else {
        width = toOptUsize(engine, second) catch return zrun_val_undefined();
        newline_str = toOptVocaStr(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
        const cut_v = argAt(args, argc, 3);
        if (!zrun_val_is_undefined(cut_v) and !zrun_val_is_null(cut_v)) cut = zrun_to_bool(cut_v);
    }

    const out = zvoca.wordWrap(aa, s, width, newline_str, cut) catch return zrun_val_undefined();
    return newStr(engine, out);
}

// ============================================================================
// Query
// ============================================================================

fn vocaIsString(_: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    return zrun_val_bool(zrun_val_is_string(argAt(args, argc, 0)));
}

fn vocaMatches(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pat = toPatternStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const ok = zvoca.matches(scratch.allocator(), s, pat) catch return zrun_val_undefined();
    return zrun_val_bool(ok);
}

fn vocaEndsWith(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const end_s = toVocaStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    const pos = toOptIsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    return zrun_val_bool(zvoca.endsWith(s, end_s, pos));
}

fn vocaIncludes(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const sub = toVocaStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    const pos = toOptIsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    return zrun_val_bool(zvoca.includes(s, sub, pos));
}

fn vocaStartsWith(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const prefix = toVocaStr(engine, argAt(args, argc, 1)) orelse return zrun_val_undefined();
    const pos = toOptIsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    return zrun_val_bool(zvoca.startsWith(s, prefix, pos));
}

// ============================================================================
// Split
// ============================================================================

fn vocaCodePoints(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const cps = zvoca.codePoints(scratch.allocator(), s) catch return zrun_val_undefined();
    const arr = zrun_new_array(engine);
    for (cps) |cp| _ = zrun_array_push(engine, arr, zrun_val_number(@floatFromInt(cp)));
    return arr;
}

fn vocaSplit(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const sep = toOptPatternStr(engine, argAt(args, argc, 1)) catch return zrun_val_undefined();
    const limit = toOptUsize(engine, argAt(args, argc, 2)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const parts = zvoca.split(scratch.allocator(), s, sep, limit) catch return zrun_val_undefined();
    return ownedSliceToJSArray(engine, parts);
}

fn vocaWords(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const pat = toOptPatternStr(engine, argAt(args, argc, 1)) catch return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const items = zvoca.words(scratch.allocator(), s, pat) catch return zrun_val_undefined();
    return ownedSliceToJSArray(engine, items);
}

// ============================================================================
// Strip
// ============================================================================

fn vocaStripTags(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const s = toVocaStr(engine, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const allow_v = argAt(args, argc, 1);

    var allowed: ?[]const u8 = null;
    if (!zrun_val_is_undefined(allow_v) and !zrun_val_is_null(allow_v)) {
        if (zrun_val_is_array(allow_v)) {
            const len = zrun_array_len(allow_v);
            var buf: std.ArrayList(u8) = .empty;
            for (0..len) |i| {
                const tag = toVocaStr(engine, zrun_array_get(allow_v, i)) orelse return zrun_val_undefined();
                if (tag.len > 0 and tag[0] == '<') {
                    buf.appendSlice(aa, tag) catch return zrun_val_undefined();
                } else {
                    buf.append(aa, '<') catch return zrun_val_undefined();
                    buf.appendSlice(aa, tag) catch return zrun_val_undefined();
                    buf.append(aa, '>') catch return zrun_val_undefined();
                }
            }
            allowed = buf.items;
        } else {
            allowed = toVocaStr(engine, allow_v) orelse return zrun_val_undefined();
        }
    }

    const out = zvoca.stripTags(aa, s, allowed) catch return zrun_val_undefined();
    return newStr(engine, out);
}

// ============================================================================
// Method table (all 67 methods + chain wrappers)
// ============================================================================

const MethodEntry = struct {
    name: []const u8,
    arity: u16,
    call: ZRunNativeFn,
};

const voca_methods = [_]MethodEntry{
    // Case (9)
    .{ .name = "camelCase", .arity = 1, .call = wrapUnaryStr(zvoca.camelCase) },
    .{ .name = "capitalize", .arity = 2, .call = vocaCapitalize },
    .{ .name = "decapitalize", .arity = 1, .call = wrapUnaryStr(zvoca.decapitalize) },
    .{ .name = "kebabCase", .arity = 1, .call = wrapUnaryStr(zvoca.kebabCase) },
    .{ .name = "lowerCase", .arity = 1, .call = wrapUnaryStr(zvoca.lowerCase) },
    .{ .name = "snakeCase", .arity = 1, .call = wrapUnaryStr(zvoca.snakeCase) },
    .{ .name = "swapCase", .arity = 1, .call = wrapUnaryStr(zvoca.swapCase) },
    .{ .name = "titleCase", .arity = 2, .call = vocaTitleCase },
    .{ .name = "upperCase", .arity = 1, .call = wrapUnaryStr(zvoca.upperCase) },
    // Chop (10)
    .{ .name = "charAt", .arity = 2, .call = vocaCharAt },
    .{ .name = "codePointAt", .arity = 2, .call = vocaCodePointAt },
    .{ .name = "first", .arity = 2, .call = vocaFirst },
    .{ .name = "graphemeAt", .arity = 2, .call = vocaGraphemeAt },
    .{ .name = "last", .arity = 2, .call = vocaLast },
    .{ .name = "prune", .arity = 3, .call = vocaPrune },
    .{ .name = "slice", .arity = 3, .call = vocaSlice },
    .{ .name = "substr", .arity = 3, .call = vocaSubstr },
    .{ .name = "substring", .arity = 3, .call = vocaSubstring },
    .{ .name = "truncate", .arity = 3, .call = vocaTruncate },
    // Count (5)
    .{ .name = "count", .arity = 1, .call = wrapUnaryCount(zvoca.count) },
    .{ .name = "countGraphemes", .arity = 1, .call = wrapUnaryCount(zvoca.countGraphemes) },
    .{ .name = "countSubstrings", .arity = 2, .call = vocaCountSubstrings },
    .{ .name = "countWhere", .arity = 3, .call = vocaCountWhere },
    .{ .name = "countWords", .arity = 2, .call = vocaCountWords },
    // Escape (3)
    .{ .name = "escapeHtml", .arity = 1, .call = wrapUnaryStr(zvoca.escapeHtml) },
    .{ .name = "escapeRegExp", .arity = 1, .call = wrapUnaryStr(zvoca.escapeRegExp) },
    .{ .name = "unescapeHtml", .arity = 1, .call = wrapUnaryStr(zvoca.unescapeHtml) },
    // Format (2)
    .{ .name = "sprintf", .arity = 1, .call = vocaSprintf },
    .{ .name = "vprintf", .arity = 2, .call = vocaVprintf },
    // Index (3)
    .{ .name = "indexOf", .arity = 3, .call = vocaIndexOf },
    .{ .name = "lastIndexOf", .arity = 3, .call = vocaLastIndexOf },
    .{ .name = "search", .arity = 2, .call = vocaSearch },
    // Manipulate (17)
    .{ .name = "insert", .arity = 3, .call = vocaInsert },
    .{ .name = "latinise", .arity = 1, .call = wrapUnaryStr(zvoca.latinise) },
    .{ .name = "pad", .arity = 3, .call = wrapPad(zvoca.pad) },
    .{ .name = "padLeft", .arity = 3, .call = wrapPad(zvoca.padLeft) },
    .{ .name = "padRight", .arity = 3, .call = wrapPad(zvoca.padRight) },
    .{ .name = "repeat", .arity = 2, .call = vocaRepeat },
    .{ .name = "replace", .arity = 3, .call = vocaReplace },
    .{ .name = "replaceAll", .arity = 3, .call = vocaReplaceAll },
    .{ .name = "reverse", .arity = 1, .call = wrapUnaryStr(zvoca.reverse) },
    .{ .name = "reverseGrapheme", .arity = 1, .call = wrapUnaryStr(zvoca.reverseGrapheme) },
    .{ .name = "slugify", .arity = 1, .call = wrapUnaryStr(zvoca.slugify) },
    .{ .name = "splice", .arity = 4, .call = vocaSplice },
    .{ .name = "tr", .arity = 3, .call = vocaTr },
    .{ .name = "trim", .arity = 2, .call = wrapTrim(zvoca.trimChars) },
    .{ .name = "trimLeft", .arity = 2, .call = wrapTrim(zvoca.trimLeftChars) },
    .{ .name = "trimRight", .arity = 2, .call = wrapTrim(zvoca.trimRightChars) },
    .{ .name = "wordWrap", .arity = 2, .call = vocaWordWrap },
    // Query (13)
    .{ .name = "endsWith", .arity = 3, .call = vocaEndsWith },
    .{ .name = "includes", .arity = 3, .call = vocaIncludes },
    .{ .name = "isAlpha", .arity = 1, .call = wrapUnaryBool(zvoca.isAlpha) },
    .{ .name = "isAlphaDigit", .arity = 1, .call = wrapUnaryBool(zvoca.isAlphaDigit) },
    .{ .name = "isBlank", .arity = 1, .call = wrapUnaryBool(zvoca.isBlank) },
    .{ .name = "isDigit", .arity = 1, .call = wrapUnaryBool(zvoca.isDigit) },
    .{ .name = "isEmpty", .arity = 1, .call = wrapUnaryBool(zvoca.isEmpty) },
    .{ .name = "isLowerCase", .arity = 1, .call = wrapUnaryBool(zvoca.isLowerCase) },
    .{ .name = "isNumeric", .arity = 1, .call = wrapUnaryBool(zvoca.isNumeric) },
    .{ .name = "isString", .arity = 1, .call = vocaIsString },
    .{ .name = "isUpperCase", .arity = 1, .call = wrapUnaryBool(zvoca.isUpperCase) },
    .{ .name = "matches", .arity = 2, .call = vocaMatches },
    .{ .name = "startsWith", .arity = 3, .call = vocaStartsWith },
    // Split (5)
    .{ .name = "chars", .arity = 1, .call = wrapUnaryStrArray(zvoca.chars) },
    .{ .name = "codePoints", .arity = 1, .call = vocaCodePoints },
    .{ .name = "graphemes", .arity = 1, .call = wrapUnaryStrArray(zvoca.graphemes) },
    .{ .name = "split", .arity = 3, .call = vocaSplit },
    .{ .name = "words", .arity = 2, .call = vocaWords },
    // Strip (2)
    .{ .name = "stripBom", .arity = 1, .call = wrapUnaryStr(zvoca.stripBom) },
    .{ .name = "stripTags", .arity = 2, .call = vocaStripTags },
};

const InstalledMethod = struct {
    name: []const u8,
    arity: u16,
    call: ZRunNativeFn,
    chain_call: ZRunNativeFn,
};

const installed_methods = blk: {
    @setEvalBranchQuota(10_000);
    var out: [voca_methods.len]InstalledMethod = undefined;
    for (voca_methods, 0..) |m, i| {
        out[i] = .{
            .name = m.name,
            .arity = m.arity,
            .call = m.call,
            .chain_call = makeChainMethod(m.call),
        };
    }
    break :blk out;
};

/// Plugin entry point: registers `globalThis.Voca` (all 67 methods + `chain` + `version`).
pub export fn zrun_plugin_voca_init(engine: *ZRunEngine) callconv(.c) c_int {
    if (zrun_abi_version() != 1) return -1;

    const chain_proto = zrun_new_object(engine);
    setProp(engine, chain_proto, "value", zrun_new_function(engine, "value", 5, 0, chainValueFn, null));
    setProp(engine, chain_proto, "thru", zrun_new_function(engine, "thru", 4, 1, chainThruFn, null));

    const voca_obj = zrun_new_object(engine);
    setProp(engine, voca_obj, "version", newStr(engine, zvoca.version));
    setProp(engine, voca_obj, "chain", zrun_new_function(engine, "chain", 5, 1, vocaChainFn, null));
    setProp(engine, voca_obj, KEY_CHAIN_PROTO, chain_proto);

    for (installed_methods) |m| {
        setProp(engine, voca_obj, m.name, zrun_new_function(engine, m.name.ptr, m.name.len, m.arity, m.call, null));
        const chain_arity: u16 = if (m.arity > 0) m.arity - 1 else 0;
        setProp(engine, chain_proto, m.name, zrun_new_function(engine, m.name.ptr, m.name.len, chain_arity, m.chain_call, null));
    }

    return zrun_define_global(engine, "Voca", 4, voca_obj);
}
