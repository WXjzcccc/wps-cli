const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const Ctx = ctxmod.Ctx;
const Session = common.Session;

fn comErr(c: *Ctx, e: anyerror, op: []const u8) anyerror {
    if (e == error.Cli) return e;
    return common.comFail(c, op);
}

pub fn colLetter(a: std.mem.Allocator, col_in: i64) ![]const u8 {
    var col = col_in;
    var buf: [16]u8 = undefined;
    var idx: usize = buf.len;
    while (col > 0) {
        const rem: usize = @intCast(@mod(col - 1, 26));
        col = @divTrunc(col - 1, 26);
        idx -= 1;
        buf[idx] = @as(u8, 'A') + @as(u8, @intCast(rem));
    }
    return a.dupe(u8, buf[idx..]);
}

fn normalizeFormula(c: *Ctx, formula: []const u8) ![]const u8 {
    var list: std.ArrayList(u8) = .empty;
    var it = std.unicode.Utf8View.init(formula) catch return c.fail("ValidationError", 50, "", "公式编码无效", .{});
    var iter = it.iterator();
    while (iter.nextCodepoint()) |cp| {
        var out_cp: u21 = cp;
        if (cp >= 0xFF01 and cp <= 0xFF5E) {
            out_cp = cp - 0xFEE0;
        } else if (cp == 0x3000 or cp == 0x00A0) {
            out_cp = ' ';
        }
        if (out_cp == ' ' or out_cp == '\t' or out_cp == '\r' or out_cp == '\n' or out_cp == 0x0b or out_cp == 0x0c) continue;
        var tmp: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(out_cp, &tmp) catch continue;
        for (tmp[0..n]) |b| {
            const up = if (b >= 'a' and b <= 'z') b - 32 else b;
            try list.append(c.a, up);
        }
    }
    return list.items;
}

const dangerous_tokens = [_][]const u8{
    "SHELL(", "DDE(", "DDEAUTO(", "EXEC(", "EXECUTE(", "CALL(", "REGISTER(",
"HYPERLINK(", "WEBSERVICE(", "ENCODEURL(", "FILTERXML(", "RTD(",
    "IMPORTDATA(", "IMPORTHTML(", "IMPORTRANGE(", "IMPORTXML(", "IMPORTFEED(",
    "_XLFN.WEBSERVICE(", "_XLFN.FILTERXML(", "_XLFN.ENCODEURL(", "_XLFN.RTD(",
};

pub fn checkFormulaSafe(c: *Ctx, formula: []const u8) !void {
    const upper = try normalizeFormula(c, formula);
    if (upper.len == 0 or upper[0] != '=') {
        return c.fail("ValidationError", 50, "", "公式必须以 '=' 开头: '{s}'", .{formula});
    }
    for (dangerous_tokens) |token| {
        if (std.mem.indexOf(u8, upper, token) != null) {
            const name = token[0 .. token.len - 1];
            return c.fail("ValidationError", 50, "", "公式中包含禁止的函数 {s}", .{name});
        }
    }
}

pub fn newWorkbook(c: *Ctx, output: ?[]const u8) ![]const u8 {
    var s = try common.start(c, "calc");
    defer common.stop(c, &s);
    const wbs = s.app.getObj("Workbooks") catch |e| return comErr(c, e, "Workbooks");
    defer wbs.release();
    const wb_v = wbs.call("Add", &.{}) catch |e| return comErr(c, e, "Workbooks.Add");
    const wb = switch (wb_v) { .obj => |o| o, else => return c.fail("ComCallError", 30, "", "WPS 操作失败: Workbooks.Add", .{}) };
    defer wb.release();
    if (output) |out| _ = wb.call("SaveAs", &.{com.as(out)}) catch |e| return comErr(c, e, "SaveAs");
    const full = wb.get("FullName") catch |e| return comErr(c, e, "FullName");
    const res = common.valueText(c.a, full) catch |e| return comErr(c, e, "FullName");
    _ = wb.call("Close", &.{com.ai(0)}) catch {};
    return res;
}

pub fn openSession(c: *Ctx, path: []const u8, readonly: bool) !Session {
    var s = try common.start(c, "calc");
    errdefer common.stop(c, &s);
    const wb = common.openCalcWb(s.app, path, readonly) catch |e| return comErr(c, e, "Workbooks.Open");
    wb.release();
    return s;
}

pub fn saveWorkbook(c: *Ctx, app: com.Obj, path: ?[]const u8) ![]const u8 {
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    if (path) |p| {
        _ = wb.call("SaveAs", &.{com.as(p)}) catch |e| return comErr(c, e, "SaveAs");
    } else {
        _ = wb.call("Save", &.{}) catch |e| return comErr(c, e, "Save");
    }
    const full = wb.get("FullName") catch |e| return comErr(c, e, "FullName");
    return common.valueText(c.a, full) catch |e| return comErr(c, e, "FullName");
}

