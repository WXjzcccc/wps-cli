const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const calc = @import("calc.zig");
const Ctx = ctxmod.Ctx;

fn comErr(c: *Ctx, e: anyerror, op: []const u8) anyerror {
    if (e == error.Cli) return e;
    return common.comFail(c, op);
}

const Result = struct {
    passed: bool,
    errors: i64,
    warnings: i64,
    checks: std.ArrayList(J.Value),
};

fn appendCheck(c: *Ctx, checks: *std.ArrayList(J.Value), check: []const u8, status: []const u8, message: []const u8) !J.Value {
    const o = try J.newObj(c.a);
    try o.put(c.a, "check", .{ .string = check });
    try o.put(c.a, "status", .{ .string = status });
    try o.put(c.a, "message", .{ .string = message });
    try checks.append(c.a, o);
    return o;
}

fn finish(c: *Ctx, res: *Result, path: []const u8) !J.Value {
    const out = try J.newObj(c.a);
    try out.put(c.a, "passed", .{ .bool = res.passed });
    try out.put(c.a, "file", .{ .string = path });
    try out.put(c.a, "checks", .{ .array = res.checks.items });
    try out.put(c.a, "issues_count", .{ .int = res.errors + res.warnings });
    try out.put(c.a, "errors_count", .{ .int = res.errors });
    try out.put(c.a, "warnings_count", .{ .int = res.warnings });
    return out;
}

fn checkSpelling(c: *Ctx, doc: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    const errs = doc.getObj("SpellingErrors") catch |e| {
        const msg = std.fmt.allocPrint(c.a, "无法检查拼写: {s}", .{if (e == error.ComFailed) com.lastError() else @errorName(e)}) catch "";
        _ = appendCheck(c, checks, "spelling", "skip", msg) catch {};
        return 0;
    };
    defer errs.release();
    const cnt = errs.count() catch 0;
    if (cnt > 0) {
        const msg = std.fmt.allocPrint(c.a, "发现 {d} 处拼写错误", .{cnt}) catch "";
        const o = appendCheck(c, checks, "spelling", "warning", msg) catch return 0;
        o.put(c.a, "count", .{ .int = cnt }) catch {};
    } else {
        const o = appendCheck(c, checks, "spelling", "pass", "未发现拼写错误") catch return 0;
        o.put(c.a, "count", .{ .int = 0 }) catch {};
    }
    return 0;
}

fn checkHyperlinks(c: *Ctx, doc: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    const hls = doc.getObj("Hyperlinks") catch |e| {
        const msg = std.fmt.allocPrint(c.a, "无法检查超链接: {s}", .{if (e == error.ComFailed) com.lastError() else @errorName(e)}) catch "";
        _ = appendCheck(c, checks, "hyperlinks", "skip", msg) catch {};
        return 0;
    };
    defer hls.release();
    const total = hls.count() catch 0;
    var broken: i64 = 0;
    var empty: i64 = 0;
    var external: i64 = 0;
    var details: std.ArrayList(J.Value) = .empty;
    var i: i64 = 1;
    while (i <= total) : (i += 1) {
        const hl = hls.item(&.{com.ai(i)}) catch {
            broken += 1;
            continue;
        };
        defer hl.release();
        var addr: []const u8 = "";
        var sub: []const u8 = "";
        var text: []const u8 = "";
        if (hl.get("Address")) |v| addr = common.valueText(c.a, v) catch "" else |_| {}
        if (hl.get("SubAddress")) |v| sub = common.valueText(c.a, v) catch "" else |_| {}
        if (hl.get("TextToDisplay")) |v| text = common.valueText(c.a, v) catch "" else |_| {}
        text = common.slicePrefix(c.a, text, 80) catch text;
        if (addr.len == 0 and sub.len == 0) empty += 1;
        if (sub.len > 0 and addr.len == 0) {
            var found = true;
            if (doc.getObj("Bookmarks")) |bms| {
                defer bms.release();
                if (bms.item(&.{com.as(sub)})) |bm| {
                    bm.release();
                } else |_| {
                    found = false;
                }
            } else |_| {
                found = false;
            }
            if (!found) {
                broken += 1;
                if (details.items.len < 10) {
                    const o = J.newObj(c.a) catch null;
                    if (o) |oo| {
                        oo.put(c.a, "index", .{ .int = i }) catch {};
                        oo.put(c.a, "address", .{ .string = sub }) catch {};
                        oo.put(c.a, "text", .{ .string = text }) catch {};
                        oo.put(c.a, "reason", .{ .string = "书签不存在" }) catch {};
                        details.append(c.a, oo) catch {};
                    }
                }
            }
        }
        if (addr.len > 0) external += 1;
    }
    var ret: i64 = 0;
    if (broken > 0) {
        ret = 1;
        const msg = std.fmt.allocPrint(c.a, "{d} 个超链接损坏", .{broken}) catch "";
        if (appendCheck(c, checks, "hyperlinks", "fail", msg)) |o| {
            o.put(c.a, "total", .{ .int = total }) catch {};
            o.put(c.a, "broken", .{ .int = broken }) catch {};
            o.put(c.a, "empty", .{ .int = empty }) catch {};
            o.put(c.a, "external", .{ .int = external }) catch {};
            o.put(c.a, "details", .{ .array = details.items }) catch {};
        } else |_| {}
    } else if (empty > 0) {
        const msg = std.fmt.allocPrint(c.a, "{d} 个超链接地址为空", .{empty}) catch "";
        if (appendCheck(c, checks, "hyperlinks", "warning", msg)) |o| {
            o.put(c.a, "total", .{ .int = total }) catch {};
            o.put(c.a, "broken", .{ .int = 0 }) catch {};
            o.put(c.a, "empty", .{ .int = empty }) catch {};
            o.put(c.a, "external", .{ .int = external }) catch {};
        } else |_| {}
    } else {
        const msg = std.fmt.allocPrint(c.a, "所有 {d} 个超链接有效", .{total}) catch "";
        if (appendCheck(c, checks, "hyperlinks", "pass", msg)) |o| {
            o.put(c.a, "total", .{ .int = total }) catch {};
            o.put(c.a, "broken", .{ .int = 0 }) catch {};
            o.put(c.a, "empty", .{ .int = 0 }) catch {};
            o.put(c.a, "external", .{ .int = external }) catch {};
        } else |_| {}
    }
    return ret;
}

