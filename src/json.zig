const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Entry = struct {
    key: []const u8,
    value: Value,
};

pub const Object = std.ArrayList(Entry);

pub const Value = union(enum) {
    null,
    bool: bool,
    int: i64,
    float: f64,
    string: []const u8,
    array: []Value,
    object: *Object,

    pub fn get(self: Value, key: []const u8) ?Value {
        switch (self) {
            .object => |o| {
                for (o.items) |e| {
                    if (std.mem.eql(u8, e.key, key)) return e.value;
                }
            },
            else => {},
        }
        return null;
    }

    pub fn getStr(self: Value, key: []const u8) ?[]const u8 {
        const v = self.get(key) orelse return null;
        return switch (v) {
            .string => |s| s,
            else => null,
        };
    }

    pub fn getInt(self: Value, key: []const u8) ?i64 {
        const v = self.get(key) orelse return null;
        return switch (v) {
            .int => |i| i,
            .float => |f| @intFromFloat(f),
            else => null,
        };
    }

    pub fn getBool(self: Value, key: []const u8) ?bool {
        const v = self.get(key) orelse return null;
        return switch (v) {
            .bool => |b| b,
            else => null,
        };
    }

    pub fn getFloat(self: Value, key: []const u8) ?f64 {
        const v = self.get(key) orelse return null;
        return switch (v) {
            .float => |f| f,
            .int => |i| @floatFromInt(i),
            else => null,
        };
    }

    pub fn asString(self: Value) ?[]const u8 {
        return switch (self) {
            .string => |s| s,
            else => null,
        };
    }

    pub fn asInt(self: Value) ?i64 {
        return switch (self) {
            .int => |i| i,
            .float => |f| @intFromFloat(f),
            else => null,
        };
    }

    pub fn asFloat(self: Value) ?f64 {
        return switch (self) {
            .float => |f| f,
            .int => |i| @floatFromInt(i),
            else => null,
        };
    }

    pub fn asBool(self: Value) ?bool {
        return switch (self) {
            .bool => |b| b,
            .int => |i| i != 0,
            else => null,
        };
    }

    pub fn put(self: Value, a: Allocator, key: []const u8, val: Value) !void {
        try self.object.append(a, .{ .key = key, .value = val });
    }

    pub fn set(self: Value, a: Allocator, key: []const u8, val: Value) !void {
        for (self.object.items) |*e| {
            if (std.mem.eql(u8, e.key, key)) {
                e.value = val;
                return;
            }
        }
        try self.object.append(a, .{ .key = key, .value = val });
    }
};

pub fn newObj(a: Allocator) !Value {
    const o = try a.create(Object);
    o.* = .empty;
    return .{ .object = o };
}

pub fn emptyArray(a: Allocator) !Value {
    return .{ .array = try a.alloc(Value, 0) };
}

pub fn newArr(a: Allocator, items: []const Value) !Value {
    return .{ .array = try a.dupe(Value, items) };
}

pub fn str(a: Allocator, s: []const u8) !Value {
    _ = a;
    return .{ .string = s };
}

pub fn int(v: i64) Value {
    return .{ .int = v };
}

pub fn float(v: f64) Value {
    return .{ .float = v };
}

pub fn boolean(v: bool) Value {
    return .{ .bool = v };
}

pub fn scalarToString(a: Allocator, v: Value) ![]const u8 {
    return switch (v) {
        .string => |s| s,
        .int => |i| try std.fmt.allocPrint(a, "{d}", .{i}),
        .float => |f| try formatFloat(a, f),
        .bool => |b| if (b) "True" else "False",
        .null => "",
        else => try stringify(a, v, false),
    };
}

pub fn stringify(a: Allocator, v: Value, pretty: bool) ![]const u8 {
    var buf: std.ArrayList(u8) = .empty;
    try writeValue(&buf, a, v, if (pretty) 0 else null);
    return buf.items;
}

fn formatFloat(a: Allocator, f: f64) ![]const u8 {
    if (!std.math.isFinite(f)) return "null";
    if (f == @floor(f) and @abs(f) < 1e16) {
        return std.fmt.allocPrint(a, "{d}.0", .{@as(i64, @intFromFloat(f))});
    }
    return std.fmt.allocPrint(a, "{d}", .{f});
}

fn writeIndent(buf: *std.ArrayList(u8), a: Allocator, n: usize) !void {
    var i: usize = 0;
    while (i < n) : (i += 1) try buf.appendSlice(a, "  ");
}

