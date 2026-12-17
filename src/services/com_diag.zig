const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const win = @import("../win.zig");
const Ctx = ctxmod.Ctx;

const HKEY_CLASSES_ROOT: usize = 0x80000000;
const HKEY_LOCAL_MACHINE: usize = 0x80000002;
const KEY_READ: u32 = 0x20019;
const KEY_WOW64_32KEY: u32 = 0x0200;
const KEY_WOW64_64KEY: u32 = 0x0100;
const REG_SZ: u32 = 1;
const REG_EXPAND_SZ: u32 = 2;

extern "advapi32" fn RegOpenKeyExW(hKey: usize, lpSubKey: [*:0]const u16, ulOptions: u32, samDesired: u32, phkResult: *usize) callconv(.winapi) i32;
extern "advapi32" fn RegQueryValueExW(hKey: usize, lpValueName: ?[*:0]const u16, lpReserved: ?*u32, lpType: ?*u32, lpData: ?[*]u8, lpcbData: *u32) callconv(.winapi) i32;
extern "advapi32" fn RegCloseKey(hKey: usize) callconv(.winapi) i32;
extern "shell32" fn IsUserAnAdmin() callconv(.winapi) i32;
extern "kernel32" fn CreateProcessW(lpApplicationName: ?[*:0]const u16, lpCommandLine: [*:0]u16, lpProcessAttributes: ?*anyopaque, lpThreadAttributes: ?*anyopaque, bInheritHandles: i32, dwCreationFlags: u32, lpEnvironment: ?*anyopaque, lpCurrentDirectory: ?[*:0]const u16, lpStartupInfo: *StartupInfoW, lpProcessInformation: *ProcessInformation) callconv(.winapi) i32;
extern "kernel32" fn WaitForSingleObject(hHandle: ?*anyopaque, dwMilliseconds: u32) callconv(.winapi) u32;
extern "kernel32" fn GetExitCodeProcess(hProcess: ?*anyopaque, lpExitCode: *u32) callconv(.winapi) i32;
extern "kernel32" fn CloseHandle(hObject: ?*anyopaque) callconv(.winapi) i32;

const StartupInfoW = extern struct {
    cb: u32,
    lpReserved: ?[*:0]u16,
    lpDesktop: ?[*:0]u16,
    lpTitle: ?[*:0]u16,
    dwX: u32,
    dwY: u32,
    dwXSize: u32,
    dwYSize: u32,
    dwXCountChars: u32,
    dwYCountChars: u32,
    dwFillAttribute: u32,
    dwFlags: u32,
    wShowWindow: u16,
    cbReserved2: u16,
    lpReserved2: ?*u8,
    hStdInput: ?*anyopaque,
    hStdOutput: ?*anyopaque,
    hStdError: ?*anyopaque,
};

const ProcessInformation = extern struct {
    hProcess: ?*anyopaque,
    hThread: ?*anyopaque,
    dwProcessId: u32,
    dwThreadId: u32,
};

fn readRegDefault(a: std.mem.Allocator, key_path: []const u8, sam_flags: u32) ?[]const u8 {
    const wpath = win.toWideZ(a, key_path) catch return null;
    var hkey: usize = 0;
    const rc = RegOpenKeyExW(HKEY_CLASSES_ROOT, wpath.ptr, 0, KEY_READ | sam_flags, &hkey);
    if (rc != 0) return null;
    defer _ = RegCloseKey(hkey);
    var size: u32 = 0;
    var typ: u32 = 0;
    if (RegQueryValueExW(hkey, null, null, &typ, null, &size) != 0) return null;
    if (size == 0) return null;
    const buf = a.alloc(u8, size + 2) catch return null;
    var sz2 = size;
    if (RegQueryValueExW(hkey, null, null, &typ, buf.ptr, &sz2) != 0) return null;
    const wslice: []const u16 = @as([*]const u16, @ptrCast(@alignCast(buf.ptr)))[0 .. sz2 / 2];
    var end = wslice.len;
    while (end > 0 and wslice[end - 1] == 0) end -= 1;
    return win.wideToUtf8(a, wslice[0..end]) catch null;
}