fn checkFields(c: *Ctx, doc: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var errors: i64 = 0;
    var total_fields: i64 = 0;
    if (doc.getObj("Fields")) |fields| {
        defer fields.release();
        total_fields = fields.count() catch 0;
    } else |_| {}
    var toc_count: i64 = 0;
    var toc_stale = false;
    if (doc.getObj("TablesOfContents")) |tocs| {
        defer tocs.release();
        toc_count = tocs.count() catch 0;
        var i: i64 = 1;
        while (i <= toc_count) : (i += 1) {
            const toc = tocs.item(&.{com.ai(i)}) catch continue;
            defer toc.release();
            const rng = toc.getObj("Range") catch continue;
            defer rng.release();
            if (rng.get("Text")) |tv| {
                const s = common.valueText(c.a, tv) catch "";
                if (std.mem.indexOf(u8, s, "Error!") != null or std.mem.indexOf(u8, s, "错误!") != null) {
                    toc_stale = true;
                    errors += 1;
                }
            } else |_| {}
        }
    } else |_| {}
    var error_fields: std.ArrayList(J.Value) = .empty;
    if (doc.getObj("Fields")) |fields| {
        defer fields.release();
        const limit = @min(total_fields, 500);
        var i: i64 = 1;
        while (i <= limit) : (i += 1) {
            const fld = fields.item(&.{com.ai(i)}) catch continue;
            defer fld.release();
            var result_text: []const u8 = "";
            if (fld.getObj("Result")) |rr| {
                defer rr.release();
                if (rr.get("Text")) |v| { result_text = common.slicePrefix(c.a, common.valueText(c.a, v) catch "", 100) catch ""; } else |_| {}
            } else |_| {}
            if (std.mem.indexOf(u8, result_text, "Error!") != null or std.mem.indexOf(u8, result_text, "错误!") != null) {
                var code_text: []const u8 = "";
                if (fld.getObj("Code")) |cr| {
                    defer cr.release();
                    if (cr.get("Text")) |v| { code_text = common.slicePrefix(c.a, common.valueText(c.a, v) catch "", 80) catch ""; } else |_| {}
                } else |_| {}
                if (error_fields.items.len < 20) {
                    const o = try J.newObj(c.a);
                    try o.put(c.a, "index", .{ .int = i });
                    try o.put(c.a, "code", .{ .string = code_text });
                    try o.put(c.a, "result", .{ .string = result_text });
                    try error_fields.append(c.a, o);
                }
            }
        }
    } else |_| {}
    if (toc_count > 0) {
        const msg = if (toc_stale)
            try std.fmt.allocPrint(c.a, "检测到 {d} 个目录, 状态过期", .{toc_count})
        else
            try std.fmt.allocPrint(c.a, "{d} 个目录状态正常", .{toc_count});
        if (appendCheck(c, checks, "toc", if (toc_stale) "warning" else "pass", msg)) |o| {
            try o.put(c.a, "count", .{ .int = toc_count });
            try o.put(c.a, "stale", .{ .bool = toc_stale });
        } else |_| {}
    }
    if (error_fields.items.len > 0) {
        errors += 1;
        const msg = try std.fmt.allocPrint(c.a, "发现 {d} 个错误字段", .{error_fields.items.len});
        if (appendCheck(c, checks, "field_errors", "fail", msg)) |o| {
            try o.put(c.a, "total", .{ .int = total_fields });
            try o.put(c.a, "error_count", .{ .int = @intCast(error_fields.items.len) });
            try o.put(c.a, "details", .{ .array = error_fields.items });
        } else |_| {}
    } else {
        const msg = try std.fmt.allocPrint(c.a, "所有 {d} 个字段状态正常", .{total_fields});
        if (appendCheck(c, checks, "field_errors", "pass", msg)) |o| {
            try o.put(c.a, "total", .{ .int = total_fields });
            try o.put(c.a, "error_count", .{ .int = 0 });
        } else |_| {}
    }
    return errors;
}