pub fn info(c: *Ctx, path: []const u8) !J.Value {
    var s = try common.start(c, "calc");
    defer common.stop(c, &s);
    const wb = common.openCalcWb(s.app, path, true) catch |e| return comErr(c, e, "Workbooks.Open");
    defer {
        _ = wb.call("Close", &.{com.ai(0)}) catch {};
        wb.release();
    }
    const out = try J.newObj(c.a);
    const full = wb.get("FullName") catch |e| return comErr(c, e, "FullName");
    try out.put(c.a, "path", .{ .string = try common.valueText(c.a, full) });
    const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
    defer sheets.release();
    const cnt = sheets.count() catch |e| return comErr(c, e, "Sheets.Count");
    try out.put(c.a, "sheets", .{ .int = cnt });
    var names: std.ArrayList(J.Value) = .empty;
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        const ws = sheets.item(&.{com.ai(i)}) catch |e| return comErr(c, e, "Sheets(Item)");
        defer ws.release();
        const nm = ws.get("Name") catch |e| return comErr(c, e, "Sheet.Name");
        try names.append(c.a, .{ .string = try common.valueText(c.a, nm) });
    }
    try out.put(c.a, "sheet_names", .{ .array = names.items });
    try out.put(c.a, "author", try wbPropJson(c, wb, "Author"));
    return out;
}

fn wbPropText(c: *Ctx, wb: com.Obj, name: []const u8) ![]const u8 {
    const prop = wb.call("BuiltinDocumentProperties", &.{com.as(name)}) catch blk: {
        break :blk wb.call("BuiltInDocumentProperties", &.{com.as(name)}) catch |e| return comErr(c, e, "BuiltinDocumentProperties");
    };
    const obj = switch (prop) { .obj => |o| o, else => return "" };
    defer obj.release();
    const v = obj.get("Value") catch |e| return comErr(c, e, "Value");
    return common.valueText(c.a, v) catch |e| return comErr(c, e, "Value");
}

fn wbPropJson(c: *Ctx, wb: com.Obj, name: []const u8) !J.Value {
    const prop = wb.call("BuiltinDocumentProperties", &.{com.as(name)}) catch blk: {
        break :blk wb.call("BuiltInDocumentProperties", &.{com.as(name)}) catch |e| return comErr(c, e, "BuiltinDocumentProperties");
    };
    const obj = switch (prop) { .obj => |o| o, else => return .null };
    defer obj.release();
    const v = obj.get("Value") catch |e| return comErr(c, e, "Value");
    return com.valueToJson(c.a, v) catch |e| return comErr(c, e, "Value");
}

fn wsObj(c: *Ctx, app: com.Obj, sheet: ?[]const u8) !com.Obj {
    if (sheet) |sh| {
        if (sh.len > 0) {
            const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
            defer wb.release();
            const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
            defer sheets.release();
            return sheets.item(&.{com.as(sh)}) catch |e| return comErr(c, e, "Sheets(Item)");
        }
    }
    return app.getObj("ActiveSheet") catch |e| return comErr(c, e, "ActiveSheet");
}

fn rangeObj(c: *Ctx, ws: com.Obj, ref: []const u8) !com.Obj {
    return ws.callObj("Range", &.{com.as(ref)}) catch |e| return comErr(c, e, "Worksheet.Range");
}

pub fn sheetList(c: *Ctx, app: com.Obj) !J.Value {
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
    defer sheets.release();
    const cnt = sheets.count() catch |e| return comErr(c, e, "Sheets.Count");
    var list: std.ArrayList(J.Value) = .empty;
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        const ws = sheets.item(&.{com.ai(i)}) catch |e| return comErr(c, e, "Sheets(Item)");
        defer ws.release();
        const nm = ws.get("Name") catch |e| return comErr(c, e, "Sheet.Name");
        const o = try J.newObj(c.a);
        try o.put(c.a, "index", .{ .int = i });
        try o.put(c.a, "name", .{ .string = try common.valueText(c.a, nm) });
        try list.append(c.a, o);
    }
    return .{ .array = list.items };
}

pub fn sheetAdd(c: *Ctx, app: com.Obj, name: ?[]const u8) ![]const u8 {
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
    defer sheets.release();
    const last = sheets.item(&.{com.ai(try sheets.count())}) catch |e| return comErr(c, e, "Sheets(Item)");
    defer last.release();
    const ws = sheets.callNamedObj("Add", &.{com.narg("After", com.ao(last))}) catch |e| return comErr(c, e, "Sheets.Add");
    defer ws.release();
    if (name) |n| {
        if (n.len > 0) ws.set("Name", com.as(n)) catch |e| return comErr(c, e, "Sheet.Name");
    }
    const nm = ws.get("Name") catch |e| return comErr(c, e, "Sheet.Name");
    return common.valueText(c.a, nm) catch |e| return comErr(c, e, "Sheet.Name");
}

pub fn sheetDelete(c: *Ctx, app: com.Obj, name: []const u8) !void {
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
    defer sheets.release();
    const ws = sheets.item(&.{com.as(name)}) catch |e| return comErr(c, e, "Sheets(Item)");
    defer ws.release();
    _ = ws.call("Delete", &.{}) catch |e| return comErr(c, e, "Sheet.Delete");
}

pub fn cellGet(c: *Ctx, app: com.Obj, ref: []const u8, sheet: ?[]const u8) !J.Value {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const rng = try rangeObj(c, ws, ref);
    defer rng.release();
    const v = rng.get("Value") catch |e| return comErr(c, e, "Range.Value");
    return common.valueToJsonNum(c.a, v) catch |e| return comErr(c, e, "Range.Value");
}

fn isLstripEq(s: []const u8) bool {
    var i: usize = 0;
    while (i < s.len and (s[i] == ' ' or s[i] == '\t' or s[i] == '\r' or s[i] == '\n')) i += 1;
    return i < s.len and s[i] == '=';
}

