const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const Ctx = ctxmod.Ctx;

fn comErr(c: *Ctx, e: anyerror, op: []const u8) anyerror {
    if (e == error.Cli) return e;
    return common.comFail(c, op);
}

pub fn info(c: *Ctx, path: []const u8) !J.Value {
    const st = std.Io.Dir.cwd().statFile(c.io, path, .{}) catch |e| {
        if (e == error.FileNotFound) return c.fail("FileNotFoundErrorCli", 21, "请检查文件路径是否正确", "文件不存在: {s}", .{path});
        return c.fail("FileOperationError", 20, "", "文件操作失败: {s}", .{path});
    };
    const out = try J.newObj(c.a);
    try out.put(c.a, "path", .{ .string = path });
    try out.put(c.a, "size_bytes", .{ .int = @intCast(st.size) });
    const mb = @as(f64, @floatFromInt(st.size)) / 1024.0 / 1024.0;
    try out.put(c.a, "size_mb", .{ .float = @round(mb * 100.0) / 100.0 });
    const ticks100 = @divFloor(st.mtime.nanoseconds, 100);
    try out.put(c.a, "modified", .{ .float = @as(f64, @floatFromInt(ticks100)) / 1e7 });
    return out;
}

pub fn merge(c: *Ctx, inputs: []const []const u8, output: []const u8) ![]const u8 {
    if (inputs.len == 0) return c.fail("ValidationError", 50, "", "至少需要一个输入文件", .{});
    var s = try common.start(c, "writer");
    defer common.stop(c, &s);
    const doc = common.openWriterDoc(s.app, inputs[0], false) catch {
        if (inputs.len > 1) return c.fail("AttributeError", 1, "", "'NoneType' object has no attribute 'EndKey'", .{});
        return c.fail("AttributeError", 1, "", "'NoneType' object has no attribute 'SaveAs'", .{});
    };
    defer doc.release();
    var i: usize = 1;
    while (i < inputs.len) : (i += 1) {
        const sel = s.app.getObj("Selection") catch |e| return comErr(c, e, "Selection");
        defer sel.release();
        _ = sel.call("EndKey", &.{com.ai(6)}) catch |e| return comErr(c, e, "Selection.EndKey");
        _ = sel.call("InsertFile", &.{com.as(inputs[i])}) catch |e| return comErr(c, e, "Selection.InsertFile");
    }
    _ = doc.call("SaveAs", &.{ com.as(output), com.ai(17) }) catch |e| return comErr(c, e, "SaveAs");
    _ = doc.call("Close", &.{com.ai(0)}) catch {};
    return output;
}

const MAX_PDF_PAGE_NUMBER: i64 = 9999;
const MAX_PDF_PAGE_RANGE_SIZE: usize = 1000;

pub fn parsePages(c: *Ctx, pages: []const u8) ![]i64 {
    if (common.trimWs(pages).len == 0) return c.fail("ValidationError", 50, "", "页码字符串不能为空", .{});
    var result: std.ArrayList(i64) = .empty;
    var it = std.mem.splitScalar(u8, pages, ',');
    while (it.next()) |part_raw| {
        const part = common.trimWs(part_raw);
        if (part.len == 0) continue;
        if (std.mem.indexOfScalar(u8, part, '-')) |dash| {
            const start_s = common.trimWs(part[0..dash]);
            const end_s = common.trimWs(part[dash + 1 ..]);
            const start = std.fmt.parseInt(i64, start_s, 10) catch return c.fail("ValidationError", 50, "", "页码格式无效: '{s}'", .{part});
            const end = std.fmt.parseInt(i64, end_s, 10) catch return c.fail("ValidationError", 50, "", "页码格式无效: '{s}'", .{part});
            if (start < 1) return c.fail("ValidationError", 50, "", "页码必须从 1 开始: {s}", .{part});
            if (start > end) return c.fail("ValidationError", 50, "", "页码范围无效: {d}-{d}（起始页不能大于结束页）", .{ start, end });
            if (end > MAX_PDF_PAGE_NUMBER) return c.fail("ValidationError", 50, "", "页码超出上限 {d}: {d}", .{ MAX_PDF_PAGE_NUMBER, end });
            if (@as(usize, @intCast(end - start + 1)) > MAX_PDF_PAGE_RANGE_SIZE) return c.fail("ValidationError", 50, "", "页码区间跨度超出 {d}: {d}-{d}", .{ MAX_PDF_PAGE_RANGE_SIZE, start, end });
            var n = start;
            while (n <= end) : (n += 1) try result.append(c.a, n);
        } else {
            const n = std.fmt.parseInt(i64, part, 10) catch return c.fail("ValidationError", 50, "", "页码格式无效: '{s}'", .{part});
            if (n < 1 or n > MAX_PDF_PAGE_NUMBER) return c.fail("ValidationError", 50, "", "页码超出范围 [1, {d}]: {d}", .{ MAX_PDF_PAGE_NUMBER, n });
            try result.append(c.a, n);
        }
    }
    if (result.items.len > MAX_PDF_PAGE_RANGE_SIZE) return c.fail("ValidationError", 50, "", "页码总数超出上限 {d}", .{MAX_PDF_PAGE_RANGE_SIZE});
    // sort + dedupe
    std.mem.sort(i64, result.items, {}, std.sort.asc(i64));
    var unique: std.ArrayList(i64) = .empty;
    for (result.items) |v| {
        if (unique.items.len == 0 or unique.items[unique.items.len - 1] != v) try unique.append(c.a, v);
    }
    return unique.items;
}

