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
}
