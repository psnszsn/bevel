const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    // The application supplies siv:
    // `bevel.module("bevel").addImport("siv", siv.module("siv"))`.
    const bevel = b.addModule("bevel", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    // Blender's icons, for applications to find (`bevel.init`'s
    // `icon_dir`): `dependency.namedLazyPath("icons")`.
    const icons = b.path("assets/icons");
    b.addNamedLazyPath("icons", icons);

    // The demo and tests are bevel's own, with siv fetched for them.
    if (!b.package.isRoot()) return;
    // bevel does not use siv-webview; skip building it.
    const siv = b.lazyDependency("siv", .{ .target = target, .optimize = optimize, .webview = .false }) orelse return;
    const siv_mod = siv.module("siv");
    bevel.addImport("siv", siv_mod);

    // The demo finds the icons in the source tree.
    const options = b.addOptions();
    options.addOptionPathDirectory("icon_dir", icons);

    const exe = b.addExecutable(.{
        .name = "bevel-demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("demo/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "siv", .module = siv_mod },
                .{ .name = "bevel", .module = bevel },
                .{ .name = "build_options", .module = options.createModule() },
            },
        }),
    });
    exe.root_module.addRPathSpecial("$ORIGIN/../lib");
    b.installArtifact(exe);
    b.installArtifact(siv.artifact("siv"));
    b.getInstallStep().dependOn(&b.addInstallFileWithDir(siv.namedLazyPath("notices"), .prefix, "share/licenses/siv/NOTICES").step);

    const tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/all.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "siv", .module = siv_mod },
                .{ .name = "bevel", .module = bevel },
                .{ .name = "build_options", .module = options.createModule() },
            },
        }),
    });
    // The drag and format rules have no siv state and test on their own.
    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/input.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{.{ .name = "siv", .module = siv_mod }},
        }),
    });
    const test_step = b.step("test", "Run the unit tests and the headless widget tests");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    test_step.dependOn(&b.addRunArtifact(tests).step);

    const run = b.addRunArtifact(exe);
    run.step.dependOn(b.getInstallStep());
    b.step("run", "Run the demo").dependOn(&run.step);
}
