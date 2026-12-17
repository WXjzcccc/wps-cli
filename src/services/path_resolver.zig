const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const common = @import("common.zig");
const Ctx = ctxmod.Ctx;

const Index = union(enum) {
    none,
    int: i64,
    str: []const u8,
    tuple: [2]i64,
};

const Component = struct {
    element: []const u8,
    index: Index,
};

fn comErr(c: *Ctx, e: anyerror, op: []const u8) anyerror {
    if (e == error.Cli) return e;
    return common.comFail(c, op);
}

fn parseFull(c: *Ctx, path: []const u8) ![]Component {
    if (path.len == 0 or path[0] != '/') {
        return c.fail("ValidationError", 50, "有效示例: /slide[1]/shape[2], /section[1]/paragraph[3]", "路径必须以 '/' 开头: '{s}'", .{path});
    }
    var list: std.ArrayList(Component) = .empty;
    var pos: usize = 0;
    while (pos < path.len) {
        if (path[pos] != '/') {
            pos += 1;
            continue;
        }
        pos += 1;
        const el_start = pos;
        while (pos < path.len and (std.ascii.isAlphabetic(path[pos]) or path[pos] == '_')) pos += 1;
        if (pos == el_start) continue;
        const element = try std.ascii.allocLowerString(c.a, path[el_start..pos]);
        var idx: Index = .none;
        if (pos < path.len and path[pos] == '[') {
            const close = std.mem.indexOfScalarPos(u8, path, pos + 1, ']') orelse
                return c.fail("ValidationError", 50, "", "无法解析路径: '{s}'", .{path});
            const raw = common.trimWs(path[pos + 1 .. close]);
            pos = close + 1;
            if (raw.len >= 2 and (raw[0] == '"' or raw[0] == '\'')) {
                if (raw[raw.len - 1] != raw[0]) return c.fail("ValidationError", 50, "", "无法解析路径: '{s}'", .{path});
                idx = .{ .str = try c.a.dupe(u8, raw[1 .. raw.len - 1]) };
            } else {
                var nums: [3]i64 = .{ 0, 0, 0 };
                var count: usize = 0;
                var it = std.mem.splitScalar(u8, raw, ',');
                while (it.next()) |part| {
                    const trimmed = common.trimWs(part);
                    if (trimmed.len == 0) continue;
                    if (count >= 2) return c.fail("ValidationError", 50, "", "索引格式无效: [{s}] — 最多支持两个维度 (row,col)", .{raw});
                    nums[count] = std.fmt.parseInt(i64, trimmed, 10) catch return c.fail("ValidationError", 50, "", "无法解析路径: '{s}'", .{path});
                    count += 1;
                }
                if (count == 1) idx = .{ .int = nums[0] } else if (count == 2) idx = .{ .tuple = .{ nums[0], nums[1] } };
            }
        }
        try list.append(c.a, .{ .element = element, .index = idx });
    }
    if (list.items.len == 0) {
        return c.fail("ValidationError", 50, "有效示例: /slide[1]/shape[2], /section[1]/paragraph[3]", "无法解析路径: '{s}'", .{path});
    }
    return list.items;
}

fn checkIndex(c: *Ctx, comp: Component, max_val: i64, path: []const u8) !void {
    switch (comp.index) {
        .int => |idx| {
            if (idx < 1 or idx > max_val) {
                const max_eff = if (max_val < 1) 1 else max_val;
                var sug: std.ArrayList(u8) = .empty;
                try sug.appendSlice(c.a, "[");
                var i: i64 = 1;
                while (i <= @min(max_eff, 5)) : (i += 1) {
                    if (i > 1) try sug.appendSlice(c.a, ", ");
                    try sug.print(c.a, "{d}", .{i});
                }
                if (max_eff > 5) try sug.appendSlice(c.a, ", ...");
                try sug.appendSlice(c.a, "]");
                return c.fail("ValidationError", 50, try std.fmt.allocPrint(c.a, "可用索引: {s}", .{sug.items}), "路径 '{s}' 中 {s}[{d}] 越界（有效范围: 1-{d}）", .{ path, comp.element, idx, max_eff });
            }
        },
        else => {},
    }
}

