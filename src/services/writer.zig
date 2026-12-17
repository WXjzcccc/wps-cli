const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const Ctx = ctxmod.Ctx;
const Session = common.Session;

pub fn newDoc(c: *Ctx, output: ?[]const u8) ![]const u8 {
    var s = try common.start(c, "writer");
    defer common.stop(c, &s);
    const docs = s.app.getObj("Documents") catch |e| return comErr(c, e, "Documents");
    const doc = docs.callObj("Add", &.{}) catch |e| return comErr(c, e, "Documents.Add");
    if (output) |out| {
        _ = doc.call("SaveAs", &.{com.as(out)}) catch |e| return comErr(c, e, "SaveAs");
    }
    const full = doc.get("FullName") catch |e| return comErr(c, e, "FullName");
    const res = common.valueText(c.a, full) catch |e| return comErr(c, e, "FullName");
    _ = doc.call("Close", &.{com.ai(0)}) catch {};
    return res;
}

fn comErr(c: *Ctx, e: anyerror, op: []const u8) anyerror {
    if (e == error.Cli) return e;
    return common.comFail(c, op);
}

pub fn openSession(c: *Ctx, path: []const u8, readonly: bool) !Session {
    var s = try common.start(c, "writer");
    errdefer common.stop(c, &s);
    _ = common.openWriterDoc(s.app, path, readonly) catch |e| return comErr(c, e, "Documents.Open");
    return s;
}

pub fn saveDoc(c: *Ctx, app: com.Obj, path: ?[]const u8) ![]const u8 {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    if (path) |p| {
        _ = doc.call("SaveAs", &.{com.as(p)}) catch |e| return comErr(c, e, "SaveAs");
    } else {
        _ = doc.call("Save", &.{}) catch |e| return comErr(c, e, "Save");
    }
    const full = doc.get("FullName") catch |e| return comErr(c, e, "FullName");
    return common.valueText(c.a, full) catch |e| return comErr(c, e, "FullName");
}

pub fn info(c: *Ctx, path: []const u8) !J.Value {
    var s = try common.start(c, "writer");
    defer common.stop(c, &s);
    const doc = common.openWriterDoc(s.app, path, true) catch |e| return comErr(c, e, "Documents.Open");
    defer {
        _ = doc.call("Close", &.{com.ai(0)}) catch {};
        doc.release();
    }
    const out = try J.newObj(c.a);
    const full = doc.get("FullName") catch |e| return comErr(c, e, "FullName");
    try out.put(c.a, "path", .{ .string = try common.valueText(c.a, full) });
    try out.put(c.a, "pages", .{ .int = try statInt(c, doc, 2) });
    try out.put(c.a, "words", .{ .int = try statInt(c, doc, 0) });
    try out.put(c.a, "characters", .{ .int = try statInt(c, doc, 3) });
    const paras = doc.getObj("Paragraphs") catch |e| return comErr(c, e, "Paragraphs");
    try out.put(c.a, "paragraphs", .{ .int = paras.count() catch |e| return comErr(c, e, "Paragraphs.Count") });
    try out.put(c.a, "author", try propValueJson(c, doc, "Author"));
    try out.put(c.a, "created", .{ .string = try propValueText(c, doc, "Creation Date") });
    try out.put(c.a, "modified", .{ .string = try propValueText(c, doc, "Last Save Time") });
    return out;
}

fn statInt(c: *Ctx, doc: com.Obj, kind: i64) !i64 {
    const v = doc.call("ComputeStatistics", &.{com.ai(kind)}) catch |e| return comErr(c, e, "ComputeStatistics");
    return com.valueAsInt(v) catch |e| return comErr(c, e, "ComputeStatistics");
}

fn docProp(c: *Ctx, doc: com.Obj, name: []const u8) !com.Value {
    const prop = doc.call("BuiltInDocumentProperties", &.{com.as(name)}) catch |e| return comErr(c, e, "BuiltInDocumentProperties");
    const obj = switch (prop) {
        .obj => |o| o,
        else => return comFailProp(c, "BuiltInDocumentProperties"),
    };
    defer obj.release();
    return obj.get("Value") catch |e| return comErr(c, e, "Value");
}

fn comFailProp(c: *Ctx, name: []const u8) anyerror {
    return c.fail("ComCallError", 30, "", "WPS 操作失败: {s} — 属性不可用", .{name});
}

fn propValueText(c: *Ctx, doc: com.Obj, name: []const u8) ![]const u8 {
    const v = try docProp(c, doc, name);
    return common.valueText(c.a, v) catch |e| return comErr(c, e, name);
}

