const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const win = @import("../win.zig");
const Ctx = ctxmod.Ctx;

fn comErr(c: *Ctx, e: anyerror, op: []const u8) anyerror {
    if (e == error.Cli) return e;
    return common.comFail(c, op);
}

fn round1(v: f64) f64 {
    return @round(v * 10.0) / 10.0;
}

pub fn dumpWriter(c: *Ctx, app: com.Obj, path_filter: []const u8) !J.Value {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    var commands: std.ArrayList(J.Value) = .empty;
    try commands.append(c.a, try dumpPageSetup(c, doc));

    if (path_filter.len == 0 or common.stringIn(path_filter, "paragraph") or common.stringIn(path_filter, "section")) {
        if (doc.getObj("Paragraphs")) |paras| {
            defer paras.release();
            const cnt = paras.count() catch 0;
            var i: i64 = 1;
            while (i <= cnt) : (i += 1) {
                const p = paras.item(&.{com.ai(i)}) catch continue;
                defer p.release();
                try commands.append(c.a, try dumpParagraph(c, p, i));
            }
        } else |_| {}
    }
    if (path_filter.len == 0 or common.stringIn(path_filter, "table")) {
        if (doc.getObj("Tables")) |tables| {
            defer tables.release();
            const cnt = tables.count() catch 0;
            var i: i64 = 1;
            while (i <= cnt) : (i += 1) {
                const t = tables.item(&.{com.ai(i)}) catch continue;
                defer t.release();
                try commands.append(c.a, try dumpTable(c, t, i));
            }
        } else |_| {}
    }
    if (path_filter.len == 0 or common.stringIn(path_filter, "image") or common.stringIn(path_filter, "shape")) {
        if (doc.getObj("InlineShapes")) |shapes| {
            defer shapes.release();
            const cnt = shapes.count() catch 0;
            var i: i64 = 1;
            while (i <= cnt) : (i += 1) {
                const sh = shapes.item(&.{com.ai(i)}) catch continue;
                defer sh.release();
                try commands.append(c.a, try dumpInlineShape(c, sh, i));
            }
        } else |_| {}
    }
    if (path_filter.len == 0 or common.stringIn(path_filter, "header") or common.stringIn(path_filter, "footer")) {
        if (doc.getObj("Sections")) |sections| {
            defer sections.release();
            const sc = sections.count() catch 0;
            var si: i64 = 1;
            while (si <= sc) : (si += 1) {
                const section = sections.item(&.{com.ai(si)}) catch continue;
                defer section.release();
                if (section.getObj("Headers")) |headers| {
                    defer headers.release();
                    if (headers.item(&.{com.ai(1)})) |header| {
                        defer header.release();
                        if (header.get("Exists")) |ex| {
                            if (ex.asBool() orelse false) try commands.append(c.a, try dumpHeaderFooter(c, header, "header", si));
                        } else |_| {}
                    } else |_| {}
                } else |_| {}
                if (section.getObj("Footers")) |footers| {
                    defer footers.release();
                    if (footers.item(&.{com.ai(1)})) |footer| {
                        defer footer.release();
                        if (footer.get("Exists")) |ex| {
                            if (ex.asBool() orelse false) try commands.append(c.a, try dumpHeaderFooter(c, footer, "footer", si));
                        } else |_| {}
                    } else |_| {}
                } else |_| {}
            }
        } else |_| {}
    }
    return .{ .array = commands.items };
}

fn dumpPageSetup(c: *Ctx, doc: com.Obj) !J.Value {
    const o = try J.newObj(c.a);
    try o.put(c.a, "action", .{ .string = "writer.page_setup" });
    const params = try J.newObj(c.a);
    if (doc.getObj("PageSetup")) |ps| {
        defer ps.release();
        const flds = [_]struct { name: []const u8, prop: []const u8 }{
            .{ .name = "top_margin", .prop = "TopMargin" },
            .{ .name = "bottom_margin", .prop = "BottomMargin" },
            .{ .name = "left_margin", .prop = "LeftMargin" },
            .{ .name = "right_margin", .prop = "RightMargin" },
            .{ .name = "page_width", .prop = "PageWidth" },
            .{ .name = "page_height", .prop = "PageHeight" },
        };
        for (flds) |f| {
            const v = ps.get(f.prop) catch continue;
            try params.put(c.a, f.name, .{ .float = round1(v.asFloat() orelse 0) });
        }
        if (ps.get("Orientation")) |ov| {
            try params.put(c.a, "orientation", .{ .string = common.valueText(c.a, ov) catch "" });
        } else |_| {}
        try o.put(c.a, "params", params);
    } else |_| {
        try o.put(c.a, "params", params);
        try o.put(c.a, "_error", .{ .string = "无法读取页面设置" });
    }
    return o;
}

