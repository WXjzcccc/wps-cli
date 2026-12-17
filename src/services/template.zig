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

fn addKeysFromText(c: *Ctx, text: []const u8, set: *std.StringHashMap(void)) !void {
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, text, pos, "{{")) |start| {
        const key_start = start + 2;
        const end = std.mem.indexOfPos(u8, text, key_start, "}}") orelse break;
        const key = text[key_start..end];
        if (key.len > 0) {
            var has_ws = false;
            for (key) |ch| {
                if (std.ascii.isWhitespace(ch)) {
                    has_ws = true;
                    break;
                }
            }
            if (!has_ws) try set.put(try c.a.dupe(u8, key), {});
        }
        pos = end + 2;
    }
}

pub fn extractKeys(c: *Ctx, app: com.Obj) ![]const []const u8 {
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    var set: std.StringHashMap(void) = .init(c.a);
    if (doc.getObj("Paragraphs")) |paras| {
        defer paras.release();
        const cnt = paras.count() catch 0;
        var i: i64 = 1;
        while (i <= cnt) : (i += 1) {
            const p = paras.item(&.{com.ai(i)}) catch continue;
            defer p.release();
            if (p.getObj("Range")) |rng| {
                defer rng.release();
                if (rng.get("Text")) |v| {
                    try addKeysFromText(c, common.valueText(c.a, v) catch "", &set);
                } else |_| {}
            } else |_| {}
        }
    } else |_| {}
    if (doc.getObj("Tables")) |tables| {
        defer tables.release();
        const tc = tables.count() catch 0;
        var ti: i64 = 1;
        while (ti <= tc) : (ti += 1) {
            const t = tables.item(&.{com.ai(ti)}) catch continue;
            defer t.release();
            const rows = t.getObj("Rows") catch continue;
            defer rows.release();
            const cols = t.getObj("Columns") catch continue;
            defer cols.release();
            const rc = rows.count() catch 0;
            const cc = cols.count() catch 0;
            var r: i64 = 1;
            while (r <= rc) : (r += 1) {
                var col: i64 = 1;
                while (col <= cc) : (col += 1) {
                    const cell = t.callObj("Cell", &.{ com.ai(r), com.ai(col) }) catch continue;
                    defer cell.release();
                    const rng = cell.getObj("Range") catch continue;
                    defer rng.release();
                    if (rng.get("Text")) |v| {
                        try addKeysFromText(c, common.valueText(c.a, v) catch "", &set);
                    } else |_| {}
                }
            }
        }
    } else |_| {}
    try extractHeaderFooterKeys(c, doc, &set);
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

fn extractHeaderFooterKeys(c: *Ctx, doc: com.Obj, set: *std.StringHashMap(void)) !void {
    const sections = doc.getObj("Sections") catch return;
    defer sections.release();
    const sc = sections.count() catch return;
    var si: i64 = 1;
    while (si <= sc) : (si += 1) {
        const section = sections.item(&.{com.ai(si)}) catch continue;
        defer section.release();
        const colls = [_][]const u8{ "Headers", "Footers" };
        for (colls) |coll_name| {
            const coll = section.getObj(coll_name) catch continue;
            defer coll.release();
            const cnt = coll.count() catch continue;
            var i: i64 = 1;
            while (i <= cnt) : (i += 1) {
                const hf = coll.item(&.{com.ai(i)}) catch continue;
                defer hf.release();
                const rng = hf.getObj("Range") catch continue;
                defer rng.release();
                if (rng.get("Text")) |v| {
                    try addKeysFromText(c, common.valueText(c.a, v) catch "", set);
                } else |_| {}
            }
        }
    }
}

fn replaceInRange(c: *Ctx, rng: com.Obj, old: []const u8, new: []const u8) !i64 {
    _ = c;
    const scan = rng.getObj("Find") catch return 0;
    defer scan.release();
    _ = scan.call("ClearFormatting", &.{}) catch {};
    scan.set("Text", com.as(old)) catch return 0;
    scan.set("MatchCase", com.ab(true)) catch return 0;
    scan.set("MatchWildcards", com.ab(false)) catch return 0;
    scan.set("Forward", com.ab(true)) catch return 0;
    scan.set("Wrap", com.ai(0)) catch return 0;
    var count: i64 = 0;
    while (true) {
        const res = scan.callNamed("Execute", &.{com.narg("Replace", com.ai(0))}) catch break;
        if (!(res.asBool() orelse false)) break;
        count += 1;
        if (count > 100000) break;
    }
    if (count == 0) return 0;
    const find = rng.getObj("Find") catch return 0;
    defer find.release();
    const repl = find.getObj("Replacement") catch return 0;
    defer repl.release();
    _ = find.call("ClearFormatting", &.{}) catch {};
    _ = repl.call("ClearFormatting", &.{}) catch {};
    find.set("Text", com.as(old)) catch return 0;
    repl.set("Text", com.as(new)) catch return 0;
    find.set("MatchCase", com.ab(true)) catch return 0;
    find.set("MatchWildcards", com.ab(false)) catch return 0;
    find.set("Forward", com.ab(true)) catch return 0;
    find.set("Wrap", com.ai(0)) catch return 0;
    _ = find.callNamed("Execute", &.{com.narg("Replace", com.ai(2))}) catch return 0;
    return count;
}

pub fn fill(c: *Ctx, app: com.Obj, data: J.Value) !J.Value {
    if (data != .object) return c.fail("ValidationError", 50, "", "--data 必须是 JSON 对象（键值对）", .{});
    if (data.object.items.len == 0) return c.fail("ValueError", 1, "", "data 不能为空", .{});
    const doc = common.activeDoc(app) catch |e| return comErr(c, e, "ActiveDocument");
    defer doc.release();
    const doc_keys = try extractKeys(c, app);
    var missing: std.ArrayList([]const u8) = .empty;
    for (doc_keys) |dk| {
        if (data.get(dk) == null) try missing.append(c.a, dk);
    }
    if (missing.items.len > 0) {
        return c.fail("KeyError", 1, "", "文档中存在但 data 中未提供的占位符键: {s}", .{try std.mem.join(c.a, ", ", missing.items)});
    }
    const replaced_obj = try J.newObj(c.a);
    var total: i64 = 0;
    for (data.object.items) |entry| {
        const val = switch (entry.value) {
            .string => |s| s,
            else => return c.fail("ValidationError", 50, "", "--data 中所有值必须是字符串类型", .{}),
        };
        const placeholder = try std.mem.concat(c.a, u8, &.{ "{{", entry.key, "}}" });
        var count: i64 = 0;
        if (doc.get("Content")) |content_v| {
            if (content_v == .obj) {
                const content = content_v.obj;
                defer content.release();
                count += try replaceInRange(c, content, placeholder, val);
            }
        } else |_| {}
        if (doc.getObj("Sections")) |sections| {
            defer sections.release();
            const sc = sections.count() catch 0;
            var si: i64 = 1;
            while (si <= sc) : (si += 1) {
                const section = sections.item(&.{com.ai(si)}) catch continue;
                defer section.release();
                const colls = [_][]const u8{ "Headers", "Footers" };
                for (colls) |coll_name| {
                    const coll = section.getObj(coll_name) catch continue;
                    defer coll.release();
                    const cnt = coll.count() catch continue;
                    var i: i64 = 1;
                    while (i <= cnt) : (i += 1) {
                        const hf = coll.item(&.{com.ai(i)}) catch continue;
                        defer hf.release();
                        const rng = hf.getObj("Range") catch continue;
                        defer rng.release();
                        count += try replaceInRange(c, rng, placeholder, val);
                    }
                }
            }
        } else |_| {}
        if (count > 0) {
            try replaced_obj.put(c.a, entry.key, .{ .int = count });
            total += count;
        }
    }
    const out = try J.newObj(c.a);
    try out.put(c.a, "replaced", replaced_obj);
    try out.put(c.a, "total", .{ .int = total });
    return out;
}
