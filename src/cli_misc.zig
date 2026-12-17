const std = @import("std");
const ctxmod = @import("ctx.zig");
const J = @import("json.zig");
const com = @import("com.zig");
const pathmod = @import("path.zig");
const win = @import("win.zig");
const cli = @import("cli_common.zig");
const common = @import("services/common.zig");
const pdf = @import("services/pdf.zig");
const export_svc = @import("services/export.zig");
const dump = @import("services/dump.zig");
const batch_svc = @import("services/batch.zig");
const resident_client = @import("resident_client.zig");
const resident_mod = @import("resident.zig");
const Ctx = ctxmod.Ctx;

const office_exts = pathmod.writer_exts ++ pathmod.calc_exts ++ pathmod.impress_exts;

pub fn dispatchPdf(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    const eq = std.mem.eql;
    if (eq(u8, sub, "info")) {
        c.command = "pdf.info";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "PDF 文件"), &pathmod.pdf_exts);
        try cli.emitSuccess(c, try pdf.info(c, path), null);
        return;
    }
    if (eq(u8, sub, "merge")) {
        c.command = "pdf.merge";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        if (p.pos.items.len == 0) return c.fail("ValidationError", 50, "", "至少需要一个输入文件", .{});
        const output = try p.reqOpt(&.{ "output", "o" });
        var paths: std.ArrayList([]const u8) = .empty;
        for (p.pos.items) |f| try paths.append(c.a, try pathmod.ensureInput(c, f, &pathmod.pdf_exts));
        const out = try pathmod.ensureOutput(c, output);
        const res = try pdf.merge(c, paths.items, out);
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = res });
        try data.put(c.a, "merged", .{ .int = @intCast(paths.items.len) });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "extract-pages")) {
        c.command = "pdf.extract_pages";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "PDF 文件"), &pathmod.pdf_exts);
        const pages = try p.posAt(1, "页码范围");
        const out = try pathmod.ensureOutput(c, try p.reqOpt(&.{ "output", "o" }));
        const res = try pdf.extractPages(c, path, pages, out);
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = res });
        try data.put(c.a, "pages", .{ .string = pages });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "split")) {
        c.command = "pdf.split";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "PDF 文件"), &pathmod.pdf_exts);
        const every = try p.reqOptInt(&.{ "every", "e" });
        const out_dir = try pathmod.ensureOutput(c, try p.reqOpt(&.{ "output-dir", "d" }));
        std.Io.Dir.cwd().createDirPath(c.io, out_dir) catch {};
        const results = try pdf.split(c, path, every, out_dir);
        var list: std.ArrayList(J.Value) = .empty;
        for (results) |r| try list.append(c.a, .{ .string = r });
        const data = try J.newObj(c.a);
        try data.put(c.a, "parts", .{ .int = @intCast(results.len) });
        try data.put(c.a, "files", .{ .array = list.items });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "watermark")) {
        c.command = "pdf.watermark";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "PDF 文件"), &pathmod.pdf_exts);
        const text = try p.posAt(1, "水印文字");
        const out = try pathmod.ensureOutput(c, try p.reqOpt(&.{ "output", "o" }));
        const res = try pdf.watermark(c, path, text, out);
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = res });
        try cli.emitSuccess(c, data, null);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 pdf 命令: {s}", .{sub});
}

pub fn dispatchExport(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    const eq = std.mem.eql;
    if (eq(u8, sub, "convert")) {
        c.command = "export.convert";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const file = try p.posAt(0, "源文件路径");
        const target_format = try p.posAt(1, "目标格式");
        const path = try pathmod.ensureInput(c, file, &office_exts);
        const out_path: ?[]const u8 = if (p.optNonEmpty(&.{ "output", "o" })) |o| try pathmod.ensureOutput(c, o) else null;
        const result = try export_svc.convert(c, path, target_format, out_path);
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = result });
        try data.put(c.a, "format", .{ .string = target_format });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "batch")) {
        c.command = "export.batch";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const glob_pattern = try p.posAt(0, "文件模式");
        const target_format = try p.reqOpt(&.{ "to", "t" });
        const out_dir = try pathmod.ensureOutput(c, try p.reqOpt(&.{ "output-dir", "d" }));
        const results = try export_svc.batchConvert(c, glob_pattern, target_format, out_dir);
        var total: i64 = 0;
        var ok_n: i64 = 0;
        var fail_n: i64 = 0;
        if (results == .array) {
            for (results.array) |r| {
                total += 1;
                const st = r.getStr("status") orelse "";
                if (std.mem.eql(u8, st, "ok")) ok_n += 1 else fail_n += 1;
            }
        }
        const data = try J.newObj(c.a);
        try data.put(c.a, "total", .{ .int = total });
        try data.put(c.a, "success_count", .{ .int = ok_n });
        try data.put(c.a, "failed_count", .{ .int = fail_n });
        try data.put(c.a, "results", results);
        try cli.emitSuccess(c, data, null);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 export 命令: {s}", .{sub});
}