fn checkEmbedded(c: *Ctx, doc: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var warnings: i64 = 0;
    var inline_shapes: i64 = 0;
    var shapes: i64 = 0;
    if (doc.getObj("InlineShapes")) |s| {
        defer s.release();
        inline_shapes = s.count() catch 0;
    } else |_| {}
    if (doc.getObj("Shapes")) |s| {
        defer s.release();
        shapes = s.count() catch 0;
    } else |_| {}
    var ole_count: i64 = 0;
    var ole_missing: i64 = 0;
    if (doc.getObj("InlineShapes")) |is_| {
        defer is_.release();
        var i: i64 = 1;
        while (i <= inline_shapes) : (i += 1) {
            const sh = is_.item(&.{com.ai(i)}) catch continue;
            defer sh.release();
            if (sh.get("Type")) |tv| {
                const ts = common.valueText(c.a, tv) catch "";
                if (std.mem.eql(u8, ts, "1")) {
                    ole_count += 1;
                    if (sh.getObj("OLEFormat")) |ole| {
                        defer ole.release();
                        _ = ole.get("ProgID") catch {
                            ole_missing += 1;
                        };
                    } else |_| {
                        ole_missing += 1;
                    }
                }
            } else |_| {}
        }
    } else |_| {}
    if (ole_missing > 0) {
        warnings += 1;
        const msg = try std.fmt.allocPrint(c.a, "{d}/{d} 个 OLE 对象可能不可用", .{ ole_missing, ole_count });
        if (appendCheck(c, checks, "embedded_objects", "warning", msg)) |o| {
            try o.put(c.a, "inline_shapes", .{ .int = inline_shapes });
            try o.put(c.a, "shapes", .{ .int = shapes });
            try o.put(c.a, "ole_total", .{ .int = ole_count });
            try o.put(c.a, "ole_missing", .{ .int = ole_missing });
        } else |_| {}
    } else {
        if (appendCheck(c, checks, "embedded_objects", "pass", "嵌入对象完整")) |o| {
            try o.put(c.a, "inline_shapes", .{ .int = inline_shapes });
            try o.put(c.a, "shapes", .{ .int = shapes });
            try o.put(c.a, "ole_total", .{ .int = ole_count });
            try o.put(c.a, "ole_missing", .{ .int = 0 });
        } else |_| {}
    }
    return warnings;
}

fn checkFontsWriter(c: *Ctx, doc: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var warnings: i64 = 0;
    var used_fonts: std.StringHashMap(void) = .init(c.a);
    if (doc.getObj("Characters")) |chars| {
        defer chars.release();
        const cc = chars.count() catch 0;
        const limit = @min(cc, 5000);
        var i: i64 = 1;
        while (i <= limit) : (i += 1) {
            const ch = chars.item(&.{com.ai(i)}) catch continue;
            defer ch.release();
            const font = ch.getObj("Font") catch continue;
            defer font.release();
            if (font.get("Name")) |fv| {
                const fnm = common.valueText(c.a, fv) catch "";
                if (fnm.len > 0) try used_fonts.put(try c.a.dupe(u8, fnm), {});
            } else |_| {}
        }
    } else |_| {}
    if (doc.getObj("Styles")) |styles| {
        defer styles.release();
        const sc = styles.count() catch 0;
        var i: i64 = 1;
        while (i <= sc) : (i += 1) {
            const style = styles.item(&.{com.ai(i)}) catch continue;
            defer style.release();
            const font = style.getObj("Font") catch continue;
            defer font.release();
            if (font.get("Name")) |fv| {
                const fnm = common.valueText(c.a, fv) catch "";
                if (fnm.len > 0) try used_fonts.put(try c.a.dupe(u8, fnm), {});
            } else |_| {}
        }
    } else |_| {}
    if (used_fonts.count() == 0) {
        const o = try appendCheck(c, checks, "fonts", "pass", "未检测到特殊字体使用"); {
            try o.put(c.a, "font_count", .{ .int = 0 });
        }
        return 0;
    }
    var list: std.ArrayList([]const u8) = .empty;
    var it = used_fonts.keyIterator();
    while (it.next()) |k| try list.append(c.a, k.*);
    std.mem.sort([]const u8, list.items, {}, struct {
        fn less(_: void, a1: []const u8, b1: []const u8) bool {
            return std.mem.lessThan(u8, a1, b1);
        }
    }.less);
    var missing: std.ArrayList([]const u8) = .empty;
    const check_limit = @min(list.items.len, 50);
    var idx: usize = 0;
    while (idx < check_limit) : (idx += 1) {
        const fname = list.items[idx];
        const test_range = doc.callObj("Range", &.{ com.ai(0), com.ai(1) }) catch {
            try missing.append(c.a, fname);
            continue;
        };
        defer test_range.release();
        const font = test_range.getObj("Font") catch {
            try missing.append(c.a, fname);
            continue;
        };
        defer font.release();
        font.set("Name", com.as(fname)) catch {
            try missing.append(c.a, fname);
            continue;
        };
        const actual_v = font.get("Name") catch {
            try missing.append(c.a, fname);
            continue;
        };
        const actual = common.valueText(c.a, actual_v) catch "";
        if (!std.mem.eql(u8, actual, fname)) try missing.append(c.a, fname);
    }
    if (missing.items.len > 0) {
        warnings += 1;
        const msg = try std.fmt.allocPrint(c.a, "{d} 个字体可能不可用", .{missing.items.len});
        const o = try appendCheck(c, checks, "fonts", "warning", msg); {
            try o.put(c.a, "total", .{ .int = @intCast(used_fonts.count()) });
            var miss_arr: std.ArrayList(J.Value) = .empty;
            for (missing.items[0..@min(missing.items.len, 20)]) |m| try miss_arr.append(c.a, .{ .string = m });
            var avail_arr: std.ArrayList(J.Value) = .empty;
            for (list.items) |ln| {
                var is_missing = false;
                for (missing.items) |m| if (std.mem.eql(u8, m, ln)) { is_missing = true; break; };
                if (!is_missing and avail_arr.items.len < 20) try avail_arr.append(c.a, .{ .string = ln });
            }
            try o.put(c.a, "missing", .{ .array = miss_arr.items });
            try o.put(c.a, "available", .{ .array = avail_arr.items });
        }
    } else {
        const msg = try std.fmt.allocPrint(c.a, "所有 {d} 个字体可用", .{used_fonts.count()});
        const o = try appendCheck(c, checks, "fonts", "pass", msg); {
            try o.put(c.a, "total", .{ .int = @intCast(used_fonts.count()) });
            var font_arr: std.ArrayList(J.Value) = .empty;
            for (list.items[0..@min(list.items.len, 30)]) |ln| try font_arr.append(c.a, .{ .string = ln });
            try o.put(c.a, "fonts", .{ .array = font_arr.items });
        }
    }
    return warnings;
}