fn dumpParagraph(c: *Ctx, para: com.Obj, index: i64) !J.Value {
    var text: []const u8 = "";
    var alignment: []const u8 = "";
    var style: []const u8 = "";
    const params = try J.newObj(c.a);
    if (para.getObj("Range")) |rng| {
        defer rng.release();
        if (rng.get("Text")) |tv| text = common.rstripCell(common.valueText(c.a, tv) catch "") else |_| {}
        if (rng.getObj("Font")) |font| {
            defer font.release();
            const fo = try J.newObj(c.a);
            if (font.get("Name")) |v| try fo.put(c.a, "name", .{ .string = common.valueText(c.a, v) catch "" }) else |_| {}
            if (font.get("Size")) |v| {
                const sz = v.asFloat() orelse 0;
                try fo.put(c.a, "size", .{ .float = round1(sz) });
            } else |_| {}
            if (font.get("Bold")) |v| try fo.put(c.a, "bold", .{ .bool = v.asBool() orelse false }) else |_| {}
            if (font.get("Italic")) |v| try fo.put(c.a, "italic", .{ .bool = v.asBool() orelse false }) else |_| {}
            if (font.get("Color")) |v| try fo.put(c.a, "color", .{ .string = common.valueText(c.a, v) catch "" }) else |_| {}
            try params.put(c.a, "font", fo);
        } else |_| {}
    } else |_| {}
    if (para.get("Alignment")) |av| alignment = common.valueText(c.a, av) catch "" else |_| {}
    if (para.get("Style")) |sv| {
        switch (sv) {
            .obj => |so| {
                defer so.release();
                if (so.get("NameLocal")) |nv| style = common.valueText(c.a, nv) catch "" else |_| {
                    if (so.get("Name")) |nv| style = common.valueText(c.a, nv) catch "" else |_| {}
                }
            },
            else => style = common.valueText(c.a, sv) catch "",
        }
    } else |_| {}
    try params.set(c.a, "index", .{ .int = index });
    try params.set(c.a, "text", .{ .string = text });
    try params.set(c.a, "style", .{ .string = style });
    try params.set(c.a, "alignment", .{ .string = alignment });
    const o = try J.newObj(c.a);
    try o.put(c.a, "action", .{ .string = "writer.insert_text" });
    try o.put(c.a, "params", params);
    return o;
}

fn dumpTable(c: *Ctx, table: com.Obj, index: i64) !J.Value {
    var data: std.ArrayList(J.Value) = .empty;
    var cols_count: i64 = 0;
    if (table.getObj("Rows")) |rows| {
        defer rows.release();
        if (table.getObj("Columns")) |cols| {
            defer cols.release();
            const rc = rows.count() catch 0;
            const cc = cols.count() catch 0;
            cols_count = cc;
            var r: i64 = 1;
            while (r <= rc) : (r += 1) {
                var row_data: std.ArrayList(J.Value) = .empty;
                var c_i: i64 = 1;
                while (c_i <= cc) : (c_i += 1) {
                    var cell_text: []const u8 = "";
                    if (table.callObj("Cell", &.{ com.ai(r), com.ai(c_i) })) |cell| {
                        defer cell.release();
                        if (cell.getObj("Range")) |rng| {
                            defer rng.release();
                            if (rng.get("Text")) |tv| cell_text = common.rstripCell(common.valueText(c.a, tv) catch "") else |_| {}
                        } else |_| {}
                    } else |_| {}
                    try row_data.append(c.a, .{ .string = cell_text });
                }
                try data.append(c.a, .{ .array = row_data.items });
            }
        } else |_| {}
    } else |_| {}
    const params = try J.newObj(c.a);
    try params.put(c.a, "index", .{ .int = index });
    try params.put(c.a, "rows", .{ .int = @intCast(data.items.len) });
    try params.put(c.a, "cols", .{ .int = cols_count });
    try params.put(c.a, "data", .{ .array = data.items });
    const o = try J.newObj(c.a);
    try o.put(c.a, "action", .{ .string = "writer.insert_table" });
    try o.put(c.a, "params", params);
    return o;
}

