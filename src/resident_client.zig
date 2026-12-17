const std = @import("std");
const ctxmod = @import("ctx.zig");
const J = @import("json.zig");
const win = @import("win.zig");
const http = @import("http.zig");
const Ctx = ctxmod.Ctx;

pub const DEFAULT_PORT: u16 = 9123;
pub const DEFAULT_HOST = "127.0.0.1";

pub fn tokenFilePath(a: std.mem.Allocator) []const u8 {
    const tmp = win.getTempDir(a);
    return std.fmt.allocPrint(a, "{s}\\wps-cli-resident-token", .{tmp}) catch "wps-cli-resident-token";
}

pub fn readAuthToken(c: *Ctx) ?[]const u8 {
    const p = tokenFilePath(c.a);
    const data = win.readFileAlloc(c.a, c.io, p, 1024 * 64) catch return null;
    const trimmed = std.mem.trim(u8, data, " \t\r\n");
    if (trimmed.len == 0) return null;
    return trimmed;
}

pub fn isRunning() bool {
    return http.isPortOpen(DEFAULT_HOST, DEFAULT_PORT) or http.isPortOpen(DEFAULT_HOST, 9123);
}

pub fn postJson(c: *Ctx, port: u16, endpoint: []const u8, payload: J.Value) !J.Value {
    const body = J.stringify(c.a, payload, false) catch return c.fail("ConnectionError", 1, "", "无法序列化请求", .{});
    const tok = readAuthToken(c);
    const resp = http.request(c, DEFAULT_HOST, port, "POST", endpoint, body, tok) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return c.fail("ConnectionError", 1, "", "无法连接驻留服务 ({s}:{d}): 连接失败", .{ DEFAULT_HOST, port });
    };
    if (resp.status == 401) return c.fail("ConnectionError", 1, "", "无法连接驻留服务 ({s}:{d}): 未授权", .{ DEFAULT_HOST, port });
    if (resp.status < 200 or resp.status >= 300) {
        const msg = J.parse(c.a, resp.body) catch null;
        const err_text = if (msg) |m| m.getStr("error") orelse "请求失败" else "请求失败";
        return c.fail("ConnectionError", 1, "", "无法连接驻留服务 ({s}:{d}): {s} ({d})", .{ DEFAULT_HOST, port, err_text, resp.status });
    }
    return J.parse(c.a, resp.body) catch return c.fail("ConnectionError", 1, "", "无法连接驻留服务 ({s}:{d}): 响应解析失败", .{ DEFAULT_HOST, port });
}

pub fn getJson(c: *Ctx, port: u16, endpoint: []const u8) !J.Value {
    const tok = readAuthToken(c);
    const resp = http.request(c, DEFAULT_HOST, port, "GET", endpoint, null, tok) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return c.fail("ConnectionError", 1, "", "无法连接驻留服务 ({s}:{d}): 连接失败", .{ DEFAULT_HOST, port });
    };
    if (resp.status == 401) return c.fail("ConnectionError", 1, "", "无法连接驻留服务 ({s}:{d}): 未授权", .{ DEFAULT_HOST, port });
    if (resp.status < 200 or resp.status >= 300) return c.fail("ConnectionError", 1, "", "无法连接驻留服务 ({s}:{d}): Status {d}", .{ DEFAULT_HOST, port, resp.status });
    return J.parse(c.a, resp.body) catch return c.fail("ConnectionError", 1, "", "无法连接驻留服务 ({s}:{d}): 响应解析失败", .{ DEFAULT_HOST, port });
}

pub fn forwardBatch(c: *Ctx, commands: J.Value, stop_on_error: bool) !J.Value {
    const req = try J.newObj(c.a);
    try req.put(c.a, "commands", commands);
    try req.put(c.a, "stop_on_error", .{ .bool = stop_on_error });
    const resp = try postJson(c, DEFAULT_PORT, "/batch", req);
    // resident returns raw result object (steps+summary)
    return resp;
}