fn propValueJson(c: *Ctx, doc: com.Obj, name: []const u8) !J.Value {
    const v = try docProp(c, doc, name);
    return com.valueToJson(c.a, v) catch |e| return comErr(c, e, name);
}

pub fn textReplace(c: *Ctx, app: com.Obj, old: []const u8, new: []const u8, wildcard: bool, case: bool) !i64 {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const content = doc.get("Content") catch |e| return comErr(c, e, "Content");
    const content_obj = switch (content) {
        .obj => |o| o,
        else => return comFailProp(c, "Content"),
    };
    defer content_obj.release();
    const find = content_obj.getObj("Find") catch |e| return comErr(c, e, "Content.Find");
    defer find.release();
    const repl = find.getObj("Replacement") catch |e| return comErr(c, e, "Replacement");
    defer repl.release();
    _ = find.call("ClearFormatting", &.{}) catch {};
    _ = repl.call("ClearFormatting", &.{}) catch {};
    find.set("Text", com.as(old)) catch |e| return comErr(c, e, "Find.Text");
    repl.set("Text", com.as(new)) catch |e| return comErr(c, e, "Replacement.Text");
    find.set("MatchCase", com.ab(case)) catch |e| return comErr(c, e, "Find.MatchCase");
    find.set("MatchWildcards", com.ab(wildcard)) catch |e| return comErr(c, e, "Find.MatchWildcards");
    find.set("Forward", com.ab(true)) catch |e| return comErr(c, e, "Find.Forward");
    find.set("Wrap", com.ai(0)) catch |e| return comErr(c, e, "Find.Wrap");

    if (!wildcard) {
        var count: i64 = 0;
        const scan = content_obj.getObj("Find") catch |e| return comErr(c, e, "Find");
        defer scan.release();
        _ = scan.call("ClearFormatting", &.{}) catch {};
        scan.set("Text", com.as(old)) catch |e| return comErr(c, e, "Find.Text");
        scan.set("MatchCase", com.ab(case)) catch |e| return comErr(c, e, "Find.MatchCase");
        scan.set("MatchWildcards", com.ab(false)) catch |e| return comErr(c, e, "Find.MatchWildcards");
        scan.set("Forward", com.ab(true)) catch |e| return comErr(c, e, "Find.Forward");
        scan.set("Wrap", com.ai(0)) catch |e| return comErr(c, e, "Find.Wrap");
        while (true) {
            const res = scan.callNamed("Execute", &.{com.narg("Replace", com.ai(0))}) catch |e| return comErr(c, e, "Find.Execute");
            if (!(res.asBool() orelse false)) break;
            count += 1;
            if (count > 1000000) break;
        }
        // 与原版行为保持一致：WPS 忽略 Find.Execute 的命名参数 Replace，
        // 因此仅统计匹配次数，不实际替换文本。
        _ = find.call("Execute", &.{}) catch {};
        return count;
    }
    _ = find.call("Execute", &.{}) catch {};
    return -1;
}

pub fn textCount(c: *Ctx, app: com.Obj) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const out = try J.newObj(c.a);
    try out.put(c.a, "words", .{ .int = try statInt(c, doc, 0) });
    try out.put(c.a, "characters", .{ .int = try statInt(c, doc, 3) });
    const paras = doc.getObj("Paragraphs") catch |e| return comErr(c, e, "Paragraphs");
    defer paras.release();
    try out.put(c.a, "paragraphs", .{ .int = paras.count() catch |e| return comErr(c, e, "Paragraphs.Count") });
    try out.put(c.a, "pages", .{ .int = try statInt(c, doc, 2) });
    return out;
}