fn writeValue(buf: *std.ArrayList(u8), a: Allocator, v: Value, indent: ?usize) !void {
    switch (v) {
        .null => try buf.appendSlice(a, "null"),
        .bool => |b| try buf.appendSlice(a, if (b) "true" else "false"),
        .int => |i| try buf.print(a, "{d}", .{i}),
        .float => |f| try buf.appendSlice(a, try formatFloat(a, f)),
        .string => |s| try writeString(buf, a, s),
        .array => |arr| {
            if (arr.len == 0) {
                try buf.appendSlice(a, "[]");
                return;
            }
            try buf.appendSlice(a, "[");
            for (arr, 0..) |item, idx| {
                if (idx > 0) try buf.appendSlice(a, ",");
                if (indent) |ind| {
                    try buf.appendSlice(a, "\n");
                    try writeIndent(buf, a, ind + 1);
                }
                try writeValue(buf, a, item, if (indent) |ind| ind + 1 else null);
            }
            if (indent) |ind| {
                try buf.appendSlice(a, "\n");
                try writeIndent(buf, a, ind);
            }
            try buf.appendSlice(a, "]");
        },
        .object => |obj| {
            if (obj.items.len == 0) {
                try buf.appendSlice(a, "{}");
                return;
            }
            try buf.appendSlice(a, "{");
            for (obj.items, 0..) |e, idx| {
                if (idx > 0) try buf.appendSlice(a, ",");
                if (indent) |ind| {
                    try buf.appendSlice(a, "\n");
                    try writeIndent(buf, a, ind + 1);
                }
                try writeString(buf, a, e.key);
                try buf.appendSlice(a, if (indent != null) ": " else ":");
                try writeValue(buf, a, e.value, if (indent) |ind| ind + 1 else null);
            }
            if (indent) |ind| {
                try buf.appendSlice(a, "\n");
                try writeIndent(buf, a, ind);
            }
            try buf.appendSlice(a, "}");
        },
    }
}

pub fn writeString(buf: *std.ArrayList(u8), a: Allocator, s: []const u8) !void {
    try buf.appendSlice(a, "\"");
    for (s) |c| {
        switch (c) {
            '"' => try buf.appendSlice(a, "\\\""),
            '\\' => try buf.appendSlice(a, "\\\\"),
            '\n' => try buf.appendSlice(a, "\\n"),
            '\r' => try buf.appendSlice(a, "\\r"),
            '\t' => try buf.appendSlice(a, "\\t"),
            0x08 => try buf.appendSlice(a, "\\b"),
            0x0c => try buf.appendSlice(a, "\\f"),
            else => {
                if (c < 0x20) {
                    try buf.print(a, "\\u{x:0>4}", .{c});
                } else {
                    try buf.append(a, c);
                }
            },
        }
    }
    try buf.appendSlice(a, "\"");
}

var last_error_text: []const u8 = "";

pub fn lastError() []const u8 {
    return last_error_text;
}