pub fn cellSet(c: *Ctx, app: com.Obj, ref: []const u8, value: J.Value, sheet: ?[]const u8) !void {
    if (value == .string) {
        if (isLstripEq(value.string)) {
            return c.fail("ValidationError", 50, "", "cell_set 不接受以 '=' 开头的值（疑似公式）", .{});
        }
    }
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const rng = try rangeObj(c, ws, ref);
    defer rng.release();
    rng.set("Value", try common.jsonToArgA(c.a, value)) catch |e| return comErr(c, e, "Range.Value");
}

pub fn cellFormula(c: *Ctx, app: com.Obj, ref: []const u8, formula: []const u8, sheet: ?[]const u8) !void {
    try checkFormulaSafe(c, formula);
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const rng = try rangeObj(c, ws, ref);
    defer rng.release();
    rng.set("Formula", com.as(formula)) catch |e| return comErr(c, e, "Range.Formula");
}

pub fn rangeGet(c: *Ctx, app: com.Obj, ref: []const u8, sheet: ?[]const u8) !J.Value {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const rng = try rangeObj(c, ws, ref);
    defer rng.release();
    const v = rng.get("Value") catch |e| return comErr(c, e, "Range.Value");
    return rangeValueToJson(c, v);
}

fn rangeValueToJson(c: *Ctx, v: com.Value) !J.Value {
    switch (v) {
        .empty, .null => return try J.emptyArray(c.a),
        .array => |arr| {
            // our SAFEARRAY conversion produces 1D or 2D arrays; Excel 2D -> rows
            if (arr.len == 0) return try J.emptyArray(c.a);
            if (arr[0] == .array) {
                var rows: std.ArrayList(J.Value) = .empty;
                for (arr) |row| {
                    var items: std.ArrayList(J.Value) = .empty;
                    for (row.array) |cell_v| try items.append(c.a, try common.valueToJsonNum(c.a, cell_v));
                    try rows.append(c.a, .{ .array = items.items });
                }
                return .{ .array = rows.items };
            }
            // 1D: single row? If scalar wrapped by COM? treat as single row
            var row_items: std.ArrayList(J.Value) = .empty;
            for (arr) |cell_v| try row_items.append(c.a, try common.valueToJsonNum(c.a, cell_v));
            const outer = try c.a.alloc(J.Value, 1);
            outer[0] = .{ .array = row_items.items };
            return .{ .array = outer };
        },
        else => {
            const inner = try common.valueToJsonNum(c.a, v);
            const inner_arr = try c.a.alloc(J.Value, 1);
            inner_arr[0] = inner;
            const outer = try c.a.alloc(J.Value, 1);
            outer[0] = .{ .array = inner_arr };
            return .{ .array = outer };
        },
    }
}

pub fn rangeSet(c: *Ctx, app: com.Obj, ref: []const u8, data: J.Value, sheet: ?[]const u8) !void {
    if (data != .array) return c.fail("ValidationError", 50, "", "range-set 数据必须是二维数组", .{});
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const rng = try rangeObj(c, ws, ref);
    defer rng.release();
    const arg = try common.jsonToArgA(c.a, data);
    rng.set("Value", arg) catch |e| return comErr(c, e, "Range.Value");
}

pub fn sortRange(c: *Ctx, app: com.Obj, range_ref: []const u8, by_col: []const u8, order: []const u8, sheet: ?[]const u8) !void {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const rng = try rangeObj(c, ws, range_ref);
    defer rng.release();
    const key_ref = try std.fmt.allocPrint(c.a, "{s}1", .{by_col});
    const key = try rangeObj(c, ws, key_ref);
    defer key.release();
    const xl_order: i64 = if (std.mem.eql(u8, order, "asc")) 1 else 2;
    // 原版行为：Sort 的 Header 命名参数无效，默认整段排序
    _ = rng.callNamed("Sort", &.{
        com.narg("Key1", com.ao(key)),
        com.narg("Order1", com.ai(xl_order)),
    }) catch |e| return comErr(c, e, "Range.Sort");
}

pub fn chartCreate(c: *Ctx, app: com.Obj, data_range: []const u8, chart_type: []const u8, title: []const u8, sheet: ?[]const u8) !i64 {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const data = try rangeObj(c, ws, data_range);
    defer data.release();
    const chart_objs = ws.callObj("ChartObjects", &.{}) catch |e| return comErr(c, e, "ChartObjects");
    defer chart_objs.release();
    const co_v = chart_objs.call("Add", &.{ com.ai(300), com.ai(50), com.ai(400), com.ai(250) }) catch |e| return comErr(c, e, "ChartObjects.Add");
    const co = switch (co_v) { .obj => |o| o, else => return common.comFail(c, "ChartObjects.Add") };
    defer co.release();
    const chart = co.getObj("Chart") catch |e| return comErr(c, e, "ChartObject.Chart");
    defer chart.release();
    _ = chart.call("SetSourceData", &.{com.ao(data)}) catch |e| return comErr(c, e, "Chart.SetSourceData");
    const type_code: i64 = if (std.mem.eql(u8, chart_type, "line")) 4 else if (std.mem.eql(u8, chart_type, "pie")) 5 else if (std.mem.eql(u8, chart_type, "scatter")) -4169 else if (std.mem.eql(u8, chart_type, "area")) 76 else 51;
    chart.set("ChartType", com.ai(type_code)) catch |e| return comErr(c, e, "Chart.ChartType");
    if (title.len > 0) {
        chart.set("HasTitle", com.ab(true)) catch |e| return comErr(c, e, "Chart.HasTitle");
        const ct = chart.getObj("ChartTitle") catch |e| return comErr(c, e, "Chart.ChartTitle");
        defer ct.release();
        ct.set("Text", com.as(title)) catch |e| return comErr(c, e, "ChartTitle.Text");
    }
    const idx = co.get("Index") catch |e| return comErr(c, e, "ChartObject.Index");
    return com.valueAsInt(idx) catch |e| return comErr(c, e, "ChartObject.Index");
}