fn docRange(c: *Ctx, doc: com.Obj, start: ?i64, end: ?i64) !com.Obj {
    if (start) |s| {
        return doc.callObj("Range", &.{ com.ai(s), com.ai(end orelse s) }) catch |e| return comErr(c, e, "Document.Range");
    }
    return doc.callObj("Range", &.{}) catch |e| return comErr(c, e, "Document.Range");
}

pub fn extractPages(c: *Ctx, input: []const u8, pages: []const u8, output: []const u8) ![]const u8 {
    const page_list = try parsePages(c, pages);
    var s = try common.start(c, "writer");
    defer common.stop(c, &s);
    const doc = common.openWriterDoc(s.app, input, false) catch {
        return c.fail("AttributeError", 1, "", "'NoneType' object has no attribute 'ComputeStatistics'", .{});
    };
    defer {
        _ = doc.call("Close", &.{com.ai(0)}) catch {};
        doc.release();
    }
    const total_v = doc.call("ComputeStatistics", &.{com.ai(2)}) catch |e| return comErr(c, e, "ComputeStatistics");
    const total = com.valueAsInt(total_v) catch |e| return comErr(c, e, "ComputeStatistics");
    var to_delete: std.ArrayList(i64) = .empty;
    var p: i64 = 1;
    while (p <= total) : (p += 1) {
        var found = false;
        for (page_list) |pp| if (pp == p) { found = true; break; };
        if (!found) try to_delete.append(c.a, p);
    }
    std.mem.sort(i64, to_delete.items, {}, std.sort.desc(i64));
    for (to_delete.items) |page_num| {
        const start_rng = try docRange(c, doc, null, null);
        defer start_rng.release();
        _ = start_rng.call("GoTo", &.{ com.ai(1), com.ai(1), com.ai(page_num) }) catch |e| return comErr(c, e, "Range.GoTo");
        const start_pos_v = start_rng.get("Start") catch |e| return comErr(c, e, "Range.Start");
        const start_pos = com.valueAsInt(start_pos_v) catch |e| return comErr(c, e, "Range.Start");
        var end_pos: i64 = 0;
        if (page_num < total) {
            const end_rng = try docRange(c, doc, null, null);
            defer end_rng.release();
            _ = end_rng.call("GoTo", &.{ com.ai(1), com.ai(1), com.ai(page_num + 1) }) catch |e| return comErr(c, e, "Range.GoTo");
            const ep = end_rng.get("Start") catch |e| return comErr(c, e, "Range.Start");
            end_pos = com.valueAsInt(ep) catch |e| return comErr(c, e, "Range.Start");
        } else {
            const full = try docRange(c, doc, null, null);
            defer full.release();
            const ep = full.get("End") catch |e| return comErr(c, e, "Range.End");
            end_pos = com.valueAsInt(ep) catch |e| return comErr(c, e, "Range.End");
        }
        const page_rng = try docRange(c, doc, start_pos, end_pos);
        defer page_rng.release();
        _ = page_rng.call("Delete", &.{}) catch |e| return comErr(c, e, "Range.Delete");
    }
    _ = doc.call("SaveAs", &.{ com.as(output), com.ai(17) }) catch |e| return comErr(c, e, "SaveAs");
    return output;
}

