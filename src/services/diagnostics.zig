const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const calc = @import("calc.zig");
const Ctx = ctxmod.Ctx;

fn packIssue(c: *Ctx, list: *std.ArrayList(J.Value), severity: []const u8, category: []const u8, subtype: []const u8, location: []const u8, message: []const u8, suggestion: []const u8) !void {
    const o = try J.newObj(c.a);
    try o.put(c.a, "severity", .{ .string = severity });
    try o.put(c.a, "category", .{ .string = category });
    try o.put(c.a, "subtype", .{ .string = subtype });
    try o.put(c.a, "location", .{ .string = location });
    try o.put(c.a, "message", .{ .string = message });
    try o.put(c.a, "suggestion", .{ .string = suggestion });
    try list.append(c.a, o);
}

fn sortedKeys(c: *Ctx, set: *std.StringHashMap(void)) ![]const []const u8 {
    var keys: std.ArrayList([]const u8) = .empty;
    var it = set.keyIterator();
    while (it.next()) |k| try keys.append(c.a, k.*);
    std.mem.sort([]const u8, keys.items, {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.less);
    return keys.items;
}

pub fn diagnoseWriter(c: *Ctx, app: com.Obj) !J.Value {
    var list: std.ArrayList(J.Value) = .empty;
    const doc = common.activeDoc(app) catch return .{ .array = list.items };
    defer doc.release();

    // 1. image alt text
    if (doc.getObj("InlineShapes")) |shapes| {
        defer shapes.release();
        const cnt = shapes.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const sh = shapes.item(&.{com.ai(i)}) catch continue;
            defer sh.release();
            var alt: []const u8 = "";
            if (sh.get("AlternativeText")) |v| alt = common.valueText(c.a, v) catch "" else |_| {}
            if (alt.len == 0) {
                var idx: i64 = i;
                if (sh.get("Index")) |iv| idx = iv.asInt() orelse i else |_| {}
                const loc = try std.fmt.allocPrint(c.a, "InlineShape {d}", .{idx});
                try packIssue(c, &list, "warning", "image", "missing_alt_text", loc, "图片缺少替代文本（alt text）", "右键图片 → 查看替代文本 → 输入描述");
            }
        }
    } else |_| {}

    // 2. fonts used
    if (doc.getObj("Paragraphs")) |paras| {
        defer paras.release();
        var seen: std.StringHashMap(void) = .init(c.a);
        const cnt = paras.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const p = paras.item(&.{com.ai(i)}) catch continue;
            defer p.release();
            if (p.getObj("Range")) |rng| {
                defer rng.release();
                if (rng.getObj("Font")) |font| {
                    defer font.release();
                    if (font.get("Name")) |nv| {
                        const fnm = common.valueText(c.a, nv) catch "";
                        if (fnm.len > 0) seen.put(try c.a.dupe(u8, fnm), {}) catch {};
                    } else |_| {}
                } else |_| {}
            } else |_| {}
        }
        const fonts = try sortedKeys(c, &seen);
        for (fonts) |font| {
            const msg = try std.fmt.allocPrint(c.a, "使用了字体: {s}", .{font});
            try packIssue(c, &list, "info", "font", "font_not_found", "文档", msg, "如果目标机器未安装此字体，可能回退为默认字体");
        }
    } else |_| {}

    // 3. table width
    var usable_width: f64 = 0;
    var have_page = false;
    if (doc.getObj("PageSetup")) |page| {
        defer page.release();
        const pw = if (page.get("PageWidth")) |v| (v.asFloat() orelse 0) else |_| 0;
        const lm = if (page.get("LeftMargin")) |v| (v.asFloat() orelse 0) else |_| 0;
        const rm = if (page.get("RightMargin")) |v| (v.asFloat() orelse 0) else |_| 0;
        usable_width = pw - lm - rm;
        have_page = true;
        // 4. page margins
        const margins = [_]struct { name: []const u8, val: f64 }{
            .{ .name = "上", .val = if (page.get("TopMargin")) |v| (v.asFloat() orelse 0) else |_| 0 },
            .{ .name = "下", .val = if (page.get("BottomMargin")) |v| (v.asFloat() orelse 0) else |_| 0 },
            .{ .name = "左", .val = lm },
            .{ .name = "右", .val = rm },
        };
        for (margins) |m| {
            if (m.val < 18) {
                const loc = try std.fmt.allocPrint(c.a, "页面{s}边距", .{m.name});
                const msg = try std.fmt.allocPrint(c.a, "页面{s}边距过小 ({d}pt)", .{ m.name, @as(i64, @intFromFloat(@round(m.val))) });
                try packIssue(c, &list, "info", "layout", "text_overflow", loc, msg, "建议边距不小于 18pt (约 6.35mm)");
            }
        }
    } else |_| {}
    if (have_page) {
        if (doc.getObj("Tables")) |tables| {
            defer tables.release();
            const tc = tables.count() catch 0;
            var i: i64 = 1;
            while (i <= tc) : (i += 1) {
                const t = tables.item(&.{com.ai(i)}) catch continue;
                defer t.release();
                const cols = t.getObj("Columns") catch continue;
                defer cols.release();
                const cc = cols.count() catch 0;
                var total: f64 = 0;
                var j: i64 = 1;
                while (j <= cc) : (j += 1) {
                    if (cols.item(&.{com.ai(j)})) |col| {
                        defer col.release();
                        if (col.get("Width")) |wv| total += wv.asFloat() orelse 0 else |_| {}
                    } else |_| {}
                }
                if (total > usable_width * 1.05) {
                    const loc = try std.fmt.allocPrint(c.a, "表格 {d}", .{i});
                    const msg = try std.fmt.allocPrint(c.a, "表格总宽度 ({d}pt) 超过页面可用宽度 ({d}pt)", .{ @as(i64, @intFromFloat(@round(total))), @as(i64, @intFromFloat(@round(usable_width))) });
                    try packIssue(c, &list, "warning", "layout", "text_overflow", loc, msg, "考虑调整表格列宽或页面边距");
                }
            }
        } else |_| {}
    }

    // 5-7 paragraph checks
    if (doc.getObj("Paragraphs")) |paras| {
        defer paras.release();
        const cnt = paras.count() catch 0;
        var style_changes: i64 = 0;
        var prev_style: []const u8 = "";
        var has_prev = false;
        var empty_count: i64 = 0;
        var max_consecutive: i64 = 0;
        var consecutive: i64 = 0;
        var prev_num: i64 = 0;
        var gap_count: i64 = 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const p = paras.item(&.{com.ai(i)}) catch continue;
            defer p.release();
            var text: []const u8 = "";
            if (p.getObj("Range")) |rng| {
                defer rng.release();
                if (rng.get("Text")) |tv| text = common.trimWs(common.valueText(c.a, tv) catch "") else |_| {}
                // numbering
                if (rng.getObj("ListFormat")) |lf| {
                    defer lf.release();
                    if (lf.get("ListType")) |ltv| {
                        if ((ltv.asInt() orelse 0) > 0) {
                            if (lf.get("ListString")) |lsv| {
                                const ls = common.trimWs(common.valueText(c.a, lsv) catch "");
                                for (ls) |ch| {
                                    if (ch >= '0' and ch <= '9') {
                                        var num: i64 = 0;
                                        for (ls) |ch2| {
                                            if (ch2 >= '0' and ch2 <= '9') num = num * 10 + (ch2 - '0');
                                        }
                                        if (prev_num > 0 and num > prev_num + 1) gap_count += 1;
                                        prev_num = num;
                                        break;
                                    }
                                }
                            } else |_| {}
                        }
                    } else |_| {}
                } else |_| {}
            } else |_| {}
            const style_v = p.get("Style") catch null;
            const style = if (style_v) |sv| common.valueText(c.a, sv) catch "" else "";
            if (text.len == 0 or std.mem.eql(u8, text, "\r") or std.mem.eql(u8, text, "\x0c")) {
                empty_count += 1;
                consecutive += 1;
                if (consecutive > max_consecutive) max_consecutive = consecutive;
            } else {
                consecutive = 0;
                if (has_prev and !std.mem.eql(u8, style, prev_style)) style_changes += 1;
                prev_style = style;
                has_prev = true;
            }
        }
        if (style_changes > 30) {
            const msg = try std.fmt.allocPrint(c.a, "文档中样式切换 {d} 次，可能风格不统一", .{style_changes});
            try packIssue(c, &list, "info", "style", "style_inconsistent", "文档", msg, "考虑统一段落样式，或使用样式集一键格式化");
        }
        if (empty_count > 50) {
            const msg = try std.fmt.allocPrint(c.a, "文档中有 {d} 个空白段落（最长连续 {d} 段）", .{ empty_count, max_consecutive });
            try packIssue(c, &list, "info", "structure", "excessive_blank_paragraphs", "文档", msg, "考虑移除多余的空白段落以减小文件体积");
        }
        if (gap_count > 0) {
            const msg = try std.fmt.allocPrint(c.a, "检测到 {d} 处段落编号断裂（编号不连续）", .{gap_count});
            try packIssue(c, &list, "warning", "structure", "numbering_gap", "文档", msg, "检查编号列表是否被手动修改或删除");
        }
    } else |_| {}

    // 8. field stale
    if (doc.getObj("Fields")) |fields| {
        defer fields.release();
        const cnt = fields.count() catch 0;
        var stale: i64 = 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const f = fields.item(&.{com.ai(i)}) catch continue;
            defer f.release();
            var code: []const u8 = "";
            var result: []const u8 = "";
            if (f.getObj("Code")) |cr| {
                defer cr.release();
                if (cr.get("Text")) |v| code = common.valueText(c.a, v) catch "" else |_| {}
            } else |_| {}
            if (f.getObj("Result")) |rr| {
                defer rr.release();
                if (rr.get("Text")) |v| result = common.valueText(c.a, v) catch "" else |_| {}
            } else |_| {}
            const upper = try std.ascii.allocUpperString(c.a, code);
            if ((std.mem.indexOf(u8, upper, "PAGE") != null or std.mem.indexOf(u8, upper, "NUMPAGES") != null) and common.trimWs(result).len == 0) stale += 1;
        }
        if (stale > 0) {
            const msg = try std.fmt.allocPrint(c.a, "检测到 {d} 个字段可能未求值或缓存过期", .{stale});
            try packIssue(c, &list, "warning", "field", "field_not_evaluated", "文档", msg, "按 Ctrl+A 全选，再按 F9 更新所有字段");
        }
    } else |_| {}

    // 9. text overflow in InlineShapes
    if (doc.getObj("InlineShapes")) |shapes| {
        defer shapes.release();
        const cnt = shapes.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const sh = shapes.item(&.{com.ai(i)}) catch continue;
            defer sh.release();
            if (sh.get("HasTextFrame")) |htf| {
                if (htf.asBool() orelse false) {
                    if (sh.getObj("TextFrame")) |tf| {
                        defer tf.release();
                        if (tf.get("Overflowing")) |ov| {
                            if (ov.asBool() orelse false) {
                                const loc = try std.fmt.allocPrint(c.a, "InlineShape {d}", .{i});
                                try packIssue(c, &list, "warning", "layout", "text_overflow", loc, "文本框内容溢出形状边界", "调整形状大小或减小字体");
                            }
                        } else |_| {}
                    } else |_| {}
                }
            } else |_| {}
        }
    } else |_| {}

    return .{ .array = list.items };
}

