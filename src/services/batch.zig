const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const pathmod = @import("../path.zig");
const writer = @import("writer.zig");
const calc = @import("calc.zig");
const impress = @import("impress.zig");
const pdf = @import("pdf.zig");
const export_svc = @import("export.zig");
const style = @import("style.zig");
const Ctx = ctxmod.Ctx;

const OpenEntry = struct {
    path: []const u8,
    app_type: []const u8,
    session: common.Session,
};

const Executor = struct {
    c: *Ctx,
    entries: std.ArrayList(OpenEntry) = .empty,

    fn detectAppType(c: *Ctx, path: []const u8) ![]const u8 {
        const ext = pathmod.extOf(path);
        if (pathmod.hasAllowedExt(path, &[_][]const u8{ ".doc", ".docx", ".wps", ".rtf", ".txt", ".html" })) return "writer";
        if (pathmod.hasAllowedExt(path, &[_][]const u8{ ".xls", ".xlsx", ".xlsm", ".et", ".csv" })) return "calc";
        if (pathmod.hasAllowedExt(path, &[_][]const u8{ ".ppt", ".pptx", ".pps", ".dps" })) return "impress";
        return c.fail("ValidationError", 50, "", "无法识别文件类型: {s}", .{ext});
    }

    fn openFile(self: *Executor, path: []const u8, app_type_in: ?[]const u8) !com.Obj {
        const abs = try pathmod.ensureInput(self.c, path, null);
        for (self.entries.items) |e| {
            if (std.mem.eql(u8, e.path, abs)) return e.session.app;
        }
        const app_type = app_type_in orelse try detectAppType(self.c, path);
        var sess = try common.start(self.c, app_type);
        errdefer common.stop(self.c, &sess);
        if (std.mem.eql(u8, app_type, "writer")) {
            const d = common.openWriterDoc(sess.app, abs, false) catch return error.ComFailed;
            d.release();
        } else if (std.mem.eql(u8, app_type, "calc")) {
            const wb = common.openCalcWb(sess.app, abs, false) catch return error.ComFailed;
            wb.release();
        } else if (std.mem.eql(u8, app_type, "impress")) {
            const p = common.openImpressPres(sess.app, abs, false) catch return error.ComFailed;
            p.release();
        } else {
            return self.c.fail("ValidationError", 50, "", "不支持的应用类型: {s}", .{app_type});
        }
        try self.entries.append(self.c.a, .{ .path = abs, .app_type = app_type, .session = sess });
        return sess.app;
    }

    fn saveAndCloseAll(self: *Executor) void {
        for (self.entries.items) |*e| {
            if (std.mem.eql(u8, e.app_type, "writer")) {
                if (e.session.app.getObj("ActiveDocument")) |doc| {
                    defer doc.release();
                    _ = doc.call("Save", &.{}) catch {};
                    _ = doc.call("Close", &.{}) catch {};
                } else |_| {}
            } else if (std.mem.eql(u8, e.app_type, "calc")) {
                if (e.session.app.getObj("ActiveWorkbook")) |wb| {
                    defer wb.release();
                    _ = wb.call("Save", &.{}) catch {};
                    _ = wb.call("Close", &.{}) catch {};
                } else |_| {}
            } else if (std.mem.eql(u8, e.app_type, "impress")) {
                if (e.session.app.getObj("ActivePresentation")) |pres| {
                    defer pres.release();
                    _ = pres.call("Save", &.{}) catch {};
                    _ = pres.call("Close", &.{}) catch {};
                } else |_| {}
            }
            common.stop(self.c, &e.session);
        }
        self.entries.clearRetainingCapacity();
    }

    fn getStr(self: *Executor, params: J.Value, key: []const u8) ![]const u8 {
        _ = self;
        return params.getStr(key) orelse "";
    }

    fn reqStr(self: *Executor, params: J.Value, key: []const u8) ![]const u8 {
        return params.getStr(key) orelse self.c.fail("ValidationError", 50, "", "缺少参数: {s}", .{key});
    }

    fn reqInt(self: *Executor, params: J.Value, key: []const u8) !i64 {
        return params.getInt(key) orelse self.c.fail("ValidationError", 50, "", "缺少参数: {s}", .{key});
    }

    fn optStr(self: *Executor, params: J.Value, key: []const u8) ?[]const u8 {
        _ = self;
        const v = params.get(key) orelse return null;
        return switch (v) {
            .string => |s| s,
            .null => null,
            else => null,
        };
    }

    fn optFloat(self: *Executor, params: J.Value, key: []const u8) ?f64 {
        _ = self;
        return params.getFloat(key);
    }

    fn handle(self: *Executor, command: []const u8, params: J.Value) !J.Value {
        const c = self.c;
        const eq = std.mem.eql;
        // ── Writer ──
        if (eq(u8, command, "writer.info")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            return writer.info(c, file);
        }
        if (eq(u8, command, "writer.replace")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "writer");
            const old = try self.reqStr(params, "old");
            const new = try self.reqStr(params, "new");
            const wildcard = params.getBool("wildcard") orelse false;
            const case = params.getBool("case") orelse false;
            const count = try writer.textReplace(c, app, old, new, wildcard, case);
            const o = try J.newObj(c.a);
            try o.put(c.a, "replaced", .{ .int = count });
            return o;
        }
        if (eq(u8, command, "writer.count")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "writer");
            return writer.textCount(c, app);
        }
        if (eq(u8, command, "writer.table-get")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "writer");
            const data = try writer.tableGet(c, app, params.getInt("index") orelse 1);
            const o = try J.newObj(c.a);
            try o.put(c.a, "data", data);
            return o;
        }
        if (eq(u8, command, "writer.table-insert")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "writer");
            const rows = try self.reqInt(params, "rows");
            const cols = try self.reqInt(params, "cols");
            const idx = try writer.tableInsert(c, app, rows, cols, params.get("data"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "table_index", .{ .int = idx });
            return o;
        }
        if (eq(u8, command, "writer.image-insert")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "writer");
            const image = try pathmod.ensureInput(c, try self.reqStr(params, "image"), null);
            try writer.imageInsert(c, app, image, params.getFloat("width"), params.getFloat("height"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (eq(u8, command, "writer.page-setup")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "writer");
            try writer.pageSetup(c, app, params.getFloat("width_mm"), params.getFloat("height_mm"), params.getFloat("margin_top"), params.getFloat("margin_bottom"), params.getFloat("margin_left"), params.getFloat("margin_right"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (eq(u8, command, "writer.style-apply")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "writer");
            const preset = params.getStr("preset") orelse "";
            try style.applyPreset(c, app, preset);
            const o = try J.newObj(c.a);
            try o.put(c.a, "preset", .{ .string = preset });
            return o;
        }
        if (eq(u8, command, "writer.export-pdf")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "writer");
            const output = try pathmod.ensureOutput(c, try self.reqStr(params, "output"));
            try writer.exportPdf(c, app, output);
            const o = try J.newObj(c.a);
            try o.put(c.a, "output", .{ .string = output });
            return o;
        }
        if (eq(u8, command, "writer.new")) {
            const out = if (self.optStr(params, "output")) |p| try pathmod.ensureOutput(c, p) else null;
            const path = try writer.newDoc(c, out);
            const o = try J.newObj(c.a);
            try o.put(c.a, "path", .{ .string = path });
            return o;
        }
        // ── Calc ──
        if (eq(u8, command, "calc.info")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            return calc.info(c, file);
        }
        if (eq(u8, command, "calc.cell-get")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "calc");
            const ref = try self.reqStr(params, "ref");
            const val = try calc.cellGet(c, app, ref, self.optStr(params, "sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "value", val);
            return o;
        }
        if (eq(u8, command, "calc.cell-set")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "calc");
            const ref = try self.reqStr(params, "ref");
            const value = params.get("value") orelse return c.fail("ValidationError", 50, "", "缺少参数: value", .{});
            try calc.cellSet(c, app, ref, value, self.optStr(params, "sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (eq(u8, command, "calc.cell-range")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "calc");
            const ref = try self.reqStr(params, "ref");
            const data = try calc.rangeGet(c, app, ref, self.optStr(params, "sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "data", data);
            return o;
        }
        if (eq(u8, command, "calc.cell-formula")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "calc");
            const ref = try self.reqStr(params, "ref");
            const formula = try self.reqStr(params, "formula");
            try calc.cellFormula(c, app, ref, formula, self.optStr(params, "sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (eq(u8, command, "calc.chart-create")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "calc");
            const data_range = try self.reqStr(params, "data_range");
            const chart_type = params.getStr("chart_type") orelse "bar";
            const title = params.getStr("title") orelse "";
            const idx = try calc.chartCreate(c, app, data_range, chart_type, title, self.optStr(params, "sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "chart_index", .{ .int = idx });
            return o;
        }
        if (eq(u8, command, "calc.sort")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "calc");
            const range_ref = params.getStr("range_ref") orelse "A1:Z1000";
            const by_col = try self.reqStr(params, "by_col");
            const order = params.getStr("order") orelse "asc";
            try calc.sortRange(c, app, if (range_ref.len > 0) range_ref else "A1:Z1000", by_col, order, self.optStr(params, "sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (eq(u8, command, "calc.export-csv")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            const output = try pathmod.ensureOutput(c, try self.reqStr(params, "output"));
            const res = try export_svc.convert(c, file, "csv", output);
            const o = try J.newObj(c.a);
            try o.put(c.a, "output", .{ .string = res });
            return o;
        }
        if (eq(u8, command, "calc.sheet-list")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "calc");
            const sheets = try calc.sheetList(c, app);
            const o = try J.newObj(c.a);
            try o.put(c.a, "sheets", sheets);
            return o;
        }
        if (eq(u8, command, "calc.new")) {
            const out = if (self.optStr(params, "output")) |p| try pathmod.ensureOutput(c, p) else null;
            const path = try calc.newWorkbook(c, out);
            const o = try J.newObj(c.a);
            try o.put(c.a, "path", .{ .string = path });
            return o;
        }
        // ── Impress ──
        if (eq(u8, command, "impress.info")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            return impress.info(c, file);
        }
        if (eq(u8, command, "impress.slide-list")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "impress");
            const slides = try impress.slideList(c, app);
            const o = try J.newObj(c.a);
            try o.put(c.a, "slides", slides);
            return o;
        }
        if (eq(u8, command, "impress.slide-add")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "impress");
            const layout = params.getInt("layout") orelse 1;
            const at: ?i64 = params.getInt("at");
            const title = params.getStr("title") orelse "";
            const idx = try impress.slideAdd(c, app, layout, at, title);
            const o = try J.newObj(c.a);
            try o.put(c.a, "slide_index", .{ .int = idx });
            return o;
        }
        if (eq(u8, command, "impress.slide-delete")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "impress");
            try impress.slideDelete(c, app, try self.reqInt(params, "index"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (eq(u8, command, "impress.text-get")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "impress");
            const text = try impress.textGet(c, app, try self.reqInt(params, "slide_idx"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "text", .{ .string = text });
            return o;
        }
        if (eq(u8, command, "impress.text-set")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "impress");
            try impress.textSet(c, app, try self.reqInt(params, "slide_idx"), params.getStr("placeholder") orelse "title", params.getStr("text") orelse "");
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (eq(u8, command, "impress.image-insert")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "impress");
            const image = try pathmod.ensureInput(c, try self.reqStr(params, "image"), null);
            try impress.imageInsert(c, app, try self.reqInt(params, "slide_idx"), image, 100, 100, params.getFloat("width"), params.getFloat("height"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (eq(u8, command, "impress.export-pdf")) {
            const app = try self.openFile(try self.reqStr(params, "file"), "impress");
            const output = try pathmod.ensureOutput(c, try self.reqStr(params, "output"));
            try impress.exportPdf(c, app, output);
            const o = try J.newObj(c.a);
            try o.put(c.a, "output", .{ .string = output });
            return o;
        }
        if (eq(u8, command, "impress.new")) {
            const out = if (self.optStr(params, "output")) |p| try pathmod.ensureOutput(c, p) else null;
            const path = try impress.newPres(c, out);
            const o = try J.newObj(c.a);
            try o.put(c.a, "path", .{ .string = path });
            return o;
        }
        // ── PDF ──
        if (eq(u8, command, "pdf.info")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            return pdf.info(c, file);
        }
        if (eq(u8, command, "pdf.merge")) {
            const files_v = params.get("files") orelse return c.fail("ValidationError", 50, "", "缺少参数: files", .{});
            if (files_v != .array) return c.fail("ValidationError", 50, "", "files 必须是数组", .{});
            var paths: std.ArrayList([]const u8) = .empty;
            for (files_v.array) |fv| {
                const f = switch (fv) { .string => |s| s, else => continue };
                try paths.append(c.a, try pathmod.ensureInput(c, f, null));
            }
            const output = try pathmod.ensureOutput(c, try self.reqStr(params, "output"));
            const res = try pdf.merge(c, paths.items, output);
            const o = try J.newObj(c.a);
            try o.put(c.a, "output", .{ .string = res });
            return o;
        }
        if (eq(u8, command, "pdf.split")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            const output_dir = try pathmod.ensureOutput(c, try self.reqStr(params, "output_dir"));
            std.Io.Dir.cwd().createDirPath(c.io, output_dir) catch {};
            const files = try pdf.split(c, file, try self.reqInt(params, "every"), output_dir);
            var list: std.ArrayList(J.Value) = .empty;
            for (files) |f| try list.append(c.a, .{ .string = f });
            const o = try J.newObj(c.a);
            try o.put(c.a, "files", .{ .array = list.items });
            return o;
        }
        if (eq(u8, command, "pdf.watermark")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            const output = try pathmod.ensureOutput(c, try self.reqStr(params, "output"));
            const res = try pdf.watermark(c, file, try self.reqStr(params, "text"), output);
            const o = try J.newObj(c.a);
            try o.put(c.a, "output", .{ .string = res });
            return o;
        }
        if (eq(u8, command, "pdf.extract-pages")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            const output = try pathmod.ensureOutput(c, try self.reqStr(params, "output"));
            const res = try pdf.extractPages(c, file, try self.reqStr(params, "pages"), output);
            const o = try J.newObj(c.a);
            try o.put(c.a, "output", .{ .string = res });
            return o;
        }
        // ── Export ──
        if (eq(u8, command, "export.convert")) {
            const file = try pathmod.ensureInput(c, try self.reqStr(params, "file"), null);
            const fmt = try self.reqStr(params, "format");
            const output: ?[]const u8 = if (self.optStr(params, "output")) |p| try pathmod.ensureOutput(c, p) else null;
            const res = try export_svc.convert(c, file, fmt, output);
            const o = try J.newObj(c.a);
            try o.put(c.a, "output", .{ .string = res });
            return o;
        }
        if (eq(u8, command, "export.batch")) {
            const pattern = try self.reqStr(params, "pattern");
            const fmt = try self.reqStr(params, "format");
            const output_dir = try pathmod.ensureOutput(c, try self.reqStr(params, "output_dir"));
            const results = try export_svc.batchConvert(c, pattern, fmt, output_dir);
            const o = try J.newObj(c.a);
            try o.put(c.a, "converted", .{ .int = if (results == .array) @intCast(results.array.len) else 0 });
            try o.put(c.a, "files", results);
            return o;
        }
        return c.fail("ValidationError", 50, "", "未知命令: {s}", .{command});
    }
};

pub fn execute(c: *Ctx, commands: J.Value, stop_on_error: bool) !J.Value {
    if (commands != .array) return c.fail("ValidationError", 50, "", "输入必须是 JSON 数组", .{});
    const out = try J.newObj(c.a);
    var steps: std.ArrayList(J.Value) = .empty;
    var succeeded: i64 = 0;
    var failed: i64 = 0;
    var ex = Executor{ .c = c };
    defer ex.saveAndCloseAll();
    for (commands.array, 0..) |cmd_v, i| {
        const step = try J.newObj(c.a);
        try step.put(c.a, "index", .{ .int = @intCast(i) });
        if (cmd_v != .object) {
            try step.put(c.a, "success", .{ .bool = false });
            try step.put(c.a, "command", .{ .string = "" });
            const err = try J.newObj(c.a);
            try err.put(c.a, "type", .{ .string = "ValidationError" });
            try err.put(c.a, "message", .{ .string = "命令项必须是对象" });
            try step.put(c.a, "error", err);
            try steps.append(c.a, step);
            failed += 1;
            if (stop_on_error) break;
            continue;
        }
        const cmd_name = cmd_v.getStr("command") orelse "";
        const params = cmd_v.get("params") orelse try J.newObj(c.a);
        if (cmd_name.len == 0) {
            try step.put(c.a, "success", .{ .bool = false });
            try step.put(c.a, "command", .{ .string = "" });
            const err = try J.newObj(c.a);
            try err.put(c.a, "type", .{ .string = "ValidationError" });
            try err.put(c.a, "message", .{ .string = "缺少 command 字段" });
            try step.put(c.a, "error", err);
            try steps.append(c.a, step);
            failed += 1;
            if (stop_on_error) break;
            continue;
        }
        const res = ex.handle(cmd_name, params);
        if (res) |result_val| {
            try step.put(c.a, "success", .{ .bool = true });
            try step.put(c.a, "command", .{ .string = cmd_name });
            try step.put(c.a, "result", result_val);
            succeeded += 1;
        } else |e| {
            const err_type = if (e == error.Cli) (if (c.err_type.len > 0) c.err_type else "Error") else if (e == error.ComFailed) "ComCallError" else @errorName(e);
            const raw_msg = if (e == error.Cli) c.err_msg else if (e == error.ComFailed) com.lastError() else @errorName(e);
            const safe_msg = pathmod.redact(c, raw_msg);
            try step.put(c.a, "success", .{ .bool = false });
            try step.put(c.a, "command", .{ .string = cmd_name });
            const err = try J.newObj(c.a);
            try err.put(c.a, "type", .{ .string = err_type });
            try err.put(c.a, "message", .{ .string = safe_msg });
            if (e == error.Cli and c.err_type.len > 0) {
                try err.put(c.a, "code", .{ .int = c.err_code });
                if (c.err_suggestion.len > 0) try err.put(c.a, "suggestion", .{ .string = c.err_suggestion });
            }
            try step.put(c.a, "error", err);
            failed += 1;
            c.err_type = "";
            c.err_msg = "";
            c.err_code = 1;
            c.err_suggestion = "";
        }
        try steps.append(c.a, step);
        if (failed > 0 and stop_on_error and step.getBool("success") == false) break;
    }
    try out.put(c.a, "steps", .{ .array = steps.items });
    const summary = try J.newObj(c.a);
    try summary.put(c.a, "total", .{ .int = @intCast(commands.array.len) });
    try summary.put(c.a, "succeeded", .{ .int = succeeded });
    try summary.put(c.a, "failed", .{ .int = failed });
    try out.put(c.a, "summary", summary);
    return out;
}