pub fn dispatchDump(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    const eq = std.mem.eql;
    if (eq(u8, sub, "writer")) {
        c.command = "dump.writer";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const input_path = try pathmod.ensureInput(c, try p.posAt(0, "Word 文档"), &pathmod.writer_exts);
        const path_filter = if (p.pos.items.len > 1) p.pos.items[1] else "";
        const out_path = try pathmod.ensureOutput(c, try p.reqOpt(&.{ "output", "o" }));
        const count = try dump.dumpWriterToFile(c, input_path, out_path, path_filter);
        const data = try J.newObj(c.a);
        try data.put(c.a, "commands", .{ .int = count });
        try data.put(c.a, "output", .{ .string = out_path });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "impress")) {
        c.command = "dump.impress";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const input_path = try pathmod.ensureInput(c, try p.posAt(0, "PPT 文档"), &pathmod.impress_exts);
        const path_filter = if (p.pos.items.len > 1) p.pos.items[1] else "";
        const out_path = try pathmod.ensureOutput(c, try p.reqOpt(&.{ "output", "o" }));
        const count = try dump.dumpImpressToFile(c, input_path, out_path, path_filter);
        const data = try J.newObj(c.a);
        try data.put(c.a, "commands", .{ .int = count });
        try data.put(c.a, "output", .{ .string = out_path });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "batch")) {
        c.command = "dump.batch";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const in_path = try pathmod.ensureInput(c, try p.reqOpt(&.{ "input", "i" }), &[_][]const u8{".json"});
        const out_path = try pathmod.ensureOutput(c, try p.reqOpt(&.{ "output", "o" }));
        const app_type = p.optNonEmpty(&.{ "type", "t" }) orelse "writer";
        const executed = try dump.batchReplayToFile(c, app_type, in_path, out_path);
        const data = try J.newObj(c.a);
        try data.put(c.a, "executed", .{ .int = executed });
        try data.put(c.a, "output", .{ .string = out_path });
        try cli.emitSuccess(c, data, null);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 dump 命令: {s}", .{sub});
}

fn printBatchSummary(c: *Ctx, result: J.Value) void {
    const summary = result.get("summary");
    var total: i64 = 0;
    var succeeded: i64 = 0;
    var failed: i64 = 0;
    if (summary) |s| {
        total = s.getInt("total") orelse 0;
        succeeded = s.getInt("succeeded") orelse 0;
        failed = s.getInt("failed") orelse 0;
    }
    c.outf("\n共 {d} 条命令: {d} 成功, {d} 失败\n", .{ total, succeeded, failed });
    if (failed > 0) {
        if (result.get("steps")) |steps| {
            if (steps == .array) {
                for (steps.array) |step| {
                    const ok = step.getBool("success") orelse true;
                    if (ok) continue;
                    const idx = step.getInt("index") orelse 0;
                    const cmd = step.getStr("command") orelse "";
                    const err = step.get("error") orelse J.Value{ .null = {} };
                    const et = err.getStr("type") orelse "Unknown";
                    const em = err.getStr("message") orelse "";
                    c.errOutf("  [#{d}] {s}: {s}: {s}\n", .{ idx, cmd, et, em });
                }
            }
        }
    }
}