fn dumpInlineShape(c: *Ctx, shape: com.Obj, index: i64) !J.Value {
    const params = try J.newObj(c.a);
    try params.put(c.a, "index", .{ .int = index });
    const w = if (shape.get("Width")) |v| v.asFloat() orelse 0 else |_| 0;
    const h = if (shape.get("Height")) |v| v.asFloat() orelse 0 else |_| 0;
    try params.put(c.a, "width", .{ .float = round1(w) });
    try params.put(c.a, "height", .{ .float = round1(h) });
    var alt: []const u8 = "";
    if (shape.get("AlternativeText")) |v| alt = common.valueText(c.a, v) catch "" else |_| {}
    try params.put(c.a, "alt_text", .{ .string = alt });
    if (shape.getObj("LinkFormat")) |lf| {
        defer lf.release();
        if (lf.get("SourceFullName")) |v| {
            const path = common.valueText(c.a, v) catch "";
            if (path.len > 0) try params.put(c.a, "source_path", .{ .string = path });
        } else |_| {}
    } else |_| {}
    const o = try J.newObj(c.a);
    try o.put(c.a, "action", .{ .string = "writer.insert_image" });
    try o.put(c.a, "params", params);
    return o;
}

fn dumpHeaderFooter(c: *Ctx, hf: com.Obj, kind: []const u8, section_index: i64) !J.Value {
    var paragraphs: std.ArrayList(J.Value) = .empty;
    if (hf.getObj("Range")) |rng| {
        defer rng.release();
        if (rng.getObj("Paragraphs")) |paras| {
            defer paras.release();
            const cnt = paras.count() catch 0;
            var i: i64 = 1;
            while (i <= cnt) : (i += 1) {
                const p = paras.item(&.{com.ai(i)}) catch continue;
                defer p.release();
                const po = try J.newObj(c.a);
                var text: []const u8 = "";
                if (p.getObj("Range")) |prng| {
                    defer prng.release();
                    if (prng.get("Text")) |tv| text = common.rstripCell(common.valueText(c.a, tv) catch "") else |_| {}
                } else |_| {}
                var alignment: []const u8 = "";
                if (p.get("Alignment")) |av| alignment = common.valueText(c.a, av) catch "" else |_| {}
                try po.put(c.a, "text", .{ .string = text });
                try po.put(c.a, "alignment", .{ .string = alignment });
                try paragraphs.append(c.a, po);
            }
        } else |_| {}
    } else |_| {}
    const params = try J.newObj(c.a);
    try params.put(c.a, "section_index", .{ .int = section_index });
    try params.put(c.a, "paragraphs", .{ .array = paragraphs.items });
    const o = try J.newObj(c.a);
    try o.put(c.a, "action", .{ .string = try std.fmt.allocPrint(c.a, "writer.set_{s}", .{kind}) });
    try o.put(c.a, "params", params);
    return o;
}