fn countOf(c: *Ctx, obj: com.Obj, prop: []const u8) !i64 {
    const coll = obj.getObj(prop) catch |e| return comErr(c, e, prop);
    defer coll.release();
    return coll.count() catch |e| return comErr(c, e, prop);
}

fn itemOf(c: *Ctx, obj: com.Obj, prop: []const u8, idx: i64) !com.Obj {
    const coll = obj.getObj(prop) catch |e| return comErr(c, e, prop);
    defer coll.release();
    return coll.item(&.{com.ai(idx)}) catch |e| return comErr(c, e, prop);
}

fn collectionOf(c: *Ctx, base: com.Obj, prop: []const u8) !com.Obj {
    if (base.getObj(prop)) |coll| return coll else |_| {}
    if (base.getObj("Range")) |rng| {
        defer rng.release();
        if (rng.getObj(prop)) |coll| return coll else |_| {}
    } else |_| {}
    return base.getObj(prop) catch |e| return comErr(c, e, prop);
}

pub fn resolveWriter(c: *Ctx, app: com.Obj, path: []const u8) !com.Obj {
    const comps = try parseFull(c, path);
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    if (comps.len == 1 and std.mem.eql(u8, comps[0].element, "body") and comps[0].index == .none) {
        const content = doc.getObj("Content") catch |e| return comErr(c, e, "Content");
        doc.release();
        return content;
    }
    var current: ?com.Obj = null;
    errdefer if (current) |cur| cur.release();
    for (comps) |comp| {
        if (std.mem.eql(u8, comp.element, "section")) {
            const cnt = try countOf(c, doc, "Sections");
            try checkIndex(c, comp, cnt, path);
            const idx = switch (comp.index) { .int => |i| i, else => 1 };
            if (current) |cur| cur.release();
            current = try itemOf(c, doc, "Sections", idx);
        } else if (std.mem.eql(u8, comp.element, "paragraph")) {
            const base = current orelse doc;
            const paras = try collectionOf(c, base, "Paragraphs");
            defer paras.release();
            const cnt = paras.count() catch |e| return comErr(c, e, "Paragraphs.Count");
            try checkIndex(c, comp, cnt, path);
            const idx = switch (comp.index) { .int => |i| i, else => 1 };
            const next = paras.item(&.{com.ai(idx)}) catch |e| return comErr(c, e, "Paragraphs(Item)");
            if (current) |cur| cur.release();
            current = next;
        } else if (std.mem.eql(u8, comp.element, "table")) {
            const base = current orelse doc;
            const tables = try collectionOf(c, base, "Tables");
            defer tables.release();
            const cnt = tables.count() catch |e| return comErr(c, e, "Tables.Count");
            try checkIndex(c, comp, cnt, path);
            const idx = switch (comp.index) { .int => |i| i, else => 1 };
            const next = tables.item(&.{com.ai(idx)}) catch |e| return comErr(c, e, "Tables(Item)");
            if (current) |cur| cur.release();
            current = next;
        } else if (std.mem.eql(u8, comp.element, "cell")) {
            const base = current orelse return c.fail("ValidationError", 50, "有效示例: /section[1]/table[2]/cell[3,1]", "路径 '{s}': cell 必须跟在 table 后面", .{path});
            const pair: [2]i64 = switch (comp.index) {
                .tuple => |t| t,
                else => return c.fail("ValidationError", 50, "有效示例: /cell[3,1]", "路径 '{s}': cell 需要 (row, col) 索引", .{path}),
            };
            const rows = try countOf(c, base, "Rows");
            const cols = try countOf(c, base, "Columns");
            try checkIndex(c, .{ .element = "row", .index = .{ .int = pair[0] } }, rows, path);
            try checkIndex(c, .{ .element = "col", .index = .{ .int = pair[1] } }, cols, path);
            const next = base.callObj("Cell", &.{ com.ai(pair[0]), com.ai(pair[1]) }) catch |e| return comErr(c, e, "Table.Cell");
            if (current) |cur| cur.release();
            current = next;
        } else if (std.mem.eql(u8, comp.element, "header") or std.mem.eql(u8, comp.element, "footer")) {
            const cnt = try countOf(c, doc, "Sections");
            try checkIndex(c, comp, cnt, path);
            const idx = switch (comp.index) { .int => |i| i, else => 1 };
            const section = try itemOf(c, doc, "Sections", idx);
            defer section.release();
            const coll_name = if (std.mem.eql(u8, comp.element, "header")) "Headers" else "Footers";
            const coll = section.getObj(coll_name) catch |e| return comErr(c, e, coll_name);
            defer coll.release();
            const next = coll.item(&.{com.ai(1)}) catch |e| return comErr(c, e, coll_name);
            if (current) |cur| cur.release();
            current = next;
        } else if (std.mem.eql(u8, comp.element, "body")) {
            const next = doc.addRef();
            if (current) |cur| cur.release();
            current = next;
        } else {
            return c.fail("ValidationError", 50, "支持的 Writer 元素: body, section, paragraph, table, cell, header, footer", "路径 '{s}': Writer 不支持元素类型 '{s}'", .{ path, comp.element });
        }
    }
    doc.release();
    if (current) |cur| return cur;
    doc.release();
    return c.fail("ValidationError", 50, "路径至少需要包含一个元素", "路径 '{s}': 无法解析到有效对象", .{path});
}

