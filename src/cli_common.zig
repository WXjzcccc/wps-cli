const std = @import("std");
const ctxmod = @import("ctx.zig");
const J = @import("json.zig");
const com = @import("com.zig");
const pathmod = @import("path.zig");
const Ctx = ctxmod.Ctx;

pub const KV = struct {
    key: []const u8,
    value: []const u8,
};

pub const Parsed = struct {
    c: *Ctx,
    pos: std.ArrayList([]const u8) = .empty,
    opts: std.ArrayList(KV) = .empty,

    pub fn has(self: *const Parsed, name: []const u8) bool {
        for (self.opts.items) |kv| if (std.mem.eql(u8, kv.key, name)) return true;
        return false;
    }

    pub fn opt(self: *const Parsed, names: []const []const u8) ?[]const u8 {
        for (names) |n| {
            for (self.opts.items) |kv| {
                if (std.mem.eql(u8, kv.key, n)) return kv.value;
            }
        }
        return null;
    }

    pub fn optNonEmpty(self: *const Parsed, names: []const []const u8) ?[]const u8 {
        const v = self.opt(names) orelse return null;
        if (v.len == 0) return null;
        return v;
    }

    pub fn optInt(self: *const Parsed, names: []const []const u8, default: i64) !i64 {
        const v = self.opt(names) orelse return default;
        if (v.len == 0) return default;
        return std.fmt.parseInt(i64, v, 10) catch self.c.fail("ValidationError", 50, "", "选项 {s} 必须是整数: {s}", .{ names[0], v });
    }

    pub fn optFloat(self: *const Parsed, names: []const []const u8, default: f64) !f64 {
        const v = self.opt(names) orelse return default;
        if (v.len == 0) return default;
        return std.fmt.parseFloat(f64, v) catch self.c.fail("ValidationError", 50, "", "选项 {s} 必须是数字: {s}", .{ names[0], v });
    }

    pub fn reqOpt(self: *const Parsed, names: []const []const u8) ![]const u8 {
        const v = self.opt(names) orelse return self.c.fail("ValidationError", 50, "", "缺少必需选项: --{s}", .{names[0]});
        if (v.len == 0) return self.c.fail("ValidationError", 50, "", "缺少必需选项: --{s}", .{names[0]});
        return v;
    }

    pub fn reqOptInt(self: *const Parsed, names: []const []const u8) !i64 {
        const v = try self.reqOpt(names);
        return std.fmt.parseInt(i64, v, 10) catch self.c.fail("ValidationError", 50, "", "选项 {s} 必须是整数: {s}", .{ names[0], v });
    }

    pub fn posAt(self: *const Parsed, idx: usize, name: []const u8) ![]const u8 {
        if (idx < self.pos.items.len) return self.pos.items[idx];
        return self.c.fail("ValidationError", 50, "", "缺少参数: {s}", .{name});
    }
};

pub fn isFlagName(name: []const u8, bools: []const []const u8) bool {
    const base = if (std.mem.indexOfScalar(u8, name, '=')) |eq| name[0..eq] else name;
    for (bools) |b| if (std.mem.eql(u8, b, base)) return true;
    return false;
}

pub fn parse(c: *Ctx, tokens: []const []const u8, bools_in: []const []const u8) !Parsed {
    var p = Parsed{ .c = c };
    // common bool flags
    const common_bools = [_][]const u8{ "json", "j" };
    var i: usize = 0;
    var stop_opts = false;
    while (i < tokens.len) : (i += 1) {
        const tok = tokens[i];
        if (stop_opts) {
            try p.pos.append(c.a, tok);
            continue;
        }
        if (std.mem.eql(u8, tok, "--")) {
            stop_opts = true;
            continue;
        }
        const is_long = std.mem.startsWith(u8, tok, "--");
        const is_short = !is_long and tok.len >= 2 and tok[0] == '-';
        if (!is_long and !is_short) {
            try p.pos.append(c.a, tok);
            continue;
        }
        const body = if (is_long) tok[2..] else tok[1..];
        if (body.len == 0) {
            try p.pos.append(c.a, tok);
            continue;
        }
        if (std.mem.indexOfScalar(u8, body, '=')) |eq| {
            try p.opts.append(c.a, .{ .key = body[0..eq], .value = body[eq + 1 ..] });
            continue;
        }
        const is_bool = isFlagName(body, bools_in) or isFlagName(body, &common_bools);
        if (is_bool) {
            try p.opts.append(c.a, .{ .key = body, .value = "" });
            continue;
        }
        // option with value
        if (i + 1 < tokens.len) {
            const next = tokens[i + 1];
            const next_is_opt = next.len >= 2 and next[0] == '-' and !(next.len >= 2 and (next[1] >= '0' and next[1] <= '9'));
            if (!next_is_opt) {
                try p.opts.append(c.a, .{ .key = body, .value = next });
                i += 1;
                continue;
            }
        }
        try p.opts.append(c.a, .{ .key = body, .value = "" });
    }
    return p;
}