pub fn dumpImpress(c: *Ctx, app: com.Obj, path_filter: []const u8) !J.Value {
    _ = path_filter;
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    var commands: std.ArrayList(J.Value) = .empty;
    if (pres.getObj("PageSetup")) |ps| {
        defer ps.release();
        const w = if (ps.get("SlideWidth")) |v| v.asFloat() orelse 0 else |_| 0;
        const h = if (ps.get("SlideHeight")) |v| v.asFloat() orelse 0 else |_| 0;
        const params = try J.newObj(c.a);
        try params.put(c.a, "width", .{ .float = round1(w) });
        try params.put(c.a, "height", .{ .float = round1(h) });
        const o = try J.newObj(c.a);
        try o.put(c.a, "action", .{ .string = "impress.slide_setup" });
        try o.put(c.a, "params", params);
        try commands.append(c.a, o);
    } else |_| {}
    if (pres.getObj("Slides")) |slides| {
        defer slides.release();
        const sc = slides.count() catch 0;
        var si: i64 = 1;
        while (si <= sc) : (si += 1) {
            const sl = slides.item(&.{com.ai(si)}) catch continue;
            defer sl.release();
            // layout
            if (sl.get("Layout")) |lv| {
                var layout_name: []const u8 = "";
                switch (lv) {
                    .obj => |lo| {
                        defer lo.release();
                        if (lo.get("Name")) |nv| layout_name = common.valueText(c.a, nv) catch "" else |_| {}
                    },
                    else => layout_name = common.valueText(c.a, lv) catch "",
                }
                const params = try J.newObj(c.a);
                try params.put(c.a, "slide_index", .{ .int = si });
                try params.put(c.a, "layout_name", .{ .string = layout_name });
                const o = try J.newObj(c.a);
                try o.put(c.a, "action", .{ .string = "impress.set_layout" });
                try o.put(c.a, "params", params);
                try commands.append(c.a, o);
            } else |_| {}
            if (sl.getObj("Shapes")) |shapes| {
                defer shapes.release();
                const shc = shapes.count() catch 0;
                var j: i64 = 1;
                while (j <= shc) : (j += 1) {
                    const shape = shapes.item(&.{com.ai(j)}) catch continue;
                    defer shape.release();
                    const shape_type_v = shape.get("Type") catch continue;
                    const shape_type = shape_type_v.asInt() orelse -1;
                    const params = try J.newObj(c.a);
                    try params.put(c.a, "slide_index", .{ .int = si });
                    try params.put(c.a, "shape_index", .{ .int = j });
                    const left = if (shape.get("Left")) |v| v.asFloat() orelse 0 else |_| 0;
                    const top = if (shape.get("Top")) |v| v.asFloat() orelse 0 else |_| 0;
                    const width = if (shape.get("Width")) |v| v.asFloat() orelse 0 else |_| 0;
                    const height = if (shape.get("Height")) |v| v.asFloat() orelse 0 else |_| 0;
                    try params.put(c.a, "left", .{ .float = round1(left) });
                    try params.put(c.a, "top", .{ .float = round1(top) });
                    try params.put(c.a, "width", .{ .float = round1(width) });
                    try params.put(c.a, "height", .{ .float = round1(height) });
                    const action: []const u8 = if (shape_type == 1 or shape_type == 14 or shape_type == 17) "impress.set_text" else if (shape_type == 13) "impress.insert_image" else if (shape_type == 19) "impress.insert_table" else "impress.shape_info";
                    if (shape_type == 1 or shape_type == 14 or shape_type == 17) {
                        var text: []const u8 = "";
                        if (shape.get("HasTextFrame")) |htf| {
                            if (htf.asBool() orelse false) {
                                if (shape.getObj("TextFrame")) |tf| {
                                    defer tf.release();
                                    if (tf.getObj("TextRange")) |tr| {
                                        defer tr.release();
                                        if (tr.get("Text")) |tv| text = common.valueText(c.a, tv) catch "" else |_| {}
                                    } else |_| {}
                                } else |_| {}
                            }
                        } else |_| {}
                        try params.put(c.a, "text", .{ .string = text });
                        try params.put(c.a, "shape_type", .{ .int = shape_type });
                    } else if (shape_type == 13) {
                        var alt: []const u8 = "";
                        if (shape.get("AlternativeText")) |v| alt = common.valueText(c.a, v) catch "" else |_| {}
                        try params.put(c.a, "alt_text", .{ .string = alt });
                    } else if (shape_type == 19) {
                        var data: std.ArrayList(J.Value) = .empty;
                        if (shape.getObj("Table")) |tbl| {
                            defer tbl.release();
                            if (tbl.getObj("Rows")) |rows| {
                                defer rows.release();
                                if (tbl.getObj("Columns")) |cols| {
                                    defer cols.release();
                                    const rc = rows.count() catch 0;
                                    const cc = cols.count() catch 0;
                                    var r: i64 = 1;
                                    while (r <= rc) : (r += 1) {
                                        var row_data: std.ArrayList(J.Value) = .empty;
                                        var c_i: i64 = 1;
                                        while (c_i <= cc) : (c_i += 1) {
                                            var ctext: []const u8 = "";
                                            if (tbl.callObj("Cell", &.{ com.ai(r), com.ai(c_i) })) |cell| {
                                                defer cell.release();
                                                if (cell.getObj("Shape")) |cs| {
                                                    defer cs.release();
                                                    if (cs.getObj("TextFrame")) |tf| {
                                                        defer tf.release();
                                                        if (tf.getObj("TextRange")) |tr| {
                                                            defer tr.release();
                                                            if (tr.get("Text")) |tv| ctext = common.valueText(c.a, tv) catch "" else |_| {}
                                                        } else |_| {}
                                                    } else |_| {}
                                                } else |_| {}
                                            } else |_| {}
                                            try row_data.append(c.a, .{ .string = ctext });
                                        }
                                        try data.append(c.a, .{ .array = row_data.items });
                                    }
                                } else |_| {}
                            } else |_| {}
                        } else |_| {}
                        try params.put(c.a, "data", .{ .array = data.items });
                    } else {
                        try params.put(c.a, "shape_type", .{ .int = shape_type });
                    }
                    const co = try J.newObj(c.a);
                    try co.put(c.a, "action", .{ .string = action });
                    try co.put(c.a, "params", params);
                    try commands.append(c.a, co);
                }
            } else |_| {}
        }
    } else |_| {}
    return .{ .array = commands.items };
}

