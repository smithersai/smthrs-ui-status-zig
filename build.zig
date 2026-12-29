const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const lib = b.addModule("status", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const components = b.dependency("smthrs_ui_css", .{ .target = target, .optimize = optimize });
    const casing = b.dependency("unicode_case", .{ .target = target, .optimize = optimize });
    lib.addImport("components", components.module("components"));
    lib.addImport("casing", casing.module("casing"));

    const tests = b.addTest(.{ .root_module = lib });
    b.step("test", "Run UI status tests").dependOn(&b.addRunArtifact(tests).step);

    const exe = b.addExecutable(.{
        .name = "ui-status",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "status", .module = lib }},
        }),
    });
    b.installArtifact(exe);
}
