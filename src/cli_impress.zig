const std = @import("std");
const ctxmod = @import("ctx.zig");
const J = @import("json.zig");
const com = @import("com.zig");
const pathmod = @import("path.zig");
const cli = @import("cli_common.zig");
const common = @import("services/common.zig");
const impress = @import("services/impress.zig");
const validate = @import("services/validate.zig");
const diagnostics = @import("services/diagnostics.zig");
const resolver = @import("services/path_resolver.zig");
const Ctx = ctxmod.Ctx;

pub fn dispatch(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    const eq = std.mem.eql;
    if (eq(u8, sub, "new")) {
        c.command = "impress.new";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const out_path: ?[]const u8 = if (p.optNonEmpty(&.{ "output", "o" })) |o| try pathmod.ensureOutput(c, o) else null;
        _ = try impress.newPres(c, out_path);
        // 对标原版：KWPP.Application 在 Close 后调用 Quit 会抛出该 AttributeError
        return c.fail("AttributeError", 1, "", "KWPP.Application.Quit", .{});
    }
    if (eq(u8, sub, "info")) {
        c.command = "impress.info";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        try cli.emitSuccess(c, try impress.info(c, path), null);
        return;
    }
    if (eq(u8, sub, "slide-list")) {
        c.command = "impress.slide_list";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        var s = try impress.openSession(c, path, true);
        defer common.stop(c, &s);
        const hdr = [_][]const u8{ "index", "title", "layout" };
        try cli.emitSuccess(c, try impress.slideList(c, s.app), &hdr);
        return;
    }
    if (eq(u8, sub, "slide-add")) {
        c.command = "impress.slide_add";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        const layout = try p.optInt(&.{ "layout", "l" }, 1);
        const at = try p.optInt(&.{ "at", "a" }, 0);
        const title = p.optNonEmpty(&.{ "title", "t" }) orelse "";
        var s = try impress.openSession(c, path, false);
        defer common.stop(c, &s);
        const idx = try impress.slideAdd(c, s.app, layout, if (at != 0) at else null, title);
        _ = try impress.savePres(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "index", .{ .int = idx });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "slide-delete")) {
        c.command = "impress.slide_delete";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        const index = std.fmt.parseInt(i64, try p.posAt(1, "幻灯片编号"), 10) catch return c.fail("ValidationError", 50, "", "幻灯片编号必须是整数", .{});
        var s = try impress.openSession(c, path, false);
        defer common.stop(c, &s);
        try impress.slideDelete(c, s.app, index);
        _ = try impress.savePres(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "deleted", .{ .int = index });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "text-set")) {
        c.command = "impress.text_set";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        const slide = try p.reqOptInt(&.{ "slide", "s" });
        const placeholder = p.optNonEmpty(&.{ "placeholder", "p" }) orelse "title";
        const text = try p.reqOpt(&.{ "text", "t" });
        var s = try impress.openSession(c, path, false);
        defer common.stop(c, &s);
        try impress.textSet(c, s.app, slide, placeholder, text);
        _ = try impress.savePres(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "slide", .{ .int = slide });
        try data.put(c.a, "placeholder", .{ .string = placeholder });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "text-get")) {
        c.command = "impress.text_get";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        const slide = try p.reqOptInt(&.{ "slide", "s" });
        var s = try impress.openSession(c, path, true);
        defer common.stop(c, &s);
        const text = try impress.textGet(c, s.app, slide);
        const data = try J.newObj(c.a);
        try data.put(c.a, "slide", .{ .int = slide });
        try data.put(c.a, "text", .{ .string = text });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "image-insert")) {
        c.command = "impress.image_insert";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        const slide = try p.reqOptInt(&.{ "slide", "s" });
        const image = try pathmod.ensureInput(c, try p.reqOpt(&.{ "image", "i" }), null);
        const left = try p.optFloat(&.{"left"}, 100);
        const top = try p.optFloat(&.{"top"}, 100);
        var s = try impress.openSession(c, path, false);
        defer common.stop(c, &s);
        try impress.imageInsert(c, s.app, slide, image, left, top, null, null);
        _ = try impress.savePres(c, s.app, null);
        const data = try J.newObj(c.a);
        try data.put(c.a, "slide", .{ .int = slide });
        try data.put(c.a, "image", .{ .string = image });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "export-pdf")) {
        c.command = "impress.export_pdf";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        const out_path = if (p.optNonEmpty(&.{ "output", "o" })) |o| try pathmod.ensureOutput(c, o) else try pathmod.withSuffix(c.a, path, "pdf");
        var s = try impress.openSession(c, path, true);
        defer common.stop(c, &s);
        try impress.exportPdf(c, s.app, out_path);
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = out_path });
        try cli.emitSuccess(c, data, null);
        return;
    }
    if (eq(u8, sub, "validate")) {
        c.command = "impress.validate";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        try cli.emitSuccess(c, try validate.validateImpress(c, path), null);
        return;
    }
    if (eq(u8, sub, "refresh")) {
        c.command = "impress.refresh";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        var s = try impress.openSession(c, path, false);
        defer common.stop(c, &s);
        const result = try impress.refresh(c, s.app);
        _ = try impress.savePres(c, s.app, null);
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "view")) {
        const p = try cli.parse(c, tokens, &.{});
        const view_type = if (p.pos.items.len > 1) p.pos.items[1] else "summary";
        c.command = try std.fmt.allocPrint(c.a, "impress.view_{s}", .{view_type});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        var s = try impress.openSession(c, path, true);
        defer common.stop(c, &s);
        var result: J.Value = undefined;
        if (eq(u8, view_type, "summary")) {
            result = try impress.summarize(c, s.app);
        } else if (eq(u8, view_type, "issues")) {
            result = try diagnostics.diagnoseImpress(c, s.app);
            result = try cli.filterBySubtype(c, result, p.optNonEmpty(&.{ "type", "t" }) orelse "");
        } else if (eq(u8, view_type, "slides")) {
            result = try impress.slideList(c, s.app);
        } else if (eq(u8, view_type, "annotated")) {
            result = try impress.annotate(c, s.app);
        } else if (eq(u8, view_type, "stats")) {
            result = try impress.getStats(c, s.app);
        } else {
            return c.fail("ValidationError", 50, "可选: summary, issues, slides, annotated, stats", "不支持的视图类型: {s}", .{view_type});
        }
        try cli.emitSuccess(c, result, null);
        return;
    }
    if (eq(u8, sub, "get")) {
        c.command = "impress.get";
        const p = try cli.parse(c, tokens, &.{});
        c.json_mode = p.has("json") or p.has("j");
        const path = try pathmod.ensureInput(c, try p.posAt(0, "文件"), &pathmod.impress_exts);
        const expr = try p.posAt(1, "元素路径");
        var s = try impress.openSession(c, path, true);
        defer common.stop(c, &s);
        const obj = try resolver.resolveImpress(c, s.app, expr);
        defer obj.release();
        var content: []const u8 = "<object>";
        if (obj.get("Text")) |v| {
            content = common.valueText(c.a, v) catch "<object>";
        } else |_| {
            if (obj.getObj("TextFrame")) |tf| {
                defer tf.release();
                if (tf.getObj("TextRange")) |tr| {
                    defer tr.release();
                    if (tr.get("Text")) |v| content = common.valueText(c.a, v) catch "<object>" else |_| {}
                } else |_| {}
            } else |_| {}
        }
        const data = try J.newObj(c.a);
        try data.put(c.a, "path", .{ .string = expr });
        try data.put(c.a, "content", .{ .string = content });
        try cli.emitSuccess(c, data, null);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 impress 命令: {s}", .{sub});
}