pub fn dumpWriterToFile(c: *Ctx, input_path: []const u8, output_path: []const u8, path_filter: []const u8) !i64 {
    var s = try common.start(c, "writer");
    defer common.stop(c, &s);
    const doc = common.openWriterDoc(s.app, input_path, true) catch |e| return comErr(c, e, "Documents.Open");
    defer doc.release();
    const commands = try dumpWriter(c, s.app, path_filter);
    const text = J.stringify(c.a, commands, true) catch |e| return comErr(c, e, "json");
    win.writeFileData(c.io, output_path, text) catch return c.fail("FileOperationError", 20, "", "文件操作失败: {s}", .{output_path});
    _ = doc.call("Close", &.{}) catch {};
    return @intCast(commands.array.len);
}

pub fn dumpImpressToFile(c: *Ctx, input_path: []const u8, output_path: []const u8, path_filter: []const u8) !i64 {
    var s = try common.start(c, "impress");
    defer common.stop(c, &s);
    const pres = common.openImpressPres(s.app, input_path, true) catch |e| return comErr(c, e, "Presentations.Open");
    defer pres.release();
    const commands = try dumpImpress(c, s.app, path_filter);
    const text = J.stringify(c.a, commands, true) catch |e| return comErr(c, e, "json");
    win.writeFileData(c.io, output_path, text) catch return c.fail("FileOperationError", 20, "", "文件操作失败: {s}", .{output_path});
    _ = pres.call("Close", &.{}) catch {};
    return @intCast(commands.array.len);
}

fn replayWriter(c: *Ctx, app: com.Obj, commands: J.Value) !i64 {
    if (commands != .array) return 0;
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    var executed: i64 = 0;
    for (commands.array) |cmd| {
        if (cmd != .object) continue;
        const action = cmd.getStr("action") orelse "";
        const known = std.mem.eql(u8, action, "writer.page_setup") or std.mem.eql(u8, action, "writer.insert_text") or std.mem.eql(u8, action, "writer.insert_table") or std.mem.eql(u8, action, "writer.insert_image") or std.mem.eql(u8, action, "writer.set_header") or std.mem.eql(u8, action, "writer.set_footer");
        if (!known) continue;
        const params = cmd.get("params") orelse continue;
        if (std.mem.eql(u8, action, "writer.page_setup")) {
            replayPageSetup(c, doc, params) catch continue;
        } else if (std.mem.eql(u8, action, "writer.insert_text")) {
            replayInsertText(c, doc, params) catch continue;
        } else if (std.mem.eql(u8, action, "writer.insert_table")) {
            replayInsertTable(c, doc, params) catch continue;
        } else if (std.mem.eql(u8, action, "writer.insert_image")) {
            replayInsertImage(c, doc, params) catch continue;
        }
        executed += 1;
    }
    return executed;
}