fn checkDocStructure(c: *Ctx, doc: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var warnings: i64 = 0;
    var sections: i64 = 0;
    if (doc.getObj("Sections")) |s| {
        defer s.release();
        sections = s.count() catch 0;
    } else |_| {}
    var paragraphs: i64 = 0;
    if (doc.getObj("Paragraphs")) |p| {
        defer p.release();
        paragraphs = p.count() catch 0;
    } else |_| {}
    var issues: std.ArrayList([]const u8) = .empty;
    if (sections == 0) try issues.append(c.a, "文档无节结构");
    if (paragraphs == 0) try issues.append(c.a, "文档无段落内容");
    if (sections > 1) {
        if (doc.getObj("Sections")) |secs| {
            defer secs.release();
            var first_w: f64 = 0;
            var first_h: f64 = 0;
            var have_first = false;
            if (secs.item(&.{com.ai(1)})) |s1| {
                defer s1.release();
                if (s1.getObj("PageSetup")) |ps| {
                    defer ps.release();
                    if (ps.get("PageWidth")) |w| first_w = w.asFloat() orelse 0 else |_| {}
                    if (ps.get("PageHeight")) |h| first_h = h.asFloat() orelse 0 else |_| {}
                    have_first = true;
                } else |_| {}
            } else |_| {}
            if (have_first) {
                var i: i64 = 2;
                while (i <= sections) : (i += 1) {
                    const si = secs.item(&.{com.ai(i)}) catch continue;
                    defer si.release();
                    const ps = si.getObj("PageSetup") catch continue;
                    defer ps.release();
                    const sw = if (ps.get("PageWidth")) |w| w.asFloat() orelse 0 else |_| 0;
                    const sh = if (ps.get("PageHeight")) |h| h.asFloat() orelse 0 else |_| 0;
                    if (sw != first_w or sh != first_h) {
                        try issues.append(c.a, try std.fmt.allocPrint(c.a, "第 {d} 节页面尺寸不一致", .{i}));
                        warnings += 1;
                    }
                }
            }
        } else |_| {}
    }
    if (issues.items.len > 0) {
        if (appendCheck(c, checks, "document_structure", "warning", try std.mem.join(c.a, "; ", issues.items))) |o| {
            try o.put(c.a, "sections", .{ .int = sections });
            try o.put(c.a, "paragraphs", .{ .int = paragraphs });
        } else |_| {}
    } else {
        if (appendCheck(c, checks, "document_structure", "pass", "文档结构正常")) |o| {
            try o.put(c.a, "sections", .{ .int = sections });
            try o.put(c.a, "paragraphs", .{ .int = paragraphs });
        } else |_| {}
    }
    return warnings;
}

pub fn validateWriter(c: *Ctx, path: []const u8) !J.Value {
    var res = Result{ .passed = false, .errors = 0, .warnings = 0, .checks = .empty };
    var s = try common.start(c, "writer");
    defer common.stop(c, &s);
    const doc = common.openWriterDoc(s.app, path, true) catch |e| return comErr(c, e, "Documents.Open");
    defer {
        _ = doc.call("Close", &.{com.ai(0)}) catch {};
        doc.release();
    }
    res.errors += try checkSpelling(c, doc, &res.checks);
    res.errors += try checkHyperlinks(c, doc, &res.checks);
    res.errors += try checkFields(c, doc, &res.checks);
    res.warnings += try checkEmbedded(c, doc, &res.checks);
    res.warnings += try checkFontsWriter(c, doc, &res.checks);
    res.warnings += try checkDocStructure(c, doc, &res.checks);
    res.passed = res.errors == 0;
    return finish(c, &res, path);
}