pub fn dispatchBatch(c: *Ctx, tokens: []const []const u8) !void {
    c.command = "batch";
    const p = try cli.parse(c, tokens, &.{ "stop-on-error", "s", "json", "j" });
    c.json_mode = p.has("json") or p.has("j");
    const commands_opt = p.optNonEmpty(&.{ "commands", "c" });
    const input_opt = p.optNonEmpty(&.{ "input", "i" });
    const stdin_flag = p.has("json") or p.has("j");
    const stop_on_error = p.has("stop-on-error") or p.has("s");
    var raw: ?[]const u8 = null;
    var source: []const u8 = "";
    if (commands_opt) |cs| {
        raw = cs;
        source = "--commands";
    } else if (input_opt) |f| {
        raw = win.readFileAlloc(c.a, c.io, f, 64 * 1024 * 1024) catch {
            c.errOutf("错误: 无法读取输入文件: {s}\n", .{f});
            return error.ExitSilent;
        };
        source = try std.fmt.allocPrint(c.a, "--input {s}", .{f});
    } else if (stdin_flag) {
        raw = win.readStdinAll(c.a, c.io) catch {
            c.errOut("错误: 无法读取 stdin\n");
            return error.ExitSilent;
        };
        source = "--json (stdin)";
    } else {
        c.errOut("错误: 请提供 --commands、--input 或 --json 参数。\n示例: wps batch --commands '[{\"command\":\"calc.cell-set\",\"params\":{...}}]'\n");
        return error.ExitSilent;
    }
    const raw_text = raw orelse "";
    if (common.trimWs(raw_text).len == 0) {
        c.errOut("错误: 输入为空\n");
        return error.ExitSilent;
    }
    const parsed = J.parse(c.a, common.trimWs(raw_text)) catch {
        c.errOutf("错误: JSON 解析失败 ({s}): Invalid JSON\n", .{source});
        return error.ExitSilent;
    };
    if (parsed != .array) {
        c.errOut("错误: 输入必须是 JSON 数组\n");
        return error.ExitSilent;
    }
    c.json_mode = true;
    if (parsed.array.len == 0) {
        const data = try J.newObj(c.a);
        try data.put(c.a, "steps", try J.emptyArray(c.a));
        const summary = try J.newObj(c.a);
        try summary.put(c.a, "total", .{ .int = 0 });
        try summary.put(c.a, "succeeded", .{ .int = 0 });
        try summary.put(c.a, "failed", .{ .int = 0 });
        try data.put(c.a, "summary", summary);
        try cli.emitSuccess(c, data, null);
        c.out("命令数组为空，无操作执行。\n");
        return;
    }
    if (resident_client.isRunning()) {
        if (resident_client.forwardBatch(c, parsed, stop_on_error)) |result| {
            try cli.emitSuccess(c, result, null);
            printBatchSummary(c, result);
            return;
        } else |_| {
            // fallback local
            c.err_type = "";
            c.err_msg = "";
            c.err_code = 1;
            c.err_suggestion = "";
        }
    }
    const result = try batch_svc.execute(c, parsed, stop_on_error);
    try cli.emitSuccess(c, result, null);
    printBatchSummary(c, result);
}

pub fn dispatchResident(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    const eq = std.mem.eql;
    if (eq(u8, sub, "start")) {
        c.command = "resident.start";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const port = try p.optInt(&.{ "port", "p" }, resident_client.DEFAULT_PORT);
        const host = p.optNonEmpty(&.{ "host", "h" }) orelse resident_client.DEFAULT_HOST;
        const data = try J.newObj(c.a);
        try data.put(c.a, "status", .{ .string = "starting" });
        try data.put(c.a, "host", .{ .string = host });
        try data.put(c.a, "port", .{ .int = port });
        try cli.emitSuccess(c, data, null);
        var daemon = resident_mod.Daemon{ .c = c, .port = @intCast(port), .host = host };
        try daemon.start();
        return;
    }
    if (eq(u8, sub, "stop")) {
        c.command = "resident.stop";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const port: u16 = @intCast(try p.optInt(&.{ "port", "p" }, resident_client.DEFAULT_PORT));
        const empty = try J.newObj(c.a);
        const result = try resident_client.postJson(c, port, "/shutdown", empty);
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "sessions")) {
        c.command = "resident.sessions";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const port: u16 = @intCast(try p.optInt(&.{ "port", "p" }, resident_client.DEFAULT_PORT));
        const result = try resident_client.getJson(c, port, "/sessions");
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "open")) {
        c.command = "resident.open";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文档路径"), null);
        const app_type = p.optNonEmpty(&.{ "type", "t" }) orelse "writer";
        const port: u16 = @intCast(try p.optInt(&.{ "port", "p" }, resident_client.DEFAULT_PORT));
        const req = try J.newObj(c.a);
        try req.put(c.a, "path", .{ .string = path });
        try req.put(c.a, "type", .{ .string = app_type });
        const result = try resident_client.postJson(c, port, "/open", req);
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "close")) {
        c.command = "resident.close";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const sid = try p.posAt(0, "会话 ID");
        const port: u16 = @intCast(try p.optInt(&.{ "port", "p" }, resident_client.DEFAULT_PORT));
        const req = try J.newObj(c.a);
        try req.put(c.a, "session_id", .{ .string = sid });
        const result = try resident_client.postJson(c, port, "/close", req);
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "status")) {
        c.command = "resident.status";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const port: u16 = @intCast(try p.optInt(&.{ "port", "p" }, resident_client.DEFAULT_PORT));
        const result = try resident_client.getJson(c, port, "/status");
        try cli.emitSuccess(c, result, null);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 resident 命令: {s}", .{sub});
}
