const std = @import("std");
const ctxmod = @import("ctx.zig");
const comdiag = @import("services/com_diag.zig");
const Ctx = ctxmod.Ctx;

const VERSION = "0.2.0";
const ZIG_VERSION = "0.17.1";
const WIN_RELEASE = "11";
const WIN_BUILD = "26300";

pub fn dispatchDoctor(c: *Ctx, tokens: []const []const u8) !void {
    c.command = "doctor";
    var report = false;
    for (tokens) |t| {
        if (std.mem.eql(u8, t, "--report")) report = true;
    }
    if (report) {
        const versions = comdiag.detectVersions(c);
        c.out("### Environment Report (`wps doctor --report`)\n\n");
        c.outf("- wps-cli: {s}\n", .{VERSION});
        c.outf("- Zig: {s}\n", .{ZIG_VERSION});
        c.outf("- Platform: win32 (Windows {s}, Build {s})\n", .{ WIN_RELEASE, WIN_BUILD });
        c.outf("- WPS Writer: {s}\n", .{versions.writer});
        c.outf("- WPS Calc: {s}\n", .{versions.calc});
        c.outf("- WPS Impress: {s}\n", .{versions.impress});
        c.out("\n<!-- 此报告未包含文件名、文件路径、单元格内容，可放心粘贴 -->\n\n");
        c.out("### What I was doing\n\n");
        c.out("<!-- 请在此粘贴你执行的命令和期望/实际行为 -->\n");
        return;
    }
    c.outf("wps-cli: {s}\n", .{VERSION});
    c.out("平台: win32\n");
    c.outf("Zig: {s}\n", .{ZIG_VERSION});
    const versions = comdiag.detectVersions(c);
    c.outf("WPS Writer: {s}\n", .{versions.writer});
    c.outf("WPS Calc: {s}\n", .{versions.calc});
    c.outf("WPS Impress: {s}\n", .{versions.impress});
    c.out("诊断完成\n");
}