pub fn refresh(c: *Ctx, app: com.Obj, field_type: ?[]const u8) !J.Value {
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    const out = try J.newObj(c.a);
    try out.put(c.a, "field_type", .{ .string = field_type orelse "all" });
    var actions: std.ArrayList(J.Value) = .empty;
    const mode = field_type orelse "all";
    if (std.mem.eql(u8, mode, "all")) {
        if (wb.call("RefreshAll", &.{})) |_| {
            try actions.append(c.a, try actObj(c, "refresh_all", "ok", null));
        } else |_| {
            try actions.append(c.a, try actObj(c, "refresh_all", "error", com.lastError()));
        }
        if (wb.getObj("PivotCaches")) |caches| {
            defer caches.release();
            const cnt = caches.count() catch 0;
            var i: i64 = 1;
            while (i <= cnt) : (i += 1) {
                const name = try std.fmt.allocPrint(c.a, "pivot_cache_{d}_refresh", .{i});
                if (caches.item(&.{com.ai(i)})) |pc| {
                    defer pc.release();
                    if (pc.call("Refresh", &.{})) |_| {
                        try actions.append(c.a, try actObj(c, name, "ok", null));
                    } else |_| {
                        try actions.append(c.a, try actObj(c, name, "error", com.lastError()));
                    }
                } else |_| {
                    try actions.append(c.a, try actObj(c, name, "error", com.lastError()));
                }
            }
        } else |_| {
            try actions.append(c.a, try actObj(c, "pivot_refresh", "error", com.lastError()));
        }
    } else if (std.mem.eql(u8, mode, "pivot")) {
        if (wb.getObj("PivotCaches")) |caches| {
            defer caches.release();
            const cnt = caches.count() catch 0;
            var i: i64 = 1;
            while (i <= cnt) : (i += 1) {
                const name = try std.fmt.allocPrint(c.a, "pivot_cache_{d}_refresh", .{i});
                if (caches.item(&.{com.ai(i)})) |pc| {
                    defer pc.release();
                    if (pc.call("Refresh", &.{})) |_| {
                        try actions.append(c.a, try actObj(c, name, "ok", null));
                    } else |_| {
                        try actions.append(c.a, try actObj(c, name, "error", com.lastError()));
                    }
                } else |_| {
                    try actions.append(c.a, try actObj(c, name, "error", com.lastError()));
                }
            }
            if (cnt == 0) {
                const ko = try J.newObj(c.a);
                try ko.put(c.a, "action", .{ .string = "pivot_refresh" });
                try ko.put(c.a, "status", .{ .string = "skip" });
                try ko.put(c.a, "message", .{ .string = "工作簿中无透视表缓存" });
                try actions.append(c.a, ko);
            }
        } else |_| {
            try actions.append(c.a, try actObj(c, "pivot_refresh", "error", com.lastError()));
        }
    }
    try out.put(c.a, "actions", .{ .array = actions.items });
    return out;
}

fn actObj(c: *Ctx, action: []const u8, status: []const u8, message: ?[]const u8) !J.Value {
    const o = try J.newObj(c.a);
    try o.put(c.a, "action", .{ .string = action });
    try o.put(c.a, "status", .{ .string = status });
    if (message) |m| try o.put(c.a, "message", .{ .string = m });
    return o;
}

fn cellValueToJson(c: *Ctx, v: com.Value) !J.Value {
    return common.valueToJsonNum(c.a, v) catch .null;
}

