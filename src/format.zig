//! printf-style formatting functions, emulating voca.js's "Format" chapter.
//! https://vocajs.com/#Format
//!
//! Provides:
//! - sprintf: printf-style formatting with a runtime format string
//! - vprintf: alias of sprintf (in Zig both accept an `anytype` tuple)
//!
//! Supported specifiers: %s %c %d %i %u %o %b %x %X %f %F %e %E %g %G %%
//! Supported flags: '-', '+', '0', ' ', '\'' (thousands separator)
//! Supported modifiers: width (digits or '*'), precision ('.' digits or '.*'),
//! positional arguments (%1$s ... %N$s).
//!
//! Note: unlike std.fmt (which requires a comptime format string), this
//! implementation parses the format string at runtime, matching voca.js.

const std = @import("std");
const Allocator = std.mem.Allocator;

/// A runtime-value argument, produced by coercing an element of the caller's
/// tuple or passed directly via `sprintfSlice` / `vprintfSlice`.
pub const Arg = union(enum) {
    string: []const u8,
    integer: i64,
    float: f64,
    boolean: bool,
};

/// Public alias for `Arg`, used by `sprintfSlice` / `vprintfSlice`.
pub const FormatArg = Arg;

/// Parsed state for a single conversion specification.
const Spec = struct {
    arg_index: ?usize = null,
    left_align: bool = false,
    force_sign: bool = false,
    zero_pad: bool = false,
    space_sign: bool = false,
    group: bool = false,
    width: ?usize = null,
    precision: ?usize = null,
};

/// Coerces an arbitrary tuple element into an `Arg`.
fn toArg(value: anytype) Arg {
    const T = @TypeOf(value);
    return switch (@typeInfo(T)) {
        .comptime_int => .{ .integer = value },
        .comptime_float => .{ .float = value },
        .int => |info| if (info.signedness == .signed)
            .{ .integer = value }
        else if (info.bits <= 63)
            .{ .integer = @intCast(value) }
        else
            .{ .integer = @bitCast(value) },
        .float => .{ .float = value },
        .bool => .{ .boolean = value },
        .pointer => |info| switch (info.size) {
            .slice => if (info.child == u8)
                .{ .string = value }
            else
                @compileError("unsupported slice argument type: " ++ @typeName(T)),
            .one => blk: {
                if (info.child == u8) {
                    // pointer to a single byte
                    break :blk .{ .integer = value.* };
                }
                if (@typeInfo(info.child) == .array and
                    @typeInfo(info.child).array.child == u8)
                {
                    // string literal (*const [N:0]u8)
                    const s: []const u8 = value;
                    break :blk .{ .string = s };
                }
                @compileError("unsupported pointer argument type: " ++ @typeName(T));
            },
            .many => if (info.child == u8)
                .{ .string = std.mem.span(value) }
            else
                @compileError("unsupported many-pointer argument type: " ++ @typeName(T)),
            else => @compileError("unsupported pointer argument type: " ++ @typeName(T)),
        },
        .array => |info| if (info.child == u8) blk: {
            const s: []const u8 = &value;
            break :blk .{ .string = s };
        } else @compileError("unsupported array argument type: " ++ @typeName(T)),
        else => @compileError("unsupported argument type: " ++ @typeName(T)),
    };
}

/// Converts the caller's argument tuple into a runtime-indexable array of Arg.
fn buildArgs(args: anytype) [@typeInfo(@TypeOf(args)).@"struct".field_names.len]Arg {
    const fields = @typeInfo(@TypeOf(args)).@"struct".field_names;
    var values: [fields.len]Arg = undefined;
    inline for (fields, 0..) |field_name, i| values[i] = toArg(@field(args, field_name));
    return values;
}

pub const FormatError = error{
    InvalidFormatString,
    UnknownConversion,
    NotEnoughArguments,
    InvalidWidth,
    InvalidArgumentType,
    InvalidCodepoint,
    InvalidCharacter,
    Overflow,
    BufferTooSmall,
    Utf8CannotEncodeSurrogateHalf,
    CodepointTooLarge,
    OutOfMemory,
};