fn isCellRef(s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len and std.ascii.isAlphabetic(s[i])) i += 1;
    if (i == 0) return false;
    var digits: usize = 0;
    while (i < s.len and s[i] >= '0' and s[i] <= '9') : (i += 1) digits += 1;
    return digits > 0 and i == s.len;
}

pub fn resolveCalc(c: *Ctx, app: com.Obj, path: []const u8) !com.Obj {
    var comps: []Component = undefined;
    if (path.len > 0 and path[0] == '$') {
        const colon = std.mem.indexOfScalarPos(u8, path, 1, ':') orelse
            return c.fail("ValidationError", 50, "有效示例: $Sheet1:A1, $Sheet1:A1:B10", "无效的 Excel 风格路径: '{s}'", .{path});
        if (colon <= 1 or colon + 1 >= path.len) return c.fail("ValidationError", 50, "有效示例: $Sheet1:A1, $Sheet1:A1:B10", "无效的 Excel 风格路径: '{s}'", .{path});
        const sheet_name = path[1..colon];
        const ref = path[colon + 1 ..];
        const arr = try c.a.alloc(Component, 2);
        arr[0] = .{ .element = "sheet", .index = .{ .str = sheet_name } };
        arr[1] = .{ .element = if (isCellRef(ref)) "cell" else "range", .index = .{ .str = ref } };
        comps = arr;
    } else {
        comps = try parseFull(c, path);
    }
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    var current: ?com.Obj = null;
    var ws: ?com.Obj = null;
    errdefer {
        if (current) |cur| cur.release();
        if (ws) |w| if (current) |cur| { if (cur.p != w.p) w.release(); } else w.release();
    }
    for (comps) |comp| {
        if (std.mem.eql(u8, comp.element, "sheet")) {
            switch (comp.index) {
                .str => |name| {
                    const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
                    defer sheets.release();
                    const sh = sheets.item(&.{com.as(name)}) catch {
                        var names: std.ArrayList([]const u8) = .empty;
                        const cnt = sheets.count() catch 0;
                        var i: i64 = 1;
                        while (i <= cnt) : (i += 1) {
                            if (sheets.item(&.{com.ai(i)})) |s| {
                                defer s.release();
                                if (s.get("Name")) |nv| { try names.append(c.a, common.valueText(c.a, nv) catch ""); } else |_| {}
                            } else |_| {}
                        }
                        return c.fail("ValidationError", 50, try std.fmt.allocPrint(c.a, "可用工作表: [{s}]", .{try std.mem.join(c.a, ", ", names.items)}), "路径 '{s}': 工作表 '{s}' 不存在", .{ path, name });
                    };
                    if (ws) |w| w.release();
                    ws = sh;
                    if (current) |cur| cur.release();
                    current = sh.addRef();
                },
                .int => |idx| {
                    const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
                    defer sheets.release();
                    const cnt = sheets.count() catch |e| return comErr(c, e, "Sheets.Count");
                    try checkIndex(c, comp, cnt, path);
                    const sh = sheets.item(&.{com.ai(idx)}) catch |e| return comErr(c, e, "Sheets(Item)");
                    if (ws) |w| w.release();
                    ws = sh;
                    if (current) |cur| cur.release();
                    current = sh.addRef();
                },
                else => return c.fail("ValidationError", 50, "有效示例: /sheet[\"Sheet1\"] 或 /sheet[1]", "路径 '{s}': sheet 需要名称或数字索引", .{path}),
            }
        } else if (std.mem.eql(u8, comp.element, "cell") or std.mem.eql(u8, comp.element, "range")) {
            const is_cell = std.mem.eql(u8, comp.element, "cell");
            const ref = switch (comp.index) {
                .str => |s| s,
                else => {
                    if (is_cell) return c.fail("ValidationError", 50, "有效示例: /sheet[\"Sheet1\"]/cell[\"C12\"]", "路径 '{s}': cell 需要 Excel 单元格引用 (如 'C12')", .{path});
                    return c.fail("ValidationError", 50, "有效示例: /sheet[\"Sheet1\"]/range[\"A1:B10\"]", "路径 '{s}': range 需要区域引用 (如 'A1:B10')", .{path});
                },
            };
            if (is_cell and !isCellRef(ref)) return c.fail("ValidationError", 50, "有效示例: /sheet[\"Sheet1\"]/cell[\"C12\"]", "路径 '{s}': cell 需要 Excel 单元格引用 (如 'C12')", .{path});
            if (!is_cell and std.mem.indexOfScalar(u8, ref, ':') == null) return c.fail("ValidationError", 50, "有效示例: /sheet[\"Sheet1\"]/range[\"A1:B10\"]", "路径 '{s}': range 需要区域引用 (如 'A1:B10')", .{path});
            var ws_use: com.Obj = undefined;
            var ws_owned = false;
            if (ws) |w| {
                ws_use = w;
            } else {
                ws_use = app.getObj("ActiveSheet") catch |e| return comErr(c, e, "ActiveSheet");
                ws_owned = true;
            }
            defer if (ws_owned) ws_use.release();
            const rng = ws_use.callObj("Range", &.{com.as(ref)}) catch {
                return c.fail("ValidationError", 50, if (is_cell) "请检查单元格引用格式 (如 A1, B3)" else "请检查区域引用格式 (如 A1:B10)", "路径 '{s}': 无法访问{s} {s}", .{ path, if (is_cell) "单元格" else "区域", ref });
            };
            if (current) |cur| cur.release();
            current = rng;
        } else if (std.mem.eql(u8, comp.element, "chart")) {
            var ws_use: com.Obj = undefined;
            var ws_owned = false;
            if (ws) |w| {
                ws_use = w;
            } else {
                ws_use = app.getObj("ActiveSheet") catch |e| return comErr(c, e, "ActiveSheet");
                ws_owned = true;
            }
            defer if (ws_owned) ws_use.release();
            const cos = ws_use.callObj("ChartObjects", &.{}) catch |e| return comErr(c, e, "ChartObjects");
            defer cos.release();
            const cnt = cos.count() catch |e| return comErr(c, e, "ChartObjects.Count");
            try checkIndex(c, comp, cnt, path);
            const idx = switch (comp.index) { .int => |i| i, else => 1 };
            const co = cos.item(&.{com.ai(idx)}) catch |e| return comErr(c, e, "ChartObjects(Item)");
            if (current) |cur| cur.release();
            current = co;
        } else {
            return c.fail("ValidationError", 50, "支持的 Calc 元素: sheet, cell, range, chart", "路径 '{s}': Calc 不支持元素类型 '{s}'", .{ path, comp.element });
        }
    }
    if (current) |cur| {
        if (ws) |w| if (w.p == cur.p) {
            ws.?.release();
            return cur.addRef();
        };
        if (ws) |w| w.release();
        return cur;
    }
    if (ws) |w| w.release();
    return c.fail("ValidationError", 50, "路径至少需要包含一个元素", "路径 '{s}': 无法解析到有效对象", .{path});
}

