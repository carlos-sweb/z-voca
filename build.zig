const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // 1. Obtener la dependencia usando el nombre EXACTO de build.zig.zon (.z_string)
    const zstring_dep = b.dependency("z_string", .{ .target = target, .optimize = optimize });

    // 2. Extraer el módulo expuesto por el paquete z-string
    const zstring_module = zstring_dep.module("zstring");

    // z-string 0.5.0 pins zregex 0.1.0, whose array syntax is invalid in
    // Zig 0.17. Override its import with the compatible version we pin.
    const zregex_dep = b.dependency("zregex", .{ .target = target, .optimize = optimize });
    zstring_module.addImport("zregex", zregex_dep.module("zregex"));

    // 3. Módulo de tu librería principal
    const mod = b.addModule("z_voca", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Importamos zstring dentro de z_voca para poder usarlo en src/root.zig
    mod.addImport("zstring", zstring_module);
    mod.addImport("zregex", zregex_dep.module("zregex"));

    // Native Zig API documentation, generated from the public module.
    const docs_lib = b.addLibrary(.{ .name = "z_voca", .root_module = mod });
    const install_docs = b.addInstallDirectory(.{
        .source_dir = docs_lib.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });
    b.step("docs", "Generate Zig API documentation in zig-out/docs").dependOn(&install_docs.step);

    // 4. Módulo del ejecutable
    const exe_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "z_voca", .module = mod },
            // Si también quieres usar `@import("zstring")` directamente en main.zig:
            .{ .name = "zstring", .module = zstring_module },
        },
    });

    const exe = b.addExecutable(.{
        .name = "z_voca",
        .root_module = exe_mod,
    });

    b.installArtifact(exe);

    // --- Pasos de ejecución (run) ---
    const run_step = b.step("run", "Run the app");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());

    run_cmd.addPassthruArgs();

    // --- Pasos de Test ---
    const mod_tests = b.addTest(.{
        .root_module = mod,
    });

    const run_mod_tests = b.addRunArtifact(mod_tests);

    const exe_tests = b.addTest(.{
        .root_module = exe.root_module,
    });
    const run_exe_tests = b.addRunArtifact(exe_tests);

    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_mod_tests.step);
    test_step.dependOn(&run_exe_tests.step);

    // z-run Plugin C-ABI v1 library (`zig build lib -Doptimize=ReleaseFast`):
    const LibLinkage = enum { static, dynamic, both };
    const lib_linkage = b.option(LibLinkage, "linkage", "Library linkage for `zig build lib`: static (default), dynamic, or both") orelse .static;
    const strip_lib = optimize != .debug;

    const lib_step = b.step("lib", "Build precompiled z-run plugin libzvoca (.a default, or -Dlinkage=dynamic|both)");
    {
        if (lib_linkage == .static or lib_linkage == .both) {
            const plugin_static_mod = b.createModule(.{
                .root_source_file = b.path("src/zrun_plugin.zig"),
                .target = target,
                .optimize = optimize,
                .strip = strip_lib,
            });
            plugin_static_mod.addImport("zstring", zstring_module);
            plugin_static_mod.addImport("zregex", zregex_dep.module("zregex"));
            const static_lib = b.addLibrary(.{
                .name = "zvoca",
                .root_module = plugin_static_mod,
                .linkage = .static,
            });
            const install_static = b.addInstallArtifact(static_lib, .{});
            lib_step.dependOn(&install_static.step);
        }

        if (lib_linkage == .dynamic or lib_linkage == .both) {
            const plugin_dyn_mod = b.createModule(.{
                .root_source_file = b.path("src/zrun_plugin.zig"),
                .target = target,
                .optimize = optimize,
                .strip = strip_lib,
                .link_libc = true,
            });
            plugin_dyn_mod.addImport("zstring", zstring_module);
            plugin_dyn_mod.addImport("zregex", zregex_dep.module("zregex"));
            const shared_lib = b.addLibrary(.{
                .name = "zvoca",
                .root_module = plugin_dyn_mod,
                .linkage = .dynamic,
            });
            shared_lib.linker_allow_shlib_undefined = true;
            const install_shared = b.addInstallArtifact(shared_lib, .{});
            lib_step.dependOn(&install_shared.step);
        }
    }
}