pub fn summarize(c: *Ctx, app: com.Obj) !J.Value {
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    const out = try J.newObj(c.a);
    const meta = try J.newObj(c.a);
    try meta.put(c.a, "title", .{ .string = try wbPropText(c, wb, "Title") });
    try meta.put(c.a, "author", .{ .string = try wbPropText(c, wb, "Author") });
    const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
    defer sheets.release();
    var sheet_count: i64 = 0;
    if (sheets.count()) |n| sheet_count = n else |_| {}
    try meta.put(c.a, "sheets", .{ .int = sheet_count });
    try out.put(c.a, "metadata", meta);

    var sheets_list: std.ArrayList(J.Value) = .empty;
    var charts_list: std.ArrayList(J.Value) = .empty;
    var si: i64 = 1;
    while (si <= sheet_count) : (si += 1) {
        const ws = sheets.item(&.{com.ai(si)}) catch continue;
        defer ws.release();
        const wso = try J.newObj(c.a);
        try wso.put(c.a, "index", .{ .int = si });
        const nm = ws.get("Name") catch null;
        const sheet_name = if (nm) |v| common.valueText(c.a, v) catch "" else "";
        try wso.put(c.a, "name", .{ .string = sheet_name });
        if (ws.getObj("UsedRange")) |used| {
            defer used.release();
            if (used.getObj("Rows")) |r| {
                defer r.release();
                if (r.count()) |rc| {
                    if (used.getObj("Columns")) |col| {
                        defer col.release();
                        if (col.count()) |cc| {
                            try wso.put(c.a, "used_rows", .{ .int = rc });
                            try wso.put(c.a, "used_cols", .{ .int = cc });
                            const rngstr = try std.fmt.allocPrint(c.a, "A1:{s}{d}", .{ try colLetter(c.a, cc), rc });
                            try wso.put(c.a, "used_range", .{ .string = rngstr });
                            // preview
                            var preview: std.ArrayList(J.Value) = .empty;
                            const prow = @min(rc, 5);
                            const pcol = @min(cc, 10);
                            var r_i: i64 = 1;
                            while (r_i <= prow) : (r_i += 1) {
                                var row_data: std.ArrayList(J.Value) = .empty;
                                var c_i: i64 = 1;
                                while (c_i <= pcol) : (c_i += 1) {
                                    var val_str: []const u8 = "";
                                    if (used.callObj("Cells", &.{ com.ai(r_i), com.ai(c_i) })) |cell| {
                                        defer cell.release();
                                        if (cell.get("Value")) |cv| {
                                            if (cv != .empty and cv != .null) val_str = common.valueText(c.a, cv) catch "";
                                            if (std.mem.eql(u8, val_str, "None")) val_str = "";
                                        } else |_| {}
                                    } else |_| {}
                                    try row_data.append(c.a, .{ .string = val_str });
                                }
                                try preview.append(c.a, .{ .array = row_data.items });
                            }
                            try wso.put(c.a, "preview", .{ .array = preview.items });
                        } else |_| {}
                    } else |_| {}
                } else |_| {}
            } else |_| {}
        } else |_| {}
        try sheets_list.append(c.a, wso);

        if (ws.callObj("ChartObjects", &.{})) |cos| {
            defer cos.release();
            const cc = cos.count() catch 0;
            var j: i64 = 1;
            while (j <= cc) : (j += 1) {
                var ctitle: []const u8 = "";
                if (cos.item(&.{com.ai(j)})) |co| {
                    defer co.release();
                    if (co.getObj("Chart")) |chart| {
                        defer chart.release();
                        if (chart.get("HasTitle")) |htv| {
                            if (htv.asBool() orelse false) {
                                if (chart.getObj("ChartTitle")) |ct| {
                                    defer ct.release();
                                    if (ct.get("Text")) |tv| { ctitle = common.valueText(c.a, tv) catch ""; } else |_| {}
                                } else |_| {}
                            }
                        } else |_| {}
                    } else |_| {}
                } else |_| {}
                const ch = try J.newObj(c.a);
                try ch.put(c.a, "sheet", .{ .string = sheet_name });
                try ch.put(c.a, "index", .{ .int = j });
                try ch.put(c.a, "title", .{ .string = ctitle });
                try charts_list.append(c.a, ch);
            }
        } else |_| {}
    }
    try out.put(c.a, "sheets", .{ .array = sheets_list.items });
    try out.put(c.a, "charts", .{ .array = charts_list.items });

    var names_list: std.ArrayList(J.Value) = .empty;
    if (wb.getObj("Names")) |names| {
        defer names.release();
        const nc = names.count() catch 0;
        var i: i64 = 1;
        while (i <= nc) : (i += 1) {
            if (names.item(&.{com.ai(i)})) |nm_obj| {
                defer nm_obj.release();
                const no = try J.newObj(c.a);
                const nmv = nm_obj.get("Name") catch null;
                try no.put(c.a, "name", .{ .string = if (nmv) |v| common.valueText(c.a, v) catch "" else "" });
                const refv = nm_obj.get("RefersTo") catch null;
                try no.put(c.a, "refers_to", .{ .string = if (refv) |v| common.valueText(c.a, v) catch "" else "" });
                try names_list.append(c.a, no);
            } else |_| {}
        }
    } else |_| {}
    try out.put(c.a, "names", .{ .array = names_list.items });
    return out;
}

pub fn annotate(c: *Ctx, app: com.Obj) !J.Value {
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    const sheets = wb.getObj("Sheets") catch |e| return comErr(c, e, "Sheets");
    defer sheets.release();
    const sc = sheets.count() catch 0;
    var lines: std.ArrayList(J.Value) = .empty;
    var si: i64 = 1;
    while (si <= sc) : (si += 1) {
        const ws = sheets.item(&.{com.ai(si)}) catch continue;
        defer ws.release();
        const nmv = ws.get("Name") catch continue;
        const sname = common.valueText(c.a, nmv) catch "";
        try lines.append(c.a, .{ .string = try std.fmt.allocPrint(c.a, "[/workbook/sheet[{s}]]", .{sname}) });
        const used = ws.getObj("UsedRange") catch continue;
        defer used.release();
        const rows = used.getObj("Rows") catch continue;
        defer rows.release();
        const cols = used.getObj("Columns") catch continue;
        defer cols.release();
        const rc = rows.count() catch 0;
        const cc = cols.count() catch 0;
        const max_r = @min(rc, 100);
        const max_c = @min(cc, 20);
        var r: i64 = 1;
        while (r <= max_r) : (r += 1) {
            var c_i: i64 = 1;
            while (c_i <= max_c) : (c_i += 1) {
                const cell = used.callObj("Cells", &.{ com.ai(r), com.ai(c_i) }) catch continue;
                defer cell.release();
                const addr_v = cell.get("Address") catch continue;
                const addr = common.valueText(c.a, addr_v) catch "";
                var val_str: []const u8 = "";
                if (cell.get("Value")) |vv| {
                    if (vv != .empty and vv != .null) val_str = common.valueText(c.a, vv) catch "";
                } else |_| {}
                var formula_str: []const u8 = "";
                if (cell.get("HasFormula")) |hf| {
                    if (hf.asBool() orelse false) {
                        if (cell.get("Formula")) |fv| { formula_str = common.valueText(c.a, fv) catch ""; } else |_| {}
                    }
                } else |_| {}
                if (val_str.len == 0 or std.mem.eql(u8, val_str, "None")) continue;
                const prefix = if (formula_str.len > 0)
                    try std.fmt.allocPrint(c.a, "[/workbook/sheet[{s}]/cell[{s}] formula={s}]", .{ sname, addr, formula_str })
                else
                    try std.fmt.allocPrint(c.a, "[/workbook/sheet[{s}]/cell[{s}]]", .{ sname, addr });
                const preview = try common.slicePrefix(c.a, val_str, 80);
                try lines.append(c.a, .{ .string = try std.fmt.allocPrint(c.a, "{s} {s}", .{ prefix, preview }) });
            }
        }
    }
    return .{ .array = lines.items };
}

