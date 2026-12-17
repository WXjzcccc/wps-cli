const std = @import("std");
const ctxmod = @import("ctx.zig");
const J = @import("json.zig");
const com = @import("com.zig");
const pathmod = @import("path.zig");
const cli = @import("cli_common.zig");
const common = @import("services/common.zig");
const calc = @import("services/calc.zig");
const export_svc = @import("services/export.zig");
const validate = @import("services/validate.zig");
const diagnostics = @import("services/diagnostics.zig");
const resolver = @import("services/path_resolver.zig");
const Ctx = ctxmod.Ctx;

pub fn dispatch(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    const eq = std.mem.eql;
    if (eq(u8, sub, "new")) {
        c.command = "calc.new";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const out_path: ?[]const u8 = if (p.optNonEmpty(&.{ "output", "o" })) |o| try pathmod.ensureOutput(c, o) else null;
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = try calc.newWorkbook(c, out_path) });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "info")) {
        c.command = "calc.info";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        try cli.emitSuccess(c, try calc.info(c, path), null);
        return;
    }
    if (eq(u8, sub, "sheet-list")) {
        c.command = "calc.sheet_list";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        var s = try calc.openSession(c, path, true);
        defer common.stop(c, &s);
        const hdr = [_][]const u8{ "index", "name" };
        try cli.emitSuccess(c, try calc.sheetList(c, s.app), &hdr);
        return;
    }
    if (eq(u8, sub, "cell-get")) {
        c.command = "calc.cell_get";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const ref = try p.posAt(1, "单元格引用");
        const sheet = p.optNonEmpty(&.{ "sheet", "s" });
        var s = try calc.openSession(c, path, true);
        defer common.stop(c, &s);
        const value = try calc.cellGet(c, s.app, ref, sheet);
        const data = try J.newObj(c.a);
        try data.put(c.a, "ref", .{ .string = ref });
        try data.put(c.a, "value", value);
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "cell-set")) {
        c.command = "calc.cell_set";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const ref = try p.posAt(1, "单元格引用");
        const value = try p.posAt(2, "值");
        const sheet = p.optNonEmpty(&.{ "sheet", "s" });
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        try calc.cellSet(c, s.app, ref, .{ .string = value }, sheet);
        _ = try calc.saveWorkbook(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "ref", .{ .string = ref });
        try data.put(c.a, "value", .{ .string = value });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "cell-range")) {
        c.command = "calc.cell_range";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const ref = try p.posAt(1, "区域引用");
        const sheet = p.optNonEmpty(&.{ "sheet", "s" });
        var s = try calc.openSession(c, path, true);
        defer common.stop(c, &s);
        const values = try calc.rangeGet(c, s.app, ref, sheet);
        var rows: i64 = 0;
        var cols: i64 = 0;
        if (values == .array) {
            rows = @intCast(values.array.len);
            if (rows > 0 and values.array[0] == .array) cols = @intCast(values.array[0].array.len);
        }
        const data = try J.newObj(c.a);
        try data.put(c.a, "range", .{ .string = ref });
        try data.put(c.a, "values", values);
        try data.put(c.a, "rows", .{ .int = rows });
        try data.put(c.a, "cols", .{ .int = cols });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "cell-formula")) {
        c.command = "calc.cell_formula";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const ref = try p.posAt(1, "单元格引用");
        const formula = try p.posAt(2, "公式");
        const sheet = p.optNonEmpty(&.{ "sheet", "s" });
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        try calc.cellFormula(c, s.app, ref, formula, sheet);
        _ = try calc.saveWorkbook(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "ref", .{ .string = ref });
        try data.put(c.a, "formula", .{ .string = formula });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "chart-create")) {
        c.command = "calc.chart_create";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const data_range = try p.reqOpt(&.{ "data", "d" });
        const chart_type = p.optNonEmpty(&.{ "type", "t" }) orelse "bar";
        const title = p.optNonEmpty(&.{"title"}) orelse "";
        const sheet = p.optNonEmpty(&.{ "sheet", "s" });
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        const idx = try calc.chartCreate(c, s.app, data_range, chart_type, title, sheet);
        _ = try calc.saveWorkbook(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "chart_index", .{ .int = idx });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "sort")) {
        c.command = "calc.sort";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const by = try p.reqOpt(&.{ "by", "b" });
        const order = p.optNonEmpty(&.{"order"}) orelse "asc";
        const range_ref = p.optNonEmpty(&.{ "range", "r" }) orelse "A1:Z1000";
        const sheet = p.optNonEmpty(&.{ "sheet", "s" });
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        try calc.sortRange(c, s.app, range_ref, by, order, sheet);
        _ = try calc.saveWorkbook(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "sorted_by", .{ .string = by });
        try data.put(c.a, "order", .{ .string = order });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "export-csv")) {
        c.command = "calc.export_csv";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const out_path: ?[]const u8 = if (p.optNonEmpty(&.{ "output", "o" })) |o| try pathmod.ensureOutput(c, o) else null;
        const result = try export_svc.convert(c, path, "csv", out_path);
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = result });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "validate")) {
        c.command = "calc.validate";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        try cli.emitSuccess(c, try validate.validateCalc(c, path), null);
        return;
    }
    if (eq(u8, sub, "refresh")) {
        c.command = "calc.refresh";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const field = p.optNonEmpty(&.{ "field", "f" }) orelse "all";
        if (!eq(u8, field, "all") and !eq(u8, field, "pivot"))
            return c.fail("ValidationError", 50, "可选: all, pivot", "不支持的刷新类型: {s}", .{field});
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        const result = try calc.refresh(c, s.app, if (!eq(u8, field, "all")) field else null);
        _ = try calc.saveWorkbook(c, s.app, null);
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "view")) {
        const p = try cli.parse(c, tokens, &.{});
        const view_type = if (p.pos.items.len > 1) p.pos.items[1] else "summary";
        c.command = try std.fmt.allocPrint(c.a, "calc.view_{s}", .{view_type});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        var s = try calc.openSession(c, path, true);
        defer common.stop(c, &s);
        var result: J.Value = undefined;
        if (eq(u8, view_type, "summary")) {
            result = try calc.summarize(c, s.app);
        } else if (eq(u8, view_type, "issues")) {
            result = try diagnostics.diagnoseCalc(c, s.app);
            result = try cli.filterBySubtype(c, result, p.optNonEmpty(&.{ "type", "t" }) orelse "");
        } else if (eq(u8, view_type, "sheets")) {
            result = try calc.sheetList(c, s.app);
        } else if (eq(u8, view_type, "annotated")) {
            result = try calc.annotate(c, s.app);
        } else if (eq(u8, view_type, "stats")) {
            result = try calc.getStats(c, s.app);
        } else {
            return c.fail("ValidationError", 50, "可选: summary, issues, sheets, annotated, stats", "不支持的视图类型: {s}", .{view_type});
        }
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "get")) {
        c.command = "calc.get";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const expr = try p.posAt(1, "元素路径");
        var s = try calc.openSession(c, path, true);
        defer common.stop(c, &s);
        const obj = try resolver.resolveCalc(c, s.app, expr);
        defer obj.release();
        var value: J.Value = .null;
        if (obj.get("Value")) |v| {
            value = common.valueToJsonNum(c.a, v) catch .null;
        } else |_| {}
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = expr });
        try data.put(c.a, "value", value);
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "conditional-format-add")) {
        c.command = "calc.conditional_format_add";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const range_ref = try p.reqOpt(&.{ "range", "r" });
        const cf_type = p.optNonEmpty(&.{ "type", "t" }) orelse "cellvalue";
        const op = p.optNonEmpty(&.{ "op", "p" }) orelse "greaterthan";
        const f1 = p.optNonEmpty(&.{ "formula1", "f1" }) orelse "";
        const f2 = p.optNonEmpty(&.{ "formula2", "f2" }) orelse "";
        const sheet = p.optNonEmpty(&.{ "sheet", "s" });
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        const idx = try calc.conditionalFormatAdd(c, s.app, range_ref, cf_type, op, f1, f2, sheet);
        _ = try calc.saveWorkbook(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "index", .{ .int = idx });
        try data.put(c.a, "range", .{ .string = range_ref });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "conditional-format-list")) {
        c.command = "calc.conditional_format_list";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        var s = try calc.openSession(c, path, true);
        defer common.stop(c, &s);
        try cli.emitSuccess(c, try calc.conditionalFormatList(c, s.app, p.optNonEmpty(&.{"sheet"})), null);
        return;
    }
    if (eq(u8, sub, "conditional-format-delete")) {
        c.command = "calc.conditional_format_delete";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const index = try p.reqOptInt(&.{ "index", "i" });
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        try calc.conditionalFormatDelete(c, s.app, index, p.optNonEmpty(&.{"sheet"}));
        _ = try calc.saveWorkbook(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "deleted_index", .{ .int = index });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "data-validation-add")) {
        c.command = "calc.data_validation_add";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const range_ref = try p.reqOpt(&.{ "range", "r" });
        const vtype = p.optNonEmpty(&.{ "type", "t" }) orelse "list";
        const f1 = p.optNonEmpty(&.{ "formula1", "f1" }) orelse "";
        const f2 = p.optNonEmpty(&.{ "formula2", "f2" }) orelse "";
        const alert_style = p.optNonEmpty(&.{ "alert", "a" }) orelse "stop";
        const message = p.optNonEmpty(&.{ "message", "m" }) orelse "";
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        try calc.dataValidationAdd(c, s.app, range_ref, vtype, f1, f2, alert_style, message, p.optNonEmpty(&.{"sheet"}));
        _ = try calc.saveWorkbook(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "range", .{ .string = range_ref });
        try data.put(c.a, "type", .{ .string = vtype });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "data-validation-list")) {
        c.command = "calc.data_validation_list";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        var s = try calc.openSession(c, path, true);
        defer common.stop(c, &s);
        try cli.emitSuccess(c, try calc.dataValidationList(c, s.app, p.optNonEmpty(&.{"sheet"})), null);
        return;
    }
    if (eq(u8, sub, "sparkline-add")) {
        c.command = "calc.sparkline_add";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.calc_exts);
        const range_ref = try p.reqOpt(&.{ "range", "r" });
        const source = try p.reqOpt(&.{ "source", "d" });
        const stype = p.optNonEmpty(&.{ "type", "t" }) orelse "line";
        var s = try calc.openSession(c, path, false);
        defer common.stop(c, &s);
        const idx = try calc.sparklineAdd(c, s.app, range_ref, stype, source, p.optNonEmpty(&.{"sheet"}));
        _ = try calc.saveWorkbook(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "sparkline_index", .{ .int = idx });
        try data.put(c.a, "range", .{ .string = range_ref });
        try cli.emitSuccess(c, data, null);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 calc 命令: {s}", .{sub});
}
