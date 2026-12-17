const std = @import("std");
const ctxmod = @import("ctx.zig");
const win = @import("win.zig");
const Ctx = ctxmod.Ctx;

pub const MAX_GLOB_RESULTS = 200;
pub const MAX_REPLACE_TEXT_LEN = 1000;

pub const writer_exts = [_][]const u8{ ".doc", ".docx", ".wps", ".rtf", ".txt", ".html", ".htm", ".xml" };
pub const calc_exts = [_][]const u8{ ".xls", ".xlsx", ".xlsm", ".et", ".ett", ".csv", ".tsv" };
pub const impress_exts = [_][]const u8{ ".ppt", ".pptx", ".pps", ".ppsx", ".dps", ".dpt", ".pot", ".potx" };
pub const pdf_exts = [_][]const u8{".pdf"};

pub fn extOf(path: []const u8) []const u8 {
    const base = std.fs.path.basename(path);
    if (std.mem.lastIndexOfScalar(u8, base, '.')) |idx| return base[idx..];
    return "";
}

pub fn hasAllowedExt(path: []const u8, exts: []const []const u8) bool {
    const ext = extOf(path);
    for (exts) |e| if (std.ascii.eqlIgnoreCase(ext, e)) return true;
    return false;
}

pub fn isUnc(path: []const u8) bool {
    return std.mem.startsWith(u8, path, "\\\\") or std.mem.startsWith(u8, path, "//");
}

pub fn validatePath(c: *Ctx, path: []const u8) ![]const u8 {
    if (isUnc(path)) return c.fail("ValidationError", 50, "", "不允许使用 UNC 路径（\\\\server\\share）", .{});
    if (win.isSymlink(c.a, path)) return c.fail("ValidationError", 50, "", "不允许符号链接", .{});
    if (std.mem.indexOfScalar(u8, path, 0) != null) return c.fail("ValidationError", 50, "", "路径包含非法字符", .{});
    return win.getFullPath(c.a, path) catch return c.fail("ValidationError", 50, "", "路径无效: {s}", .{path});
}

pub fn ensureInput(c: *Ctx, path: []const u8, exts: ?[]const []const u8) ![]const u8 {
    const abs = try validatePath(c, path);
    if (!win.exists(c.a, abs)) {
        c.ctxAdd("path", path);
        return c.fail("FileNotFoundErrorCli", 21, "请检查文件路径是否正确", "文件不存在: {s}", .{path});
    }
    if (!win.isFile(c.a, abs)) return c.fail("ValidationError", 50, "", "路径不是文件: {s}", .{path});
    if (exts) |allowed| {
        if (!hasAllowedExt(abs, allowed)) {
            const sorted = try c.a.alloc([]const u8, allowed.len);
            for (allowed, 0..) |item, idx| sorted[idx] = item;
            std.mem.sort([]const u8, sorted, {}, struct {
                fn less(_: void, a1: []const u8, b1: []const u8) bool {
                    return std.mem.lessThan(u8, a1, b1);
                }
            }.less);
            var buf: std.ArrayList(u8) = .empty;
            try buf.appendSlice(c.a, "[");
            for (sorted, 0..) |item, idx| {
                if (idx > 0) try buf.appendSlice(c.a, ", ");
                try buf.print(c.a, "'{s}'", .{item});
            }
            try buf.appendSlice(c.a, "]");
            return c.fail("ValidationError", 50, "", "不支持的文件扩展名 '{s}'，允许: {s}", .{ extOf(abs), buf.items });
        }
    }
    return abs;
}

pub fn ensureOutput(c: *Ctx, path: []const u8) ![]const u8 {
    const abs = try validatePath(c, path);
    if (win.isDir(c.a, abs)) return abs;
    if (std.fs.path.dirname(abs)) |parent| {
        if (parent.len > 0) win.makeDirAll(c.io, c.a, parent);
    }
    return abs;
}

pub fn ensureParentDir(c: *Ctx, path: []const u8) void {
    if (std.fs.path.dirname(path)) |parent| {
        if (parent.len > 0) win.makeDirAll(c.io, c.a, parent);
    }
}