pub fn getStats(c: *Ctx, app: com.Obj) !J.Value {
    const wb = common.activeWb(app) catch |e| return comErr(c, e, "ActiveWorkbook");
    defer wb.release();
    const out = try J.newObj(c.a);
    var sheets_count: i64 = 0;
    var names_count: i64 = 0;
    if (wb.getObj("Sheets")) |sh| {
        defer sh.release();
        sheets_count = sh.count() catch 0;
    } else |_| {}
    if (wb.getObj("Names")) |nm| {
        defer nm.release();
        names_count = nm.count() catch 0;
    } else |_| {}
    try out.put(c.a, "sheets", .{ .int = sheets_count });
    try out.put(c.a, "names", .{ .int = names_count });
    var total_rows: i64 = 0;
    var total_cols: i64 = 0;
    var total_charts: i64 = 0;
    var total_merged: i64 = 0;
    if (wb.getObj("Sheets")) |sheets| {
        defer sheets.release();
        var si: i64 = 1;
        while (si <= sheets_count) : (si += 1) {
            const ws = sheets.item(&.{com.ai(si)}) catch continue;
            defer ws.release();
            if (ws.getObj("UsedRange")) |used| {
                defer used.release();
                if (used.getObj("Rows")) |r| {
                    defer r.release();
                    total_rows += r.count() catch 0;
                } else |_| {}
                if (used.getObj("Columns")) |col| {
                    defer col.release();
                    const cc = col.count() catch 0;
                    if (cc > total_cols) total_cols = cc;
                } else |_| {}
                if (used.getObj("MergeCells")) |mc| {
                    defer mc.release();
                    total_merged += mc.count() catch 0;
                } else |_| {}
            } else |_| {}
            if (ws.callObj("ChartObjects", &.{})) |cos| {
                defer cos.release();
                total_charts += cos.count() catch 0;
            } else |_| {}
        }
    } else |_| {}
    try out.put(c.a, "total_used_rows", .{ .int = total_rows });
    try out.put(c.a, "total_used_cols", .{ .int = total_cols });
    try out.put(c.a, "total_charts", .{ .int = total_charts });
    try out.put(c.a, "total_merged", .{ .int = total_merged });
    return out;
}

// ── Conditional formatting ──