/// Formats `format` with the values in `args` (a tuple), printf-style.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory`, `InvalidFormatString`, `UnknownConversion`,
/// `NotEnoughArguments`, `InvalidWidth`, `InvalidArgumentType`,
/// `InvalidCodepoint`, `InvalidCharacter`, `Overflow`, `BufferTooSmall`,
/// `Utf8CannotEncodeSurrogateHalf`, or `CodepointTooLarge`.
pub fn sprintf(allocator: Allocator, format: []const u8, args: anytype) FormatError![]u8 {
    const arg_list = buildArgs(args);

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try formatInto(&out, allocator, format, &arg_list);

    return out.toOwnedSlice(allocator);
}

/// Formats `format` with a runtime slice of `FormatArg` values, printf-style.
/// Ideal for dynamic hosts (such as JS interpreters) whose argument list is
/// only known at runtime. The returned string must be freed by the caller.
pub fn sprintfSlice(allocator: Allocator, format: []const u8, args: []const FormatArg) FormatError![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try formatInto(&out, allocator, format, args);

    return out.toOwnedSlice(allocator);
}

/// Alias of `sprintfSlice` mirroring voca.js's `v.vprintf(format, args)`.
pub const vprintfSlice = sprintfSlice;

/// Alias of `sprintf`. In voca.js, `vprintf(format, args)` takes an explicit
/// array; in Zig both variants accept an `anytype` tuple, so they are identical.
/// The returned string must be freed by the caller.
/// Errors: `OutOfMemory`, `InvalidFormatString`, `UnknownConversion`,
/// `NotEnoughArguments`, `InvalidWidth`, `InvalidArgumentType`,
/// `InvalidCodepoint`, `InvalidCharacter`, `Overflow`, `BufferTooSmall`,
/// `Utf8CannotEncodeSurrogateHalf`, or `CodepointTooLarge`.
pub fn vprintf(allocator: Allocator, format: []const u8, args: anytype) FormatError![]u8 {
    return sprintf(allocator, format, args);
}

fn formatInto(out: *std.ArrayList(u8), allocator: Allocator, format: []const u8, args: []const Arg) FormatError!void {
    var i: usize = 0;
    var next_arg: usize = 0;

    while (i < format.len) {
        if (format[i] != '%') {
            try out.append(allocator, format[i]);
            i += 1;
            continue;
        }

        i += 1;
        if (i >= format.len) return FormatError.InvalidFormatString;

        if (format[i] == '%') {
            try out.append(allocator, '%');
            i += 1;
            continue;
        }

        var spec = Spec{};

        // Positional argument: %N$<spec>
        var save = i;
        while (i < format.len and std.ascii.isDigit(format[i])) i += 1;
        if (i < format.len and format[i] == '$') {
            const pos = try std.fmt.parseInt(usize, format[save..i], 10);
            if (pos == 0) return FormatError.InvalidFormatString;
            spec.arg_index = pos - 1;
            i += 1;
        } else {
            i = save;
        }

        // Flags
        while (i < format.len) {
            switch (format[i]) {
                '-' => spec.left_align = true,
                '+' => spec.force_sign = true,
                '0' => spec.zero_pad = true,
                ' ' => spec.space_sign = true,
                '\'' => spec.group = true,
                else => break,
            }
            i += 1;
        }

        // Width: digits or '*'
        if (i < format.len and format[i] == '*') {
            spec.width = try nextIntArg(args, &next_arg);
            i += 1;
        } else {
            save = i;
            while (i < format.len and std.ascii.isDigit(format[i])) i += 1;
            if (i > save) {
                spec.width = try std.fmt.parseInt(usize, format[save..i], 10);
            }
        }

        // Precision: '.' followed by digits or '*'
        if (i < format.len and format[i] == '.') {
            i += 1;
            if (i < format.len and format[i] == '*') {
                spec.precision = try nextIntArg(args, &next_arg);
                i += 1;
            } else {
                save = i;
                while (i < format.len and std.ascii.isDigit(format[i])) i += 1;
                if (i > save) {
                    spec.precision = try std.fmt.parseInt(usize, format[save..i], 10);
                } else {
                    spec.precision = 0;
                }
            }
        }

        if (i >= format.len) return FormatError.InvalidFormatString;
        const conv = format[i];
        i += 1;

        const arg_index = spec.arg_index orelse blk: {
            const idx = next_arg;
            next_arg += 1;
            break :blk idx;
        };
        if (arg_index >= args.len) return FormatError.NotEnoughArguments;

        try formatOne(out, allocator, args[arg_index], conv, spec);
    }
}