pub fn withSuffix(a: std.mem.Allocator, path: []const u8, new_ext: []const u8) ![]const u8 {
    const base = std.fs.path.basename(path);
    const dir = std.fs.path.dirname(path);
    const stem = if (std.mem.lastIndexOfScalar(u8, base, '.')) |idx| base[0..idx] else base;
    const new_base = try std.fmt.allocPrint(a, "{s}.{s}", .{ stem, new_ext });
    if (dir) |d| return std.fmt.allocPrint(a, "{s}\\{s}", .{ d, new_base });
    return new_base;
}

pub fn sanitizeFilename(c: *Ctx, name: []const u8) ![]const u8 {
    var buf: std.ArrayList(u8) = .empty;
    for (name) |ch| {
        const bad = ch == '<' or ch == '>' or ch == ':' or ch == '"' or ch == '/' or ch == '\\' or ch == '|' or ch == '?' or ch == '*';
        try buf.append(c.a, if (bad) '_' else ch);
    }
    var start: usize = 0;
    var end: usize = buf.items.len;
    while (start < end and (buf.items[start] == '.' or buf.items[start] == ' ')) start += 1;
    while (end > start and (buf.items[end - 1] == '.' or buf.items[end - 1] == ' ')) end -= 1;
    if (start >= end) return c.fail("ValidationError", 50, "", "文件名不能为空", .{});
    return buf.items[start..end];
}

pub fn redact(c: *Ctx, text: []const u8) []const u8 {
    if (text.len == 0) return text;
    var out: std.ArrayList(u8) = .empty;
    const home = win.getHomeDir(c.a);
    var i: usize = 0;
    while (i < text.len) {
        if (home.len > 0 and std.mem.startsWith(u8, text[i..], home)) {
            out.appendSlice(c.a, "~") catch {};
            i += home.len;
            continue;
        }
        // UNC
        if (i + 1 < text.len and ((text[i] == '\\' and text[i + 1] == '\\') or (text[i] == '/' and text[i + 1] == '/'))) {
            out.appendSlice(c.a, "<unc-path>") catch {};
            i += 2;
            while (i < text.len and !isPathStop(text[i])) i += 1;
            continue;
        }
        // drive letter path
        if (i + 2 < text.len and std.ascii.isAlphabetic(text[i]) and text[i + 1] == ':' and (text[i + 2] == '\\' or text[i + 2] == '/')) {
            out.appendSlice(c.a, "<path>") catch {};
            i += 3;
            while (i < text.len and !isPathStop(text[i])) i += 1;
            continue;
        }
        // relative ./ or ../
        if ((text[i] == '.' and i + 1 < text.len and (text[i + 1] == '/' or text[i + 1] == '\\')) or
            (i + 2 < text.len and text[i] == '.' and text[i + 1] == '.' and (text[i + 2] == '/' or text[i + 2] == '\\')))
        {
            const at_boundary = i == 0 or std.mem.indexOfScalar(u8, " \t'\"(", text[i - 1]) != null;
            if (at_boundary) {
                out.appendSlice(c.a, "<rel-path>") catch {};
                while (i < text.len and !isPathStop(text[i])) i += 1;
                continue;
            }
        }
        out.append(c.a, text[i]) catch {};
        i += 1;
    }
    return out.items;
}

fn isPathStop(ch: u8) bool {
    return ch == ' ' or ch == '\t' or ch == '\r' or ch == '\n' or ch == '\'' or ch == '"' or ch == ')' or ch == '(';
}

fn matchSegment(pattern: []const u8, name: []const u8) bool {
    return matchImpl(pattern, 0, name, 0);
}

fn matchImpl(pat: []const u8, pi_in: usize, name: []const u8, ni_in: usize) bool {
    var pi = pi_in;
    var ni = ni_in;
    while (pi < pat.len) {
        const pc = pat[pi];
        if (pc == '*') {
            while (pi < pat.len and pat[pi] == '*') pi += 1;
            if (pi == pat.len) return true;
            var k = ni;
            while (k <= name.len) : (k += 1) {
                if (matchImpl(pat, pi, name, k)) return true;
            }
            return false;
        }
        if (ni >= name.len) return false;
        if (pc == '?') {
            pi += 1;
            ni += 1;
            continue;
        }
        if (pc == '[') {
            var j = pi + 1;
            var negate = false;
            if (j < pat.len and (pat[j] == '!' or pat[j] == '^')) {
                negate = true;
                j += 1;
            }
            var matched = false;
            var first = true;
            while (j < pat.len and (pat[j] != ']' or first)) {
                first = false;
                if (j + 2 < pat.len and pat[j + 1] == '-' and pat[j + 2] != ']') {
                    if (name[ni] >= pat[j] and name[ni] <= pat[j + 2]) matched = true;
                    j += 3;
                } else {
                    if (pat[j] == name[ni]) matched = true;
                    j += 1;
                }
            }
            if (j >= pat.len) return false;
            if (matched == negate) return false;
            pi = j + 1;
            ni += 1;
            continue;
        }
        if (pc != name[ni]) return false;
        pi += 1;
        ni += 1;
    }
    return ni == name.len;
}