pub fn split(c: *Ctx, input: []const u8, every: i64, output_dir: []const u8) ![]const []const u8 {
    if (every <= 0) return c.fail("ValidationError", 50, "", "拆分粒度必须为正整数", .{});
    std.Io.Dir.cwd().createDirPath(c.io, output_dir) catch {};
    var s = try common.start(c, "writer");
    defer common.stop(c, &s);
    const doc = common.openWriterDoc(s.app, input, true) catch {
        return c.fail("AttributeError", 1, "", "'NoneType' object has no attribute 'ComputeStatistics'", .{});
    };
    defer doc.release();
    const total_v = doc.call("ComputeStatistics", &.{com.ai(2)}) catch |e| return comErr(c, e, "ComputeStatistics");
    const total = com.valueAsInt(total_v) catch |e| return comErr(c, e, "ComputeStatistics");
    var results: std.ArrayList([]const u8) = .empty;
    var start: i64 = 1;
    while (start <= total) : (start += every) {
        const end = @min(start + every - 1, total);
        const rng = try docRange(c, doc, null, null);
        defer rng.release();
        _ = rng.call("GoTo", &.{ com.ai(1), com.ai(1), com.ai(start) }) catch |e| return comErr(c, e, "Range.GoTo");
        const start_pos_v = rng.get("Start") catch |e| return comErr(c, e, "Range.Start");
        const start_pos = com.valueAsInt(start_pos_v) catch |e| return comErr(c, e, "Range.Start");
        var end_pos: i64 = 0;
        if (end < total) {
            const end_rng = try docRange(c, doc, null, null);
            defer end_rng.release();
            _ = end_rng.call("GoTo", &.{ com.ai(1), com.ai(1), com.ai(end + 1) }) catch |e| return comErr(c, e, "Range.GoTo");
            const ep = end_rng.get("Start") catch |e| return comErr(c, e, "Range.Start");
            end_pos = com.valueAsInt(ep) catch |e| return comErr(c, e, "Range.Start");
        } else {
            const full = try docRange(c, doc, null, null);
            defer full.release();
            const ep = full.get("End") catch |e| return comErr(c, e, "Range.End");
            end_pos = com.valueAsInt(ep) catch |e| return comErr(c, e, "Range.End");
        }
        const part_rng = try docRange(c, doc, start_pos, end_pos);
        defer part_rng.release();
        const part_path = try std.fmt.allocPrint(c.a, "{s}\\part_{d}-{d}.pdf", .{ output_dir, start, end });
        _ = part_rng.call("Copy", &.{}) catch |e| return comErr(c, e, "Range.Copy");
        const docs = s.app.getObj("Documents") catch |e| return comErr(c, e, "Documents");
        defer docs.release();
        const new_doc_v = docs.call("Add", &.{}) catch |e| return comErr(c, e, "Documents.Add");
        const new_doc = switch (new_doc_v) { .obj => |o| o, else => return common.comFail(c, "Documents.Add") };
        defer new_doc.release();
        const new_rng = try docRange(c, new_doc, null, null);
        defer new_rng.release();
        _ = new_rng.call("Paste", &.{}) catch |e| return comErr(c, e, "Range.Paste");
        _ = new_doc.call("SaveAs", &.{ com.as(part_path), com.ai(17) }) catch |e| return comErr(c, e, "SaveAs");
        _ = new_doc.call("Close", &.{com.ai(0)}) catch {};
        try results.append(c.a, part_path);
    }
    _ = doc.call("Close", &.{com.ai(0)}) catch {};
    return results.items;
}

pub fn watermark(c: *Ctx, input: []const u8, text: []const u8, output: []const u8) ![]const u8 {
    const cp_count = std.unicode.utf8CountCodepoints(text) catch text.len;
    if (cp_count > 100) return c.fail("ValidationError", 50, "", "水印文字过长（最多 100 字符）", .{});
    var s = try common.start(c, "writer");
    defer common.stop(c, &s);
    const doc = common.openWriterDoc(s.app, input, false) catch {
        return c.fail("AttributeError", 1, "", "'NoneType' object has no attribute 'Sections'", .{});
    };
    defer {
        _ = doc.call("Close", &.{com.ai(0)}) catch {};
        doc.release();
    }
    const sections = doc.getObj("Sections") catch |e| return comErr(c, e, "Sections");
    defer sections.release();
    const sc = sections.count() catch 0;
    var i: i64 = 1;
    while (i <= sc) : (i += 1) {
        const section = sections.item(&.{com.ai(i)}) catch continue;
        defer section.release();
        const headers = section.getObj("Headers") catch continue;
        defer headers.release();
        const header = headers.item(&.{com.ai(1)}) catch continue;
        defer header.release();
        const shapes = header.getObj("Shapes") catch |e| return comErr(c, e, "Header.Shapes");
        defer shapes.release();
        const shape_v = shapes.call("AddTextEffect", &.{
            com.ai(1), com.as(text), com.as("宋体"), com.af(36),
            com.ab(false), com.ab(false), com.af(0), com.af(0),
        }) catch |e| return comErr(c, e, "Shapes.AddTextEffect");
        const shape = switch (shape_v) { .obj => |o| o, else => return common.comFail(c, "Shapes.AddTextEffect") };
        defer shape.release();
        shape.set("Rotation", com.ai(-45)) catch {};
        if (shape.getObj("Fill")) |fill| {
            defer fill.release();
            if (fill.getObj("ForeColor")) |fc| {
                defer fc.release();
                fc.set("RGB", com.ai(0xCCCCCC)) catch {};
            } else |_| {}
        } else |_| {}
        if (shape.getObj("TextEffect")) |te| {
            defer te.release();
            te.set("NormalizedHeight", com.ab(false)) catch {};
        } else |_| {}
    }
    _ = doc.call("SaveAs", &.{ com.as(output), com.ai(17) }) catch |e| return comErr(c, e, "SaveAs");
    return output;
}
