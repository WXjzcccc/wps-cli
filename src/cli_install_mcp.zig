const std = @import("std");
const ctxmod = @import("ctx.zig");
const J = @import("json.zig");
const win = @import("win.zig");
const pathmod = @import("path.zig");
const cli = @import("cli_common.zig");
const Ctx = ctxmod.Ctx;

const Target = struct {
    key: []const u8,
    desc: []const u8,
    skill_dir: []const u8,
    skill_file: []const u8,
    mcp_path: []const u8,
};

const targets = [_]Target{
    .{ .key = "claude", .desc = "Claude Code", .skill_dir = "~/.claude/skills/wps-cli", .skill_file = "~/.claude/skills/wps-cli.md", .mcp_path = "~/.claude/mcp.json" },
    .{ .key = "cursor", .desc = "Cursor IDE", .skill_dir = ".cursor/skills/wps-cli", .skill_file = ".cursor/skills/wps-cli.md", .mcp_path = ".cursor/mcp.json" },
    .{ .key = "vscode", .desc = "VS Code / Cline", .skill_dir = "~/.vscode/skills/wps-cli", .skill_file = "~/.vscode/skills/wps-cli.md", .mcp_path = "~/.vscode/mcp.json" },
    .{ .key = "windsurf", .desc = "Windsurf", .skill_dir = ".windsurf/skills/wps-cli", .skill_file = ".windsurf/skills/wps-cli.md", .mcp_path = ".windsurf/mcp.json" },
    .{ .key = "codex", .desc = "Codex CLI", .skill_dir = ".agents/skills/wps-cli", .skill_file = ".agents/skills/wps-cli.md", .mcp_path = ".agents/mcp.json" },
    .{ .key = "hermes", .desc = "Hermes Agent", .skill_dir = ".hermes/skills/wps-cli", .skill_file = ".hermes/skills/wps-cli.md", .mcp_path = ".hermes/mcp.json" },
    .{ .key = "minimax", .desc = "MiniMax CLI", .skill_dir = ".minimax/skills/wps-cli", .skill_file = ".minimax/skills/wps-cli.md", .mcp_path = ".minimax/mcp.json" },
    .{ .key = "opencode", .desc = "OpenCode", .skill_dir = ".opencode/skills/wps-cli", .skill_file = ".opencode/skills/wps-cli.md", .mcp_path = ".opencode/mcp.json" },
    .{ .key = "nanobot", .desc = "NanoBot", .skill_dir = ".nanobot/skills/wps-cli", .skill_file = ".nanobot/skills/wps-cli.md", .mcp_path = ".nanobot/mcp.json" },
    .{ .key = "zeroclaw", .desc = "ZeroClaw", .skill_dir = ".zeroclaw/skills/wps-cli", .skill_file = ".zeroclaw/skills/wps-cli.md", .mcp_path = ".zeroclaw/mcp.json" },
    .{ .key = "openclaw", .desc = "OpenClaw", .skill_dir = ".openclaw/skills/wps-cli", .skill_file = ".openclaw/skills/wps-cli.md", .mcp_path = ".openclaw/mcp.json" },
};

fn findTarget(key: []const u8) ?Target {
    for (targets) |t| if (std.mem.eql(u8, t.key, key)) return t;
    return null;
}

fn expandPath(c: *Ctx, path: []const u8) ![]const u8 {
    var norm = try c.a.dupe(u8, path);
    for (norm) |*ch| {
        if (ch.* == '/') ch.* = '\\';
    }
    if ((std.mem.startsWith(u8, norm, "~\\")) and norm.len > 2) {
        const home = win.getHomeDir(c.a);
        const rest = norm[2..];
        return std.fmt.allocPrint(c.a, "{s}\\{s}", .{ std.mem.trimEnd(u8, home, "\\/"), rest });
    }
    return norm;
}

fn ensureParent(c: *Ctx, path: []const u8) void {
    if (std.fs.path.dirname(path)) |parent| {
        if (parent.len > 0) win.makeDirAll(c.io, c.a, parent);
    }
}