pub fn diagnoseCalc(c: *Ctx, app: com.Obj) !J.Value {
    var list: std.ArrayList(J.Value) = .empty;
    const wb = common.activeWb(app) catch return .{ .array = list.items };
    defer wb.release();
    const sheets = wb.getObj("Sheets") catch return .{ .array = list.items };
    defer sheets.release();
    const sc = sheets.count() catch 0;
    var si: i64 = 1;
    while (si <= sc) : (si += 1) {
        const ws = sheets.item(&.{com.ai(si)}) catch continue;
        defer ws.release();
        const nmv = ws.get("Name") catch null;
        const sname = if (nmv) |v| common.valueText(c.a, v) catch "" else "";

        // formula errors
        if (ws.getObj("UsedRange")) |used| {
            defer used.release();
            if (used.call("SpecialCells", &.{com.ai(-4123)})) |sp_v| {
                if (sp_v == .obj) {
                    const sp = sp_v.obj;
                    defer sp.release();
                    const areas = sp.getObj("Areas") catch null;
                    var processed: usize = 0;
                    if (areas) |ar| {
                        defer ar.release();
                        const ac = ar.count() catch 0;
                        var ai_: i64 = 1;
                        while (ai_ <= ac) : (ai_ += 1) {
                            const area = ar.item(&.{com.ai(ai_)}) catch continue;
                            defer area.release();
                            if (area.getObj("Rows")) |r| {
                                defer r.release();
                                if (area.getObj("Columns")) |cc| {
                                    defer cc.release();
                                    const rows = r.count() catch 0;
                                    const cols = cc.count() catch 0;
                                    var rr: i64 = 1;
                                    while (rr <= @min(rows, 100) and processed < 500) : (rr += 1) {
                                        var cc_i: i64 = 1;
                                        while (cc_i <= @min(cols, 50) and processed < 500) : (cc_i += 1) {
                                            const cell = area.callObj("Cells", &.{ com.ai(rr), com.ai(cc_i) }) catch continue;
                                            defer cell.release();
                                            processed += 1;
                                            const tv = cell.get("Text") catch continue;
                                            const text = common.valueText(c.a, tv) catch "";
                                            const err_sub: ?[]const u8 = if (std.mem.indexOf(u8, text, "#REF!") != null) "formula_ref_missing_sheet" else if (std.mem.indexOf(u8, text, "#VALUE!") != null or std.mem.indexOf(u8, text, "#DIV/0!") != null or std.mem.indexOf(u8, text, "#N/A") != null or std.mem.indexOf(u8, text, "#NUM!") != null or std.mem.indexOf(u8, text, "#NAME?") != null or std.mem.indexOf(u8, text, "#NULL!") != null) "formula_eval_error" else null;
                                            if (err_sub) |sub| {
                                                const addr_v = cell.get("Address") catch null;
                                                const addr = if (addr_v) |v| common.valueText(c.a, v) catch "" else "";
                                                const loc = try std.fmt.allocPrint(c.a, "Sheet[{s}] {s}", .{ sname, addr });
                                                const msg = try std.fmt.allocPrint(c.a, "公式错误: {s}", .{text});
                                                const sugg = try std.fmt.allocPrint(c.a, "检查单元格 {s} 的公式引用", .{addr});
                                                try packIssue(c, &list, "error", "formula", sub, loc, msg, sugg);
                                            }
                                        }
                                    }
                                } else |_| {}
                            } else |_| {}
                        }
                    } else {}
                }
            } else |_| {}

            // hidden rows
            var hidden_rows: std.ArrayList([]const u8) = .empty;
            if (ws.getObj("Rows")) |rows_obj| {
                defer rows_obj.release();
                const total_rows = rows_obj.count() catch 0;
                const limit = @min(total_rows, 199);
                var r: i64 = 1;
                while (r <= limit) : (r += 1) {
                    if (rows_obj.item(&.{com.ai(r)})) |row| {
                        defer row.release();
                        if (row.get("Hidden")) |hv| {
                            if (hv.asBool() orelse false) try hidden_rows.append(c.a, try std.fmt.allocPrint(c.a, "{d}", .{r}));
                        } else |_| {}
                    } else |_| {}
                }
            } else |_| {}
            if (hidden_rows.items.len > 0) {
                const first10 = hidden_rows.items[0..@min(hidden_rows.items.len, 10)];
                const ellipsis = if (hidden_rows.items.len > 10) "..." else "";
                const msg = try std.fmt.allocPrint(c.a, "{d} 行被隐藏 (行: {s}{s})", .{ hidden_rows.items.len, try std.mem.join(c.a, ", ", first10), ellipsis });
                const loc = try std.fmt.allocPrint(c.a, "Sheet[{s}]", .{sname});
                try packIssue(c, &list, "info", "structure", "broken_part_ref", loc, msg, "右键行号 → 取消隐藏可恢复显示");
            }
            // hidden cols
            var hidden_cols: std.ArrayList([]const u8) = .empty;
            if (ws.getObj("Columns")) |cols_obj| {
                defer cols_obj.release();
                const total_cols = cols_obj.count() catch 0;
                const limit = @min(total_cols, 49);
                var col: i64 = 1;
                while (col <= limit) : (col += 1) {
                    if (cols_obj.item(&.{com.ai(col)})) |co| {
                        defer co.release();
                        if (co.get("Hidden")) |hv| {
                            if (hv.asBool() orelse false) try hidden_cols.append(c.a, try calc.colLetter(c.a, col));
                        } else |_| {}
                    } else |_| {}
                }
            } else |_| {}
            if (hidden_cols.items.len > 0) {
                const first10 = hidden_cols.items[0..@min(hidden_cols.items.len, 10)];
                const ellipsis = if (hidden_cols.items.len > 10) "..." else "";
                const msg = try std.fmt.allocPrint(c.a, "{d} 列被隐藏 (列: {s}{s})", .{ hidden_cols.items.len, try std.mem.join(c.a, ", ", first10), ellipsis });
                const loc = try std.fmt.allocPrint(c.a, "Sheet[{s}]", .{sname});
                try packIssue(c, &list, "info", "structure", "broken_part_ref", loc, msg, "右键列标 → 取消隐藏可恢复显示");
            }
            // numbers as text
            var text_count: i64 = 0;
            if (used.get("Count")) |cnt_v| {
                const max_check: i64 = @min(cnt_v.asInt() orelse 0, 500);
                var i: i64 = 1;
                while (i <= max_check) : (i += 1) {
                    const cell_v = used.itemVal(&.{com.ai(i)}) catch continue;
                    const cell = switch (cell_v) { .obj => |o| o, else => continue };
                    defer cell.release();
                    const errs = cell.getObj("Errors") catch continue;
                    defer errs.release();
                    const err_item = errs.item(&.{com.ai(6)}) catch continue;
                    defer err_item.release();
                    const ev = err_item.get("Value") catch continue;
                    if (ev.asBool() orelse false) {
                        text_count += 1;
                        if (text_count <= 5) {
                            const addr_v = cell.get("Address") catch null;
                            const addr = if (addr_v) |v| common.valueText(c.a, v) catch "" else "";
                            const loc = try std.fmt.allocPrint(c.a, "Sheet[{s}] {s}", .{ sname, addr });
                            const sugg = try std.fmt.allocPrint(c.a, "选中 {s}，点击错误提示 → 转换为数字", .{addr});
                            try packIssue(c, &list, "warning", "data", "number_as_text", loc, "数值存储为文本格式", sugg);
                        }
                    }
                }
            } else |_| {}
            if (text_count > 5) {
                const loc = try std.fmt.allocPrint(c.a, "Sheet[{s}]", .{sname});
                const msg = try std.fmt.allocPrint(c.a, "检测到 {d} 个单元格将数值存为文本", .{text_count});
                try packIssue(c, &list, "warning", "data", "number_as_text", loc, msg, "全选区域 → 错误检查 → 全部转换为数字");
            }
            // merged cells
            if (used.getObj("MergeCells")) |mc| {
                defer mc.release();
                const mc_count = mc.count() catch 0;
                if (mc_count > 20) {
                    const loc = try std.fmt.allocPrint(c.a, "Sheet[{s}]", .{sname});
                    const msg = try std.fmt.allocPrint(c.a, "工作表包含 {d} 个合并单元格区域", .{mc_count});
                    try packIssue(c, &list, "info", "structure", "merged_cell", loc, msg, "合并单元格可能影响排序、筛选和公式填充");
                }
            } else |_| {}
            // conditional format conflict
            if (used.getObj("FormatConditions")) |fc| {
                defer fc.release();
                const fcc = fc.count() catch 0;
                if (fcc > 10) {
                    const loc = try std.fmt.allocPrint(c.a, "Sheet[{s}]", .{sname});
                    const msg = try std.fmt.allocPrint(c.a, "工作表包含 {d} 个条件格式规则，可能存在冲突", .{fcc});
                    try packIssue(c, &list, "info", "style", "conditional_format_conflict", loc, msg, "检查条件格式优先级，确保规则的 ApplyTo 区域不重叠");
                }
            } else |_| {}
        } else |_| {}
    }
    // defined names
    if (wb.getObj("Names")) |names| {
        defer names.release();
        const nc = names.count() catch 0;
        var i: i64 = 1;
        while (i <= nc) : (i += 1) {
            const nm_obj = names.item(&.{com.ai(i)}) catch continue;
            defer nm_obj.release();
            const nmv = nm_obj.get("Name") catch null;
            const nm = if (nmv) |v| common.valueText(c.a, v) catch "" else "";
            const rv = nm_obj.get("RefersTo") catch null;
            const refers = if (rv) |v| common.valueText(c.a, v) catch "" else "";
            if (std.mem.indexOf(u8, refers, "#REF!") != null) {
                const loc = try std.fmt.allocPrint(c.a, "名称 '{s}'", .{nm});
                const msg = try std.fmt.allocPrint(c.a, "命名区域 '{s}' 引用断裂: {s}", .{ nm, refers });
                try packIssue(c, &list, "error", "formula", "definedname_broken", loc, msg, "重新定义或删除此命名区域（公式 → 名称管理器）");
            }
            if (std.mem.indexOfScalar(u8, refers, '!')) |bang| {
                var sheet_ref = common.trimWs(refers[0..bang]);
                while (sheet_ref.len > 0 and sheet_ref[0] == '\'') sheet_ref = sheet_ref[1..];
                while (sheet_ref.len > 0 and sheet_ref[sheet_ref.len - 1] == '\'') sheet_ref = sheet_ref[0 .. sheet_ref.len - 1];
                if (sheet_ref.len > 0 and std.mem.indexOfScalar(u8, sheet_ref, '=') != null) {
                    const eq = std.mem.lastIndexOfScalar(u8, sheet_ref, '=').?;
                    sheet_ref = common.trimWs(sheet_ref[eq + 1 ..]);
                }
                if (sheet_ref.len > 0) {
                    const sheets2 = wb.getObj("Sheets") catch return .{ .array = list.items };
                    const chk = sheets2.item(&.{com.as(sheet_ref)});
                    if (chk) |so| {
                        so.release();
                        sheets2.release();
                    } else |_| {
                        sheets2.release();
                        const loc = try std.fmt.allocPrint(c.a, "名称 '{s}'", .{nm});
                        const msg = try std.fmt.allocPrint(c.a, "命名区域 '{s}' 引用的工作表 '{s}' 不存在", .{ nm, sheet_ref });
                        try packIssue(c, &list, "error", "formula", "definedname_target_missing", loc, msg, "检查引用的工作表是否被删除或重命名");
                    }
                }
            }
        }
    } else |_| {}
    return .{ .array = list.items };
}