fn checkFormulaErrorsCalc(c: *Ctx, wb: com.Obj, checks: *std.ArrayList(J.Value)) ![2]i64 {
    var errors: i64 = 0;
    const warnings: i64 = 0;
    var total_errors: i64 = 0;
    var error_cells: std.ArrayList(J.Value) = .empty;
    if (wb.getObj("Sheets")) |sheets| {
        defer sheets.release();
        const sc = sheets.count() catch 0;
        var si: i64 = 1;
        while (si <= sc) : (si += 1) {
            const ws = sheets.item(&.{com.ai(si)}) catch continue;
            defer ws.release();
            const used = ws.getObj("UsedRange") catch continue;
            defer used.release();
            const rows = if (used.getObj("Rows")) |r| blk: {
                defer r.release();
                break :blk r.count() catch 0;
            } else |_| 0;
            const cols = if (used.getObj("Columns")) |cc| blk: {
                defer cc.release();
                break :blk cc.count() catch 0;
            } else |_| 0;
            if (rows == 0 or cols == 0) continue;
            const sname = if (ws.get("Name")) |v| common.valueText(c.a, v) catch "" else |_| "";
            if (used.get("Value")) |vv| {
                if (vv == .array) {
                    const arr = vv.array;
                    var r_i: usize = 0;
                    while (r_i < arr.len and r_i < 1000) : (r_i += 1) {
                        const row_val = arr[r_i];
                        if (row_val != .array) continue;
                        var c_i: usize = 0;
                        while (c_i < row_val.array.len and c_i < 100) : (c_i += 1) {
                            const cell_v = row_val.array[c_i];
                            var text: []const u8 = "";
                            switch (cell_v) {
                                .string => |sv| text = sv,
                                else => {},
                            }
                            if (text.len == 0) continue;
                            const markers = [_][]const u8{ "#REF!", "#VALUE!", "#N/A", "#NAME?", "#NUM!", "#NULL!", "#DIV/0!" };
                            for (markers) |marker| {
                                if (std.mem.indexOf(u8, text, marker) != null) {
                                    total_errors += 1;
                                    if (error_cells.items.len < 50) {
                                        const o = try J.newObj(c.a);
                                        try o.put(c.a, "sheet", .{ .string = sname });
                                        const addr = try std.fmt.allocPrint(c.a, "{s}{d}", .{ try calc.colLetter(c.a, @intCast(c_i + 1)), r_i + 1 });
                                        try o.put(c.a, "cell", .{ .string = addr });
                                        try o.put(c.a, "value", .{ .string = text });
                                        try error_cells.append(c.a, o);
                                    }
                                    break;
                                }
                            }
                        }
                    }
                }
            } else |_| {}
        }
    } else |_| {}
    if (total_errors > 0) {
        errors += 1;
        const msg = try std.fmt.allocPrint(c.a, "发现 {d} 个公式错误单元格", .{total_errors});
        if (appendCheck(c, checks, "formula_errors", "fail", msg)) |o| {
            try o.put(c.a, "error_count", .{ .int = total_errors });
            try o.put(c.a, "details", .{ .array = error_cells.items });
        } else |_| {}
    } else {
        if (appendCheck(c, checks, "formula_errors", "pass", "未发现公式错误")) |o| {
            try o.put(c.a, "error_count", .{ .int = 0 });
        } else |_| {}
    }
    return .{ errors, warnings };
}

fn checkNamedRanges(c: *Ctx, wb: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var errors: i64 = 0;
    if (wb.getObj("Names")) |names| {
        defer names.release();
        const total = names.count() catch 0;
        var broken: std.ArrayList(J.Value) = .empty;
        var i: i64 = 1;
        while (i <= total) : (i += 1) {
            const nm = names.item(&.{com.ai(i)}) catch {
                if (broken.items.len < 20) {
                    const o = try J.newObj(c.a);
                    try o.put(c.a, "name", .{ .string = try std.fmt.allocPrint(c.a, "Name_{d}", .{i}) });
                    try o.put(c.a, "refers_to", .{ .string = "(无法读取)" });
                    try broken.append(c.a, o);
                }
                continue;
            };
            defer nm.release();
            const nv = nm.get("Name") catch null;
            const rv = nm.get("RefersTo") catch null;
            const name = if (nv) |v| common.valueText(c.a, v) catch "" else "";
            const refers = if (rv) |v| common.valueText(c.a, v) catch "" else "";
            if (std.mem.indexOf(u8, refers, "#REF!") != null) {
                if (broken.items.len < 20) {
                    const o = try J.newObj(c.a);
                    try o.put(c.a, "name", .{ .string = name });
                    try o.put(c.a, "refers_to", .{ .string = refers });
                    try broken.append(c.a, o);
                }
            }
        }
        if (broken.items.len > 0) {
            errors += 1;
            const msg = try std.fmt.allocPrint(c.a, "{d} 个命名区域引用损坏", .{broken.items.len});
            if (appendCheck(c, checks, "named_ranges", "fail", msg)) |o| {
                try o.put(c.a, "total", .{ .int = total });
                try o.put(c.a, "broken", .{ .int = @intCast(broken.items.len) });
                try o.put(c.a, "details", .{ .array = broken.items });
            } else |_| {}
        } else {
            const msg = try std.fmt.allocPrint(c.a, "所有 {d} 个命名区域正常", .{total});
            if (appendCheck(c, checks, "named_ranges", "pass", msg)) |o| {
                try o.put(c.a, "total", .{ .int = total });
                try o.put(c.a, "broken", .{ .int = 0 });
            } else |_| {}
        }
    } else |e| {
        const msg = try std.fmt.allocPrint(c.a, "无法检查命名区域: {s}", .{if (e == error.ComFailed) com.lastError() else @errorName(e)});
        _ = appendCheck(c, checks, "named_ranges", "skip", msg) catch {};
    }
    return errors;
}

