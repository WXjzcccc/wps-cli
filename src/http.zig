const std = @import("std");
const ctxmod = @import("ctx.zig");
const win = @import("win.zig");
const Ctx = ctxmod.Ctx;

pub const SOCKET = usize;
const INVALID_SOCKET: SOCKET = std.math.maxInt(usize);
const AF_INET: i32 = 2;
const SOCK_STREAM: i32 = 1;
const IPPROTO_TCP: i32 = 6;
const SOL_SOCKET: i32 = 0xffff;
const SO_REUSEADDR: i32 = 4;
const SD_BOTH: i32 = 2;

pub const sockaddr_in = extern struct {
    sin_family: u16,
    sin_port: u16,
    sin_addr: u32,
    sin_zero: [8]u8,
};

const WSAData = extern struct {
    wVersion: u16,
    wHighVersion: u16,
    szDescription: [257]u8,
    szSystemStatus: [129]u8,
    iMaxSockets: u16,
    iMaxUdpDg: u16,
    lpVendorInfo: ?[*]u8,
};

extern "ws2_32" fn WSAStartup(wVersionRequested: u16, lpWSAData: *WSAData) callconv(.winapi) i32;
extern "ws2_32" fn WSACleanup() callconv(.winapi) i32;
extern "ws2_32" fn socket(af: i32, typ: i32, protocol: i32) callconv(.winapi) SOCKET;
extern "ws2_32" fn bind(s: SOCKET, name: *const sockaddr_in, namelen: i32) callconv(.winapi) i32;
extern "ws2_32" fn listen(s: SOCKET, backlog: i32) callconv(.winapi) i32;
extern "ws2_32" fn accept(s: SOCKET, addr: ?*sockaddr_in, addrlen: ?*i32) callconv(.winapi) SOCKET;
extern "ws2_32" fn recv(s: SOCKET, buf: [*]u8, len: i32, flags: i32) callconv(.winapi) i32;
extern "ws2_32" fn send(s: SOCKET, buf: [*]const u8, len: i32, flags: i32) callconv(.winapi) i32;
extern "ws2_32" fn closesocket(s: SOCKET) callconv(.winapi) i32;
extern "ws2_32" fn connect(s: SOCKET, name: *const sockaddr_in, namelen: i32) callconv(.winapi) i32;
extern "ws2_32" fn setsockopt(s: SOCKET, level: i32, optname: i32, optval: [*]const u8, optlen: i32) callconv(.winapi) i32;
extern "ws2_32" fn shutdown(s: SOCKET, how: i32) callconv(.winapi) i32;
extern "ws2_32" fn inet_addr(cp: [*:0]const u8) callconv(.winapi) u32;

pub var initialized: bool = false;

pub fn ensureInit() void {
    if (initialized) return;
    var data: WSAData = undefined;
    _ = WSAStartup(0x0202, &data);
    initialized = true;
}

pub fn makeAddr(host: []const u8, port: u16) !sockaddr_in {
    var buf: [256]u8 = undefined;
    const h = if (std.mem.eql(u8, host, "localhost") or host.len == 0) "127.0.0.1" else host;
    if (h.len >= buf.len) return error.InvalidAddress;
    @memcpy(buf[0..h.len], h);
    buf[h.len] = 0;
    const cstr: [*:0]const u8 = @ptrCast(&buf[0]);
    const ip = inet_addr(cstr);
    if (ip == 0xFFFFFFFF) return error.InvalidAddress;
    return .{
        .sin_family = AF_INET,
        .sin_port = @byteSwap(port),
        .sin_addr = ip,
        .sin_zero = .{ 0, 0, 0, 0, 0, 0, 0, 0 },
    };
}

pub fn createListener(host: []const u8, port: u16) !SOCKET {
    ensureInit();
    const addr = try makeAddr(host, port);
    const s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) return error.SocketFailed;
    var yes: i32 = 1;
    _ = setsockopt(s, SOL_SOCKET, SO_REUSEADDR, @ptrCast(&yes), @sizeOf(i32));
    if (bind(s, &addr, @sizeOf(sockaddr_in)) != 0) {
        _ = closesocket(s);
        return error.BindFailed;
    }
    if (listen(s, 16) != 0) {
        _ = closesocket(s);
        return error.ListenFailed;
    }
    return s;
}

pub fn acceptConn(listener: SOCKET) ?SOCKET {
    const c = accept(listener, null, null);
    if (c == INVALID_SOCKET) return null;
    return c;
}

pub fn sockRecv(s: SOCKET, buf: []u8) i32 {
    return recv(s, buf.ptr, @intCast(buf.len), 0);
}

pub fn sockSendAll(s: SOCKET, data: []const u8) void {
    var off: usize = 0;
    while (off < data.len) {
        const n = send(s, data.ptr + off, @intCast(data.len - off), 0);
        if (n <= 0) break;
        off += @intCast(n);
    }
}

pub fn closeSock(s: SOCKET) void {
    _ = closesocket(s);
}

pub fn shutdownSock(s: SOCKET) void {
    _ = shutdown(s, SD_BOTH);
}

pub fn connectRaw(host: []const u8, port: u16) ?SOCKET {
    ensureInit();
    const addr = makeAddr(host, port) catch return null;
    const s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) return null;
    if (connect(s, &addr, @sizeOf(sockaddr_in)) != 0) {
        _ = closesocket(s);
        return null;
    }
    return s;
}

pub const Response = struct {
    status: i32,
    body: []u8,
};

pub fn request(c: *Ctx, host: []const u8, port: u16, method: []const u8, path: []const u8, body: ?[]const u8, auth: ?[]const u8) !Response {
    const s = connectRaw(host, port) orelse return error.ConnectionRefused;
    defer closeSock(s);
    var req_buf: std.ArrayList(u8) = .empty;
    try req_buf.print(c.a, "{s} {s} HTTP/1.1\r\nHost: {s}:{d}\r\nContent-Type: application/json\r\n", .{ method, path, host, port });
    if (auth) |tok| try req_buf.print(c.a, "Authorization: Bearer {s}\r\n", .{tok});
    try req_buf.print(c.a, "Content-Length: {d}\r\nConnection: close\r\n\r\n", .{if (body) |b| b.len else 0});
    if (body) |b| try req_buf.appendSlice(c.a, b);
    sockSendAll(s, req_buf.items);
    var resp: std.ArrayList(u8) = .empty;
    var buf: [8192]u8 = undefined;
    while (true) {
        const n = sockRecv(s, &buf);
        if (n <= 0) break;
        try resp.appendSlice(c.a, buf[0..@intCast(n)]);
    }
    const sep = std.mem.indexOf(u8, resp.items, "\r\n\r\n") orelse return error.BadResponse;
    const head = resp.items[0..sep];
    const body_bytes = resp.items[sep + 4 ..];
    var status: i32 = 0;
    if (std.mem.indexOfScalar(u8, head, ' ')) |sp| {
        const rest = head[sp + 1 ..];
        var i: usize = 0;
        while (i < rest.len and rest[i] >= '0' and rest[i] <= '9') : (i += 1) {}
        status = std.fmt.parseInt(i32, rest[0..i], 10) catch 0;
    }
    return .{ .status = status, .body = body_bytes };
}

pub fn isPortOpen(host: []const u8, port: u16) bool {
    const s = connectRaw(host, port) orelse return false;
    closeSock(s);
    return true;
}
