const std = @import("std");

pub const Ctx = struct {
    a: std.mem.Allocator,
    io: std.Io,
    json_mode: bool = false,
    err_type: []const u8 = "Error",
    err_msg: []const u8 = "",
    err_code: i32 = 1,
    err_suggestion: []const u8 = "",
    err_context: std.ArrayList(ValPair) = .empty,
    command: []const u8 = "",

    pub const ValPair = struct { key: []const u8, value: []const u8 };

    pub fn fail(self: *Ctx, err_type: []const u8, code: i32, suggestion: []const u8, comptime fmt: []const u8, args: anytype) anyerror {
        self.err_type = err_type;
        self.err_code = code;
        self.err_suggestion = suggestion;
        self.err_msg = std.fmt.allocPrint(self.a, fmt, args) catch "内存分配失败";
        return error.Cli;
    }

    pub fn ctxAdd(self: *Ctx, key: []const u8, value: []const u8) void {
        self.err_context.append(self.a, .{ .key = key, .value = value }) catch {};
    }

    pub fn failMsg(self: *Ctx, err_type: []const u8, code: i32, suggestion: []const u8, msg: []const u8) anyerror {
        self.err_type = err_type;
        self.err_code = code;
        self.err_suggestion = suggestion;
        self.err_msg = msg;
        return error.Cli;
    }

    fn writeTranslated(self: *Ctx, file: std.Io.File, bytes: []const u8) void {
        var count: usize = 0;
        for (bytes) |ch| {
            if (ch == '\n') count += 1;
        }
        const buf = self.a.alloc(u8, bytes.len + count) catch {
            file.writeStreamingAll(self.io, bytes) catch {};
            return;
        };
        var j: usize = 0;
        for (bytes, 0..) |ch, i| {
            if (ch == '\n' and (i == 0 or bytes[i - 1] != '\r')) {
                buf[j] = '\r';
                j += 1;
            }
            buf[j] = ch;
            j += 1;
        }
        file.writeStreamingAll(self.io, buf[0..j]) catch {};
    }

    pub fn out(self: *Ctx, bytes: []const u8) void {
        self.writeTranslated(std.Io.File.stdout(), bytes);
    }

    pub fn stdoutWrite(self: *Ctx, bytes: []const u8) !void {
        self.writeTranslated(std.Io.File.stdout(), bytes);
    }

    pub fn outf(self: *Ctx, comptime fmt: []const u8, args: anytype) void {
        const s = std.fmt.allocPrint(self.a, fmt, args) catch return;
        self.out(s);
    }

    pub fn errOut(self: *Ctx, bytes: []const u8) void {
        self.writeTranslated(std.Io.File.stderr(), bytes);
    }

    pub fn errOutf(self: *Ctx, comptime fmt: []const u8, args: anytype) void {
        const s = std.fmt.allocPrint(self.a, fmt, args) catch return;
        self.errOut(s);
    }
};
