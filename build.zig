const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = .{ .cpu_model = .baseline } });
    const optimize: std.builtin.Optimize = b.option(std.builtin.Optimize, "optimize", "Optimization mode (default: safe)") orelse switch (b.graph.release_mode) {
        .off => .safe,
        .any => blk: {
            std.debug.print("choose: --release=fast, --release=safe, or --release=small\n", .{});
            break :blk .safe;
        },
        .fast => .fast,
        .safe => .safe,
        .small => .small,
    };

    const release_requested = b.graph.release_mode != .off;
    const strip: bool = b.option(bool, "strip", "Strip debug info (default: true in release modes)") orelse
        (release_requested or optimize == .fast or optimize == .small);

    const main_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .strip = strip,
    });
    linkWin(main_mod);
    const exe = b.addExecutable(.{
        .name = "wps",
        .root_module = main_mod,
    });
    b.installArtifact(exe);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .strip = strip,
    });
    linkWin(test_mod);
    const tests = b.addTest(.{ .root_module = test_mod });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_tests.step);
}

fn linkWin(m: *std.Build.Module) void {
    m.linkSystemLibrary("ole32", .{});
    m.linkSystemLibrary("oleaut32", .{});
    m.linkSystemLibrary("advapi32", .{});
    m.linkSystemLibrary("shell32", .{});
    m.linkSystemLibrary("ws2_32", .{});
}
