const std = @import("std");
const ctxmod = @import("ctx.zig");
const com = @import("com.zig");
const J = @import("json.zig");
const win = @import("win.zig");
const http = @import("http.zig");
const pathmod = @import("path.zig");
const common = @import("services/common.zig");
const writer = @import("services/writer.zig");
const calc = @import("services/calc.zig");
const template = @import("services/template.zig");
const batch_svc = @import("services/batch.zig");
const resident_client = @import("resident_client.zig");
const Ctx = ctxmod.Ctx;

extern "advapi32" fn SystemFunction036(pbBuffer: *anyopaque, len: u32) callconv(.winapi) u8;

const SessionEntry = struct {
    id: []const u8,
    app_type: []const u8,
    session: common.Session,
};

pub const Daemon = struct {
    c: *Ctx,
    port: u16,
    host: []const u8,
    token: []const u8 = "",
    listener: http.SOCKET = 0,
    running: bool = true,
    entries: std.ArrayList(SessionEntry) = .empty,

    fn genHex(a: std.mem.Allocator, nbytes: usize) ![]const u8 {
        const bytes = try a.alloc(u8, nbytes);
        if (SystemFunction036(@ptrCast(bytes.ptr), @intCast(nbytes)) == 0) {
            for (bytes, 0..) |*b, idx| b.* = @truncate(idx * 37 + 11);
        }
        const hexchars = "0123456789abcdef";
        const out = try a.alloc(u8, nbytes * 2);
        for (bytes, 0..) |b, i| {
            out[i * 2] = hexchars[b >> 4];
            out[i * 2 + 1] = hexchars[b & 0xF];
        }
        return out;
    }

    pub fn start(self: *Daemon) !void {
        self.listener = http.createListener(self.host, self.port) catch {
            return self.c.fail("SessionError", 11, "", "无法监听 {s}:{d}", .{ self.host, self.port });
        };
        defer http.closeSock(self.listener);
        self.token = try genHex(self.c.a, 32);
        const token_file = resident_client.tokenFilePath(self.c.a);
        win.writeFileData(self.c.io, token_file, self.token) catch {};
        self.c.outf("\n  驻留服务已启动 (端口 {d})，Token 已保存到 {s}\n\n", .{ self.port, token_file });
        defer self.cleanup(token_file);
        while (self.running) {
            const conn = http.acceptConn(self.listener) orelse continue;
            self.handleConn(conn);
            http.closeSock(conn);
        }
    }

    fn cleanup(self: *Daemon, token_file: []const u8) void {
        for (self.entries.items) |*e| common.stop(self.c, &e.session);
        self.entries.clearRetainingCapacity();
        std.Io.Dir.cwd().deleteFile(self.c.io, token_file) catch {};
    }

    fn sendResponse(self: *Daemon, sock: http.SOCKET, status: i32, value: J.Value) void {
        const body = J.stringify(self.c.a, value, true) catch "{}";
        const reason = if (status == 200) "OK" else if (status == 400) "Bad Request" else if (status == 401) "Unauthorized" else if (status == 404) "Not Found" else "Internal Server Error";
        const head = std.fmt.allocPrint(self.c.a, "HTTP/1.1 {d} {s}\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n", .{ status, reason, body.len }) catch return;
        http.sockSendAll(sock, head);
        http.sockSendAll(sock, body);
    }

    fn sendError(self: *Daemon, sock: http.SOCKET, status: i32, message: []const u8) void {
        const o = J.newObj(self.c.a) catch return;
        o.put(self.c.a, "success", .{ .bool = false }) catch {};
        o.put(self.c.a, "error", .{ .string = message }) catch {};
        self.sendResponse(sock, status, o);
    }

    fn handleConn(self: *Daemon, sock: http.SOCKET) void {
        const c = self.c;
        var raw: std.ArrayList(u8) = .empty;
        var buf: [8192]u8 = undefined;
        var header_end: ?usize = null;
        var content_length: usize = 0;
        while (true) {
            const n = http.sockRecv(sock, &buf);
            if (n <= 0) break;
            raw.appendSlice(c.a, buf[0..@intCast(n)]) catch break;
            if (header_end == null) {
                if (std.mem.indexOf(u8, raw.items, "\r\n\r\n")) |idx| {
                    header_end = idx + 4;
                    const head = raw.items[0..idx];
                    if (headerValue(head, "content-length")) |clv| {
                        content_length = std.fmt.parseInt(usize, std.mem.trim(u8, clv, " \t"), 10) catch 0;
                    }
                }
            }
            if (header_end) |he| {
                if (raw.items.len >= he + content_length) break;
            }
            if (raw.items.len > 12 * 1024 * 1024) break;
        }
        const he = header_end orelse return;
        if (content_length > 10 * 1024 * 1024) {
            self.sendError(sock, 400, "请求体过大（上限 10485760 bytes）");
            return;
        }
        const head = raw.items[0..he];
        const body_bytes = if (raw.items.len >= he) raw.items[he..@min(raw.items.len, he + content_length)] else "";
        // parse request line
        const line_end = std.mem.indexOf(u8, head, "\r\n") orelse return;
        const req_line = head[0..line_end];
        var parts = std.mem.splitScalar(u8, req_line, ' ');
        const method = parts.next() orelse return;
        const path_full = parts.next() orelse return;
        const path = if (std.mem.indexOfScalar(u8, path_full, '?')) |qi| path_full[0..qi] else path_full;

        // auth
        if (self.token.len > 0) {
            const expected = std.fmt.allocPrint(c.a, "Bearer {s}", .{self.token}) catch return;
            const actual = headerValue(head, "authorization") orelse "";
            if (!std.mem.eql(u8, actual, expected)) {
                self.sendError(sock, 401, "未授权：缺少或无效的 Authorization Token");
                return;
            }
        }

        var body = J.Value{ .object = undefined };
        if (body_bytes.len > 0) {
            body = J.parse(c.a, body_bytes) catch {
                self.sendError(sock, 400, "无效的 JSON 请求体");
                return;
            };
        } else {
            body = J.newObj(c.a) catch return;
        }

        if (std.mem.eql(u8, method, "GET")) {
            if (std.mem.eql(u8, path, "/sessions")) {
                const arr = c.a.alloc(J.Value, self.entries.items.len) catch return;
                for (self.entries.items, 0..) |e, i| {
                    const so = J.newObj(c.a) catch return;
                    so.put(c.a, "session_id", .{ .string = e.id }) catch {};
                    so.put(c.a, "app_type", .{ .string = e.app_type }) catch {};
                    arr[i] = so;
                }
                self.sendResponse(sock, 200, .{ .array = arr });
            } else if (std.mem.eql(u8, path, "/status")) {
                const o = J.newObj(c.a) catch return;
                o.put(c.a, "status", .{ .string = "running" }) catch {};
                o.put(c.a, "port", .{ .int = self.port }) catch {};
                self.sendResponse(sock, 200, o);
            } else {
                self.sendError(sock, 404, std.fmt.allocPrint(c.a, "未知端点: GET {s}", .{path}) catch "未知端点");
            }
            return;
        }
        if (!std.mem.eql(u8, method, "POST")) {
            self.sendError(sock, 404, "不支持的 HTTP 方法");
            return;
        }
        const handled = self.routePost(path, body);
        if (handled) |result| {
            self.sendResponse(sock, 200, result);
        } else |e| {
            if (e == error.Cli) {
                const status: i32 = if (c.err_code == 50 or c.err_code == 21 or c.err_code == 40) 400 else 500;
                self.sendError(sock, status, if (c.err_msg.len > 0) c.err_msg else "请求失败");
                c.err_type = "";
                c.err_msg = "";
                c.err_code = 1;
                c.err_suggestion = "";
            } else if (e == error.ComFailed) {
                self.sendError(sock, 500, std.fmt.allocPrint(c.a, "ComCallError: {s}", .{com.lastError()}) catch "ComCallError");
            } else {
                self.sendError(sock, 500, std.fmt.allocPrint(c.a, "{s}: {s}", .{ @errorName(e), @errorName(e) }) catch "内部错误");
            }
        }
    }

    fn findSession(self: *Daemon, sid: []const u8) ?*SessionEntry {
        for (self.entries.items) |*e| {
            if (std.mem.eql(u8, e.id, sid)) return e;
        }
        return null;
    }

    fn routePost(self: *Daemon, path: []const u8, body: J.Value) !J.Value {
        const c = self.c;
        if (std.mem.eql(u8, path, "/open")) {
            const app_type = body.getStr("type") orelse "writer";
            if (!std.mem.eql(u8, app_type, "writer") and !std.mem.eql(u8, app_type, "calc") and !std.mem.eql(u8, app_type, "impress")) {
                return c.fail("ValueError", 50, "", "不支持的应用类型: {s}，可选: writer/calc/impress", .{app_type});
            }
            const path_in = body.getStr("path") orelse return c.fail("ValueError", 50, "", "缺少 path", .{});
            const abs = try pathmod.ensureInput(c, path_in, null);
            const sess = if (std.mem.eql(u8, app_type, "writer")) try writer.openSession(c, abs, false) else if (std.mem.eql(u8, app_type, "calc")) try calc.openSession(c, abs, false) else try @import("services/impress.zig").openSession(c, abs, false);
            const sid = try genHex(c.a, 6);
            const id = try std.fmt.allocPrint(c.a, "s{s}", .{sid});
            try self.entries.append(c.a, .{ .id = id, .app_type = app_type, .session = sess });
            const o = try J.newObj(c.a);
            try o.put(c.a, "session_id", .{ .string = id });
            try o.put(c.a, "app_type", .{ .string = app_type });
            try o.put(c.a, "path", .{ .string = abs });
            return o;
        }
        if (std.mem.eql(u8, path, "/close")) {
            const sid = body.getStr("session_id") orelse return c.fail("ValueError", 50, "", "缺少 session_id", .{});
            for (self.entries.items, 0..) |*e, idx| {
                if (std.mem.eql(u8, e.id, sid)) {
                    common.stop(c, &e.session);
                    _ = self.entries.orderedRemove(idx);
                    const o = try J.newObj(c.a);
                    try o.put(c.a, "session_id", .{ .string = sid });
                    try o.put(c.a, "closed", .{ .bool = true });
                    return o;
                }
            }
            const o = try J.newObj(c.a);
            try o.put(c.a, "session_id", .{ .string = sid });
            try o.put(c.a, "closed", .{ .bool = false });
            try o.put(c.a, "reason", .{ .string = "会话不存在" });
            return o;
        }
        if (std.mem.eql(u8, path, "/shutdown")) {
            self.running = false;
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "shutting_down" });
            return o;
        }
        if (std.mem.eql(u8, path, "/batch")) {
            const commands = body.get("commands") orelse return c.fail("ValueError", 50, "", "缺少 commands", .{});
            const stop = body.getBool("stop_on_error") orelse false;
            return batch_svc.execute(c, commands, stop);
        }
        const sid = body.getStr("session_id") orelse return c.fail("ValueError", 50, "", "缺少 session_id", .{});
        if (sid.len == 0) return c.fail("ValueError", 50, "", "缺少 session_id", .{});
        const entry = self.findSession(sid) orelse return c.fail("ValueError", 50, "", "会话不存在: {s}", .{sid});
        const app = entry.session.app;
        if (std.mem.eql(u8, path, "/batch")) {
            const commands = body.get("commands") orelse return c.fail("ValueError", 50, "", "缺少 commands", .{});
            const stop = body.getBool("stop_on_error") orelse false;
            return batch_svc.execute(c, commands, stop);
        }
        // Writer endpoints
        if (std.mem.eql(u8, path, "/writer/info") or std.mem.eql(u8, path, "/writer/count")) {
            return writer.textCount(c, app);
        }
        if (std.mem.eql(u8, path, "/writer/text-get")) {
            const start_pos = body.getInt("start") orelse 0;
            const end_pos = body.getInt("end") orelse -1;
            const o = try J.newObj(c.a);
            try o.put(c.a, "text", .{ .string = try writer.textGet(c, app, start_pos, end_pos) });
            return o;
        }
        if (std.mem.eql(u8, path, "/writer/replace")) {
            const old = body.getStr("old") orelse return c.fail("ValueError", 50, "", "缺少 old", .{});
            const new = body.getStr("new") orelse return c.fail("ValueError", 50, "", "缺少 new", .{});
            const wildcard = body.getBool("wildcard") orelse false;
            const case = body.getBool("case") orelse false;
            const count = try writer.textReplace(c, app, old, new, wildcard, case);
            const o = try J.newObj(c.a);
            try o.put(c.a, "replaced", .{ .int = count });
            return o;
        }
        if (std.mem.eql(u8, path, "/writer/template-fill")) {
            const data = body.get("data") orelse return c.fail("ValueError", 50, "", "缺少 data", .{});
            return template.fill(c, app, data);
        }
        if (std.mem.eql(u8, path, "/writer/table-get")) {
            const idx = body.getInt("index") orelse 1;
            const o = try J.newObj(c.a);
            try o.put(c.a, "data", try writer.tableGet(c, app, idx));
            return o;
        }
        if (std.mem.eql(u8, path, "/writer/table-insert")) {
            const rows = body.getInt("rows") orelse return c.fail("ValueError", 50, "", "缺少 rows", .{});
            const cols = body.getInt("cols") orelse return c.fail("ValueError", 50, "", "缺少 cols", .{});
            const o = try J.newObj(c.a);
            try o.put(c.a, "table_index", .{ .int = try writer.tableInsert(c, app, rows, cols, body.get("data")) });
            return o;
        }
        if (std.mem.eql(u8, path, "/writer/save")) {
            const out = body.getStr("output");
            const saved = try writer.saveDoc(c, app, out);
            const o = try J.newObj(c.a);
            try o.put(c.a, "path", .{ .string = saved });
            return o;
        }
        // Calc endpoints
        if (std.mem.eql(u8, path, "/calc/info")) {
            const p = body.getStr("path") orelse return c.fail("ValueError", 50, "", "缺少 path", .{});
            return calc.info(c, p);
        }
        if (std.mem.eql(u8, path, "/calc/cell-get")) {
            const ref = body.getStr("ref") orelse return c.fail("ValueError", 50, "", "缺少 ref", .{});
            const val = try calc.cellGet(c, app, ref, body.getStr("sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "value", val);
            return o;
        }
        if (std.mem.eql(u8, path, "/calc/cell-set")) {
            const ref = body.getStr("ref") orelse return c.fail("ValueError", 50, "", "缺少 ref", .{});
            const val = body.get("value") orelse return c.fail("ValueError", 50, "", "缺少 value", .{});
            try calc.cellSet(c, app, ref, val, body.getStr("sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (std.mem.eql(u8, path, "/calc/cell-formula")) {
            const ref = body.getStr("ref") orelse return c.fail("ValueError", 50, "", "缺少 ref", .{});
            const formula = body.getStr("formula") orelse return c.fail("ValueError", 50, "", "缺少 formula", .{});
            try calc.cellFormula(c, app, ref, formula, body.getStr("sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (std.mem.eql(u8, path, "/calc/range-get")) {
            const ref = body.getStr("ref") orelse return c.fail("ValueError", 50, "", "缺少 ref", .{});
            const data = try calc.rangeGet(c, app, ref, body.getStr("sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "data", data);
            return o;
        }
        if (std.mem.eql(u8, path, "/calc/range-set")) {
            const ref = body.getStr("ref") orelse return c.fail("ValueError", 50, "", "缺少 ref", .{});
            const data = body.get("data") orelse return c.fail("ValueError", 50, "", "缺少 data", .{});
            try calc.rangeSet(c, app, ref, data, body.getStr("sheet"));
            const o = try J.newObj(c.a);
            try o.put(c.a, "status", .{ .string = "ok" });
            return o;
        }
        if (std.mem.eql(u8, path, "/calc/sheet-list")) {
            const o = try J.newObj(c.a);
            try o.put(c.a, "sheets", try calc.sheetList(c, app));
            return o;
        }
        if (std.mem.eql(u8, path, "/calc/sheet-add")) {
            const o = try J.newObj(c.a);
            try o.put(c.a, "name", .{ .string = try calc.sheetAdd(c, app, body.getStr("name")) });
            return o;
        }
        if (std.mem.eql(u8, path, "/calc/save")) {
            const out = body.getStr("output");
            const saved = try calc.saveWorkbook(c, app, out);
            const o = try J.newObj(c.a);
            try o.put(c.a, "path", .{ .string = saved });
            return o;
        }
        return c.fail("ValueError", 50, "", "未知端点: POST {s}", .{path});
    }
};

fn headerValue(head: []const u8, name: []const u8) ?[]const u8 {
    var lines = std.mem.splitSequence(u8, head, "\r\n");
    _ = lines.next(); // request line
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const hname = std.mem.trim(u8, line[0..colon], " \t");
        if (std.ascii.eqlIgnoreCase(hname, name)) {
            return std.mem.trim(u8, line[colon + 1 ..], " \t");
        }
    }
    return null;
}