fn collectSlideFonts(c: *Ctx, sl: com.Obj, fonts: *std.StringHashMap(void), skip_songti: bool) void {
    const shapes = sl.getObj("Shapes") catch return;
    defer shapes.release();
    const sc = shapes.count() catch 0;
    var j: i64 = 1;
    while (j <= sc) : (j += 1) {
        const sh = shapes.item(&.{com.ai(j)}) catch continue;
        defer sh.release();
        const htf = sh.get("HasTextFrame") catch continue;
        if (!(htf.asBool() orelse false)) continue;
        const tf = sh.getObj("TextFrame") catch continue;
        defer tf.release();
        const tr = tf.getObj("TextRange") catch continue;
        defer tr.release();
        if (tr.callObj("Runs", &.{})) |runs| {
            defer runs.release();
            const rc = runs.count() catch 0;
            var r_i: i64 = 1;
            while (r_i <= rc) : (r_i += 1) {
                const run = runs.item(&.{com.ai(r_i)}) catch continue;
                defer run.release();
                const font = run.getObj("Font") catch continue;
                defer font.release();
                const nv = font.get("Name") catch continue;
                const fnm = common.valueText(c.a, nv) catch "";
                if (fnm.len == 0) continue;
                if (skip_songti and std.mem.eql(u8, fnm, "宋体")) continue;
                fonts.put(c.a.dupe(u8, fnm) catch continue, {}) catch {};
            }
        } else |_| {
            // fallback: whole text range font
            if (tr.getObj("Font")) |font| {
                defer font.release();
                const nv = font.get("Name") catch continue;
                const fnm = common.valueText(c.a, nv) catch "";
                if (fnm.len == 0) continue;
                if (skip_songti and std.mem.eql(u8, fnm, "宋体")) continue;
                fonts.put(c.a.dupe(u8, fnm) catch continue, {}) catch {};
            } else |_| {}
        }
    }
}