pub fn tableInsert(c: *Ctx, app: com.Obj, rows: i64, cols: i64, data: ?J.Value) !i64 {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const sel = app.getObj("Selection") catch |e| return comErr(c, e, "Selection");
    defer sel.release();
    const rng = sel.getObj("Range") catch |e| return comErr(c, e, "Selection.Range");
    defer rng.release();
    const tables = doc.getObj("Tables") catch |e| return comErr(c, e, "Tables");
    defer tables.release();
    const table = tables.call("Add", &.{ com.ao(rng), com.ai(rows), com.ai(cols) }) catch |e| return comErr(c, e, "Tables.Add");
    const tobj = switch (table) { .obj => |o| o, else => return comFailProp(c, "Tables.Add") };
    defer tobj.release();
    if (tobj.getObj("Borders")) |b| {
        defer b.release();
        b.set("Enable", com.ab(true)) catch {};
    } else |_| {}
    if (data) |d| {
        if (d == .array) {
            const row_arr = d.array;
            for (row_arr, 0..) |rowv, i| {
                if (rowv != .array) continue;
                for (rowv.array, 0..) |cellv, j| {
                    const text = J.scalarToString(c.a, cellv) catch "";
                    const cell = tobj.callObj("Cell", &.{ com.ai(@intCast(i + 1)), com.ai(@intCast(j + 1)) }) catch |e| return comErr(c, e, "Table.Cell");
                    defer cell.release();
                    const cr = cell.getObj("Range") catch |e| return comErr(c, e, "Cell.Range");
                    defer cr.release();
                    cr.set("Text", com.as(text)) catch |e| return comErr(c, e, "Range.Text");
                }
            }
        }
    }
    if (tobj.get("Index")) |idx| {
        if (idx.asInt()) |iv| return iv;
    } else |_| {}
    const tables2 = doc.getObj("Tables") catch |e| return comErr(c, e, "Tables");
    defer tables2.release();
    return tables2.count() catch |e| return comErr(c, e, "Tables.Count");
}

pub fn tableGet(c: *Ctx, app: com.Obj, index: i64) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const tables = doc.getObj("Tables") catch |e| return comErr(c, e, "Tables");
    defer tables.release();
    const table = tables.item(&.{com.ai(index)}) catch |e| return comErr(c, e, "Tables(Item)");
    defer table.release();
    const rows_obj = table.getObj("Rows") catch |e| return comErr(c, e, "Table.Rows");
    defer rows_obj.release();
    const cols_obj = table.getObj("Columns") catch |e| return comErr(c, e, "Table.Columns");
    defer cols_obj.release();
    const nrows = rows_obj.count() catch |e| return comErr(c, e, "Rows.Count");
    const ncols = cols_obj.count() catch |e| return comErr(c, e, "Columns.Count");
    var rows_list: std.ArrayList(J.Value) = .empty;
    var i: i64 = 1;
    while (i <= nrows) : (i += 1) {
        var row_list: std.ArrayList(J.Value) = .empty;
        var j: i64 = 1;
        while (j <= ncols) : (j += 1) {
            const cell = table.callObj("Cell", &.{ com.ai(i), com.ai(j) }) catch |e| return comErr(c, e, "Table.Cell");
            defer cell.release();
            const rng = cell.getObj("Range") catch |e| return comErr(c, e, "Cell.Range");
            defer rng.release();
            const tv = rng.get("Text") catch |e| return comErr(c, e, "Range.Text");
            const ts = common.valueText(c.a, tv) catch "";
            try row_list.append(c.a, .{ .string = try c.a.dupe(u8, common.trimWs(ts)) });
        }
        try rows_list.append(c.a, .{ .array = row_list.items });
    }
    return .{ .array = rows_list.items };
}

pub fn imageInsert(c: *Ctx, app: com.Obj, path: []const u8, width: ?f64, height: ?f64) !void {
    const sel = app.getObj("Selection") catch |e| return comErr(c, e, "Selection");
    defer sel.release();
    const shapes = sel.getObj("InlineShapes") catch |e| return comErr(c, e, "Selection.InlineShapes");
    defer shapes.release();
    const shape = shapes.callObj("AddPicture", &.{com.as(path)}) catch |e| return comErr(c, e, "InlineShapes.AddPicture");
    defer shape.release();
    if (width) |w| shape.set("Width", com.af(w)) catch |e| return comErr(c, e, "Shape.Width");
    if (height) |h| shape.set("Height", com.af(h)) catch |e| return comErr(c, e, "Shape.Height");
}

pub fn pageSetup(c: *Ctx, app: com.Obj, width_mm: ?f64, height_mm: ?f64, margin_top: ?f64, margin_bottom: ?f64, margin_left: ?f64, margin_right: ?f64) !void {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const page = doc.getObj("PageSetup") catch |e| return comErr(c, e, "PageSetup");
    defer page.release();
    const k: f64 = 2.835;
    if (width_mm) |v| page.set("PageWidth", com.af(v * k)) catch |e| return comErr(c, e, "PageWidth");
    if (height_mm) |v| page.set("PageHeight", com.af(v * k)) catch |e| return comErr(c, e, "PageHeight");
    if (margin_top) |v| page.set("TopMargin", com.af(v * k)) catch |e| return comErr(c, e, "TopMargin");
    if (margin_bottom) |v| page.set("BottomMargin", com.af(v * k)) catch |e| return comErr(c, e, "BottomMargin");
    if (margin_left) |v| page.set("LeftMargin", com.af(v * k)) catch |e| return comErr(c, e, "LeftMargin");
    if (margin_right) |v| page.set("RightMargin", com.af(v * k)) catch |e| return comErr(c, e, "RightMargin");
}