const Parser = struct {
    a: Allocator,
    text: []const u8,
    pos: usize = 0,

    fn fail(self: *Parser, msg: []const u8, pos_in: usize) error{InvalidJson} {
        const p = @min(pos_in, self.text.len);
        var line: usize = 1;
        var last_nl: ?usize = null;
        for (self.text[0..p], 0..) |ch, idx| {
            if (ch == '\n') {
                line += 1;
                last_nl = idx;
            }
        }
        const col = if (last_nl) |ln| p - ln else p + 1;
        last_error_text = std.fmt.allocPrint(self.a, "{s}: line {d} column {d} (char {d})", .{ msg, line, col, p }) catch msg;
        return error.InvalidJson;
    }

    fn peek(self: *Parser) ?u8 {
        if (self.pos >= self.text.len) return null;
        return self.text[self.pos];
    }

    fn skipWs(self: *Parser) void {
        while (self.pos < self.text.len) {
            switch (self.text[self.pos]) {
                ' ', '\t', '\r', '\n' => self.pos += 1,
                else => break,
            }
        }
    }

    fn parseValue(self: *Parser) anyerror!Value {
        self.skipWs();
        const c = self.peek() orelse return self.fail("Expecting value", self.pos);
        switch (c) {
            '{' => return self.parseObject(),
            '[' => return self.parseArray(),
            '"' => return .{ .string = try self.parseString() },
            't' => {
                if (self.expectWord("true")) return .{ .bool = true };
                return self.fail("Expecting value", self.pos);
            },
            'f' => {
                if (self.expectWord("false")) return .{ .bool = false };
                return self.fail("Expecting value", self.pos);
            },
            'n' => {
                if (self.expectWord("null")) return .null;
                return self.fail("Expecting value", self.pos);
            },
            '-', '0'...'9' => return self.parseNumber(),
            else => return self.fail("Expecting value", self.pos),
        }
    }

    fn expectWord(self: *Parser, w: []const u8) bool {
        if (self.pos + w.len > self.text.len) return false;
        if (!std.mem.eql(u8, self.text[self.pos .. self.pos + w.len], w)) return false;
        self.pos += w.len;
        return true;
    }

    fn parseObject(self: *Parser) anyerror!Value {
        self.pos += 1;
        const v = try newObj(self.a);
        self.skipWs();
        if (self.peek() == '}') {
            self.pos += 1;
            return v;
        }
        while (true) {
            self.skipWs();
            if (self.peek() != '"') return self.fail("Expecting property name enclosed in double quotes", self.pos);
            const key = try self.parseString();
            self.skipWs();
            if (self.peek() != ':') return self.fail("Expecting ':' delimiter", self.pos);
            self.pos += 1;
            const val = try self.parseValue();
            try v.object.append(self.a, .{ .key = key, .value = val });
            self.skipWs();
            const c = self.peek() orelse return self.fail("Expecting ',' delimiter", self.pos);
            if (c == ',') {
                self.pos += 1;
                continue;
            }
            if (c == '}') {
                self.pos += 1;
                return v;
            }
            return self.fail("Expecting ',' delimiter", self.pos);
        }
    }

    fn parseArray(self: *Parser) anyerror!Value {
        self.pos += 1;
        var list: std.ArrayList(Value) = .empty;
        self.skipWs();
        if (self.peek() == ']') {
            self.pos += 1;
            return .{ .array = list.items };
        }
        while (true) {
            const val = try self.parseValue();
            try list.append(self.a, val);
            self.skipWs();
            const c = self.peek() orelse return self.fail("Expecting ',' delimiter", self.pos);
            if (c == ',') {
                self.pos += 1;
                continue;
            }
            if (c == ']') {
                self.pos += 1;
                return .{ .array = list.items };
            }
            return self.fail("Expecting ',' delimiter", self.pos);
        }
    }

    fn parseString(self: *Parser) anyerror![]const u8 {
        const str_start = self.pos;
        self.pos += 1;
        var buf: std.ArrayList(u8) = .empty;
        while (self.pos < self.text.len) {
            const c = self.text[self.pos];
            self.pos += 1;
            if (c == '"') return buf.items;
            if (c == '\\') {
                if (self.pos >= self.text.len) return self.fail("Unterminated string starting at", str_start);
                const e = self.text[self.pos];
                self.pos += 1;
                switch (e) {
                    '"' => try buf.append(self.a, '"'),
                    '\\' => try buf.append(self.a, '\\'),
                    '/' => try buf.append(self.a, '/'),
                    'b' => try buf.append(self.a, 0x08),
                    'f' => try buf.append(self.a, 0x0c),
                    'n' => try buf.append(self.a, '\n'),
                    'r' => try buf.append(self.a, '\r'),
                    't' => try buf.append(self.a, '\t'),
                    'u' => {
                        var cp = try self.parseHex4();
                        if (cp >= 0xD800 and cp <= 0xDBFF) {
                            if (self.pos + 2 <= self.text.len and self.text[self.pos] == '\\' and self.text[self.pos + 1] == 'u') {
                                self.pos += 2;
                                const low = try self.parseHex4();
                                if (low >= 0xDC00 and low <= 0xDFFF) {
                                    cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00);
                                }
                            }
                        }
                        try appendUtf8(&buf, self.a, @intCast(cp));
                    },
                    else => return self.fail("Invalid \\escape", self.pos - 1),
                }
            } else {
                try buf.append(self.a, c);
            }
        }
        return self.fail("Unterminated string starting at", str_start);
    }

    fn parseHex4(self: *Parser) !u32 {
        if (self.pos + 4 > self.text.len) return error.InvalidJson;
        const s = self.text[self.pos .. self.pos + 4];
        self.pos += 4;
        return std.fmt.parseInt(u32, s, 16) catch return error.InvalidJson;
    }

    fn parseNumber(self: *Parser) anyerror!Value {
        const start = self.pos;
        var is_float = false;
        if (self.peek() == '-') self.pos += 1;
        while (self.peek()) |c| {
            switch (c) {
                '0'...'9' => self.pos += 1,
                '.', 'e', 'E', '+', '-' => {
                    if (c == '.' or c == 'e' or c == 'E') is_float = true;
                    self.pos += 1;
                },
                else => break,
            }
        }
        const s = self.text[start..self.pos];
        if (s.len == 0) return self.fail("Expecting value", start);
        if (is_float) {
            const f = std.fmt.parseFloat(f64, s) catch return self.fail("Expecting value", start);
            return .{ .float = f };
        }
        if (std.fmt.parseInt(i64, s, 10)) |i| {
            return .{ .int = i };
        } else |_| {
            const f = std.fmt.parseFloat(f64, s) catch return self.fail("Expecting value", start);
            return .{ .float = f };
        }
    }
};

fn appendUtf8(buf: *std.ArrayList(u8), a: Allocator, cp: u21) !void {
    if (cp < 0x80) {
        try buf.append(a, @intCast(cp));
    } else if (cp < 0x800) {
        try buf.append(a, @intCast(0xC0 | (cp >> 6)));
        try buf.append(a, @intCast(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        try buf.append(a, @intCast(0xE0 | (cp >> 12)));
        try buf.append(a, @intCast(0x80 | ((cp >> 6) & 0x3F)));
        try buf.append(a, @intCast(0x80 | (cp & 0x3F)));
    } else {
        try buf.append(a, @intCast(0xF0 | (cp >> 18)));
        try buf.append(a, @intCast(0x80 | ((cp >> 12) & 0x3F)));
        try buf.append(a, @intCast(0x80 | ((cp >> 6) & 0x3F)));
        try buf.append(a, @intCast(0x80 | (cp & 0x3F)));
    }
}

pub fn parse(a: Allocator, text: []const u8) !Value {
    last_error_text = "";
    var p = Parser{ .a = a, .text = text };
    const v = try p.parseValue();
    p.skipWs();
    if (p.pos != text.len) return p.fail("Extra data", p.pos);
    return v;
}