fn readJsonObject(c: *Ctx, path: []const u8, warn_invalid: bool) !J.Value {
    if (!win.exists(c.a, path)) return J.newObj(c.a);
    const raw = win.readFileAlloc(c.a, c.io, path, 4 * 1024 * 1024) catch {
        if (warn_invalid) c.errOutf("警告: {s} 并非合法 JSON，将创建新文件\n", .{path});
        return J.newObj(c.a);
    };
    const parsed = J.parse(c.a, raw) catch {
        if (warn_invalid) c.errOutf("警告: {s} 并非合法 JSON，将创建新文件\n", .{path});
        return J.newObj(c.a);
    };
    if (parsed != .object) return J.newObj(c.a);
    return parsed;
}

fn writeJsonFile(c: *Ctx, path: []const u8, value: J.Value) !void {
    ensureParent(c, path);
    const s = try J.stringify(c.a, value, true);
    const with_nl = try std.fmt.allocPrint(c.a, "{s}\n", .{s});
    win.writeFileData(c.io, path, with_nl) catch return c.fail("FileOperationError", 20, "", "文件操作失败: {s}", .{path});
}

fn mergeMcpEntry(c: *Ctx, existing: J.Value) !void {
    const entry = try J.newObj(c.a);
    try entry.put(c.a, "command", .{ .string = "wps" });
    var args: std.ArrayList(J.Value) = .empty;
    try args.append(c.a, .{ .string = "mcp" });
    try args.append(c.a, .{ .string = "serve" });
    try entry.put(c.a, "args", .{ .array = args.items });
    try existing.set(c.a, "wps-cli", entry);
}

fn findSkillDir(c: *Ctx) ?[]const u8 {
    const exe_path = win.getEnv(c.a, "TEMP"); // unused fallback
    _ = exe_path;
    const cwd = win.getFullPath(c.a, ".") catch ".";
    const roots = [_][]const u8{ cwd, std.fs.path.dirname(cwd) orelse cwd, std.fs.path.dirname(std.fs.path.dirname(cwd) orelse cwd) orelse cwd };
    for (roots) |root| {
        const cand = std.fmt.allocPrint(c.a, "{s}\\skills\\wps-cli", .{root}) catch continue;
        const skill_md = std.fmt.allocPrint(c.a, "{s}\\SKILL.md", .{cand}) catch continue;
        if (win.isDir(c.a, cand) and win.isFile(c.a, skill_md)) return cand;
    }
    return null;
}

fn findSkillMd(c: *Ctx) ?[]const u8 {
    const cwd = win.getFullPath(c.a, ".") catch ".";
    const roots = [_][]const u8{ cwd, std.fs.path.dirname(cwd) orelse cwd, std.fs.path.dirname(std.fs.path.dirname(cwd) orelse cwd) orelse cwd };
    for (roots) |root| {
        const cand = std.fmt.allocPrint(c.a, "{s}\\SKILL.md", .{root}) catch continue;
        if (win.isFile(c.a, cand)) return cand;
    }
    return null;
}

fn copyDirRecursive(c: *Ctx, src: []const u8, dst: []const u8) !void {
    win.makeDirAll(c.io, c.a, dst);
    var dir = std.Io.Dir.cwd().openDir(c.io, src, .{ .iterate = true }) catch return c.fail("FileOperationError", 20, "", "无法读取源目录: {s}", .{src});
    defer dir.close(c.io);
    var it = dir.iterate();
    while (it.next(c.io) catch null) |entry| {
        const sp = try std.fmt.allocPrint(c.a, "{s}\\{s}", .{ src, entry.name });
        const dp = try std.fmt.allocPrint(c.a, "{s}\\{s}", .{ dst, entry.name });
        if (entry.kind == .directory) {
            try copyDirRecursive(c, sp, dp);
        } else if (entry.kind == .file) {
            const data = win.readFileAlloc(c.a, c.io, sp, 64 * 1024 * 1024) catch return c.fail("FileOperationError", 20, "", "读取失败: {s}", .{sp});
            win.writeFileData(c.io, dp, data) catch return c.fail("FileOperationError", 20, "", "写入失败: {s}", .{dp});
        }
    }
}

fn copyFile(c: *Ctx, src: []const u8, dst: []const u8) !void {
    const data = win.readFileAlloc(c.a, c.io, src, 64 * 1024 * 1024) catch return c.fail("FileOperationError", 20, "", "读取失败: {s}", .{src});
    ensureParent(c, dst);
    win.writeFileData(c.io, dst, data) catch return c.fail("FileOperationError", 20, "", "写入失败: {s}", .{dst});
}