pub fn exportPdf(c: *Ctx, app: com.Obj, output: []const u8) !void {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    _ = doc.call("ExportAsFixedFormat", &.{ com.as(output), com.ai(17) }) catch |e| return comErr(c, e, "ExportAsFixedFormat");
}

pub fn refreshFields(c: *Ctx, app: com.Obj, field_type: ?[]const u8) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const out = try J.newObj(c.a);
    try out.put(c.a, "field_type", .{ .string = field_type orelse "all" });
    var actions: std.ArrayList(J.Value) = .empty;
    const mode = field_type orelse "all";

    if (std.mem.eql(u8, mode, "all")) {
        if (doc.getObj("Fields")) |fields| {
            defer fields.release();
            const cnt = fields.count() catch 0;
            if (fields.call("Update", &.{})) |_| {
                try actions.append(c.a, try actionObj(c, "fields_update", "ok", cnt, null));
            } else |_| {
                try actions.append(c.a, try actionObj(c, "fields_update", "error", null, com.lastError()));
            }
        } else |_| {
            try actions.append(c.a, try actionObj(c, "fields_update", "error", null, com.lastError()));
        }
        try updateTocs(c, doc, &actions, false);
    } else if (std.mem.eql(u8, mode, "toc")) {
        try updateTocs(c, doc, &actions, true);
    } else if (std.mem.eql(u8, mode, "page")) {
        if (doc.getObj("Fields")) |fields| {
            defer fields.release();
            if (fields.call("Update", &.{})) |_| {
                try actions.append(c.a, try actionObj(c, "page_fields_update", "ok", null, null));
            } else |_| {
                try actions.append(c.a, try actionObj(c, "page_fields_update", "error", null, com.lastError()));
            }
        } else |_| {
            try actions.append(c.a, try actionObj(c, "page_fields_update", "error", null, com.lastError()));
        }
    }
    try out.put(c.a, "actions", .{ .array = actions.items });
    return out;
}

fn updateTocs(c: *Ctx, doc: com.Obj, actions: *std.ArrayList(J.Value), terse: bool) !void {
    const tocs = doc.getObj("TablesOfContents") catch {
        try actions.append(c.a, try actionObj(c, "toc_update", "error", null, com.lastError()));
        return;
    };
    defer tocs.release();
    const cnt = tocs.count() catch {
        try actions.append(c.a, try actionObj(c, "toc_update", "error", null, com.lastError()));
        return;
    };
    if (cnt == 0 and terse) {
        try actions.append(c.a, try actionObj2(c, "toc_update", "skip", "文档中无目录"));
        return;
    }
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        const action_name = try std.fmt.allocPrint(c.a, "toc_{d}_update", .{i});
        if (tocs.item(&.{com.ai(i)})) |toc| {
            defer toc.release();
            if (toc.call("Update", &.{})) |_| {
                try actions.append(c.a, try actionObj(c, action_name, "ok", null, null));
            } else |_| {
                try actions.append(c.a, try actionObj(c, action_name, "error", null, com.lastError()));
            }
        } else |_| {
            try actions.append(c.a, try actionObj(c, action_name, "error", null, com.lastError()));
        }
    }
}

fn actionObj(c: *Ctx, action: []const u8, status: []const u8, count: ?i64, message: ?[]const u8) !J.Value {
    const o = try J.newObj(c.a);
    try o.put(c.a, "action", .{ .string = action });
    if (count) |n| try o.put(c.a, "count", .{ .int = n });
    try o.put(c.a, "status", .{ .string = status });
    if (message) |m| try o.put(c.a, "message", .{ .string = m });
    return o;
}

fn actionObj2(c: *Ctx, action: []const u8, status: []const u8, message: []const u8) !J.Value {
    return actionObj(c, action, status, null, message);
}

