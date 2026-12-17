const std = @import("std");

pub const WCHAR = u16;
const INVALID_FILE_ATTRIBUTES: u32 = 0xFFFFFFFF;
pub const FILE_ATTRIBUTE_DIRECTORY: u32 = 0x10;
pub const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;

extern "kernel32" fn GetFullPathNameW(lpFileName: [*:0]const u16, nBufferLength: u32, lpBuffer: ?[*]u16, lpFilePart: ?*?[*]u16) callconv(.winapi) u32;
extern "kernel32" fn GetFileAttributesW(lpFileName: [*:0]const u16) callconv(.winapi) u32;
extern "kernel32" fn GetEnvironmentVariableW(lpName: [*:0]const u16, lpBuffer: ?[*]u16, nSize: u32) callconv(.winapi) u32;
extern "kernel32" fn SetConsoleOutputCP(wCodePageID: u32) callconv(.winapi) i32;
extern "kernel32" fn SetConsoleCP(wCodePageID: u32) callconv(.winapi) i32;
extern "kernel32" fn GetTempPathW(nBufferLength: u32, lpBuffer: [*]u16) callconv(.winapi) u32;
extern "kernel32" fn CreateDirectoryW(lpPathName: [*:0]const u16, lpSecurityAttributes: ?*anyopaque) callconv(.winapi) i32;

pub fn initConsole() void {
    _ = SetConsoleOutputCP(65001);
    _ = SetConsoleCP(65001);
}

pub fn toWideZ(a: std.mem.Allocator, s: []const u8) ![:0]u16 {
    return std.unicode.utf8ToUtf16LeAllocZ(a, s) catch return error.OutOfMemory;
}

pub fn wideToUtf8(a: std.mem.Allocator, w: []const u16) ![]const u8 {
    return std.unicode.utf16LeToUtf8Alloc(a, w) catch return error.OutOfMemory;
}

pub fn getFullPath(a: std.mem.Allocator, path: []const u8) ![]const u8 {
    const w = try toWideZ(a, path);
    const need = GetFullPathNameW(w.ptr, 0, null, null);
    if (need == 0) return error.PathError;
    const buf = try a.alloc(u16, need + 1);
    const written = GetFullPathNameW(w.ptr, @intCast(buf.len), buf.ptr, null);
    if (written == 0 or written >= buf.len) return error.PathError;
    return wideToUtf8(a, buf[0..written]);
}

pub fn attributes(a: std.mem.Allocator, path: []const u8) !u32 {
    const w = try toWideZ(a, path);
    return GetFileAttributesW(w.ptr);
}

pub fn exists(a: std.mem.Allocator, path: []const u8) bool {
    const attr = attributes(a, path) catch return false;
    return attr != INVALID_FILE_ATTRIBUTES;
}

pub fn isFile(a: std.mem.Allocator, path: []const u8) bool {
    const attr = attributes(a, path) catch return false;
    return attr != INVALID_FILE_ATTRIBUTES and (attr & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

pub fn isDir(a: std.mem.Allocator, path: []const u8) bool {
    const attr = attributes(a, path) catch return false;
    return attr != INVALID_FILE_ATTRIBUTES and (attr & FILE_ATTRIBUTE_DIRECTORY) != 0;
}

pub fn isSymlink(a: std.mem.Allocator, path: []const u8) bool {
    const attr = attributes(a, path) catch return false;
    if (attr == INVALID_FILE_ATTRIBUTES) return false;
    // Treat only reparse points that are symlinks; junctions also flagged, acceptable for safety
    return (attr & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
}

pub fn getEnv(a: std.mem.Allocator, name: []const u8) ?[]const u8 {
    const w = toWideZ(a, name) catch return null;
    const need = GetEnvironmentVariableW(w.ptr, null, 0);
    if (need == 0) return null;
    const buf = a.alloc(u16, need) catch return null;
    const written = GetEnvironmentVariableW(w.ptr, buf.ptr, need);
    if (written == 0) return null;
    return wideToUtf8(a, buf[0..written]) catch null;
}

pub fn getTempDir(a: std.mem.Allocator) []const u8 {
    var buf: [1024]u16 = undefined;
    const n = GetTempPathW(buf.len, &buf);
    if (n > 0 and n < buf.len) {
        if (wideToUtf8(a, buf[0..n])) |s| {
            if (s.len > 0 and (s[s.len - 1] == '\\' or s[s.len - 1] == '/')) return s[0 .. s.len - 1];
            return s;
        } else |_| {}
    }
    return getEnv(a, "TEMP") orelse "C:\\Windows\\Temp";
}

pub fn getHomeDir(a: std.mem.Allocator) []const u8 {
    return getEnv(a, "USERPROFILE") orelse getEnv(a, "HOME") orelse "~";
}

pub fn makeDirAll(io: std.Io, a: std.mem.Allocator, path: []const u8) void {
    _ = a;
    if (path.len == 0) return;
    std.Io.Dir.cwd().createDirPath(io, path) catch {};
}

pub fn readFileAlloc(a: std.mem.Allocator, io: std.Io, path: []const u8, max: usize) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(max)) catch |e| switch (e) {
        error.FileNotFound => return error.FileNotFound,
        else => return error.FileReadFailed,
    };
}

pub fn writeFileData(io: std.Io, path: []const u8, data: []const u8) !void {
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data }) catch return error.FileWriteFailed;
}

pub fn readStdinAll(a: std.mem.Allocator, io: std.Io) ![]u8 {
    var list: std.ArrayList(u8) = .empty;
    var buf: [4096]u8 = undefined;
    while (true) {
        const n = std.Io.File.stdin().readStreaming(io, &.{buf[0..]}) catch |e| switch (e) {
            error.EndOfStream => break,
            else => return error.FileReadFailed,
        };
        if (n == 0) break;
        try list.appendSlice(a, buf[0..n]);
    }
    return list.items;
}