pub fn installSkill(c: *Ctx, target: []const u8) !void {
    c.command = "install.skill";
    c.json_mode = true;
    var target_list: std.ArrayList(Target) = .empty;
    if (std.mem.eql(u8, target, "all")) {
        for (targets) |t| try target_list.append(c.a, t);
    } else {
        const t = findTarget(target) orelse {
            var keys: std.ArrayList([]const u8) = .empty;
            try keys.append(c.a, "all");
            for (targets) |tt| try keys.append(c.a, tt.key);
            c.errOutf("不支持的目标: {s}，可选: {s}\n", .{ target, try std.mem.join(c.a, "/", keys.items) });
            return error.ExitSilent;
        };
        try target_list.append(c.a, t);
    }
    const skill_dir = findSkillDir(c);
    const skill_file: ?[]const u8 = if (skill_dir == null) findSkillMd(c) else null;
    if (skill_dir == null and skill_file == null) {
        c.errOut("错误: 找不到 SKILL.md 或 skills/wps-cli/ 目录。请确保在 wps-cli 项目目录下运行。\n");
        return error.ExitSilent;
    }
    var installed: std.ArrayList(J.Value) = .empty;
    for (target_list.items) |t| {
        const item = try J.newObj(c.a);
        try item.put(c.a, "target", .{ .string = t.key });
        try item.put(c.a, "description", .{ .string = t.desc });
        if (skill_dir) |sd| {
            const dest_dir = try expandPath(c, t.skill_dir);
            ensureParent(c, dest_dir);
            std.Io.Dir.cwd().deleteTree(c.io, dest_dir) catch {};
            try copyDirRecursive(c, sd, dest_dir);
            try item.put(c.a, "path", .{ .string = dest_dir });
            try item.put(c.a, "type", .{ .string = "directory" });
        } else {
            const dest = try expandPath(c, t.skill_file);
            try copyFile(c, skill_file.?, dest);
            try item.put(c.a, "path", .{ .string = dest });
            try item.put(c.a, "type", .{ .string = "file" });
        }
        try installed.append(c.a, item);
    }
    const data = try J.newObj(c.a);
    try data.put(c.a, "source", .{ .string = skill_dir orelse skill_file.? });
    try data.put(c.a, "installed", .{ .array = installed.items });
    try cli.emitSuccess(c, data, null);
    c.outf("\n安装模式: {s}\n\n", .{if (skill_dir != null) "skill 包目录（含模块化参考文档）" else "单文件（回退模式）"});
    for (installed.items) |it| {
        c.outf("  {s}: {s} ({s})\n", .{ it.getStr("target") orelse "", it.getStr("path") orelse "", it.getStr("type") orelse "" });
    }
}

fn doMcpInstall(c: *Ctx, target_in: []const u8, cmd: []const u8, only_three: bool) !void {
    c.command = cmd;
    c.json_mode = true;
    const target = try std.ascii.allocLowerString(c.a, target_in);
    var found: ?Target = null;
    var desc: []const u8 = "";
    if (only_three) {
        if (std.mem.eql(u8, target, "claude")) desc = "Claude Code MCP 配置" else if (std.mem.eql(u8, target, "cursor")) desc = "Cursor IDE MCP 配置" else if (std.mem.eql(u8, target, "vscode")) desc = "VS Code / Cline MCP 配置";
        if (desc.len == 0) {
            c.errOutf("不支持的目标: {s}，可选: claude, cursor, vscode\n", .{target});
            return error.ExitSilent;
        }
        found = findTarget(target);
    } else {
        found = findTarget(target);
        if (found == null) {
            var keys: std.ArrayList([]const u8) = .empty;
            for (targets) |t| try keys.append(c.a, t.key);
            c.errOutf("不支持的目标: {s}，可选: {s}\n", .{ target, try std.mem.join(c.a, ", ", keys.items) });
            return error.ExitSilent;
        }
        desc = found.?.desc;
    }
    const t = found.?;
    const config_path = try expandPath(c, t.mcp_path);
    const existing = try readJsonObject(c, config_path, true);
    try mergeMcpEntry(c, existing);
    try writeJsonFile(c, config_path, existing);
    const data = try J.newObj(c.a);
    try data.put(c.a, "target", .{ .string = target });
    try data.put(c.a, "config_path", .{ .string = config_path });
    try data.put(c.a, "description", .{ .string = desc });
    try cli.emitSuccess(c, data, null);
    c.outf("已写入: {s}\n", .{config_path});
}