fn nextIntArg(args: []const Arg, next_arg: *usize) FormatError!usize {
    if (next_arg.* >= args.len) return FormatError.NotEnoughArguments;
    const a = args[next_arg.*];
    next_arg.* += 1;
    return switch (a) {
        .integer => |v| if (v < 0) FormatError.InvalidWidth else @intCast(v),
        .boolean => |b| @intFromBool(b),
        else => FormatError.InvalidWidth,
    };
}

fn formatOne(out: *std.ArrayList(u8), allocator: Allocator, arg: Arg, conv: u8, spec: Spec) FormatError!void {
    switch (conv) {
        's' => try formatString(out, allocator, arg, spec),
        'c' => try formatChar(out, allocator, arg, spec),
        'd', 'i' => try formatInt(out, allocator, arg, spec, 10, false, false),
        'u' => try formatInt(out, allocator, arg, spec, 10, true, false),
        'b' => try formatInt(out, allocator, arg, spec, 2, true, false),
        'o' => try formatInt(out, allocator, arg, spec, 8, true, false),
        'x' => try formatInt(out, allocator, arg, spec, 16, true, false),
        'X' => try formatInt(out, allocator, arg, spec, 16, true, true),
        'f', 'F' => try formatFloat(out, allocator, arg, spec, .decimal, conv == 'F'),
        'e' => try formatFloat(out, allocator, arg, spec, .scientific, false),
        'E' => try formatFloat(out, allocator, arg, spec, .scientific, true),
        'g', 'G' => try formatGeneral(out, allocator, arg, spec, conv == 'G'),
        else => return FormatError.UnknownConversion,
    }
}

// ---------------------------------------------------------------------------
// %s
// ---------------------------------------------------------------------------

fn formatString(out: *std.ArrayList(u8), allocator: Allocator, arg: Arg, spec: Spec) FormatError!void {
    var owned: ?[]u8 = null;
    defer if (owned) |o| allocator.free(o);

    const s: []const u8 = switch (arg) {
        .string => |v| v,
        else => blk: {
            owned = try argToOwnedString(allocator, arg);
            break :blk owned.?;
        },
    };

    var content = s;
    if (spec.precision) |p| {
        if (p < content.len) content = content[0..p];
    }

    if (spec.width) |w| {
        if (w > content.len) {
            const pad = w - content.len;
            if (spec.left_align) {
                try out.appendSlice(allocator, content);
                try out.appendNTimes(allocator, ' ', pad);
            } else {
                try out.appendNTimes(allocator, ' ', pad);
                try out.appendSlice(allocator, content);
            }
            return;
        }
    }
    try out.appendSlice(allocator, content);
}

fn argToOwnedString(allocator: Allocator, arg: Arg) FormatError![]u8 {
    return switch (arg) {
        .string => |s| allocator.dupe(u8, s),
        .boolean => |b| allocator.dupe(u8, if (b) "true" else "false"),
        .integer => |v| blk: {
            var buf: [64]u8 = undefined;
            const n = std.fmt.printInt(&buf, v, 10, .lower, .{});
            break :blk allocator.dupe(u8, buf[0..n]);
        },
        .float => |f| blk: {
            var buf: [512]u8 = undefined;
            const s = try std.fmt.float.render(&buf, f, .{ .mode = .decimal });
            break :blk allocator.dupe(u8, s);
        },
    };
}

// ---------------------------------------------------------------------------
// %c
// ---------------------------------------------------------------------------

