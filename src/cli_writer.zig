const std = @import("std");
const ctxmod = @import("ctx.zig");
const J = @import("json.zig");
const com = @import("com.zig");
const pathmod = @import("path.zig");
const cli = @import("cli_common.zig");
const common = @import("services/common.zig");
const writer = @import("services/writer.zig");
const style = @import("services/style.zig");
const template = @import("services/template.zig");
const validate = @import("services/validate.zig");
const diagnostics = @import("services/diagnostics.zig");
const resolver = @import("services/path_resolver.zig");
const Ctx = ctxmod.Ctx;
const Session = common.Session;

fn cpLen(s: []const u8) usize {
    return std.unicode.utf8CountCodepoints(s) catch s.len;
}

fn finishWriterSet(c: *Ctx, out: J.Value) !void {
    _ = c;
    _ = out;
}

pub fn dispatch(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    const eq = std.mem.eql;
    if (eq(u8, sub, "new")) {
        c.command = "writer.new";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const output = p.optNonEmpty(&.{ "output", "o" });
        const out_path: ?[]const u8 = if (output) |o| try pathmod.ensureOutput(c, o) else null;
        const res = try writer.newDoc(c, out_path);
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = res });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "info")) {
        c.command = "writer.info";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        try cli.emitSuccess(c, try writer.info(c, path), null);
        return;
    }
    if (eq(u8, sub, "replace")) {
        c.command = "writer.replace";
        const p = try cli.parse(c, tokens, &.{ "wildcard", "w", "case" });
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const old = try p.posAt(1, "查找文本");
        const new_text = try p.posAt(2, "替换文本");
        if (cpLen(old) > pathmod.MAX_REPLACE_TEXT_LEN or cpLen(new_text) > pathmod.MAX_REPLACE_TEXT_LEN)
            return c.fail("ValidationError", 50, "", "查找/替换文本长度不能超过 {d} 字符", .{pathmod.MAX_REPLACE_TEXT_LEN});
        if (old.len == 0) return c.fail("ValidationError", 50, "", "查找文本不能为空", .{});
        const wildcard = p.has("wildcard") or p.has("w");
        const case = p.has("case");
        if (wildcard) {
            var i: usize = 0;
            while (i + 1 < new_text.len) : (i += 1) {
                if (new_text[i] == '\\' and new_text[i + 1] >= '1' and new_text[i + 1] <= '9') {
                    return c.fail("ValidationError", 50, "", "通配符替换模式中不允许使用反向引用 (\\1-\\9)，可能导致内容指数级膨胀", .{});
                }
            }
        }
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        const count = try writer.textReplace(c, s.app, old, new_text, wildcard, case);
        _ = try writer.saveDoc(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "replaced", .{ .int = count });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "count")) {
        c.command = "writer.count";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        var s = try writer.openSession(c, path, true);
        defer common.stop(c, &s);
        try cli.emitSuccess(c, try writer.textCount(c, s.app), null);
        return;
    }
    if (eq(u8, sub, "table-insert")) {
        c.command = "writer.table_insert";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const rows = try p.reqOptInt(&.{ "rows", "r" });
        const cols = try p.reqOptInt(&.{ "cols", "c" });
        if (rows <= 0 or cols <= 0) return c.fail("ValidationError", 50, "", "rows / cols 必须为正整数", .{});
        var data_val: ?J.Value = null;
        if (p.optNonEmpty(&.{ "data", "d" })) |ds| {
            data_val = J.parse(c.a, ds) catch return c.fail("ValidationError", 50, "", "--data 必须是合法 JSON: {s}", .{J.lastError()});
        }
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        _ = writer.tableInsert(c, s.app, rows, cols, data_val) catch |e| return e;
        _ = try writer.saveDoc(c, s.app, null);
        // 对标原版：WPS 的 Table 对象不暴露 Index 属性，原版返回 AttributeError
        return c.fail("AttributeError", 1, "", "Add.Index", .{});
    }
    if (eq(u8, sub, "table-get")) {
        c.command = "writer.table_get";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const index = try p.optInt(&.{ "index", "i" }, 1);
        var s = try writer.openSession(c, path, true);
        defer common.stop(c, &s);
        const res = try writer.tableGet(c, s.app, index);
        const data = try J.newObj(c.a);
        try data.put(c.a, "data", res);
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "image-insert")) {
        c.command = "writer.image_insert";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const image = try pathmod.ensureInput(c, try p.reqOpt(&.{ "image", "i" }), null);
        const width = try p.optFloat(&.{ "width", "w" }, 0);
        const height = try p.optFloat(&.{ "height", "h" }, 0);
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        try writer.imageInsert(c, s.app, image, if (width != 0) width else null, if (height != 0) height else null);
        _ = try writer.saveDoc(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "image", .{ .string = image });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "page-setup")) {
        c.command = "writer.page_setup";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const width = try p.optFloat(&.{"width"}, 210);
        const height = try p.optFloat(&.{"height"}, 297);
        const mt = try p.optFloat(&.{"margin-top"}, 25.4);
        const mb = try p.optFloat(&.{"margin-bottom"}, 25.4);
        const ml = try p.optFloat(&.{"margin-left"}, 31.75);
        const mr = try p.optFloat(&.{"margin-right"}, 31.75);
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        try writer.pageSetup(c, s.app, width, height, mt, mb, ml, mr);
        _ = try writer.saveDoc(c, s.app, null);
        try cli.emitSuccess(c, .null, null);
        return;
    }
    if (eq(u8, sub, "export-pdf")) {
        c.command = "writer.export_pdf";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const out_path = if (p.optNonEmpty(&.{ "output", "o" })) |o| try pathmod.ensureOutput(c, o) else try pathmod.withSuffix(c.a, path, "pdf");
        var s = try writer.openSession(c, path, true);
        defer common.stop(c, &s);
        try writer.exportPdf(c, s.app, out_path);
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = out_path });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "style-apply")) {
        c.command = "writer.style_apply";
        const p = try cli.parse(c, tokens, &.{ "list", "l" });
        c.json_mode = p.has("json") or p.has("j");
        if (p.has("list")) {
            const data = try J.newObj(c.a);
            try data.put(c.a, "presets", try style.listPresets(c));
            try cli.emitSuccess(c, data, null);
            return;
        }
        const file = try p.posAt(0, "文件");
        const preset = try p.posAt(1, "样式预设名称");
        const path = try pathmod.ensureInput(c, file, &pathmod.writer_exts);
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        try style.applyPreset(c, s.app, preset);
        _ = try writer.saveDoc(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "preset", .{ .string = preset });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "merge")) {
        c.command = "writer.merge";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const ds = try p.reqOpt(&.{ "data", "d" });
        const parsed = J.parse(c.a, ds) catch return c.fail("ValidationError", 50, "", "--data 必须是合法 JSON: {s}", .{J.lastError()});
        if (parsed != .object) return c.fail("ValidationError", 50, "", "--data 必须是 JSON 对象（键值对）", .{});
        for (parsed.object.items) |e| {
            if (e.value != .string) return c.fail("ValidationError", 50, "", "--data 中所有值必须是字符串类型", .{});
        }
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        const result = try template.fill(c, s.app, parsed);
        const out_path = if (p.optNonEmpty(&.{ "output", "o" })) |o| try pathmod.ensureOutput(c, o) else path;
        _ = try writer.saveDoc(c, s.app, out_path);
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "validate")) {
        c.command = "writer.validate";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        try cli.emitSuccess(c, try validate.validateWriter(c, path), null);
        return;
    }
    if (eq(u8, sub, "refresh")) {
        c.command = "writer.refresh";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const field = p.optNonEmpty(&.{ "field", "f" }) orelse "all";
        if (!eq(u8, field, "all") and !eq(u8, field, "toc") and !eq(u8, field, "page"))
            return c.fail("ValidationError", 50, "可选: all, toc, page", "不支持的字段类型: {s}", .{field});
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        const result = try writer.refreshFields(c, s.app, if (!eq(u8, field, "all")) field else null);
        _ = try writer.saveDoc(c, s.app, null);
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "formfield-list")) {
        c.command = "writer.formfield_list";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        var s = try writer.openSession(c, path, true);
        defer common.stop(c, &s);
        const hdr = [_][]const u8{ "index", "name", "type", "result" };
        try cli.emitSuccess(c, try writer.formfieldList(c, s.app), &hdr);
        return;
    }
    if (eq(u8, sub, "formfield-get")) {
        c.command = "writer.formfield_get";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const index = try p.reqOptInt(&.{ "index", "i" });
        var s = try writer.openSession(c, path, true);
        defer common.stop(c, &s);
        try cli.emitSuccess(c, try writer.formfieldGet(c, s.app, index), null);
        return;
    }
    if (eq(u8, sub, "formfield-set")) {
        c.command = "writer.formfield_set";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const index = try p.reqOptInt(&.{ "index", "i" });
        const value = try p.reqOpt(&.{ "value", "v" });
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        try writer.formfieldSet(c, s.app, index, value);
        _ = try writer.saveDoc(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "index", .{ .int = index });
        try data.put(c.a, "value", .{ .string = value });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "contentcontrol-list")) {
        c.command = "writer.contentcontrol_list";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        var s = try writer.openSession(c, path, true);
        defer common.stop(c, &s);
        const hdr = [_][]const u8{ "index", "title", "tag", "type", "text" };
        try cli.emitSuccess(c, try writer.contentControlList(c, s.app), &hdr);
        return;
    }
    if (eq(u8, sub, "contentcontrol-set")) {
        c.command = "writer.contentcontrol_set";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const index = try p.reqOptInt(&.{ "index", "i" });
        const text = try p.reqOpt(&.{ "text", "t" });
        var s = try writer.openSession(c, path, false);
        defer common.stop(c, &s);
        try writer.contentControlSet(c, s.app, index, text);
        _ = try writer.saveDoc(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "index", .{ .int = index });
        try data.put(c.a, "text", .{ .string = text });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "view")) {
        const p = try cli.parse(c, tokens, &.{});
        const view_type = if (p.pos.items.len > 1) p.pos.items[1] else "summary";
        c.command = try std.fmt.allocPrint(c.a, "writer.view_{s}", .{view_type});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        var s = try writer.openSession(c, path, true);
        defer common.stop(c, &s);
        var result: J.Value = undefined;
        if (eq(u8, view_type, "summary")) {
            result = try writer.summarize(c, s.app);
        } else if (eq(u8, view_type, "issues")) {
            result = try diagnostics.diagnoseWriter(c, s.app);
            result = try cli.filterBySubtype(c, result, p.optNonEmpty(&.{ "type", "t" }) orelse "");
        } else if (eq(u8, view_type, "outline")) {
            const sum = try writer.summarize(c, s.app);
            result = sum.get("headings") orelse try J.emptyArray(c.a);
        } else if (eq(u8, view_type, "annotated")) {
            result = try writer.annotate(c, s.app);
        } else if (eq(u8, view_type, "stats")) {
            result = try writer.getStats(c, s.app);
        } else {
            return c.fail("ValidationError", 50, "可选: summary, issues, outline, annotated, stats", "不支持的视图类型: {s}", .{view_type});
        }
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "get")) {
        c.command = "writer.get";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.writer_exts);
        const expr = try p.posAt(1, "元素路径");
        var s = try writer.openSession(c, path, true);
        defer common.stop(c, &s);
        const obj = try resolver.resolveWriter(c, s.app, expr);
        defer obj.release();
        var content: []const u8 = "<object>";
        if (obj.get("Text")) |v| {
            content = common.valueText(c.a, v) catch "<object>";
        } else |_| {
            if (obj.getObj("Range")) |rng| {
                defer rng.release();
                if (rng.get("Text")) |v| content = common.valueText(c.a, v) catch "<object>" else |_| {}
            } else |_| {}
        }
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = expr });
        try data.put(c.a, "content", .{ .string = content });
        try cli.emitSuccess(c, data, null);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 writer 命令: {s}", .{sub});
}