pub fn formfieldList(c: *Ctx, app: com.Obj) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    var list: std.ArrayList(J.Value) = .empty;
    const fields = doc.getObj("FormFields") catch return .{ .array = list.items };
    defer fields.release();
    const total = fields.count() catch 0;
    var i: i64 = 1;
    while (i <= total) : (i += 1) {
        const o = try J.newObj(c.a);
        try o.put(c.a, "index", .{ .int = i });
        if (fields.item(&.{com.ai(i)})) |ff| {
            defer ff.release();
            var name: []const u8 = "";
            if (ff.get("Name")) |v| name = common.valueText(c.a, v) catch "" else |_| {}
            var ftype: []const u8 = "unknown";
            if (ff.get("Type")) |tv| {
                const t = tv.asInt() orelse -999;
                ftype = if (t == 70) "text" else if (t == 71) "checkbox" else if (t == 83) "dropdown" else try std.fmt.allocPrint(c.a, "unknown({d})", .{t});
            } else |_| {}
            var result: []const u8 = "";
            if (ff.get("Result")) |v| result = common.valueText(c.a, v) catch "" else |_| {}
            try o.put(c.a, "name", .{ .string = name });
            try o.put(c.a, "type", .{ .string = ftype });
            try o.put(c.a, "result", .{ .string = result });
        } else |_| {
            try o.put(c.a, "name", .{ .string = "" });
            try o.put(c.a, "type", .{ .string = "unknown" });
            try o.put(c.a, "result", .{ .string = "" });
            try o.put(c.a, "error", .{ .string = "无法读取表单域信息" });
        }
        try list.append(c.a, o);
    }
    return .{ .array = list.items };
}

pub fn formfieldGet(c: *Ctx, app: com.Obj, index: i64) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const fields = doc.getObj("FormFields") catch |e| return comErr(c, e, "FormFields");
    defer fields.release();
    const ff = fields.item(&.{com.ai(index)}) catch |e| return comErr(c, e, "FormFields(Item)");
    defer ff.release();
    const o = try J.newObj(c.a);
    try o.put(c.a, "index", .{ .int = index });
    var name: []const u8 = "";
    if (ff.get("Name")) |v| name = common.valueText(c.a, v) catch "" else |_| {}
    var ftype: []const u8 = "unknown";
    if (ff.get("Type")) |tv| {
        const t = tv.asInt() orelse -999;
        ftype = if (t == 70) "text" else if (t == 71) "checkbox" else if (t == 83) "dropdown" else try std.fmt.allocPrint(c.a, "unknown({d})", .{t});
    } else |_| {}
    var result: []const u8 = "";
    if (ff.get("Result")) |v| result = common.valueText(c.a, v) catch "" else |_| {}
    var help: []const u8 = "";
    if (ff.get("StatusText")) |v| help = common.valueText(c.a, v) catch "" else |_| {}
    try o.put(c.a, "name", .{ .string = name });
    try o.put(c.a, "type", .{ .string = ftype });
    try o.put(c.a, "result", .{ .string = result });
    try o.put(c.a, "help_text", .{ .string = help });
    return o;
}

pub fn formfieldSet(c: *Ctx, app: com.Obj, index: i64, value: []const u8) !void {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const fields = doc.getObj("FormFields") catch |e| return comErr(c, e, "FormFields");
    defer fields.release();
    const ff = fields.item(&.{com.ai(index)}) catch |e| return comErr(c, e, "FormFields(Item)");
    defer ff.release();
    ff.set("Result", com.as(value)) catch |e| return comErr(c, e, "FormField.Result");
}

pub fn contentControlList(c: *Ctx, app: com.Obj) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    var list: std.ArrayList(J.Value) = .empty;
    const ccs = doc.getObj("ContentControls") catch return .{ .array = list.items };
    defer ccs.release();
    const total = ccs.count() catch 0;
    var i: i64 = 1;
    while (i <= total) : (i += 1) {
        const o = try J.newObj(c.a);
        try o.put(c.a, "index", .{ .int = i });
        if (ccs.item(&.{com.ai(i)})) |cc| {
            defer cc.release();
            var cc_type: []const u8 = "unknown";
            if (cc.get("Type")) |tv| {
                const t = tv.asInt() orelse -999;
                cc_type = switch (t) {
                    0 => "rich_text",
                    1 => "plain_text",
                    2 => "picture",
                    3 => "combobox",
                    4 => "dropdown",
                    5 => "building_block",
                    6 => "date",
                    7 => "checkbox",
                    else => try std.fmt.allocPrint(c.a, "unknown({d})", .{t}),
                };
            } else |_| {}
            var text: []const u8 = "";
            if (cc.getObj("Range")) |rng| {
                defer rng.release();
                if (rng.get("Text")) |v| {
                    const s = common.valueText(c.a, v) catch "";
                    text = try common.slicePrefix(c.a, common.trimWs(s), 200);
                } else |_| {}
            } else |_| {}
            var title: []const u8 = "";
            if (cc.get("Title")) |v| title = common.valueText(c.a, v) catch "" else |_| {}
            var tag: []const u8 = "";
            if (cc.get("Tag")) |v| tag = common.valueText(c.a, v) catch "" else |_| {}
            var lock: []const u8 = "";
            if (cc.get("LockContents")) |v| {
                if (v.asBool() orelse false) lock = "content_locked";
            } else |_| {}
            if (lock.len == 0) {
                if (cc.get("LockContentControl")) |v| {
                    if (v.asBool() orelse false) lock = "cannot_delete";
                } else |_| {}
            }
            try o.put(c.a, "title", .{ .string = title });
            try o.put(c.a, "tag", .{ .string = tag });
            try o.put(c.a, "type", .{ .string = cc_type });
            try o.put(c.a, "text", .{ .string = text });
            try o.put(c.a, "lock", .{ .string = lock });
        } else |_| {
            try o.put(c.a, "title", .{ .string = "" });
            try o.put(c.a, "tag", .{ .string = "" });
            try o.put(c.a, "type", .{ .string = "unknown" });
            try o.put(c.a, "text", .{ .string = "" });
            try o.put(c.a, "lock", .{ .string = "" });
            try o.put(c.a, "error", .{ .string = "无法读取内容控件信息" });
        }
        try list.append(c.a, o);
    }
    return .{ .array = list.items };
}