fn formatChar(out: *std.ArrayList(u8), allocator: Allocator, arg: Arg, spec: Spec) FormatError!void {
    const cp: u21 = switch (arg) {
        .integer => |v| blk: {
            if (v < 0 or v > 0x10FFFF) return FormatError.CodepointTooLarge;
            break :blk @intCast(v);
        },
        .boolean => |b| @intFromBool(b),
        .string => |s| if (s.len == 0)
            return FormatError.InvalidArgumentType
        else blk: {
            const seq_len = std.unicode.utf8ByteSequenceLength(s[0]) catch return FormatError.InvalidArgumentType;
            const end = @min(seq_len, s.len);
            break :blk std.unicode.utf8Decode(s[0..end]) catch return FormatError.InvalidArgumentType;
        },
        .float => return FormatError.InvalidArgumentType,
    };

    var tmp: [4]u8 = undefined;
    const n: usize = try std.unicode.utf8Encode(cp, &tmp);
    const ch = tmp[0..n];

    if (spec.width) |w| {
        if (w > ch.len) {
            const pad = w - ch.len;
            if (spec.left_align) {
                try out.appendSlice(allocator, ch);
                try out.appendNTimes(allocator, ' ', pad);
            } else {
                try out.appendNTimes(allocator, ' ', pad);
                try out.appendSlice(allocator, ch);
            }
            return;
        }
    }
    try out.appendSlice(allocator, ch);
}

// ---------------------------------------------------------------------------
// Integer conversions: %d %i %u %o %b %x %X
// ---------------------------------------------------------------------------

fn formatInt(
    out: *std.ArrayList(u8),
    allocator: Allocator,
    arg: Arg,
    spec: Spec,
    base: u8,
    comptime unsigned: bool,
    upper: bool,
) FormatError!void {
    const case: std.fmt.Case = if (upper) .upper else .lower;

    var neg = false;
    var mag: u64 = undefined;
    switch (arg) {
        .integer => |v| {
            if (unsigned) {
                mag = @bitCast(v);
            } else if (v < 0) {
                neg = true;
                mag = @as(u64, @bitCast(-(v + 1))) + 1;
            } else {
                mag = @intCast(v);
            }
        },
        .boolean => |b| mag = @intFromBool(b),
        .float => |f| {
            if (!std.math.isFinite(f)) return FormatError.Overflow;
            const t = @trunc(f);
            const abs_t = @abs(t);
            // 2^64 is exact in IEEE 754 f64; every finite f64 strictly below 2^64 fits in u64.
            const max_u64_exclusive: f64 = 18446744073709551616.0;
            if (abs_t >= max_u64_exclusive) return FormatError.Overflow;
            if (unsigned) {
                mag = @intFromFloat(abs_t);
            } else if (t < 0) {
                neg = true;
                mag = @intFromFloat(abs_t);
            } else {
                mag = @intFromFloat(abs_t);
            }
        },
        else => return FormatError.InvalidArgumentType,
    }

    var buf: [64]u8 = undefined;
    const end = std.fmt.printInt(&buf, mag, base, case, .{});
    const digits = buf[0..end];

    // Determine sign string separately so appendNumber can place it before zero-padding.
    const sign_str: []const u8 = if (!unsigned) blk: {
        if (neg) break :blk "-";
        if (spec.force_sign) break :blk "+";
        if (spec.space_sign) break :blk " ";
        break :blk "";
    } else "";

    // Assemble digits (precision zeros + grouping) without sign.
    var core: std.ArrayList(u8) = .empty;
    defer core.deinit(allocator);

    if (spec.precision) |p| {
        if (p > digits.len) try core.appendNTimes(allocator, '0', p - digits.len);
    }

    if (spec.group and base == 10) {
        try appendGrouped(&core, allocator, digits);
    } else {
        try core.appendSlice(allocator, digits);
    }

    try appendNumber(out, allocator, sign_str, core.items, spec);
}

fn appendGrouped(out: *std.ArrayList(u8), allocator: Allocator, digits: []const u8) FormatError!void {
    const n = digits.len;
    if (n <= 3) {
        try out.appendSlice(allocator, digits);
        return;
    }
    const first = n % 3;
    var i: usize = 0;
    if (first > 0) {
        try out.appendSlice(allocator, digits[0..first]);
        i = first;
    }
    while (i < n) {
        try out.append(allocator, ',');
        try out.appendSlice(allocator, digits[i .. i + 3]);
        i += 3;
    }
}