pub fn conditionalFormatAdd(c: *Ctx, app: com.Obj, range_ref: []const u8, cf_type: []const u8, operator: []const u8, formula1: []const u8, formula2: []const u8, sheet: ?[]const u8) !i64 {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const rng = try rangeObj(c, ws, range_ref);
    defer rng.release();
    const fcs = rng.getObj("FormatConditions") catch |e| return comErr(c, e, "FormatConditions");
    defer fcs.release();
    const xl_type: i64 = if (std.mem.eql(u8, cf_type, "formulabased")) 2 else if (std.mem.eql(u8, cf_type, "databar")) 4 else if (std.mem.eql(u8, cf_type, "colorscale")) 3 else if (std.mem.eql(u8, cf_type, "iconset")) 6 else if (std.mem.eql(u8, cf_type, "toprank")) 5 else if (std.mem.eql(u8, cf_type, "aboveaverage")) 12 else 1;
    const xl_op: i64 = if (std.mem.eql(u8, operator, "lessthan")) 6 else if (std.mem.eql(u8, operator, "between")) 1 else if (std.mem.eql(u8, operator, "equal")) 3 else if (std.mem.eql(u8, operator, "notequal")) 4 else 5;
    var cf: com.Obj = undefined;
    if (std.mem.eql(u8, operator, "contains") or std.mem.eql(u8, operator, "notcontains")) {
        const text_op: i64 = if (std.mem.eql(u8, operator, "contains")) 0 else 1;
        const res = fcs.callNamed("Add", &.{
            com.narg("Type", com.ai(9)),
            com.narg("TextOperator", com.ai(text_op)),
            com.narg("String", com.as(formula1)),
        });
        if (res) |v| {
            cf = switch (v) { .obj => |o| o, else => return common.comFail(c, "FormatConditions.Add") };
        } else |_| {
            const escaped = try replaceAll(c.a, formula1, "\"", "\"\"");
            const first_cell = if (std.mem.indexOfScalar(u8, range_ref, ':')) |idx| range_ref[0..idx] else range_ref;
            const formula = if (std.mem.eql(u8, operator, "contains"))
                try std.fmt.allocPrint(c.a, "=ISNUMBER(SEARCH(\"{s}\",{s}))", .{ escaped, first_cell })
            else
                try std.fmt.allocPrint(c.a, "=NOT(ISNUMBER(SEARCH(\"{s}\",{s})))", .{ escaped, first_cell });
            try checkFormulaSafe(c, formula);
            const v2 = fcs.callNamed("Add", &.{
                com.narg("Type", com.ai(2)),
                com.narg("Formula1", com.as(formula)),
            }) catch |e| return comErr(c, e, "FormatConditions.Add");
            cf = switch (v2) { .obj => |o| o, else => return common.comFail(c, "FormatConditions.Add") };
        }
    } else if (std.mem.eql(u8, cf_type, "formulabased")) {
        try checkFormulaSafe(c, formula1);
        const v = fcs.callNamed("Add", &.{
            com.narg("Type", com.ai(2)),
            com.narg("Formula1", com.as(formula1)),
        }) catch |e| return comErr(c, e, "FormatConditions.Add");
        cf = switch (v) { .obj => |o| o, else => return common.comFail(c, "FormatConditions.Add") };
    } else if (std.mem.eql(u8, cf_type, "databar") or std.mem.eql(u8, cf_type, "colorscale") or std.mem.eql(u8, cf_type, "iconset")) {
        const v = fcs.callNamed("Add", &.{com.narg("Type", com.ai(xl_type))}) catch |e| return comErr(c, e, "FormatConditions.Add");
        cf = switch (v) { .obj => |o| o, else => return common.comFail(c, "FormatConditions.Add") };
    } else {
        const v = fcs.callNamed("Add", &.{
            com.narg("Type", com.ai(xl_type)),
            com.narg("Operator", com.ai(xl_op)),
            com.narg("Formula1", com.as(formula1)),
            com.narg("Formula2", com.as(formula2)),
        }) catch |e| return comErr(c, e, "FormatConditions.Add");
        cf = switch (v) { .obj => |o| o, else => return common.comFail(c, "FormatConditions.Add") };
    }
    defer cf.release();
    _ = cf.call("SetFirstPriority", &.{}) catch {};
    cf.set("StopIfTrue", com.ab(true)) catch {};
    if (cf.getObj("Interior")) |interior| {
        defer interior.release();
        interior.set("Color", com.ai(0x00FFFF)) catch {};
    } else |_| {}
    if (cf.getObj("Font")) |font| {
        defer font.release();
        font.set("Color", com.ai(0x0000FF)) catch {};
    } else |_| {}
    if (cf.get("Index")) |idxv| {
        if (idxv.asInt()) |iv| return iv;
    } else |_| {}
    const fcs2 = rng.getObj("FormatConditions") catch |e| return comErr(c, e, "FormatConditions");
    defer fcs2.release();
    return fcs2.count() catch |e| return comErr(c, e, "FormatConditions.Count");
}

fn replaceAll(a: std.mem.Allocator, s: []const u8, needle: []const u8, repl: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, s, pos, needle)) |idx| {
        try out.appendSlice(a, s[pos..idx]);
        try out.appendSlice(a, repl);
        pos = idx + needle.len;
    }
    try out.appendSlice(a, s[pos..]);
    return out.items;
}

pub fn conditionalFormatList(c: *Ctx, app: com.Obj, sheet: ?[]const u8) !J.Value {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    var results: std.ArrayList(J.Value) = .empty;
    const cells = ws.getObj("Cells") catch return .{ .array = results.items };
    defer cells.release();
    const fcs = cells.getObj("FormatConditions") catch return .{ .array = results.items };
    defer fcs.release();
    const cnt = fcs.count() catch return .{ .array = results.items };
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        const fc = fcs.item(&.{com.ai(i)}) catch continue;
        defer fc.release();
        const o = try J.newObj(c.a);
        try o.put(c.a, "index", .{ .int = i });
        const type_v = fc.get("Type") catch null;
        try o.put(c.a, "type", .{ .string = if (type_v) |v| common.valueText(c.a, v) catch "" else "" });
        var op: []const u8 = "";
        if (fc.get("Operator")) |v| op = common.valueText(c.a, v) catch "" else |_| {}
        try o.put(c.a, "operator", .{ .string = op });
        var f1: []const u8 = "";
        if (fc.get("Formula1")) |v| f1 = common.valueText(c.a, v) catch "" else |_| {}
        try o.put(c.a, "formula1", .{ .string = f1 });
        var f2: []const u8 = "";
        if (fc.get("Formula2")) |v| f2 = common.valueText(c.a, v) catch "" else |_| {}
        try o.put(c.a, "formula2", .{ .string = f2 });
        var applies: []const u8 = "";
        if (fc.getObj("AppliesTo")) |ap| {
            defer ap.release();
            if (ap.get("Address")) |av| applies = common.valueText(c.a, av) catch "" else |_| {}
        } else |_| {}
        try o.put(c.a, "applies_to", .{ .string = applies });
        try results.append(c.a, o);
    }
    return .{ .array = results.items };
}

pub fn conditionalFormatDelete(c: *Ctx, app: com.Obj, index: i64, sheet: ?[]const u8) !void {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const cells = ws.getObj("Cells") catch |e| return comErr(c, e, "Cells");
    defer cells.release();
    const fcs = cells.getObj("FormatConditions") catch return c.fail("RuntimeError", 1, "", "删除条件格式失败 (index={d}): {s}", .{ index, com.lastError() });
    defer fcs.release();
    if (index == 0) {
        _ = fcs.call("Delete", &.{}) catch return c.fail("RuntimeError", 1, "", "删除条件格式失败 (index={d}): {s}", .{ index, com.lastError() });
    } else {
        const fc = fcs.item(&.{com.ai(index)}) catch return c.fail("RuntimeError", 1, "", "删除条件格式失败 (index={d}): {s}", .{ index, com.lastError() });
        defer fc.release();
        _ = fc.call("Delete", &.{}) catch return c.fail("RuntimeError", 1, "", "删除条件格式失败 (index={d}): {s}", .{ index, com.lastError() });
    }
}