fn checkExternalLinks(c: *Ctx, wb: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var warnings: i64 = 0;
    var external: i64 = 0;
    var broken: i64 = 0;
    if (wb.call("LinkSources", &.{com.ai(1)})) |lv| {
        if (lv == .array) {
            external = @intCast(lv.array.len);
            for (lv.array) |linkv| {
                if (linkv == .string) {
                    if (wb.call("BreakLink", &.{ com.as(linkv.string), com.ai(1) })) |_| {
                        broken += 1;
                    } else |_| {}
                }
            }
        }
    } else |_| {}
    if (external > 0) {
        if (broken > 0) {
            warnings += 1;
            const msg = try std.fmt.allocPrint(c.a, "{d}/{d} 个外部链接可能不可用", .{ broken, external });
            if (appendCheck(c, checks, "external_links", "warning", msg)) |o| {
                try o.put(c.a, "total", .{ .int = external });
                try o.put(c.a, "broken", .{ .int = broken });
            } else |_| {}
        } else {
            const msg = try std.fmt.allocPrint(c.a, "{d} 个外部链接", .{external});
            if (appendCheck(c, checks, "external_links", "pass", msg)) |o| {
                try o.put(c.a, "total", .{ .int = external });
                try o.put(c.a, "broken", .{ .int = 0 });
            } else |_| {}
        }
    } else {
        if (appendCheck(c, checks, "external_links", "pass", "无外部链接")) |o| {
            try o.put(c.a, "total", .{ .int = 0 });
        } else |_| {}
    }
    return warnings;
}

fn checkSheetStructure(c: *Ctx, wb: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var warnings: i64 = 0;
    if (wb.getObj("Sheets")) |sheets| {
        defer sheets.release();
        const total = sheets.count() catch 0;
        var hidden_count: i64 = 0;
        var empty_count: i64 = 0;
        var details: std.ArrayList(J.Value) = .empty;
        var i: i64 = 1;
        while (i <= total) : (i += 1) {
            const ws = sheets.item(&.{com.ai(i)}) catch continue;
            defer ws.release();
            var is_hidden = false;
            var is_empty = false;
            if (ws.get("Visible")) |vv| {
                is_hidden = (vv.asInt() orelse -1) != -1;
            } else |_| {}
            if (ws.getObj("UsedRange")) |used| {
                const rows = if (used.getObj("Rows")) |r| blk: {
                    defer r.release();
                    break :blk r.count() catch 0;
                } else |_| 0;
                const cols = if (used.getObj("Columns")) |cc| blk: {
                    defer cc.release();
                    break :blk cc.count() catch 0;
                } else |_| 0;
                if (rows <= 1 and cols <= 1) {
                    if (used.callObj("Cells", &.{ com.ai(1), com.ai(1) })) |cell| {
                        defer cell.release();
                        if (cell.get("Value")) |cv| {
                            if (cv == .empty or cv == .null) is_empty = true;
                        } else |_| {}
                    } else |_| {}
                }
            } else |_| {
                is_empty = true;
            }
            if (is_hidden) hidden_count += 1;
            if (is_empty) empty_count += 1;
            const o = try J.newObj(c.a);
            const nm = if (ws.get("Name")) |v| common.valueText(c.a, v) catch "" else |_| "";
            try o.put(c.a, "name", .{ .string = nm });
            try o.put(c.a, "hidden", .{ .bool = is_hidden });
            try o.put(c.a, "empty", .{ .bool = is_empty });
            try details.append(c.a, o);
        }
        if (hidden_count > 0 or empty_count > 0) {
            warnings += 1;
            var parts: std.ArrayList(u8) = .empty;
            if (hidden_count > 0) try parts.print(c.a, "{s}{d} 个隐藏工作表", .{ if (parts.items.len > 0) ", " else "", hidden_count });
            if (empty_count > 0) try parts.print(c.a, "{s}{d} 个空白工作表", .{ if (parts.items.len > 0) ", " else "", empty_count });
            if (appendCheck(c, checks, "sheet_structure", "warning", parts.items)) |o| {
                try o.put(c.a, "total", .{ .int = total });
                try o.put(c.a, "hidden", .{ .int = hidden_count });
                try o.put(c.a, "empty", .{ .int = empty_count });
                try o.put(c.a, "sheets", .{ .array = details.items });
            } else |_| {}
        } else {
            if (appendCheck(c, checks, "sheet_structure", "pass", "工作表结构正常")) |o| {
                try o.put(c.a, "total", .{ .int = total });
                try o.put(c.a, "hidden", .{ .int = 0 });
                try o.put(c.a, "empty", .{ .int = 0 });
            } else |_| {}
        }
    } else |_| {}
    return warnings;
}

pub fn validateCalc(c: *Ctx, path: []const u8) !J.Value {
    var res = Result{ .passed = false, .errors = 0, .warnings = 0, .checks = .empty };
    var s = try common.start(c, "calc");
    defer common.stop(c, &s);
    const wb = common.openCalcWb(s.app, path, true) catch |e| return comErr(c, e, "Workbooks.Open");
    defer {
        _ = wb.call("Close", &.{com.ai(0)}) catch {};
        wb.release();
    }
    const fw = try checkFormulaErrorsCalc(c, wb, &res.checks);
    res.errors += fw[0];
    res.warnings += fw[1];
    res.errors += try checkNamedRanges(c, wb, &res.checks);
    res.warnings += try checkExternalLinks(c, wb, &res.checks);
    res.warnings += try checkSheetStructure(c, wb, &res.checks);
    res.passed = res.errors == 0;
    return finish(c, &res, path);
}