// ---------------------------------------------------------------------------
// Float conversions: %f %F %e %E
// ---------------------------------------------------------------------------

fn argToF64(arg: Arg) FormatError!f64 {
    return switch (arg) {
        .float => |f| f,
        .integer => |i| @floatFromInt(i),
        .boolean => |b| @floatFromInt(@intFromBool(b)),
        else => FormatError.InvalidArgumentType,
    };
}

fn formatFloat(
    out: *std.ArrayList(u8),
    allocator: Allocator,
    arg: Arg,
    spec: Spec,
    comptime mode: std.fmt.float.Mode,
    upper: bool,
) FormatError!void {
    const v = try argToF64(arg);
    var buf: [512]u8 = undefined;
    const prec = spec.precision orelse 6;
    const rendered = try std.fmt.float.render(&buf, v, .{ .mode = mode, .precision = prec });

    try appendFloatBody(out, allocator, rendered, mode, upper, spec);
}

/// Appends sign flags + exponent fix + width padding for a float render.
fn appendFloatBody(
    out: *std.ArrayList(u8),
    allocator: Allocator,
    rendered: []const u8,
    comptime mode: std.fmt.float.Mode,
    upper: bool,
    spec: Spec,
) FormatError!void {
    const neg = rendered.len > 0 and rendered[0] == '-';
    const sign: []const u8 = if (neg)
        "-"
    else if (spec.force_sign)
        "+"
    else if (spec.space_sign)
        " "
    else
        "";

    const digits = if (neg) rendered[1..] else rendered;

    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(allocator);

    if (std.mem.eql(u8, digits, "inf") or std.mem.eql(u8, digits, "nan")) {
        if (upper) {
            try body.appendSlice(allocator, if (digits[0] == 'i') "INF" else "NAN");
        } else {
            try body.appendSlice(allocator, digits);
        }
    } else if (mode == .scientific) {
        try appendScientific(&body, allocator, digits, upper);
    } else {
        try body.appendSlice(allocator, digits);
    }

    try appendNumber(out, allocator, sign, body.items, spec);
}

/// Rewrites the exponent of a scientific render to C style: "1.5e0" -> "1.5e+00",
/// "1.23e-5" -> "1.23e-05".
fn appendScientific(out: *std.ArrayList(u8), allocator: Allocator, digits: []const u8, upper: bool) FormatError!void {
    const ep = std.mem.indexOfScalar(u8, digits, 'e') orelse {
        try out.appendSlice(allocator, digits);
        return;
    };
    try out.appendSlice(allocator, digits[0..ep]);
    try out.append(allocator, if (upper) 'E' else 'e');

    var exp_start = ep + 1;
    var exp_neg = false;
    if (exp_start < digits.len and digits[exp_start] == '-') {
        exp_neg = true;
        exp_start += 1;
    }
    const exp_val = try std.fmt.parseInt(u32, digits[exp_start..], 10);
    try out.append(allocator, if (exp_neg) '-' else '+');
    if (exp_val < 10) try out.append(allocator, '0');

    var tmp: [8]u8 = undefined;
    const n = std.fmt.printInt(&tmp, exp_val, 10, .lower, .{});
    try out.appendSlice(allocator, tmp[0..n]);
}

// ---------------------------------------------------------------------------
// General conversions: %g %G
// ---------------------------------------------------------------------------

