const std = @import("std");
const Io = std.Io;

const z_voca = @import("z_voca");
const zstring = @import("zstring").ZString;

pub fn main(init: std.process.Init) !void {
    const arena: std.mem.Allocator = init.arena.allocator();

    // Create a ZString
    const str = zstring.init("learning to fly");
    const str2 = try z_voca.titleCase(arena, try str.toStringAlloc(arena), null);
    std.debug.print("{s}\n", .{str2}); // "H"

    const str3 = "hola a todos";
    const c = try z_voca.charAt(arena, str3, 2);
    const c_first = try z_voca.first(arena, str3, null);
    std.debug.print("CharAt : {s}\n", .{c});
    std.debug.print("First : {s}\n", .{c_first});
}