pub fn resolveImpress(c: *Ctx, app: com.Obj, path: []const u8) !com.Obj {
    const comps = try parseFull(c, path);
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    var current: ?com.Obj = null;
    errdefer if (current) |cur| cur.release();
    for (comps) |comp| {
        if (std.mem.eql(u8, comp.element, "slide")) {
            const cnt = try countOf(c, pres, "Slides");
            try checkIndex(c, comp, cnt, path);
            const idx = switch (comp.index) { .int => |i| i, else => 1 };
            const next = try itemOf(c, pres, "Slides", idx);
            if (current) |cur| cur.release();
            current = next;
        } else if (std.mem.eql(u8, comp.element, "shape")) {
            const base = current orelse return c.fail("ValidationError", 50, "有效示例: /slide[1]/shape[2]", "路径 '{s}': shape 必须跟在 slide 后面", .{path});
            const cnt = try countOf(c, base, "Shapes");
            try checkIndex(c, comp, cnt, path);
            const idx = switch (comp.index) { .int => |i| i, else => 1 };
            const shapes = base.getObj("Shapes") catch |e| return comErr(c, e, "Shapes");
            defer shapes.release();
            const next = shapes.item(&.{com.ai(idx)}) catch |e| return comErr(c, e, "Shapes(Item)");
            if (current) |cur| cur.release();
            current = next;
        } else if (std.mem.eql(u8, comp.element, "text")) {
            const base = current orelse return c.fail("ValidationError", 50, "有效示例: /slide[1]/shape[2]/text[1]", "路径 '{s}': text 必须跟在 shape 后面", .{path});
            const tf = base.getObj("TextFrame") catch return c.fail("ValidationError", 50, "有效示例: /slide[1]/shape[2]/text[1]", "路径 '{s}': text 必须跟在 shape 后面", .{path});
            defer tf.release();
            const tr = tf.getObj("TextRange") catch |e| return comErr(c, e, "TextFrame.TextRange");
            var next: ?com.Obj = null;
            switch (comp.index) {
                .int => |idx| {
                    if (tr.callObj("Paragraphs", &.{})) |paras| {
                        const cnt = paras.count() catch 0;
                        if (idx <= cnt) {
                            if (paras.item(&.{com.ai(idx)})) |it| {
                                paras.release();
                                tr.release();
                                next = it;
                            } else |_| {
                                paras.release();
                                next = tr;
                            }
                        } else {
                            paras.release();
                            next = tr;
                        }
                    } else |_| {
                        next = tr;
                    }
                },
                else => next = tr,
            }
            if (current) |cur| cur.release();
            current = next;
        } else if (std.mem.eql(u8, comp.element, "notes")) {
            const base = current orelse return c.fail("ValidationError", 50, "有效示例: /slide[3]/notes", "路径 '{s}': notes 必须跟在 slide 后面", .{path});
            const np = base.getObj("NotesPage") catch return c.fail("ValidationError", 50, "有效示例: /slide[3]/notes", "路径 '{s}': notes 必须跟在 slide 后面", .{path});
            if (current) |cur| cur.release();
            current = np;
        } else {
            return c.fail("ValidationError", 50, "支持的 Impress 元素: slide, shape, text, notes", "路径 '{s}': Impress 不支持元素类型 '{s}'", .{ path, comp.element });
        }
    }
    if (current) |cur| return cur;
    return c.fail("ValidationError", 50, "路径至少需要包含一个元素", "路径 '{s}': 无法解析到有效对象", .{path});
}