fn readRegMachine(a: std.mem.Allocator, key_path: []const u8, sam_flags: u32) ?[]const u8 {
    const wpath = win.toWideZ(a, key_path) catch return null;
    var hkey: usize = 0;
    const rc = RegOpenKeyExW(HKEY_LOCAL_MACHINE, wpath.ptr, 0, KEY_READ | sam_flags, &hkey);
    if (rc != 0) return null;
    defer _ = RegCloseKey(hkey);
    var size: u32 = 0;
    var typ: u32 = 0;
    if (RegQueryValueExW(hkey, null, null, &typ, null, &size) != 0) return null;
    if (size == 0) return null;
    const buf = a.alloc(u8, size + 2) catch return null;
    var sz2 = size;
    if (RegQueryValueExW(hkey, null, null, &typ, buf.ptr, &sz2) != 0) return null;
    const wslice: []const u16 = @as([*]const u16, @ptrCast(@alignCast(buf.ptr)))[0 .. sz2 / 2];
    var end = wslice.len;
    while (end > 0 and wslice[end - 1] == 0) end -= 1;
    return win.wideToUtf8(a, wslice[0..end]) catch null;
}

pub const RegInfo = struct {
    prog_id: []const u8,
    clsid: ?[]const u8 = null,
    local_server32: ?[]const u8 = null,
    local_server_exists: bool = false,
    registry_view: []const u8 = "native",
    error_text: []const u8 = "",
};

pub fn checkProgidRegistry(a: std.mem.Allocator, prog_id: []const u8) []RegInfo {
    var list: std.ArrayList(RegInfo) = .empty;
    const views = [_]struct { name: []const u8, sam: u32, path: []const u8 }{
        .{ .name = "native", .sam = 0, .path = prog_id },
        .{ .name = "32bit", .sam = KEY_WOW64_32KEY, .path = "" },
        .{ .name = "64bit", .sam = KEY_WOW64_64KEY, .path = prog_id },
    };
    for (views) |v| {
        if (std.mem.eql(u8, v.name, "64bit")) continue;
        const full_path = if (std.mem.eql(u8, v.name, "32bit"))
            std.fmt.allocPrint(a, "WOW6432Node\\{s}\\CLSID", .{prog_id}) catch continue
        else
            std.fmt.allocPrint(a, "{s}\\CLSID", .{prog_id}) catch continue;
        const clsid = readRegDefault(a, full_path, v.sam) orelse {
            list.append(a, .{ .prog_id = prog_id, .registry_view = v.name, .error_text = std.fmt.allocPrint(a, "注册表键不存在: HKCR\\{s}\\CLSID", .{v.path}) catch "" }) catch {};
            continue;
        };
        const ls_path = std.fmt.allocPrint(a, "CLSID\\{s}\\LocalServer32", .{clsid}) catch continue;
        const ls = readRegDefault(a, ls_path, v.sam) orelse readRegDefault(a, std.fmt.allocPrint(a, "WOW6432Node\\CLSID\\{s}\\LocalServer32", .{clsid}) catch "", v.sam);
        var exists = false;
        var err: []const u8 = "";
        if (ls) |lsv| {
            exists = exePathExists(a, lsv);
            if (!exists) err = "LocalServer32 指向的路径不存在";
        } else {
            err = std.fmt.allocPrint(a, "CLSID {s} 缺少 LocalServer32 键", .{clsid}) catch "";
        }
        list.append(a, .{ .prog_id = prog_id, .clsid = clsid, .local_server32 = ls, .local_server_exists = exists, .registry_view = v.name, .error_text = err }) catch {};
    }
    if (list.items.len == 0) {
        list.append(a, .{ .prog_id = prog_id, .error_text = "所有注册表视图均未找到此 ProgID" }) catch {};
    }
    return list.items;
}

fn exePathExists(a: std.mem.Allocator, path: []const u8) bool {
    const p = commonTrim(path);
    var exe = p;
    if (p.len > 0 and p[0] == '"') {
        if (std.mem.indexOfScalarPos(u8, p, 1, '"')) |end| exe = p[1..end] else exe = p[1..];
    } else if (std.mem.indexOfScalar(u8, p, ' ')) |space| {
        exe = p[0..space];
    }
    return win.isFile(a, exe);
}

