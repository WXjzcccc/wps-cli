const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const Ctx = ctxmod.Ctx;

pub const writer_progids = [_][]const u8{ "KWPS.Application", "WPS.Application", "Kingsoft.WPS.Application" };
pub const calc_progids = [_][]const u8{ "KET.Application", "ET.Application", "Kingsoft.ET.Application" };
pub const impress_progids = [_][]const u8{ "KWPP.Application", "WPP.Application", "Kingsoft.WPP.Application" };

pub const Session = struct {
    app: com.Obj,
    app_type: []const u8,
};

fn progidsFor(app_type: []const u8) ?[]const []const u8 {
    if (std.mem.eql(u8, app_type, "writer")) return &writer_progids;
    if (std.mem.eql(u8, app_type, "calc")) return &calc_progids;
    if (std.mem.eql(u8, app_type, "impress")) return &impress_progids;
    return null;
}

pub fn start(c: *Ctx, app_type: []const u8) !Session {
    const candidates = progidsFor(app_type) orelse
        return c.fail("ValueError", 1, "", "不支持的应用类型: {s}", .{app_type});
    for (candidates) |prog| {
        const app = com.createApp(c.a, prog) catch continue;
        // verify usable
        if (app.get("Version")) |_| {
            app.set("AutomationSecurity", com.ai(3)) catch {};
            app.set("DisplayAlerts", com.ab(false)) catch {};
            app.set("Visible", com.ab(false)) catch {};
            return .{ .app = app, .app_type = app_type };
        } else |_| {
            _ = app.call("Quit", &.{}) catch {};
            app.release();
            continue;
        }
    }
    return c.fail("WpsNotFoundError", 10, "运行 'wps doctor' 诊断环境", "无法连接 WPS {s}。请确认 WPS Office 已安装。\n已尝试的 ProgID: {s}", .{ app_type, try std.mem.join(c.a, ", ", candidates) });
}

pub fn stop(c: *Ctx, session: *Session) void {
    _ = c;
    _ = session.app.call("Quit", &.{}) catch {};
    session.app.release();
    session.app.owned = false;
}

pub fn openWriterDoc(app: com.Obj, path: []const u8, readonly: bool) !com.Obj {
    const docs = try app.getObj("Documents");
    const v = try docs.callFull("Open", &.{com.as(path)}, &.{
        com.narg("ConfirmConversions", com.ab(false)),
        com.narg("ReadOnly", com.ab(readonly)),
        com.narg("AddToRecentFiles", com.ab(false)),
    });
    return switch (v) {
        .obj => |o| o,
        else => {
            com.noteError("Documents.Open 未返回文档对象（该文件格式可能不受当前 WPS 版本支持）");
            return error.ComFailed;
        },
    };
}

pub fn openCalcWb(app: com.Obj, path: []const u8, readonly: bool) !com.Obj {
    const wbs = try app.getObj("Workbooks");
    const v = try wbs.callFull("Open", &.{com.as(path)}, &.{
        com.narg("UpdateLinks", com.ai(0)),
        com.narg("ReadOnly", com.ab(readonly)),
    });
    return switch (v) {
        .obj => |o| o,
        else => {
            com.noteError("Workbooks.Open 未返回工作簿对象（该文件格式可能不受当前 WPS 版本支持）");
            return error.ComFailed;
        },
    };
}

pub fn openImpressPres(app: com.Obj, path: []const u8, readonly: bool) !com.Obj {
    const pres = try app.getObj("Presentations");
    const v = try pres.callFull("Open", &.{com.as(path)}, &.{
        com.narg("ReadOnly", com.ab(readonly)),
    });
    return switch (v) {
        .obj => |o| o,
        else => {
            com.noteError("Presentations.Open 未返回演示文稿对象（该文件格式可能不受当前 WPS 版本支持）");
            return error.ComFailed;
        },
    };
}

pub fn activeDoc(app: com.Obj) !com.Obj {
    return app.getObj("ActiveDocument");
}
pub fn activeWb(app: com.Obj) !com.Obj {
    return app.getObj("ActiveWorkbook");
}
pub fn activePres(app: com.Obj) !com.Obj {
    return app.getObj("ActivePresentation");
}

pub fn jsonToArg(v: @import("../json.zig").Value) com.Arg {
    return switch (v) {
        .string => |s| com.as(s),
        .int => |i| com.ai(i),
        .float => |f| com.af(f),
        .bool => |b| com.ab(b),
        .null => .{ .null_ = {} },
        .array => |arr| blk: {
            const args = std.heap.page_allocator.alloc(com.Arg, arr.len) catch break :blk com.as("");
            // note: lifetime caller must ensure; for synchronous calls use arena
            _ = args;
            break :blk com.as("");
        },
        .object => com.as(""),
    };
}