pub fn contentControlSet(c: *Ctx, app: com.Obj, index: i64, text: []const u8) !void {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const ccs = doc.getObj("ContentControls") catch |e| return comErr(c, e, "ContentControls");
    defer ccs.release();
    const cc = ccs.item(&.{com.ai(index)}) catch |e| return comErr(c, e, "ContentControls(Item)");
    defer cc.release();
    const rng = cc.getObj("Range") catch |e| return comErr(c, e, "ContentControl.Range");
    defer rng.release();
    rng.set("Text", com.as(text)) catch |e| return comErr(c, e, "Range.Text");
}

fn styleNameOf(c: *Ctx, para: com.Obj) []const u8 {
    const v = para.get("Style") catch return "";
    return common.valueText(c.a, v) catch "";
}

fn headingLevel(style: []const u8) i64 {
    var found: ?i64 = null;
    for (style) |ch| {
        if (ch >= '0' and ch <= '9') {
            found = ch - '0';
            break;
        }
    }
    return found orelse 1;
}

pub fn summarize(c: *Ctx, app: com.Obj) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const out = try J.newObj(c.a);
    const meta = try J.newObj(c.a);
    try meta.put(c.a, "title", .{ .string = try propValueText(c, doc, "Title") });
    try meta.put(c.a, "author", .{ .string = try propValueText(c, doc, "Author") });
    try meta.put(c.a, "pages", .{ .int = try statInt(c, doc, 2) });
    try meta.put(c.a, "words", .{ .int = try statInt(c, doc, 0) });
    if (doc.getObj("Paragraphs")) |paras| {
        defer paras.release();
        try meta.put(c.a, "paragraphs", .{ .int = paras.count() catch 0 });
    } else |_| {
        try meta.put(c.a, "paragraphs", .{ .int = 0 });
    }
    try out.put(c.a, "metadata", meta);

    var headings: std.ArrayList(J.Value) = .empty;
    if (doc.getObj("Paragraphs")) |paras| {
        defer paras.release();
        const cnt = paras.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const p = paras.item(&.{com.ai(i)}) catch continue;
            defer p.release();
            const style_name = styleNameOf(c, p);
            if (common.stringIn(style_name, "标题") or common.stringIn(style_name, "Heading") or common.stringIn(style_name, "heading")) {
                const ho = try J.newObj(c.a);
                try ho.put(c.a, "level", .{ .int = headingLevel(style_name) });
                if (p.getObj("Range")) |rng| {
                    defer rng.release();
                    var text: []const u8 = "";
                    if (rng.get("Text")) |tv| text = common.valueText(c.a, tv) catch "" else |_| {}
                    try ho.put(c.a, "text", .{ .string = try common.slicePrefix(c.a, common.trimWs(text), 100) });
                    var page: i64 = -1;
                    if (rng.call("Information", &.{com.ai(3)})) |pv| page = pv.asInt() orelse -1 else |_| {}
                    try ho.put(c.a, "page", .{ .int = page });
                } else |_| {
                    try ho.put(c.a, "text", .{ .string = "" });
                }
                try headings.append(c.a, ho);
            }
        }
    } else |_| {}
    try out.put(c.a, "headings", .{ .array = headings.items });

    var tables: std.ArrayList(J.Value) = .empty;
    if (doc.getObj("Tables")) |tbls| {
        defer tbls.release();
        const cnt = tbls.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const to = try J.newObj(c.a);
            try to.put(c.a, "index", .{ .int = i });
            if (tbls.item(&.{com.ai(i)})) |t| {
                defer t.release();
                const r = t.getObj("Rows") catch null;
                var rc: i64 = 0;
                if (r) |ro| {
                    rc = ro.count() catch 0;
                    ro.release();
                }
                const cols = t.getObj("Columns") catch null;
                var cc: i64 = 0;
                if (cols) |co| {
                    cc = co.count() catch 0;
                    co.release();
                }
                try to.put(c.a, "rows", .{ .int = rc });
                try to.put(c.a, "cols", .{ .int = cc });
            } else |_| {}
            try tables.append(c.a, to);
        }
    } else |_| {}
    try out.put(c.a, "tables", .{ .array = tables.items });

    var images: std.ArrayList(J.Value) = .empty;
    if (doc.getObj("InlineShapes")) |shapes| {
        defer shapes.release();
        const cnt = shapes.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const io_ = try J.newObj(c.a);
            try io_.put(c.a, "index", .{ .int = i });
            if (shapes.item(&.{com.ai(i)})) |sh| {
                defer sh.release();
                try io_.put(c.a, "type", .{ .string = "InlineShape" });
                const w: ?com.Value = sh.get("Width") catch null;
                if (w) |wv| try io_.put(c.a, "width", try com.valueToJson(c.a, wv)) else {}
                const h: ?com.Value = sh.get("Height") catch null;
                if (h) |hv| try io_.put(c.a, "height", try com.valueToJson(c.a, hv)) else {}
                var has_alt = false;
                if (sh.get("AlternativeText")) |av| {
                    const at = common.valueText(c.a, av) catch "";
                    has_alt = at.len > 0;
                } else |_| {}
                try io_.put(c.a, "has_alt_text", .{ .bool = has_alt });
            } else |_| {}
            try images.append(c.a, io_);
        }
    } else |_| {}
    try out.put(c.a, "images", .{ .array = images.items });
    return out;
}