fn setIfPresent(c: *Ctx, obj: com.Obj, params: J.Value, key: []const u8, prop: []const u8) !void {
    if (params.get(key)) |v| {
        const arg = try common.jsonToArgA(c.a, v);
        try obj.set(prop, arg);
    }
}

fn replayPageSetup(c: *Ctx, doc: com.Obj, params: J.Value) !void {
    const ps = try doc.getObj("PageSetup");
    defer ps.release();
    try setIfPresent(c, ps, params, "top_margin", "TopMargin");
    try setIfPresent(c, ps, params, "bottom_margin", "BottomMargin");
    try setIfPresent(c, ps, params, "left_margin", "LeftMargin");
    try setIfPresent(c, ps, params, "right_margin", "RightMargin");
    try setIfPresent(c, ps, params, "page_width", "PageWidth");
    try setIfPresent(c, ps, params, "page_height", "PageHeight");
}

fn replayInsertText(c: *Ctx, doc: com.Obj, params: J.Value) !void {
    _ = c;
    const text = params.getStr("text") orelse "";
    if (text.len == 0) return;
    const idx = params.getInt("index") orelse 0;
    if (idx > 0) {
        const paras = try doc.getObj("Paragraphs");
        defer paras.release();
        const cnt = try paras.count();
        if (idx <= cnt) {
            const para = try paras.item(&.{com.ai(idx)});
            defer para.release();
            const rng = try para.getObj("Range");
            defer rng.release();
            try rng.set("Text", com.as(text));
            if (params.get("alignment")) |av| {
                if (av == .string) {
                    if (std.fmt.parseInt(i64, common.trimWs(av.string), 10)) |num| {
                        para.set("Alignment", com.ai(num)) catch {};
                    } else |_| {}
                } else if (av.asInt()) |num| {
                    para.set("Alignment", com.ai(num)) catch {};
                }
            }
        }
    }
}

fn replayInsertTable(c: *Ctx, doc: com.Obj, params: J.Value) !void {
    if (params.get("data")) |data| {
        if (data != .array or data.array.len == 0) return;
        const rows: i64 = @intCast(data.array.len);
        var cols: i64 = 1;
        if (data.array[0] == .array) cols = @intCast(data.array[0].array.len);
        const rng = try doc.callObj("Range", &.{ com.ai(0), com.ai(0) });
        defer rng.release();
        const tables = try doc.getObj("Tables");
        defer tables.release();
        const tv = try tables.call("Add", &.{ com.ao(rng), com.ai(rows), com.ai(cols) });
        const table = switch (tv) { .obj => |o| o, else => return };
        defer table.release();
        for (data.array, 0..) |rowv, r_idx| {
            if (rowv != .array) continue;
            for (rowv.array, 0..) |cellv, c_idx| {
                const cell = table.callObj("Cell", &.{ com.ai(@intCast(r_idx + 1)), com.ai(@intCast(c_idx + 1)) }) catch continue;
                defer cell.release();
                const cr = cell.getObj("Range") catch continue;
                defer cr.release();
                cr.set("Text", com.as(try J.scalarToString(c.a, cellv))) catch {};
            }
        }
    }
}

fn replayInsertImage(c: *Ctx, doc: com.Obj, params: J.Value) !void {
    const source = params.getStr("source_path") orelse "";
    if (source.len > 0 and win.exists(c.a, source)) {
        const ish = try doc.getObj("InlineShapes");
        defer ish.release();
        const v = try ish.call("AddPicture", &.{com.as(source)});
        if (v == .obj) v.obj.release();
    }
}