pub fn dataValidationAdd(c: *Ctx, app: com.Obj, range_ref: []const u8, validation_type: []const u8, formula1: []const u8, formula2: []const u8, alert_style: []const u8, alert_message: []const u8, sheet: ?[]const u8) !void {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const rng = try rangeObj(c, ws, range_ref);
    defer rng.release();
    const dv = rng.getObj("Validation") catch return c.fail("RuntimeError", 1, "", "添加数据验证失败 (range={s}, type={s}): {s}", .{ range_ref, validation_type, com.lastError() });
    defer dv.release();
    if (formula1.len > 0 and isLstripEq(formula1)) try checkFormulaSafe(c, formula1);
    if (formula2.len > 0 and isLstripEq(formula2)) try checkFormulaSafe(c, formula2);
    const xl_type: i64 = if (std.mem.eql(u8, validation_type, "whole")) 1 else if (std.mem.eql(u8, validation_type, "decimal")) 2 else if (std.mem.eql(u8, validation_type, "list")) 3 else if (std.mem.eql(u8, validation_type, "date")) 4 else if (std.mem.eql(u8, validation_type, "time")) 5 else if (std.mem.eql(u8, validation_type, "textlength")) 6 else if (std.mem.eql(u8, validation_type, "custom")) 7 else 3;
    const xl_alert: i64 = if (std.mem.eql(u8, alert_style, "warning")) 2 else if (std.mem.eql(u8, alert_style, "information")) 3 else 1;
    _ = dv.callNamed("Add", &.{
        com.narg("Type", com.ai(xl_type)),
        com.narg("AlertStyle", com.ai(xl_alert)),
        com.narg("Operator", com.ai(1)),
        com.narg("Formula1", com.as(formula1)),
        com.narg("Formula2", com.as(formula2)),
    }) catch return c.fail("RuntimeError", 1, "", "添加数据验证失败 (range={s}, type={s}): {s}", .{ range_ref, validation_type, com.lastError() });
    if (std.mem.eql(u8, validation_type, "list")) {
        dv.set("InCellDropdown", com.ab(true)) catch {};
    }
    if (alert_message.len > 0) {
        dv.set("ErrorTitle", com.as("输入错误")) catch {};
        dv.set("ErrorMessage", com.as(alert_message)) catch {};
    }
}

pub fn dataValidationList(c: *Ctx, app: com.Obj, sheet: ?[]const u8) !J.Value {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    var results: std.ArrayList(J.Value) = .empty;
    const used = ws.getObj("UsedRange") catch return .{ .array = results.items };
    defer used.release();
    const dv = used.getObj("Validation") catch return .{ .array = results.items };
    defer dv.release();
    const cnt = dv.count() catch return .{ .array = results.items };
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        var item = dv.item(&.{com.ai(i)}) catch blk: {
            break :blk dv;
        };
        defer if (item.p != dv.p) item.release();
        const o = try J.newObj(c.a);
        try o.put(c.a, "index", .{ .int = i });
        const tv = item.get("Type") catch null;
        try o.put(c.a, "type", .{ .string = if (tv) |v| common.valueText(c.a, v) catch "" else "" });
        var f1: []const u8 = "";
        if (item.get("Formula1")) |v| f1 = common.valueText(c.a, v) catch "" else |_| {}
        try o.put(c.a, "formula1", .{ .string = f1 });
        var f2: []const u8 = "";
        if (item.get("Formula2")) |v| f2 = common.valueText(c.a, v) catch "" else |_| {}
        try o.put(c.a, "formula2", .{ .string = f2 });
        try results.append(c.a, o);
    }
    return .{ .array = results.items };
}

pub fn sparklineAdd(c: *Ctx, app: com.Obj, range_ref: []const u8, spark_type: []const u8, source_data: []const u8, sheet: ?[]const u8) !i64 {
    const ws = try wsObj(c, app, sheet);
    defer ws.release();
    const target = rangeObj(c, ws, range_ref) catch |e| return comErr(c, e, "Range");
    defer target.release();
    const groups = target.getObj("SparklineGroups") catch {
        return c.fail("RuntimeError", 1, "", "该版本的 WPS 不支持迷你图 (Sparklines) 功能，请使用 WPS 2019 或更高版本", .{});
    };
    defer groups.release();
    const xl_type: i64 = if (std.mem.eql(u8, spark_type, "column")) 2 else if (std.mem.eql(u8, spark_type, "stacked100")) 3 else 1;
    const sg_v = groups.callNamed("Add", &.{
        com.narg("Type", com.ai(xl_type)),
        com.narg("SourceData", com.as(source_data)),
    }) catch return c.fail("RuntimeError", 1, "", "添加迷你图失败 (range={s}): {s}", .{ range_ref, com.lastError() });
    const sg = switch (sg_v) { .obj => |o| o, else => return 1 };
    defer sg.release();
    const idxv = sg.get("Index") catch return 1;
    return com.valueAsInt(idxv) catch 1;
}