pub fn mcpInstall(c: *Ctx, target: []const u8) !void {
    return doMcpInstall(c, target, "mcp.install", true);
}

pub fn installMcp(c: *Ctx, target: []const u8) !void {
    return doMcpInstall(c, target, "install.mcp", false);
}

pub fn mcpStatus(c: *Ctx) !void {
    c.command = "mcp.status";
    c.json_mode = true;
    const three = [_][]const u8{ "claude", "cursor", "vscode" };
    var statuses: std.ArrayList(J.Value) = .empty;
    var any_registered = false;
    for (three) |key| {
        const t = findTarget(key).?;
        const config_path = try expandPath(c, t.mcp_path);
        const exists = win.exists(c.a, config_path);
        var registered = false;
        if (exists) {
            if (win.readFileAlloc(c.a, c.io, config_path, 4 * 1024 * 1024)) |raw| {
                if (J.parse(c.a, raw)) |parsed| {
                    if (parsed == .object) registered = parsed.get("wps-cli") != null;
                } else |_| {}
            } else |_| {}
        }
        if (registered) any_registered = true;
        const o = try J.newObj(c.a);
        try o.put(c.a, "target", .{ .string = key });
        try o.put(c.a, "config_path", .{ .string = config_path });
        try o.put(c.a, "config_exists", .{ .bool = exists });
        try o.put(c.a, "registered", .{ .bool = registered });
        try statuses.append(c.a, o);
    }
    const data = try J.newObj(c.a);
    try data.put(c.a, "statuses", .{ .array = statuses.items });
    try cli.emitSuccess(c, data, null);
    if (!any_registered) c.errOut("\n提示: 运行 'wps mcp install' 安装到 Claude Code\n");
}

pub fn installAllTools(c: *Ctx, target: []const u8) !void {
    c.out("=== 安装 SKILL.md ===\n");
    try installSkill(c, target);
    c.out("\n=== 安装 MCP 配置 ===\n");
    if (std.mem.eql(u8, target, "all")) {
        for (targets) |t| {
            c.outf("\n--- {s} ---\n", .{t.key});
            try installMcp(c, t.key);
        }
    } else {
        try installMcp(c, target);
    }
    c.command = "install.all_tools";
    c.json_mode = true;
    const data = try J.newObj(c.a);
    try data.put(c.a, "status", .{ .string = "ok" });
    try cli.emitSuccess(c, data, null);
    c.out("\n安装完成！重启 AI 工具后即可使用 wps-cli 能力。\n");
}

pub fn dispatchMcpSub(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    if (std.mem.eql(u8, sub, "install")) {
        const p = try cli.parse(c, tokens, &.{});
        const target = p.optNonEmpty(&.{ "target", "t" }) orelse "claude";
        try mcpInstall(c, target);
        return;
    }
    if (std.mem.eql(u8, sub, "status")) {
        try mcpStatus(c);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 mcp 命令: {s}", .{sub});
}

pub fn dispatchInstall(c: *Ctx, sub: []const u8, tokens: []const []const u8) !void {
    const p = try cli.parse(c, tokens, &.{});
    if (std.mem.eql(u8, sub, "skill")) {
        const target = p.optNonEmpty(&.{ "target", "t" }) orelse "all";
        try installSkill(c, target);
        return;
    }
    if (std.mem.eql(u8, sub, "mcp")) {
        const target = p.optNonEmpty(&.{ "target", "t" }) orelse "claude";
        try installMcp(c, target);
        return;
    }
    if (std.mem.eql(u8, sub, "all-tools")) {
        const target = p.optNonEmpty(&.{ "target", "t" }) orelse "all";
        try installAllTools(c, target);
        return;
    }
    return c.fail("ValidationError", 50, "", "未知 install 命令: {s}", .{sub});
}
