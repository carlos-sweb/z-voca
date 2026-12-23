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

    // Agnostic C-ABI v1 library (`zig build lib -Doptimize=ReleaseFast`):
    const LibLinkage = enum { static, dynamic, both };
    const lib_linkage = b.option(LibLinkage, "linkage", "Library linkage for `zig build lib`: static (default), dynamic, or both") orelse .static;
    const strip_lib = optimize != .debug;
    const is_windows = target.result.os.tag == .windows;

    const lib_step = b.step("lib", "Build agnostic libzvoca C-ABI library (.a default, or -Dlinkage=dynamic|both)");
    var static_lib_for_test: ?*std.Build.Step.Compile = null;
    var header_installed = false;
    {
        if (lib_linkage == .static or lib_linkage == .both) {
            const c_api_static_mod = b.createModule(.{
                .root_source_file = b.path("src/c_api.zig"),
                .target = target,
                .optimize = optimize,
                .strip = strip_lib,
                .pic = true,
            });
            c_api_static_mod.addImport("zstring", zstring_module);
            c_api_static_mod.addImport("zregex", zregex_dep.module("zregex"));
            const static_lib = b.addLibrary(.{
                .name = if (is_windows and lib_linkage == .both) "zvoca_static" else "zvoca",
                .root_module = c_api_static_mod,
                .linkage = .static,
            });
            static_lib.installHeader(b.path("include/zvoca.h"), "zvoca.h");
            header_installed = true;
            const install_static = b.addInstallArtifact(static_lib, .{});
            lib_step.dependOn(&install_static.step);
            static_lib_for_test = static_lib;
        }

        if (lib_linkage == .dynamic or lib_linkage == .both) {
            const c_api_dyn_mod = b.createModule(.{
                .root_source_file = b.path("src/c_api.zig"),
                .target = target,
                .optimize = optimize,
                .strip = strip_lib,
                .pic = true,
                .link_libc = true,
            });
            c_api_dyn_mod.addImport("zstring", zstring_module);
            c_api_dyn_mod.addImport("zregex", zregex_dep.module("zregex"));
            const shared_lib = b.addLibrary(.{
                .name = "zvoca",
                .root_module = c_api_dyn_mod,
                .linkage = .dynamic,
            });
            if (!header_installed) {
                shared_lib.installHeader(b.path("include/zvoca.h"), "zvoca.h");
            }
            const install_shared = b.addInstallArtifact(shared_lib, .{});
            lib_step.dependOn(&install_shared.step);
        }
    }

    // C11 ABI integration test (-Wall -Wextra -Wpedantic -Werror)
    const c_test_step = b.step("test-c", "Run C11 ABI integration test");
    {
        const c_static = static_lib_for_test orelse blk: {
            const c_api_mod = b.createModule(.{
                .root_source_file = b.path("src/c_api.zig"),
                .target = target,
                .optimize = optimize,
                .pic = true,
            });
            c_api_mod.addImport("zstring", zstring_module);
            c_api_mod.addImport("zregex", zregex_dep.module("zregex"));
            break :blk b.addLibrary(.{
                .name = "zvoca",
                .root_module = c_api_mod,
                .linkage = .static,
            });
        };
        const c_mod = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        c_mod.addCSourceFile(.{
            .file = b.path("tests/c_abi_test.c"),
            .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Wpedantic", "-Werror" },
        });
        c_mod.addIncludePath(b.path("include"));
        const c_exe = b.addExecutable(.{
            .name = "zvoca_c_abi_test",
            .root_module = c_mod,
        });
        c_exe.root_module.linkLibrary(c_static);
        const run_c = b.addRunArtifact(c_exe);
        c_test_step.dependOn(&run_c.step);
        test_step.dependOn(&run_c.step);
    }
}