fn commonTrim(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

pub fn detectInstallPath(a: std.mem.Allocator, app_type: []const u8) ?[]const u8 {
    const exe_name = if (std.mem.eql(u8, app_type, "calc")) "et.exe" else if (std.mem.eql(u8, app_type, "impress")) "wpp.exe" else "wps.exe";
    const reg_keys = [_][]const u8{
        "SOFTWARE\\Kingsoft\\WPS Office",
        "SOFTWARE\\WOW6432Node\\Kingsoft\\WPS Office",
        "SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\App Paths\\wps.exe",
    };
    for (reg_keys) |rk| {
        const sams = [_]u32{ 0, KEY_WOW64_32KEY };
        for (sams) |sam| {
            if (readRegMachine(a, rk, sam)) |install_path| {
                const trimmed = std.mem.trimEnd(u8, install_path, "\\/");
                const cand = std.fmt.allocPrint(a, "{s}\\{s}", .{ trimmed, exe_name }) catch continue;
                if (win.isFile(a, cand)) return cand;
            }
        }
    }
    // common dirs search
    const bases = [_][]const u8{ win.getEnv(a, "PROGRAMFILES") orelse "C:\\Program Files", win.getEnv(a, "PROGRAMFILES(X86)") orelse "C:\\Program Files (x86)" };
    for (bases) |base| {
        const wps_dir = std.fmt.allocPrint(a, "{s}\\Kingsoft\\WPS Office", .{base}) catch continue;
        if (findFileRecursive(a, wps_dir, exe_name, 4)) |found| return found;
    }
    // PATH
    const path_env = win.getEnv(a, "PATH") orelse return null;
    var it = std.mem.splitScalar(u8, path_env, ';');
    while (it.next()) |dir| {
        if (dir.len == 0) continue;
        const cand = std.fmt.allocPrint(a, "{s}\\{s}", .{ std.mem.trimEnd(u8, dir, "\\/"), exe_name }) catch continue;
        if (win.isFile(a, cand)) return cand;
    }
    return null;
}

pub fn findFileRecursive(a: std.mem.Allocator, dir_path: []const u8, exe_name: []const u8, depth: u32) ?[]const u8 {
    if (depth == 0) return null;
    if (!win.isDir(a, dir_path)) return null;
    var dir = std.Io.Dir.cwd().openDir(gIo(), dir_path, .{ .iterate = true }) catch return null;
    defer dir.close(gIo());
    var it = dir.iterate();
    var subdirs: std.ArrayList([]const u8) = .empty;
    while (it.next(gIo()) catch null) |entry| {
        if (entry.kind == .sym_link) continue;
        if (entry.kind == .file) {
            if (std.ascii.eqlIgnoreCase(entry.name, exe_name)) return std.fmt.allocPrint(a, "{s}\\{s}", .{ dir_path, entry.name }) catch null;
        } else if (entry.kind == .directory) {
            const sub = std.fmt.allocPrint(a, "{s}\\{s}", .{ dir_path, entry.name }) catch continue;
            subdirs.append(a, sub) catch {};
        }
    }
    for (subdirs.items) |sub| {
        if (findFileRecursive(a, sub, exe_name, depth - 1)) |found| return found;
    }
    return null;
}

var g_io_global: ?std.Io = null;
fn gIo() std.Io {
    return g_io_global.?;
}
pub fn setIo(io: std.Io) void {
    g_io_global = io;
}

pub fn detectBitness(a: std.mem.Allocator, exe_path: ?[]const u8) ?i64 {
    const p = exe_path orelse return null;
    if (!win.isFile(a, p)) return null;
    const lower = std.ascii.allocLowerString(a, p) catch p;
    if (std.mem.indexOf(u8, lower, "program files (x86)") != null) return 32;
    if (std.mem.indexOf(u8, lower, "program files") != null) return 64;
    const data = win.readFileAlloc(a, gIo(), p, 4 * 1024 * 1024) catch return null;
    if (data.len < 0x40) return null;
    const pe_off = std.mem.readInt(u32, data[0x3C..0x40], .little);
    if (pe_off + 24 > data.len) return null;
    if (!std.mem.eql(u8, data[pe_off .. pe_off + 4], "PE\x00\x00")) return null;
    const machine = std.mem.readInt(u16, data[pe_off + 4 .. pe_off + 6][0..2], .little);
    if (machine == 0x8664 or machine == 0xAA64) return 64;
    if (machine == 0x014C) return 32;
    return null;
}

pub fn findKsomgr(a: std.mem.Allocator) ?[]const u8 {
    const known = [_][]const u8{
        "C:\\Program Files\\Kingsoft\\WPS Office\\ksomgr.exe",
        "C:\\Program Files (x86)\\Kingsoft\\WPS Office\\ksomgr.exe",
    };
    for (known) |p| if (win.isFile(a, p)) return p;
    const types = [_][]const u8{ "writer", "calc", "impress" };
    for (types) |t| {
        if (detectInstallPath(a, t)) |wps_path| {
            if (std.fs.path.dirname(wps_path)) |dir| {
                for ([_][]const u8{ "ksomgr.exe", "ksomisc.exe", "ksolaunch.exe" }) |name| {
                    const cand = std.fmt.allocPrint(a, "{s}\\{s}", .{ dir, name }) catch continue;
                    if (win.isFile(a, cand)) return cand;
                    if (std.fs.path.dirname(dir)) |parent| {
                        const pcand = std.fmt.allocPrint(a, "{s}\\{s}", .{ parent, name }) catch continue;
                        if (win.isFile(a, pcand)) return pcand;
                    }
                }
            }
        }
    }
    return null;
}

pub fn isAdmin() bool {
    return IsUserAnAdmin() != 0;
}

pub const VersionInfo = struct {
    writer: []const u8,
    calc: []const u8,
    impress: []const u8,
};

const candidates = [_]struct { name: []const u8, list: []const []const u8 }{
    .{ .name = "Writer", .list = &[_][]const u8{ "KWPS.Application", "WPS.Application", "Kingsoft.WPS.Application" } },
    .{ .name = "Calc", .list = &[_][]const u8{ "KET.Application", "ET.Application", "Kingsoft.ET.Application" } },
    .{ .name = "Impress", .list = &[_][]const u8{ "KWPP.Application", "WPP.Application", "Kingsoft.WPP.Application" } },
};

pub fn detectVersions(c: *Ctx) VersionInfo {
    var results: [3][]const u8 = .{ "未检测到（COM 错误）", "未检测到（COM 错误）", "未检测到（COM 错误）" };
    for (candidates, 0..) |app, idx| {
        var found = false;
        for (app.list) |prog| {
            const obj = com.createApp(c.a, prog) catch continue;
            if (obj.get("Version")) |vv| {
                const ver = com.valueAsString(c.a, vv) catch "已连接但无法读取版本号";
                results[idx] = if (!std.mem.eql(u8, prog, app.list[0]))
                    std.fmt.allocPrint(c.a, "{s} (使用 {s})", .{ ver, prog }) catch ver
                else
                    ver;
                found = true;
            } else |_| {
                results[idx] = "已连接但无法读取版本号";
                found = true;
            }
            _ = obj.call("Quit", &.{}) catch {};
            obj.release();
            if (found) break;
        }
    }
    return .{ .writer = results[0], .calc = results[1], .impress = results[2] };
}

pub fn runKsomgr(a: std.mem.Allocator, ksomgr_path: []const u8) struct { ok: bool, output: []const u8 } {
    const cmdline = std.fmt.allocPrint(a, "\"{s}\" -regserver", .{ksomgr_path}) catch return .{ .ok = false, .output = "内存分配失败" };
    const wcmd = win.toWideZ(a, cmdline) catch return .{ .ok = false, .output = "命令编码失败" };
    var si = StartupInfoW{
        .cb = @sizeOf(StartupInfoW),
        .lpReserved = null,
        .lpDesktop = null,
        .lpTitle = null,
        .dwX = 0,
        .dwY = 0,
        .dwXSize = 0,
        .dwYSize = 0,
        .dwXCountChars = 0,
        .dwYCountChars = 0,
        .dwFillAttribute = 0,
        .dwFlags = 0,
        .wShowWindow = 0,
        .cbReserved2 = 0,
        .lpReserved2 = null,
        .hStdInput = null,
        .hStdOutput = null,
        .hStdError = null,
    };
    var pi: ProcessInformation = undefined;
    const created = CreateProcessW(null, wcmd.ptr, null, null, 0, 0x08000000, null, null, &si, &pi);
    if (created == 0) return .{ .ok = false, .output = "启动失败" };
    defer {
        _ = CloseHandle(pi.hThread);
        _ = CloseHandle(pi.hProcess);
    }
    _ = WaitForSingleObject(pi.hProcess, 30000);
    var code: u32 = 0;
    _ = GetExitCodeProcess(pi.hProcess, &code);
    if (code == 0) return .{ .ok = true, .output = "注册成功" };
    return .{ .ok = false, .output = std.fmt.allocPrint(a, "返回码 {d}", .{code}) catch "执行失败" };
}

pub fn probeProgids(c: *Ctx, app_type: []const u8) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    for (candidates) |app| {
        if (!std.ascii.eqlIgnoreCase(app.name, app_type) and !std.ascii.eqlIgnoreCase(if (std.mem.eql(u8, app_type, "writer")) "Writer" else if (std.mem.eql(u8, app_type, "calc")) "Calc" else "Impress", app.name)) continue;
        for (app.list) |prog| {
            const obj = com.createApp(c.a, prog) catch continue;
            if (obj.get("Version")) |_| try list.append(c.a, prog) else |_| {}
            _ = obj.call("Quit", &.{}) catch {};
            obj.release();
        }
    }
    return list.items;
}
