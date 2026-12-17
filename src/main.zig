const std = @import("std");
const ctxmod = @import("ctx.zig");
const com = @import("com.zig");
const J = @import("json.zig");
const win = @import("win.zig");
const pathmod = @import("path.zig");
const mcp = @import("mcp.zig");
const cli_writer = @import("cli_writer.zig");
const cli_calc = @import("cli_calc.zig");
const cli_impress = @import("cli_impress.zig");
const cli_misc = @import("cli_misc.zig");
const cli_install = @import("cli_install_mcp.zig");
const cli_doctor = @import("cli_doctor.zig");
const cli_spec = @import("cli_spec.zig");
const comdiag = @import("services/com_diag.zig");
const Ctx = ctxmod.Ctx;

fn failCode(c: *Ctx, e: anyerror) u8 {
    if (e == error.ExitSilent) return 1;
    var code: i32 = 1;
    var err_type: []const u8 = @errorName(e);
    var msg: []const u8 = @errorName(e);
    var suggestion: []const u8 = "";
    if (e == error.Cli) {
        code = c.err_code;
        err_type = if (c.err_type.len > 0) c.err_type else "Error";
        msg = if (c.err_msg.len > 0) c.err_msg else "操作失败";
        suggestion = c.err_suggestion;
    } else if (e == error.ComFailed) {
        code = 1;
        err_type = "com_error";
        msg = com.lastError();
    } else if (e == error.OutOfMemory) {
        code = 1;
        err_type = "OutOfMemoryError";
        msg = "内存分配失败";
    }
    const safe_msg = pathmod.redact(c, msg);
    const safe_sug = if (suggestion.len > 0) pathmod.redact(c, suggestion) else "";
    if (c.json_mode) {
        const o = J.newObj(c.a) catch return 1;
        o.put(c.a, "success", .{ .bool = false }) catch {};
        o.put(c.a, "command", .{ .string = c.command }) catch {};
        const err = J.newObj(c.a) catch return 1;
        err.put(c.a, "type", .{ .string = err_type }) catch {};
        err.put(c.a, "message", .{ .string = safe_msg }) catch {};
        err.put(c.a, "code", .{ .int = code }) catch {};
        err.put(c.a, "suggestion", .{ .string = safe_sug }) catch {};
        const ctx_obj = J.newObj(c.a) catch return 1;
        for (c.err_context.items) |kv| {
            const redacted_val = pathmod.redact(c, kv.value);
            ctx_obj.put(c.a, kv.key, .{ .string = redacted_val }) catch {};
        }
        err.put(c.a, "context", ctx_obj) catch {};
        o.put(c.a, "error", err) catch {};
        if (J.stringify(c.a, o, true)) |str| {
            c.out(str);
            c.out("\n");
        } else |_| {}
    } else {
        c.errOutf("错误 [{s}]: {s}\n", .{ err_type, safe_msg });
        if (safe_sug.len > 0) c.errOutf("建议: {s}\n", .{safe_sug});
    }
    if (code < 0 or code > 255) return 1;
    return @intCast(code);
}

fn dispatch(c: *Ctx, argv: []const []const u8) !void {
    if (argv.len < 2) return;
    const cmd = argv[1];
    const rest = argv[2..];
    if (std.mem.eql(u8, cmd, "version")) {
        c.out("wps-cli 0.2.0\n");
        c.out("Zig 0.17.1\n");
        return;
    }
    if (std.mem.eql(u8, cmd, "doctor")) {
        try cli_doctor.dispatchDoctor(c, rest);
        return;
    }
    const sub = rest[0];
    const sub_rest = rest[1..];
    if (std.mem.eql(u8, cmd, "writer")) {
        try cli_writer.dispatch(c, sub, sub_rest);
    } else if (std.mem.eql(u8, cmd, "calc")) {
        try cli_calc.dispatch(c, sub, sub_rest);
    } else if (std.mem.eql(u8, cmd, "impress")) {
        try cli_impress.dispatch(c, sub, sub_rest);
    } else if (std.mem.eql(u8, cmd, "pdf")) {
        try cli_misc.dispatchPdf(c, sub, sub_rest);
    } else if (std.mem.eql(u8, cmd, "export")) {
        try cli_misc.dispatchExport(c, sub, sub_rest);
    } else {
        return c.fail("ValidationError", 50, "", "未知命令: {s}", .{cmd});
    }
}

pub fn main(init: std.process.Init) !void {
    win.initConsole();
    const arena = init.arena.allocator();
    const raw_args = try init.minimal.args.toSlice(arena);
    var argv_list: std.ArrayList([]const u8) = .empty;
    for (raw_args) |arg| try argv_list.append(arena, @as([]const u8, arg));
    const argv = argv_list.items;

    var c = Ctx{ .a = arena, .io = init.io };
    comdiag.setIo(init.io);
    if (cli_spec.preflight(&c, argv[1..])) |code| {
        std.process.exit(code);
    }
    com.initCom();
    defer com.uninitCom();
    dispatch(&c, argv) catch |e| {
        const code = failCode(&c, e);
        std.process.exit(code);
    };
}

test "json roundtrip" {
    const Jmod = @import("json.zig");
    const a = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const al = arena.allocator();
    const v = try Jmod.parse(al, "{\"a\": 1, \"b\": [true, \"x\"]}");
    try std.testing.expectEqual(@as(i64, 1), v.getInt("a").?);
    const s = try Jmod.stringify(al, v, false);
    try std.testing.expect(std.mem.indexOf(u8, s, "\"a\":1") != null);
}