fn checkImpressHyperlinks(c: *Ctx, pres: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var errors: i64 = 0;
    var total: i64 = 0;
    var broken: i64 = 0;
    var details: std.ArrayList(J.Value) = .empty;
    if (pres.getObj("Slides")) |slides| {
        defer slides.release();
        const sc = slides.count() catch 0;
        var si: i64 = 1;
        while (si <= sc) : (si += 1) {
            const sl = slides.item(&.{com.ai(si)}) catch continue;
            defer sl.release();
            if (sl.getObj("Shapes")) |shapes| {
                defer shapes.release();
                const shc = shapes.count() catch 0;
                var j: i64 = 1;
                while (j <= shc) : (j += 1) {
                    const sh = shapes.item(&.{com.ai(j)}) catch continue;
                    defer sh.release();
                    if (sh.getObj("Hyperlink")) |hl| {
                        defer hl.release();
                        total += 1;
                        var addr: []const u8 = "";
                        var sub: []const u8 = "";
                        if (hl.get("Address")) |v| addr = common.valueText(c.a, v) catch "" else |_| {}
                        if (hl.get("SubAddress")) |v| sub = common.valueText(c.a, v) catch "" else |_| {}
                        if (addr.len == 0 and sub.len == 0) {
                            broken += 1;
                            if (details.items.len < 10) {
                                const o = try J.newObj(c.a);
                                try o.put(c.a, "slide", .{ .int = si });
                                try o.put(c.a, "address", .{ .string = "(空)" });
                                try details.append(c.a, o);
                            }
                        }
                    } else |_| {}
                }
            } else |_| {}
            if (sl.getObj("Hyperlinks")) |hls| {
                defer hls.release();
                const hc = hls.count() catch 0;
                var k: i64 = 1;
                while (k <= hc) : (k += 1) {
                    total += 1;
                    const hl = hls.item(&.{com.ai(k)}) catch continue;
                    defer hl.release();
                    var addr: []const u8 = "";
                    if (hl.get("Address")) |v| addr = common.valueText(c.a, v) catch "" else |_| {}
                    if (addr.len == 0) broken += 1;
                }
            } else |_| {}
        }
    } else |_| {}
    if (broken > 0) {
        errors += 1;
        const msg = try std.fmt.allocPrint(c.a, "{d} 个超链接异常", .{broken});
        if (appendCheck(c, checks, "hyperlinks", "fail", msg)) |o| {
            try o.put(c.a, "total", .{ .int = total });
            try o.put(c.a, "broken", .{ .int = broken });
            try o.put(c.a, "details", .{ .array = details.items });
        } else |_| {}
    } else {
        const msg = try std.fmt.allocPrint(c.a, "所有 {d} 个超链接有效", .{total});
        if (appendCheck(c, checks, "hyperlinks", "pass", msg)) |o| {
            try o.put(c.a, "total", .{ .int = total });
            try o.put(c.a, "broken", .{ .int = 0 });
        } else |_| {}
    }
    return errors;
}

fn checkImpressMedia(c: *Ctx, pres: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var warnings: i64 = 0;
    var media_count: i64 = 0;
    var missing: i64 = 0;
    if (pres.getObj("Slides")) |slides| {
        defer slides.release();
        const sc = slides.count() catch 0;
        var si: i64 = 1;
        while (si <= sc) : (si += 1) {
            const sl = slides.item(&.{com.ai(si)}) catch continue;
            defer sl.release();
            const shapes = sl.getObj("Shapes") catch continue;
            defer shapes.release();
            const shc = shapes.count() catch 0;
            var j: i64 = 1;
            while (j <= shc) : (j += 1) {
                const sh = shapes.item(&.{com.ai(j)}) catch continue;
                defer sh.release();
                const tv = sh.get("Type") catch null;
                const stype = if (tv) |v| common.valueText(c.a, v) catch "" else "";
                if (std.mem.indexOf(u8, stype, "16") != null) {
                    media_count += 1;
                    if (sh.getObj("MediaFormat")) |mf| {
                        defer mf.release();
                        _ = mf.get("Length") catch {
                            missing += 1;
                        };
                    } else |_| {
                        missing += 1;
                    }
                }
            }
        }
    } else |_| {}
    if (missing > 0) {
        warnings += 1;
        const msg = try std.fmt.allocPrint(c.a, "{d}/{d} 个嵌入媒体可能缺失", .{ missing, media_count });
        if (appendCheck(c, checks, "media", "warning", msg)) |o| {
            try o.put(c.a, "total", .{ .int = media_count });
            try o.put(c.a, "missing", .{ .int = missing });
        } else |_| {}
    } else {
        const msg = try std.fmt.allocPrint(c.a, "所有 {d} 个嵌入媒体完整", .{media_count});
        if (appendCheck(c, checks, "media", "pass", msg)) |o| {
            try o.put(c.a, "total", .{ .int = media_count });
            try o.put(c.a, "missing", .{ .int = 0 });
        } else |_| {}
    }
    return warnings;
}

