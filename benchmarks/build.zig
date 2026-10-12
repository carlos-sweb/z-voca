const std = @import("std");
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const dep = b.dependency("z_voca", .{ .target = target, .optimize = optimize });
    const exe = b.addExecutable(.{ .name = "z-voca-perf", .root_module = b.createModule(.{
        .root_source_file = b.path("performance.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "z_voca", .module = dep.module("z_voca") }},
    }) });
    const run = b.addRunArtifact(exe);
    b.default_step.dependOn(&run.step);
}