fn formatGeneral(out: *std.ArrayList(u8), allocator: Allocator, arg: Arg, spec: Spec, upper: bool) FormatError!void {
    const v = try argToF64(arg);

    if (std.math.isNan(v) or std.math.isInf(v)) {
        // Reuse the scientific path: it produces "inf"/"nan" and handles case.
        return formatFloat(out, allocator, arg, spec, .scientific, upper);
    }

    var buf: [512]u8 = undefined;
    const sci_full = try std.fmt.float.render(&buf, v, .{ .mode = .scientific });
    const X = parseExponent(sci_full) catch 0;

    const P: i32 = @intCast(if (spec.precision) |p| (if (p == 0) 1 else p) else 6);
    const use_exp = X < -4 or X >= P;

    var rendered_len: usize = undefined;
    if (use_exp) {
        const r = try std.fmt.float.render(&buf, v, .{ .mode = .scientific, .precision = @intCast(P - 1) });
        rendered_len = r.len;
    } else {
        const dec_prec: usize = @intCast(P - 1 - X);
        const r = try std.fmt.float.render(&buf, v, .{ .mode = .decimal, .precision = dec_prec });
        rendered_len = r.len;
    }
    const stripped = stripTrailingZeros(buf[0..rendered_len]);

    const neg = stripped.len > 0 and stripped[0] == '-';
    const sign: []const u8 = if (neg)
        "-"
    else if (spec.force_sign)
        "+"
    else if (spec.space_sign)
        " "
    else
        "";

    const digits = if (neg) stripped[1..] else stripped;

    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(allocator);

    if (use_exp) {
        try appendScientific(&body, allocator, digits, upper);
    } else {
        try body.appendSlice(allocator, digits);
    }

    try appendNumber(out, allocator, sign, body.items, spec);
}

fn parseExponent(s: []const u8) !i32 {
    const ep = std.mem.indexOfScalar(u8, s, 'e') orelse return 0;
    return std.fmt.parseInt(i32, s[ep + 1 ..], 10);
}

/// Removes trailing fractional zeros and a trailing decimal point.
/// Handles scientific notation: strips zeros from the mantissa before the 'e'/'E',
/// then shifts the exponent part to follow. ("1.23000e-5" -> "1.23e-5").
fn stripTrailingZeros(s: []u8) []u8 {
    // Find exponent position (if any)
    var exp_pos: ?usize = null;
    for (s, 0..) |c, i| {
        if (c == 'e' or c == 'E') {
            exp_pos = i;
            break;
        }
    }

    const frac_end = exp_pos orelse s.len;

    if (std.mem.indexOfScalar(u8, s[0..frac_end], '.') == null) return s;

    var end = frac_end;
    while (end > 0 and s[end - 1] == '0') end -= 1;
    if (end > 0 and s[end - 1] == '.') end -= 1;

    if (exp_pos) |ep| {
        // Move exponent part right after stripped mantissa
        const exp_part_len = s.len - ep;
        const new_len = end + exp_part_len;
        var i: usize = 0;
        while (i < exp_part_len) : (i += 1) {
            s[end + i] = s[ep + i];
        }
        return s[0..new_len];
    }
    return s[0..end];
}

// ---------------------------------------------------------------------------
// Shared padding
// ---------------------------------------------------------------------------

/// Applies width/alignment/zero-padding around `sign` + `digits`.
fn appendNumber(out: *std.ArrayList(u8), allocator: Allocator, sign: []const u8, digits: []const u8, spec: Spec) FormatError!void {
    const total = sign.len + digits.len;
    if (spec.width) |w| {
        if (w > total) {
            const pad = w - total;
            if (spec.left_align) {
                try out.appendSlice(allocator, sign);
                try out.appendSlice(allocator, digits);
                try out.appendNTimes(allocator, ' ', pad);
                return;
            }
            if (spec.zero_pad and spec.precision == null) {
                // C: the 0 flag is ignored when a precision is present.
                try out.appendSlice(allocator, sign);
                try out.appendNTimes(allocator, '0', pad);
                try out.appendSlice(allocator, digits);
                return;
            }
            try out.appendNTimes(allocator, ' ', pad);
            try out.appendSlice(allocator, sign);
            try out.appendSlice(allocator, digits);
            return;
        }
    }
    try out.appendSlice(allocator, sign);
    try out.appendSlice(allocator, digits);
}

// ============================================================================
// Tests
// ============================================================================

test "sprintf - basic string and float" {
    const allocator = std.testing.allocator;

    // v.sprintf('%s costs $%.2f', 'Tea', 1.5) -> 'Tea costs $1.50'
    const r = try sprintf(allocator, "%s costs $%.2f", .{ "Tea", 1.5 });
    defer allocator.free(r);
    try std.testing.expectEqualStrings("Tea costs $1.50", r);
}