const GlobState = struct {
    c: *Ctx,
    out: *std.ArrayList([]const u8),
    segs: []const []const u8,

    fn addFile(self: *GlobState, rel: []const u8) !void {
        const abs = win.getFullPath(self.c.a, rel) catch return;
        if (!win.isFile(self.c.a, abs)) return;
        if (win.isSymlink(self.c.a, abs)) return;
        try self.out.append(self.c.a, abs);
        if (self.out.items.len > MAX_GLOB_RESULTS) return self.c.fail("ValidationError", 50, "", "glob 匹配结果超出上限 {d}，请缩小匹配范围", .{MAX_GLOB_RESULTS});
    }

    fn walk(self: *GlobState, rel_dir: []const u8, seg_idx: usize) anyerror!void {
        if (seg_idx >= self.segs.len) return;
        const seg = self.segs[seg_idx];
        const is_last = seg_idx + 1 == self.segs.len;
        const open_path = if (rel_dir.len == 0) "." else rel_dir;
        var dir = std.Io.Dir.cwd().openDir(self.c.io, open_path, .{ .iterate = true }) catch return;
        defer dir.close(self.c.io);
        var it = dir.iterate();
        while (it.next(self.c.io) catch null) |entry| {
            if (entry.kind == .sym_link) continue;
            const child = if (rel_dir.len == 0) try self.c.a.dupe(u8, entry.name) else try std.fmt.allocPrint(self.c.a, "{s}/{s}", .{ rel_dir, entry.name });
            if (std.mem.eql(u8, seg, "**")) {
                if (entry.kind == .directory) {
                    try self.walk(child, seg_idx);
                    try self.walk(child, seg_idx + 1);
                } else if (entry.kind == .file) {
                    if (is_last or seg_idx + 1 < self.segs.len) {
                        if (is_last) try self.addFile(child) else {
                            // "**" followed by more segments cannot match a file directly
                        }
                    }
                }
                continue;
            }
            if (!matchSegment(seg, entry.name)) continue;
            if (is_last) {
                if (entry.kind == .file) try self.addFile(child);
            } else if (entry.kind == .directory) {
                try self.walk(child, seg_idx + 1);
            }
        }
    }
};

pub fn ensureSafeGlob(c: *Ctx, pattern: []const u8, max_results: usize) ![]const []const u8 {
    _ = max_results;
    if (pattern.len == 0) return c.fail("ValidationError", 50, "", "glob 模式不能为空", .{});
    if (isUnc(pattern)) return c.fail("ValidationError", 50, "", "不允许使用 UNC 路径", .{});
    if (pattern.len >= 2 and std.ascii.isAlphabetic(pattern[0]) and pattern[1] == ':') {
        return c.fail("ValidationError", 50, "", "不允许使用绝对路径模式（请改用相对当前目录的模式）", .{});
    }
    if (pattern[0] == '/' or pattern[0] == '\\') {
        return c.fail("ValidationError", 50, "", "不允许使用绝对路径模式（请改用相对当前目录的模式）", .{});
    }
    var norm: std.ArrayList(u8) = .empty;
    for (pattern) |ch| try norm.append(c.a, if (ch == '\\') '/' else ch);
    var segs: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, norm.items, '/');
    while (it.next()) |seg| {
        if (seg.len == 0) continue;
        if (std.mem.eql(u8, seg, "..")) return c.fail("ValidationError", 50, "", "glob 模式不允许包含 '..' 路径跳转", .{});
        try segs.append(c.a, seg);
    }
    if (segs.items.len == 0) return c.fail("ValidationError", 50, "", "glob 模式不能为空", .{});
    var out: std.ArrayList([]const u8) = .empty;
    var st = GlobState{ .c = c, .out = &out, .segs = segs.items };
    try st.walk("", 0);
    return out.items;
}