pub fn annotate(c: *Ctx, app: com.Obj) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    var lines: std.ArrayList(J.Value) = .empty;
    var para_idx: i64 = 0;
    var used_story = false;
    if (doc.getObj("StoryRanges")) |stories| {
        defer stories.release();
        const cnt = stories.count() catch 0;
        if (cnt > 0) {
            used_story = true;
            var si: i64 = 1;
            while (si <= cnt) : (si += 1) {
                const story = stories.item(&.{com.ai(si)}) catch continue;
                defer story.release();
                const paras = story.getObj("Paragraphs") catch continue;
                defer paras.release();
                const pc = paras.count() catch 0;
                var pi: i64 = 1;
                while (pi <= pc) : (pi += 1) {
                    const p = paras.item(&.{com.ai(pi)}) catch continue;
                    defer p.release();
                    para_idx += 1;
                    const style_name = styleNameOf(c, p);
                    const rng = p.getObj("Range") catch continue;
                    defer rng.release();
                    const tv = rng.get("Text") catch continue;
                    const text = common.trimWs(common.valueText(c.a, tv) catch "");
                    if (text.len > 0 and !std.mem.eql(u8, text, "\r") and !std.mem.eql(u8, text, "\x0c")) {
                        const line = try std.fmt.allocPrint(c.a, "[/section[1]/paragraph[{d}] style={s}] {s}", .{ para_idx, style_name, text });
                        try lines.append(c.a, .{ .string = line });
                    }
                }
            }
        }
    } else |_| {}
    if (!used_story) {
        if (doc.getObj("Paragraphs")) |paras| {
            defer paras.release();
            const cnt = paras.count() catch 0;
            var pi: i64 = 1;
            while (pi <= cnt) : (pi += 1) {
                const p = paras.item(&.{com.ai(pi)}) catch continue;
                defer p.release();
                para_idx += 1;
                const style_name = styleNameOf(c, p);
                const rng = p.getObj("Range") catch continue;
                defer rng.release();
                const tv = rng.get("Text") catch continue;
                const text = common.trimWs(common.valueText(c.a, tv) catch "");
                if (text.len > 0 and !std.mem.eql(u8, text, "\r") and !std.mem.eql(u8, text, "\x0c")) {
                    const line = try std.fmt.allocPrint(c.a, "[/body/section[1]/paragraph[{d}] style={s}] {s}", .{ para_idx, style_name, text });
                    try lines.append(c.a, .{ .string = line });
                }
            }
        } else |_| {}
    }
    if (doc.getObj("Tables")) |tbls| {
        defer tbls.release();
        const cnt = tbls.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            if (tbls.item(&.{com.ai(i)})) |t| {
                defer t.release();
                var rc: i64 = 0;
                var cc: i64 = 0;
                if (t.getObj("Rows")) |r| {
                    rc = r.count() catch 0;
                    r.release();
                } else |_| {}
                if (t.getObj("Columns")) |col| {
                    cc = col.count() catch 0;
                    col.release();
                } else |_| {}
                const line = try std.fmt.allocPrint(c.a, "[/body/section[1]/table[{d}] rows={d} cols={d}]", .{ i, rc, cc });
                try lines.append(c.a, .{ .string = line });
            } else |_| {}
        }
    } else |_| {}
    if (doc.getObj("InlineShapes")) |shapes| {
        defer shapes.release();
        const cnt = shapes.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            if (shapes.item(&.{com.ai(i)})) |sh| {
                defer sh.release();
                const w = if (sh.get("Width")) |v| common.valueText(c.a, v) catch "0" else |_| "0";
                const h = if (sh.get("Height")) |v| common.valueText(c.a, v) catch "0" else |_| "0";
                var alt: []const u8 = "(无)";
                if (sh.get("AlternativeText")) |v| {
                    const s = common.valueText(c.a, v) catch "";
                    if (s.len > 0) alt = s;
                } else |_| {}
                const line = try std.fmt.allocPrint(c.a, "[/body/section[1]/inline_shape[{d}] width={s} height={s} alt_text={s}]", .{ i, w, h, alt });
                try lines.append(c.a, .{ .string = line });
            } else |_| {}
        }
    } else |_| {}
    return .{ .array = lines.items };
}