test "sprintf - zero padding" {
    const allocator = std.testing.allocator;

    // v.sprintf('%06d', 15) -> '000015'
    const r = try sprintf(allocator, "%06d", .{15});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("000015", r);
}

test "sprintf - signed integer" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%d", .{42});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("42", r);

    const r2 = try sprintf(allocator, "%d", .{-42});
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("-42", r2);
}

test "sprintf - integer with sign flag" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%+d", .{42});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("+42", r);

    const r2 = try sprintf(allocator, "%+d", .{-42});
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("-42", r2);
}

test "sprintf - negative zero padding sign placement" {
    const allocator = std.testing.allocator;

    // C semantics: the sign comes before the zeros.
    const r = try sprintf(allocator, "%06d", .{-15});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("-00015", r);

    const r2 = try sprintf(allocator, "%+06d", .{15});
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("+00015", r2);
}

test "sprintf - left alignment" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%-6d|", .{15});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("15    |", r);
}

test "sprintf - space sign flag" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "% d", .{15});
    defer allocator.free(r);
    try std.testing.expectEqualStrings(" 15", r);
}

test "sprintf - unsigned decimal" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%u", .{@as(u64, @bitCast(@as(i64, -1)))});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("18446744073709551615", r);
}

test "sprintf - hexadecimal" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%x", .{255});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("ff", r);

    const r2 = try sprintf(allocator, "%X", .{255});
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("FF", r2);
}

test "sprintf - octal and binary" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%o", .{8});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("10", r);

    const r2 = try sprintf(allocator, "%b", .{5});
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("101", r2);
}

test "sprintf - integer precision" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%.5d", .{15});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("00015", r);
}

test "sprintf - thousands separator" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%'d", .{1234567});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("1,234,567", r);
}

test "sprintf - fixed float" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%f", .{1.5});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("1.500000", r);
}

test "sprintf - scientific notation" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%e", .{1.5});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("1.500000e+00", r);

    const r2 = try sprintf(allocator, "%E", .{0.0000123});
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("1.230000E-05", r2);
}

test "sprintf - general format" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%g", .{123456.789});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("123457", r);

    const r2 = try sprintf(allocator, "%g", .{0.0000123});
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("1.23e-05", r2);
}

test "sprintf - float with width" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%8.2f", .{1.5});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("    1.50", r);
}

test "sprintf - character" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%c", .{'A'});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("A", r);
}

test "sprintf - percent literal" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "100%%", .{});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("100%", r);
}

test "sprintf - positional arguments" {
    const allocator = std.testing.allocator;

    // v.sprintf('%2$s %1$s', 'one', 'two') -> 'two one'
    const r = try sprintf(allocator, "%2$s %1$s", .{ "one", "two" });
    defer allocator.free(r);
    try std.testing.expectEqualStrings("two one", r);
}

test "sprintf - string precision truncation" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%.3s", .{"hello"});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("hel", r);
}

test "sprintf - star width and precision" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%*d", .{ 6, 15 });
    defer allocator.free(r);
    try std.testing.expectEqualStrings("    15", r);

    const r2 = try sprintf(allocator, "%.*f", .{ 2, 1.5 });
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("1.50", r2);
}

test "sprintf - boolean" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%s", .{true});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("true", r);

    const r2 = try sprintf(allocator, "%d", .{false});
    defer allocator.free(r2);
    try std.testing.expectEqualStrings("0", r2);
}

test "sprintf - empty format" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "", .{});
    defer allocator.free(r);
    try std.testing.expectEqualStrings("", r);
}

test "sprintf - not enough arguments" {
    const allocator = std.testing.allocator;

    try std.testing.expectError(FormatError.NotEnoughArguments, sprintf(allocator, "%d %d", .{1}));
}

test "sprintf - unknown conversion" {
    const allocator = std.testing.allocator;

    try std.testing.expectError(FormatError.UnknownConversion, sprintf(allocator, "%q", .{1}));
}

test "sprintf - multiple conversions" {
    const allocator = std.testing.allocator;

    const r = try sprintf(allocator, "%s has %d apples (%.1f kg)", .{ "Alex", 3, 0.5 });
    defer allocator.free(r);
    try std.testing.expectEqualStrings("Alex has 3 apples (0.5 kg)", r);
}