fn pyReprString(a: std.mem.Allocator, s: []const u8) ![]const u8 {
    var has_single = false;
    var has_double = false;
    for (s) |ch| {
        if (ch == '\'') has_single = true;
        if (ch == '"') has_double = true;
    }
    const quote: u8 = if (has_single and !has_double) '"' else '\'';
    var buf: std.ArrayList(u8) = .empty;
    try buf.append(a, quote);
    for (s) |ch| {
        switch (ch) {
            '\\' => try buf.appendSlice(a, "\\\\"),
            '\n' => try buf.appendSlice(a, "\\n"),
            '\r' => try buf.appendSlice(a, "\\r"),
            '\t' => try buf.appendSlice(a, "\\t"),
            else => {
                if (ch == quote) {
                    try buf.append(a, '\\');
                    try buf.append(a, ch);
                } else if (ch < 0x20 or ch == 0x7f) {
                    try buf.print(a, "\\x{x:0>2}", .{ch});
                } else {
                    try buf.append(a, ch);
                }
            },
        }
    }
    try buf.append(a, quote);
    return buf.items;
}

pub fn pyRepr(a: std.mem.Allocator, v: J.Value) ![]const u8 {
    switch (v) {
        .string => |s| return pyReprString(a, s),
        .null => return "None",
        .bool => |b| return if (b) "True" else "False",
        .int => |i| return std.fmt.allocPrint(a, "{d}", .{i}),
        .float => |f| {
            if (f == @floor(f) and @abs(f) < 1e15) return std.fmt.allocPrint(a, "{d}.0", .{@as(i64, @intFromFloat(f))});
            return std.fmt.allocPrint(a, "{d}", .{f});
        },
        .array => |arr| {
            var buf: std.ArrayList(u8) = .empty;
            try buf.appendSlice(a, "[");
            for (arr, 0..) |item, idx| {
                if (idx > 0) try buf.appendSlice(a, ", ");
                try buf.appendSlice(a, try pyRepr(a, item));
            }
            try buf.appendSlice(a, "]");
            return buf.items;
        },
        .object => |o| {
            var buf: std.ArrayList(u8) = .empty;
            try buf.appendSlice(a, "{");
            for (o.items, 0..) |e, idx| {
                if (idx > 0) try buf.appendSlice(a, ", ");
                try buf.print(a, "{s}: {s}", .{ try pyReprString(a, e.key), try pyRepr(a, e.value) });
            }
            try buf.appendSlice(a, "}");
            return buf.items;
        },
    }
}

pub fn pyStr(a: std.mem.Allocator, v: J.Value) ![]const u8 {
    switch (v) {
        .string => |s| return s,
        else => return pyRepr(a, v),
    }
}

fn strDisplayWidth(s: []const u8) usize {
    var w: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        const b0 = s[i];
        if (b0 < 0x80) {
            w += 1;
            i += 1;
            continue;
        }
        var seq: usize = 1;
        var cp: u32 = b0;
        if (b0 & 0xE0 == 0xC0 and i + 2 <= s.len) {
            seq = 2;
            cp = (@as(u32, b0 & 0x1F) << 6) | @as(u32, s[i + 1] & 0x3F);
        } else if (b0 & 0xF0 == 0xE0 and i + 3 <= s.len) {
            seq = 3;
            cp = (@as(u32, b0 & 0x0F) << 12) | (@as(u32, s[i + 1] & 0x3F) << 6) | @as(u32, s[i + 2] & 0x3F);
        } else if (b0 & 0xF8 == 0xF0 and i + 4 <= s.len) {
            seq = 4;
            cp = (@as(u32, b0 & 0x07) << 18) | (@as(u32, s[i + 1] & 0x3F) << 12) | (@as(u32, s[i + 2] & 0x3F) << 6) | @as(u32, s[i + 3] & 0x3F);
        } else {
            w += 1;
            i += 1;
            continue;
        }
        i += seq;
        if (cp >= 0x1100 and (cp <= 0x115F or cp == 0x2329 or cp == 0x232A or
            (cp >= 0x2E80 and cp <= 0xA4CF and cp != 0x303F) or
            (cp >= 0xAC00 and cp <= 0xD7A3) or
            (cp >= 0xF900 and cp <= 0xFAFF) or
            (cp >= 0xFE30 and cp <= 0xFE6F) or
            (cp >= 0xFF00 and cp <= 0xFF60) or
            (cp >= 0xFFE0 and cp <= 0xFFE6)))
        {
            w += 2;
        } else {
            w += 1;
        }
    }
    return w;
}

fn appendBorder(a: std.mem.Allocator, out: *std.ArrayList(u8), left: []const u8, mid: []const u8, right: []const u8, widths: []const usize) !void {
    try out.appendSlice(a, left);
    for (widths, 0..) |w, ci| {
        if (ci > 0) try out.appendSlice(a, mid);
        var i: usize = 0;
        while (i < w + 2) : (i += 1) try out.appendSlice(a, "─");
    }
    try out.appendSlice(a, right);
    try out.appendSlice(a, "\n");
}