pub fn diagnoseImpress(c: *Ctx, app: com.Obj) !J.Value {
    var list: std.ArrayList(J.Value) = .empty;
    const pres = common.activePres(app) catch return .{ .array = list.items };
    defer pres.release();
    const slides = pres.getObj("Slides") catch return .{ .array = list.items };
    defer slides.release();
    const sc = slides.count() catch 0;
    var all_fonts: std.StringHashMap(void) = .init(c.a);
    var i: i64 = 1;
    while (i <= sc) : (i += 1) {
        const sl = slides.item(&.{com.ai(i)}) catch continue;
        defer sl.release();
        const label = try std.fmt.allocPrint(c.a, "幻灯片 {d}", .{i});

        if (sl.getObj("Shapes")) |shapes| {
            defer shapes.release();
            const shape_count = shapes.count() catch 0;
            var j: i64 = 1;
            while (j <= shape_count) : (j += 1) {
                const sh = shapes.item(&.{com.ai(j)}) catch continue;
                defer sh.release();
                const htf = sh.get("HasTextFrame") catch continue;
                if (!(htf.asBool() orelse false)) continue;
                var sh_name: []const u8 = "shape";
                if (sh.get("Name")) |nv| sh_name = common.valueText(c.a, nv) catch "shape" else |_| {}
                const tf = sh.getObj("TextFrame") catch continue;
                defer tf.release();
                const ww = tf.get("WordWrap") catch null;
                if (ww) |v| {
                    if (!(v.asBool() orelse true)) {
                        var text_len: i64 = 0;
                        if (tf.getObj("TextRange")) |tr| {
                            defer tr.release();
                            if (tr.get("Text")) |tv| {
                                const s = common.valueText(c.a, tv) catch "";
                                text_len = @intCast(std.unicode.utf8CountCodepoints(s) catch s.len);
                            } else |_| {}
                        } else |_| {}
                        const shape_width = if (sh.get("Width")) |wv| (wv.asFloat() orelse 0) else |_| 0;
                        const est = @as(f64, @floatFromInt(text_len)) * 14.0;
                        if (est > shape_width * 1.2) {
                            const loc = try std.fmt.allocPrint(c.a, "{s}, 形状 {s}", .{ label, sh_name });
                            try packIssue(c, &list, "warning", "layout", "text_overflow", loc, "形状文本可能超出边界（自动换行已关闭）", "启用形状的自动换行，或调整形状宽度");
                        }
                    }
                }
                if (tf.get("HasOverflowing")) |ov| {
                    if (ov.asBool() orelse false) {
                        const loc = try std.fmt.allocPrint(c.a, "{s}, 形状 {s}", .{ label, sh_name });
                        try packIssue(c, &list, "warning", "layout", "text_overflow", loc, "文本框内容超出形状边界", "调整形状大小、减小字体或缩减文本内容");
                    }
                } else |_| {}
                // image alt
                const stype = sh.get("Type") catch null;
                if (stype) |tv| {
                    if ((tv.asInt() orelse -1) == 13) {
                        var alt: []const u8 = "";
                        if (sh.get("AlternativeText")) |v| alt = common.valueText(c.a, v) catch "" else |_| {}
                        if (alt.len == 0) {
                            const loc = try std.fmt.allocPrint(c.a, "{s}, 形状 {s}", .{ label, sh_name });
                            try packIssue(c, &list, "warning", "image", "missing_alt_text", loc, "图片缺少替代文本（alt text）", "右键图片 → 设置对象格式 → 可选文字");
                        }
                    }
                }
            }
        } else |_| {}
        collectSlideFonts(c, sl, &all_fonts, true);
        var slide_fonts: std.StringHashMap(void) = .init(c.a);
        collectSlideFonts(c, sl, &slide_fonts, false);
        if (slide_fonts.count() > 4) {
            const fnames = try sortedKeys(c, &slide_fonts);
            const msg = try std.fmt.allocPrint(c.a, "使用了 {d} 种字体: {s}", .{ slide_fonts.count(), try std.mem.join(c.a, ", ", fnames) });
            try packIssue(c, &list, "warning", "consistency", "font_inconsistent", label, msg, "建议单页字体不超过 3 种");
        }
        if (sl.getObj("SlideShowTransition")) |tr| {
            defer tr.release();
            if (tr.get("Duration")) |dv| {
                const dur = dv.asFloat() orelse 0;
                if (dur > 5.0) {
                    const msg = try std.fmt.allocPrint(c.a, "切换时间过长 ({d:.1}秒)", .{dur});
                    try packIssue(c, &list, "info", "style", "field_cache_stale", label, msg, "考虑将切换时间缩短到 2 秒以内");
                }
            } else |_| {}
        } else |_| {}
        if (sl.get("FollowMasterBackground")) |fv| {
            if (!(fv.asBool() orelse true)) {
                try packIssue(c, &list, "info", "style", "master_override", label, "幻灯片未跟随母版背景", "若需统一修改背景，建议启用 '跟随母版背景'");
            }
        } else |_| {}
    }
    if (all_fonts.count() > 3) {
        const fnames = try sortedKeys(c, &all_fonts);
        const msg = try std.fmt.allocPrint(c.a, "使用了 {d} 种不同字体: {s}", .{ all_fonts.count(), try std.mem.join(c.a, ", ", fnames) });
        try packIssue(c, &list, "warning", "consistency", "font_inconsistent", "演示文稿", msg, "建议统一为 2-3 种字体以保持视觉一致性");
    }
    return .{ .array = list.items };
}