pub fn jsonToArgA(a: std.mem.Allocator, v: @import("../json.zig").Value) !com.Arg {
    return switch (v) {
        .string => |s| com.as(s),
        .int => |i| com.ai(i),
        .float => |f| com.af(f),
        .bool => |b| com.ab(b),
        .null => .{ .null_ = {} },
        .array => |arr| blk: {
            var list: std.ArrayList(com.Arg) = .empty;
            for (arr) |item| try list.append(a, try jsonToArgA(a, item));
            break :blk com.Arg{ .arr = list.items };
        },
        .object => com.as(""),
    };
}

pub fn comFail(c: *Ctx, operation: []const u8) anyerror {
    _ = operation;
    return c.fail("com_error", 1, "", "{s}", .{com.lastError()});
}

pub fn getProperty(obj: com.Obj, name: []const u8) !com.Value {
    return obj.get(name);
}

pub fn propInt(obj: com.Obj, name: []const u8) !i64 {
    const v = try obj.get(name);
    return com.valueAsInt(v);
}

pub fn propStr(a: std.mem.Allocator, obj: com.Obj, name: []const u8) ![]const u8 {
    const v = try obj.get(name);
    return com.valueAsString(a, v);
}

pub fn propFloat(obj: com.Obj, name: []const u8) !f64 {
    const v = try obj.get(name);
    return com.valueAsFloat(v);
}

pub fn propObj(obj: com.Obj, name: []const u8) !com.Obj {
    return obj.getObj(name);
}

pub fn countOf(obj: com.Obj) !i64 {
    return obj.count();
}


pub fn valueText(a: std.mem.Allocator, v: com.Value) ![]const u8 {
    return switch (v) {
        .string => |sv| sv,
        .int => |i| try std.fmt.allocPrint(a, "{d}", .{i}),
        .float => |f| try numStr(a, f),
        .boolean => |b| if (b) "True" else "False",
        .empty, .null => "",
        .obj => |o| blk: {
            if (o.get("NameLocal")) |nv| {
                if (com.valueAsString(a, nv)) |sv| break :blk sv else |_| {}
            } else |_| {}
            if (o.get("Name")) |nv| {
                if (com.valueAsString(a, nv)) |sv| break :blk sv else |_| {}
            } else |_| {}
            break :blk "<object>";
        },
        .array => "<array>",
    };
}

pub fn numStr(a: std.mem.Allocator, f: f64) ![]const u8 {
    if (f == @floor(f) and @abs(f) < 1e15) return std.fmt.allocPrint(a, "{d}", .{@as(i64, @intFromFloat(f))});
    return std.fmt.allocPrint(a, "{d}", .{f});
}

pub fn trimWs(s: []const u8) []const u8 {
    var i_start: usize = 0;
    var end: usize = s.len;
    while (i_start < end and (s[i_start] == ' ' or s[i_start] == '\t' or s[i_start] == '\r' or s[i_start] == '\n' or s[i_start] == 0x0b or s[i_start] == 0x0c)) i_start += 1;
    while (end > i_start and (s[end - 1] == ' ' or s[end - 1] == '\t' or s[end - 1] == '\r' or s[end - 1] == '\n' or s[end - 1] == 0x0b or s[end - 1] == 0x0c)) end -= 1;
    return s[i_start..end];
}

pub fn rstripCell(s: []const u8) []const u8 {
    var end = s.len;
    while (end > 0 and (s[end - 1] == '\r' or s[end - 1] == 0x07)) end -= 1;
    return s[0..end];
}

pub fn slicePrefix(a: std.mem.Allocator, s: []const u8, n: usize) ![]const u8 {
    return if (s.len <= n) s else try a.dupe(u8, s[0..n]);
}

pub fn stringIn(s: []const u8, needle: []const u8) bool {
    return std.mem.indexOf(u8, s, needle) != null;
}

pub fn valueToJsonNum(a: std.mem.Allocator, v: com.Value) !@import("../json.zig").Value {
    const J = @import("../json.zig");
    switch (v) {
        .array => |arr| {
            var list: std.ArrayList(J.Value) = .empty;
            for (arr) |item| try list.append(a, try valueToJsonNum(a, item));
            return .{ .array = list.items };
        },
        .obj => |o| {
            const nm = o.get("Name") catch return .{ .string = "<object>" };
            return .{ .string = try valueText(a, nm) };
        },
        else => return com.valueToJson(a, v),
    }
}