fn appendTableRow(a: std.mem.Allocator, out: *std.ArrayList(u8), cells: []const []const u8, widths: []const usize, ncols: usize) !void {
    try out.appendSlice(a, "│");
    for (0..ncols) |ci| {
        if (ci > 0) try out.appendSlice(a, "│");
        const cell = if (ci < cells.len) cells[ci] else "";
        try out.append(a, ' ');
        try out.appendSlice(a, cell);
        const cw = strDisplayWidth(cell);
        const target = widths[ci];
        if (cw < target) try out.appendNTimes(a, ' ', target - cw);
        try out.append(a, ' ');
    }
    try out.appendSlice(a, "│\n");
}

pub fn emitSuccess(c: *Ctx, data: J.Value, headers: ?[]const []const u8) !void {
    if (c.json_mode) {
        const o = try J.newObj(c.a);
        try o.put(c.a, "success", .{ .bool = true });
        try o.put(c.a, "command", .{ .string = c.command });
        try o.put(c.a, "data", data);
        const s = try J.stringify(c.a, o, true);
        try c.stdoutWrite(s);
        try c.stdoutWrite("\n");
        return;
    }
    switch (data) {
        .null => {
            try c.stdoutWrite("✓ 完成\n");
        },
        .object => |o| {
            var buf: std.ArrayList(u8) = .empty;
            for (o.items) |e| {
                try buf.print(c.a, "{s}: {s}\n", .{ e.key, try pyStr(c.a, e.value) });
            }
            try c.stdoutWrite(buf.items);
        },
        .array => |arr| {
            if (headers) |hdr| {
                var out: std.ArrayList(u8) = .empty;
                var max_cells: usize = hdr.len;
                for (arr) |item| {
                    if (item == .object and item.object.items.len > max_cells) max_cells = item.object.items.len;
                }
                var widths = try c.a.alloc(usize, max_cells);
                for (widths) |*w| w.* = 0;
                for (hdr, 0..) |h, ci| widths[ci] = strDisplayWidth(h);
                var rows: std.ArrayList([][]const u8) = .empty;
                for (arr) |item| {
                    var cells: std.ArrayList([]const u8) = .empty;
                    switch (item) {
                        .object => |o| {
                            for (o.items) |e| try cells.append(c.a, e.key);
                        },
                        .array => |a2| {
                            for (a2) |v| try cells.append(c.a, try pyStr(c.a, v));
                        },
                        else => try cells.append(c.a, try pyStr(c.a, item)),
                    }
                    for (cells.items, 0..) |cell, ci| {
                        if (ci < max_cells) {
                            const w = strDisplayWidth(cell);
                            if (w > widths[ci]) widths[ci] = w;
                        }
                    }
                    try rows.append(c.a, cells.items);
                }
                var total_width: usize = 1;
                for (widths) |w| total_width += w + 2 + 1;
                const title = c.command;
                const tw = strDisplayWidth(title);
                if (tw < total_width) {
                    const pad = total_width - tw;
                    const left = pad / 2;
                    try out.appendNTimes(c.a, ' ', left);
                    try out.appendSlice(c.a, title);
                    try out.appendNTimes(c.a, ' ', pad - left);
                } else {
                    try out.appendSlice(c.a, title);
                }
                try out.appendSlice(c.a, "\n");
                try appendBorder(c.a, &out, "┌", "┬", "┐", widths);
                try appendTableRow(c.a, &out, hdr, widths, max_cells);
                try appendBorder(c.a, &out, "├", "┼", "┤", widths);
                for (rows.items, 0..) |cells, ri| {
                    try appendTableRow(c.a, &out, cells, widths, max_cells);
                    if (ri + 1 < rows.items.len) try appendBorder(c.a, &out, "├", "┼", "┤", widths);
                }
                try appendBorder(c.a, &out, "└", "┴", "┘", widths);
                c.errOut(out.items);
            } else {
                var buf: std.ArrayList(u8) = .empty;
                for (arr) |item| {
                    try buf.appendSlice(c.a, try pyStr(c.a, item));
                    try buf.appendSlice(c.a, "\n");
                }
                try c.stdoutWrite(buf.items);
            }
        },
        else => {
            try c.stdoutWrite(try pyStr(c.a, data));
            try c.stdoutWrite("\n");
        },
    }
}

pub fn filterBySubtype(c: *Ctx, arr: J.Value, type_filter: []const u8) !J.Value {
    if (type_filter.len == 0) return arr;
    if (arr != .array) return arr;
    var out: std.ArrayList(J.Value) = .empty;
    for (arr.array) |item| {
        const st = item.getStr("subtype") orelse "";
        if (std.mem.eql(u8, st, type_filter)) try out.append(c.a, item);
    }
    return .{ .array = out.items };
}
