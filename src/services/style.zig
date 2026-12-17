const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const Ctx = ctxmod.Ctx;

const Preset = struct {
    name: []const u8,
    font: []const u8,
    size: f64,
    bold: bool,
    alignment: i64,
    first_indent: ?f64 = null,
    line_spacing: ?f64 = null,
};

pub const presets = [_]Preset{
    .{ .name = "公文标题", .font = "方正小标宋简体", .size = 22, .bold = true, .alignment = 1 },
    .{ .name = "公文一级标题", .font = "黑体", .size = 16, .bold = false, .alignment = 0 },
    .{ .name = "公文二级标题", .font = "楷体_GB2312", .size = 16, .bold = true, .alignment = 0 },
    .{ .name = "公文正文", .font = "仿宋_GB2312", .size = 16, .bold = false, .alignment = 3, .first_indent = 32, .line_spacing = 1.5 },
    .{ .name = "报告标题", .font = "微软雅黑", .size = 28, .bold = true, .alignment = 1 },
    .{ .name = "报告正文", .font = "微软雅黑", .size = 12, .bold = false, .alignment = 3, .first_indent = 24, .line_spacing = 1.5 },
};

pub fn listPresets(c: *Ctx) !J.Value {
    var list: std.ArrayList(J.Value) = .empty;
    for (presets) |p| try list.append(c.a, .{ .string = p.name });
    return .{ .array = list.items };
}

pub fn applyPreset(c: *Ctx, app: com.Obj, name: []const u8) !void {
    var found: ?Preset = null;
    for (presets) |p| {
        if (std.mem.eql(u8, p.name, name)) {
            found = p;
            break;
        }
    }
    const preset = found orelse {
        var buf: std.ArrayList(u8) = .empty;
        try buf.appendSlice(c.a, "[");
        for (presets, 0..) |p, idx| {
            if (idx > 0) try buf.appendSlice(c.a, ", ");
            try buf.print(c.a, "'{s}'", .{p.name});
        }
        try buf.appendSlice(c.a, "]");
        return c.fail("ValueError", 1, "", "未知样式预设: {s}，可选: {s}", .{ name, buf.items });
    };
    const sel = app.getObj("Selection") catch |e| {
        if (e == error.Cli) return e;
        return common.comFail(c, "Selection");
    };
    defer sel.release();
    const font = sel.getObj("Font") catch |e| {
        if (e == error.Cli) return e;
        return common.comFail(c, "Selection.Font");
    };
    defer font.release();
    font.set("Name", com.as(preset.font)) catch |e| {
        if (e == error.Cli) return e;
        return common.comFail(c, "Font.Name");
    };
    font.set("NameFarEast", com.as(preset.font)) catch {};
    font.set("Size", com.af(preset.size)) catch |e| {
        if (e == error.Cli) return e;
        return common.comFail(c, "Font.Size");
    };
    font.set("Bold", com.ab(preset.bold)) catch |e| {
        if (e == error.Cli) return e;
        return common.comFail(c, "Font.Bold");
    };
    const pf = sel.getObj("ParagraphFormat") catch |e| {
        if (e == error.Cli) return e;
        return common.comFail(c, "Selection.ParagraphFormat");
    };
    defer pf.release();
    pf.set("Alignment", com.ai(preset.alignment)) catch |e| {
        if (e == error.Cli) return e;
        return common.comFail(c, "ParagraphFormat.Alignment");
    };
    if (preset.first_indent) |fi| pf.set("FirstLineIndent", com.af(fi)) catch {};
    if (preset.line_spacing) |ls| {
        pf.set("LineSpacingRule", com.ai(4)) catch {};
        pf.set("LineSpacing", com.af(ls * 12)) catch {};
    }
}