test "vprintf - alias of sprintf" {
    const allocator = std.testing.allocator;

    // v.vprintf('%s has %d apples', 'Alex', 3) -> 'Alex has 3 apples'
    const r = try vprintf(allocator, "%s has %d apples", .{ "Alex", 3 });
    defer allocator.free(r);
    try std.testing.expectEqualStrings("Alex has 3 apples", r);
}

fn allocationFormatting(a: Allocator) !void {
    const out = try sprintf(a, "%s %08d %'.2f %.2e %.3g", .{ "hello", @as(i64, -42), @as(f64, 1234.5), @as(f64, 1.5), @as(f64, 0.00123) });
    defer a.free(out);
}

test "sprintf - every allocation failure cleans up" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationFormatting, .{});
}

test "sprintfSlice - runtime slice formatting (strings, ints, floats, booleans, positional)" {
    const allocator = std.testing.allocator;
    const args = [_]FormatArg{
        .{ .string = "Alex" },
        .{ .integer = 3 },
        .{ .float = 0.5 },
        .{ .boolean = true },
    };
    const r = try sprintfSlice(allocator, "%s has %d apples (%.1f kg, ok=%s)", &args);
    defer allocator.free(r);
    try std.testing.expectEqualStrings("Alex has 3 apples (0.5 kg, ok=true)", r);

    const pos = try vprintfSlice(allocator, "%2$d-%1$s", &.{ .{ .string = "items" }, .{ .integer = 7 } });
    defer allocator.free(pos);
    try std.testing.expectEqualStrings("7-items", pos);

    try std.testing.expectError(FormatError.NotEnoughArguments, sprintfSlice(allocator, "%s %d", &.{.{ .string = "only-one" }}));
}

fn allocationSliceFormatting(a: Allocator) !void {
    const args = [_]FormatArg{
        .{ .string = "hello" },
        .{ .integer = -42 },
        .{ .float = 1234.5 },
    };
    const out = try sprintfSlice(a, "%s %08d %'.2f", &args);
    defer a.free(out);
}

test "sprintfSlice - every allocation failure cleans up" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, allocationSliceFormatting, .{});
}

test "sprintf - %c astral codepoints and invalid range/surrogate rejection" {
    const allocator = std.testing.allocator;

    const emoji = try sprintf(allocator, "%c", .{0x1F600});
    defer allocator.free(emoji);
    try std.testing.expectEqualStrings("😀", emoji);

    try std.testing.expectError(FormatError.CodepointTooLarge, sprintf(allocator, "%c", .{-1}));
    try std.testing.expectError(FormatError.CodepointTooLarge, sprintf(allocator, "%c", .{0x110000}));
    try std.testing.expectError(FormatError.Utf8CannotEncodeSurrogateHalf, sprintf(allocator, "%c", .{0xD800}));
    try std.testing.expectError(FormatError.Utf8CannotEncodeSurrogateHalf, sprintf(allocator, "%c", .{0xDFFF}));
}

test "sprintf - %d/%u reject NaN, Infinity, -Infinity, and out-of-range floats without panic" {
    const allocator = std.testing.allocator;

    try std.testing.expectError(FormatError.Overflow, sprintf(allocator, "%d", .{std.math.nan(f64)}));
    try std.testing.expectError(FormatError.Overflow, sprintf(allocator, "%d", .{std.math.inf(f64)}));
    try std.testing.expectError(FormatError.Overflow, sprintf(allocator, "%d", .{-std.math.inf(f64)}));
    try std.testing.expectError(FormatError.Overflow, sprintf(allocator, "%u", .{std.math.nan(f64)}));
    try std.testing.expectError(FormatError.Overflow, sprintf(allocator, "%u", .{1e20}));
    try std.testing.expectError(FormatError.Overflow, sprintf(allocator, "%x", .{-1e20}));

    // Valid finite float still converts cleanly
    const ok = try sprintf(allocator, "%d", .{-42.7});
    defer allocator.free(ok);
    try std.testing.expectEqualStrings("-42", ok);
}