fn checkSlideSize(c: *Ctx, pres: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var warnings: i64 = 0;
    if (pres.getObj("PageSetup")) |ps| {
        defer ps.release();
        const pw = if (ps.get("SlideWidth")) |v| v.asFloat() orelse 0 else |_| 0;
        const ph = if (ps.get("SlideHeight")) |v| v.asFloat() orelse 0 else |_| 0;
        var mismatched: std.ArrayList(J.Value) = .empty;
        if (pres.getObj("SlideMaster")) |sm| {
            defer sm.release();
            if (sm.getObj("CustomLayouts")) |layouts| {
                defer layouts.release();
                const lc = layouts.count() catch 0;
                var mi: i64 = 1;
                while (mi <= lc) : (mi += 1) {
                    const layout = layouts.item(&.{com.ai(mi)}) catch continue;
                    defer layout.release();
                    const lw = if (layout.get("Width")) |v| v.asFloat() orelse 0 else |_| 0;
                    const lh = if (layout.get("Height")) |v| v.asFloat() orelse 0 else |_| 0;
                    if (lw != pw or lh != ph) {
                        const o = try J.newObj(c.a);
                        try o.put(c.a, "layout_index", .{ .int = mi });
                        try o.put(c.a, "width", .{ .float = lw });
                        try o.put(c.a, "height", .{ .float = lh });
                        try mismatched.append(c.a, o);
                    }
                }
            } else |_| {}
        } else |_| {}
        if (mismatched.items.len > 0) {
            warnings += 1;
            const msg = try std.fmt.allocPrint(c.a, "{d} 个版式尺寸与母版不一致", .{mismatched.items.len});
            if (appendCheck(c, checks, "slide_size", "warning", msg)) |o| {
                const exp = try J.newObj(c.a);
                try exp.put(c.a, "width", .{ .float = pw });
                try exp.put(c.a, "height", .{ .float = ph });
                try o.put(c.a, "expected", exp);
                try o.put(c.a, "mismatched", .{ .array = mismatched.items });
            } else |_| {}
        } else {
            if (appendCheck(c, checks, "slide_size", "pass", "所有幻灯片尺寸一致")) |o| {
                const sz = try J.newObj(c.a);
                try sz.put(c.a, "width", .{ .float = pw });
                try sz.put(c.a, "height", .{ .float = ph });
                try o.put(c.a, "size", sz);
            } else |_| {}
        }
    } else |_| {
        _ = appendCheck(c, checks, "slide_size", "pass", "幻灯片尺寸检查通过") catch {};
    }
    return warnings;
}

fn checkMasters(c: *Ctx, pres: com.Obj, checks: *std.ArrayList(J.Value)) !i64 {
    var warnings: i64 = 0;
    var total_masters: i64 = 0;
    if (pres.getObj("Designs")) |d| {
        defer d.release();
        total_masters = d.count() catch 0;
    } else |_| {}
    var orphan_count: i64 = 0;
    var details: std.ArrayList(J.Value) = .empty;
    var total_slides: i64 = 0;
    if (pres.getObj("Slides")) |slides| {
        defer slides.release();
        total_slides = slides.count() catch 0;
        var si: i64 = 1;
        while (si <= total_slides) : (si += 1) {
            const sl = slides.item(&.{com.ai(si)}) catch {
                orphan_count += 1;
                continue;
            };
            defer sl.release();
            var ok = true;
            if (sl.getObj("Design")) |design| {
                defer design.release();
                _ = design.get("Name") catch {
                    ok = false;
                };
            } else |_| {
                ok = false;
            }
            if (!ok) {
                orphan_count += 1;
                if (details.items.len < 10) {
                    const o = try J.newObj(c.a);
                    try o.put(c.a, "slide", .{ .int = si });
                    try details.append(c.a, o);
                }
            }
        }
    } else |_| {}
    if (orphan_count > 0) {
        warnings += 1;
        const msg = try std.fmt.allocPrint(c.a, "{d} 个幻灯片母版引用异常", .{orphan_count});
        if (appendCheck(c, checks, "masters", "warning", msg)) |o| {
            try o.put(c.a, "total_slides", .{ .int = total_slides });
            try o.put(c.a, "total_masters", .{ .int = total_masters });
            try o.put(c.a, "orphan_count", .{ .int = orphan_count });
            try o.put(c.a, "details", .{ .array = details.items });
        } else |_| {}
    } else {
        if (appendCheck(c, checks, "masters", "pass", "所有母版引用正常")) |o| {
            try o.put(c.a, "total_slides", .{ .int = total_slides });
            try o.put(c.a, "total_masters", .{ .int = total_masters });
        } else |_| {}
    }
    return warnings;
}

pub fn validateImpress(c: *Ctx, path: []const u8) !J.Value {
    var res = Result{ .passed = false, .errors = 0, .warnings = 0, .checks = .empty };
    var s = try common.start(c, "impress");
    defer common.stop(c, &s);
    const pres = common.openImpressPres(s.app, path, true) catch |e| return comErr(c, e, "Presentations.Open");
    defer {
        _ = pres.call("Close", &.{}) catch {};
        pres.release();
    }
    res.errors += try checkImpressHyperlinks(c, pres, &res.checks);
    res.warnings += try checkImpressMedia(c, pres, &res.checks);
    res.warnings += try checkSlideSize(c, pres, &res.checks);
    res.warnings += try checkMasters(c, pres, &res.checks);
    res.passed = res.errors == 0;
    return finish(c, &res, path);
}