pub fn getStats(c: *Ctx, app: com.Obj) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const stats = try J.newObj(c.a);
    try stats.put(c.a, "pages", .{ .int = statInt(c, doc, 2) catch 0 });
    try stats.put(c.a, "words", .{ .int = statInt(c, doc, 0) catch 0 });
    try stats.put(c.a, "characters", .{ .int = statInt(c, doc, 3) catch 0 });
    var paras: i64 = 0;
    if (doc.getObj("Paragraphs")) |p| {
        paras = p.count() catch 0;
        defer p.release();
    } else |_| {}
    try stats.put(c.a, "paragraphs", .{ .int = paras });
    var tables: i64 = 0;
    if (doc.getObj("Tables")) |t| {
        tables = t.count() catch 0;
        defer t.release();
    } else |_| {}
    try stats.put(c.a, "tables", .{ .int = tables });
    var shapes: i64 = 0;
    if (doc.getObj("InlineShapes")) |sh| {
        shapes = sh.count() catch 0;
        defer sh.release();
    } else |_| {}
    try stats.put(c.a, "inline_shapes", .{ .int = shapes });
    var fonts_count: i64 = 0;
    if (doc.getObj("Paragraphs")) |p| {
        defer p.release();
        var seen: std.StringHashMap(void) = .init(c.a);
        const cnt = p.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            if (p.item(&.{com.ai(i)})) |para| {
                defer para.release();
                if (para.getObj("Range")) |rng| {
                    defer rng.release();
                    if (rng.getObj("Font")) |font| {
                        defer font.release();
                        if (font.get("Name")) |nv| {
                            const fnm = common.valueText(c.a, nv) catch "";
                            if (fnm.len > 0) seen.put(fnm, {}) catch {};
                        } else |_| {}
                    } else |_| {}
                } else |_| {}
            } else |_| {}
        }
        fonts_count = @intCast(seen.count());
    } else |_| {}
    try stats.put(c.a, "fonts_used", .{ .int = fonts_count });
    return stats;
}


pub fn textGet(c: *Ctx, app: com.Obj, start: i64, end_in: i64) ![]const u8 {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const full = doc.callObj("Range", &.{}) catch |e| return comErr(c, e, "Document.Range");
    defer full.release();
    const full_end_v = full.get("End") catch |e| return comErr(c, e, "Range.End");
    const full_end = com.valueAsInt(full_end_v) catch |e| return comErr(c, e, "Range.End");
    const end = if (end_in >= 0) end_in else full_end;
    const rng = doc.callObj("Range", &.{ com.ai(start), com.ai(end) }) catch |e| return comErr(c, e, "Document.Range");
    defer rng.release();
    const tv = rng.get("Text") catch |e| return comErr(c, e, "Range.Text");
    return common.valueText(c.a, tv) catch |e| return comErr(c, e, "Range.Text");
}