fn replayImpress(c: *Ctx, app: com.Obj, commands: J.Value) !i64 {
    if (commands != .array) return 0;
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    var executed: i64 = 0;
    for (commands.array) |cmd| {
        if (cmd != .object) continue;
        const action = cmd.getStr("action") orelse "";
        const params = cmd.get("params") orelse continue;
        if (std.mem.eql(u8, action, "impress.slide_setup")) {
            if (pres.getObj("PageSetup")) |ps| {
                defer ps.release();
                if (params.get("width")) |w| {
                    const cur = ps.get("SlideWidth") catch null;
                    const val = w.asFloat() orelse if (cur) |cv| cv.asFloat() orelse 0 else 0;
                    ps.set("SlideWidth", com.af(val)) catch {};
                } else {}
                if (params.get("height")) |h| {
                    const cur = ps.get("SlideHeight") catch null;
                    const val = h.asFloat() orelse if (cur) |cv| cv.asFloat() orelse 0 else 0;
                    ps.set("SlideHeight", com.af(val)) catch {};
                } else {}
                executed += 1;
            } else |_| {}
        } else if (std.mem.eql(u8, action, "impress.set_text")) {
            const si = params.getInt("slide_index") orelse 0;
            const shi = params.getInt("shape_index") orelse 0;
            const text = params.getStr("text") orelse "";
            if (si > 0 and shi > 0) {
                if (pres.getObj("Slides")) |slides| {
                    defer slides.release();
                    if (slides.item(&.{com.ai(si)})) |sl| {
                        defer sl.release();
                        if (sl.getObj("Shapes")) |shapes| {
                            defer shapes.release();
                            if (shapes.item(&.{com.ai(shi)})) |shape| {
                                defer shape.release();
                                if (shape.get("HasTextFrame")) |htf| {
                                    if (htf.asBool() orelse false) {
                                        if (shape.getObj("TextFrame")) |tf| {
                                            defer tf.release();
                                            if (tf.getObj("TextRange")) |tr| {
                                                defer tr.release();
                                                tr.set("Text", com.as(text)) catch {};
                                            } else |_| {}
                                        } else |_| {}
                                    }
                                } else |_| {}
                            } else |_| {}
                        } else |_| {}
                    } else |_| {}
                } else |_| {}
            }
            executed += 1;
        } else {
            executed += 1;
        }
    }
    return executed;
}

pub fn batchReplayToFile(c: *Ctx, app_type: []const u8, input_json: []const u8, output_path: []const u8) !i64 {
    const raw = win.readFileAlloc(c.a, c.io, input_json, 64 * 1024 * 1024) catch return c.fail("FileOperationError", 20, "", "文件操作失败: {s}", .{input_json});
    const commands = J.parse(c.a, raw) catch return c.fail("ValidationError", 50, "", "JSON 解析失败: {s}", .{input_json});
    if (!std.mem.eql(u8, app_type, "writer") and !std.mem.eql(u8, app_type, "impress")) {
        return c.fail("ValueError", 1, "", "不支持的文档类型: {s}", .{app_type});
    }
    var s = try common.start(c, app_type);
    defer common.stop(c, &s);
    var executed: i64 = 0;
    if (std.mem.eql(u8, app_type, "writer")) {
        const docs = s.app.getObj("Documents") catch |e| return comErr(c, e, "Documents");
        defer docs.release();
        const dv = docs.call("Add", &.{}) catch |e| return comErr(c, e, "Documents.Add");
        const doc = switch (dv) { .obj => |o| o, else => return common.comFail(c, "Documents.Add") };
        defer doc.release();
        executed = try replayWriter(c, s.app, commands);
        _ = doc.call("SaveAs", &.{com.as(output_path)}) catch |e| return comErr(c, e, "SaveAs");
    } else {
        const pres_col = s.app.getObj("Presentations") catch |e| return comErr(c, e, "Presentations");
        defer pres_col.release();
        const pv = pres_col.call("Add", &.{}) catch |e| return comErr(c, e, "Presentations.Add");
        const pres = switch (pv) { .obj => |o| o, else => return common.comFail(c, "Presentations.Add") };
        defer pres.release();
        executed = try replayImpress(c, s.app, commands);
        _ = pres.call("SaveAs", &.{com.as(output_path)}) catch |e| return comErr(c, e, "SaveAs");
    }
    return executed;
}
