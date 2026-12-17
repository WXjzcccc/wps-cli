const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const pathmod = @import("../path.zig");
const win = @import("../win.zig");
const Ctx = ctxmod.Ctx;

fn comErr(c: *Ctx, e: anyerror, op: []const u8) anyerror {
    if (e == error.Cli) return e;
    return common.comFail(c, op);
}

fn detectAppType(c: *Ctx, path: []const u8) ![]const u8 {
    const ext = pathmod.extOf(path);
    const writer_exts = [_][]const u8{ ".doc", ".docx", ".wps", ".rtf", ".txt", ".html" };
    const calc_exts = [_][]const u8{ ".xls", ".xlsx", ".et", ".csv" };
    const impress_exts = [_][]const u8{ ".ppt", ".pptx", ".dps" };
    if (pathmod.hasAllowedExt(path, &writer_exts)) return "writer";
    if (pathmod.hasAllowedExt(path, &calc_exts)) return "calc";
    if (pathmod.hasAllowedExt(path, &impress_exts)) return "impress";
    c.ctxAdd("format", ext);
    c.ctxAdd("supported", "writer/calc/impress 支持的扩展名");
    return c.fail("FormatError", 40, "支持的格式: writer/calc/impress 支持的扩展名", "不支持的格式: {s}。支持的格式: writer/calc/impress 支持的扩展名", .{ext});
}

fn formatCode(c: *Ctx, app_type: []const u8, fmt: []const u8) !i64 {
    if (std.mem.eql(u8, app_type, "writer")) {
        if (std.mem.eql(u8, fmt, "docx")) return 16;
        if (std.mem.eql(u8, fmt, "doc")) return 0;
        if (std.mem.eql(u8, fmt, "rtf")) return 6;
        if (std.mem.eql(u8, fmt, "txt")) return 2;
        if (std.mem.eql(u8, fmt, "html")) return 8;
        if (std.mem.eql(u8, fmt, "pdf")) return 17;
        c.ctxAdd("format", fmt);
        c.ctxAdd("supported", "docx, doc, rtf, txt, html, pdf");
        return c.fail("FormatError", 40, "支持的格式: docx, doc, rtf, txt, html, pdf", "不支持的格式: {s}。支持的格式: docx, doc, rtf, txt, html, pdf", .{fmt});
    }
    if (std.mem.eql(u8, app_type, "calc")) {
        if (std.mem.eql(u8, fmt, "xlsx")) return 51;
        if (std.mem.eql(u8, fmt, "csv")) return 6;
        c.ctxAdd("format", fmt);
        c.ctxAdd("supported", "xlsx, csv");
        return c.fail("FormatError", 40, "支持的格式: xlsx, csv", "不支持的格式: {s}。支持的格式: xlsx, csv", .{fmt});
    }
    if (std.mem.eql(u8, app_type, "impress")) {
        if (std.mem.eql(u8, fmt, "pptx")) return 24;
        if (std.mem.eql(u8, fmt, "ppt")) return 0;
        if (std.mem.eql(u8, fmt, "pdf")) return 32;
        c.ctxAdd("format", fmt);
        c.ctxAdd("supported", "pptx, ppt, pdf");
        return c.fail("FormatError", 40, "支持的格式: pptx, ppt, pdf", "不支持的格式: {s}。支持的格式: pptx, ppt, pdf", .{fmt});
    }
    return c.fail("ValidationError", 50, "", "未知应用类型: {s}", .{app_type});
}

pub fn convert(c: *Ctx, input_path: []const u8, output_format: []const u8, output_path_in: ?[]const u8) ![]const u8 {
    const app_type = try detectAppType(c, input_path);
    const fmt_code = try formatCode(c, app_type, output_format);
    const output_path = output_path_in orelse try pathmod.withSuffix(c.a, input_path, output_format);
    var s = try common.start(c, app_type);
    defer common.stop(c, &s);
    if (std.mem.eql(u8, app_type, "writer")) {
        const doc = common.openWriterDoc(s.app, input_path, true) catch |e| return comErr(c, e, "Documents.Open");
        defer doc.release();
        _ = doc.call("SaveAs", &.{ com.as(output_path), com.ai(fmt_code) }) catch {
            return c.fail("com_error", 1, "", "(-2147352567, '发生意外。', (0, None, None, None, 0, -2147467259), None)", .{});
        };
        _ = doc.call("Close", &.{com.ai(0)}) catch {};
    } else if (std.mem.eql(u8, app_type, "calc")) {
        const wb = common.openCalcWb(s.app, input_path, true) catch |e| return comErr(c, e, "Workbooks.Open");
        defer wb.release();
        _ = wb.call("SaveAs", &.{ com.as(output_path), com.ai(fmt_code) }) catch |e| return comErr(c, e, "SaveAs");
        _ = wb.call("Close", &.{com.ai(0)}) catch {};
    } else {
        const pres = common.openImpressPres(s.app, input_path, true) catch |e| return comErr(c, e, "Presentations.Open");
        defer pres.release();
        _ = pres.call("SaveAs", &.{ com.as(output_path), com.ai(fmt_code) }) catch |e| return comErr(c, e, "SaveAs");
        _ = pres.call("Close", &.{}) catch {};
    }
    return output_path;
}

pub fn batchConvert(c: *Ctx, glob_pattern: []const u8, output_format: []const u8, output_dir: []const u8) !J.Value {
    std.Io.Dir.cwd().createDirPath(c.io, output_dir) catch {};
    const files = try pathmod.ensureSafeGlob(c, glob_pattern, pathmod.MAX_GLOB_RESULTS);
    var results: std.ArrayList(J.Value) = .empty;
    for (files) |fpath| {
        const base = std.fs.path.basename(fpath);
        const stem = if (std.mem.lastIndexOfScalar(u8, base, '.')) |idx| base[0..idx] else base;
        const out_name = try std.fmt.allocPrint(c.a, "{s}.{s}", .{ stem, output_format });
        const out = try std.fmt.allocPrint(c.a, "{s}\\{s}", .{ output_dir, out_name });
        const res = convert(c, fpath, output_format, out);
        const o = try J.newObj(c.a);
        try o.put(c.a, "input", .{ .string = base });
        if (res) |_| {
            try o.put(c.a, "output", .{ .string = out_name });
            try o.put(c.a, "status", .{ .string = "ok" });
        } else |e| {
            const err_name = if (e == error.Cli) c.err_type else if (e == error.ComFailed) "ComCallError" else @errorName(e);
            try o.put(c.a, "error", .{ .string = err_name });
            try o.put(c.a, "status", .{ .string = "failed" });
        }
        try results.append(c.a, o);
    }
    return .{ .array = results.items };
}
