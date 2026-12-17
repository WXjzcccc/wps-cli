const std = @import("std");
const Allocator = std.mem.Allocator;

const HRESULT = i32;
const WCHAR = u16;

pub const GUID = extern struct {
    Data1: u32,
    Data2: u16,
    Data3: u16,
    Data4: [8]u8,
};

pub const IID_NULL = GUID{ .Data1 = 0, .Data2 = 0, .Data3 = 0, .Data4 = .{ 0, 0, 0, 0, 0, 0, 0, 0 } };
pub const IID_IDISPATCH = GUID{ .Data1 = 0x00020400, .Data2 = 0, .Data3 = 0, .Data4 = .{ 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46 } };

const DISPID_PROPERTYPUT: i32 = -3;
const DISPID_VALUE: i32 = 0;
const DISPATCH_METHOD: u16 = 0x1;
const DISPATCH_PROPERTYGET: u16 = 0x2;
const DISPATCH_PROPERTYPUT: u16 = 0x4;
const DISPATCH_PROPERTYPUTREF: u16 = 0x8;

const VT_EMPTY: u16 = 0;
const VT_NULL: u16 = 1;
const VT_I2: u16 = 2;
const VT_I4: u16 = 3;
const VT_R4: u16 = 4;
const VT_R8: u16 = 5;
const VT_CY: u16 = 6;
const VT_DATE: u16 = 7;
const VT_BSTR: u16 = 8;
const VT_DISPATCH: u16 = 9;
const VT_ERROR: u16 = 10;
const VT_BOOL: u16 = 11;
const VT_VARIANT: u16 = 12;
const VT_UNKNOWN: u16 = 13;
const VT_UI1: u16 = 17;
const VT_UI2: u16 = 18;
const VT_UI4: u16 = 19;
const VT_I8: u16 = 20;
const VT_INT: u16 = 22;
const VT_UINT: u16 = 23;
const VT_ARRAY: u16 = 0x2000;

pub const Variant = extern struct {
    vt: u16 = 0,
    r1: u16 = 0,
    r2: u16 = 0,
    r3: u16 = 0,
    payload: Payload = .{ .u64_ = 0 },

    pub const Payload = extern union {
        u64_: u64,
        i64_: i64,
        f64_: f64,
        ptr: ?*anyopaque,
        bstr: ?[*:0]u16,
        i32_: i32,
        i16_: i16,
        bool_: i16,
        uint_: u32,
        data: [16]u8,
    };
};

const DISPPARAMS = extern struct {
    rgvarg: ?[*]Variant = null,
    rgdispidNamedArgs: ?[*]i32 = null,
    cArgs: u32 = 0,
    cNamedArgs: u32 = 0,
};

const EXCEPINFO = extern struct {
    wCode: u16 = 0,
    wReserved: u16 = 0,
    bstrSource: ?[*:0]u16 = null,
    bstrDescription: ?[*:0]u16 = null,
    bstrHelpFile: ?[*:0]u16 = null,
    dwHelpContext: u32 = 0,
    pvReserved: ?*anyopaque = null,
    pfnDeferredFillIn: ?*anyopaque = null,
    scode: i32 = 0,
};

const SAFEARRAYBOUND = extern struct {
    cElements: u32,
    lLbound: i32,
};

const SAFEARRAY = extern struct {
    cDims: u16,
    fFeatures: u16,
    cbElements: u32,
    cLocks: u32,
    pvData: ?*anyopaque,
    rgsabound: [1]SAFEARRAYBOUND,
};

const IDispatch = extern struct {
    lpVtbl: *const IDispatchVtbl,
};

const IDispatchVtbl = extern struct {
    QueryInterface: *const fn (*IDispatch, *const GUID, *?*anyopaque) callconv(.winapi) HRESULT,
    AddRef: *const fn (*IDispatch) callconv(.winapi) u32,
    Release: *const fn (*IDispatch) callconv(.winapi) u32,
    GetTypeInfoCount: *const fn (*IDispatch, *u32) callconv(.winapi) HRESULT,
    GetTypeInfo: *const fn (*IDispatch, u32, u32, ?*anyopaque) callconv(.winapi) HRESULT,
    GetIDsOfNames: *const fn (*IDispatch, *const GUID, [*]const ?[*:0]const u16, u32, u32, [*]i32) callconv(.winapi) HRESULT,
    Invoke: *const fn (*IDispatch, i32, *const GUID, u32, u16, *DISPPARAMS, ?*Variant, ?*EXCEPINFO, ?*u32) callconv(.winapi) HRESULT,
};

extern "ole32" fn CLSIDFromProgID(progid: [*:0]const u16, clsid: *GUID) callconv(.winapi) HRESULT;
extern "ole32" fn CoInitializeEx(pvReserved: ?*anyopaque, dwCoInit: u32) callconv(.winapi) HRESULT;
extern "ole32" fn CoUninitialize() callconv(.winapi) void;
extern "ole32" fn CoCreateInstance(rclsid: *const GUID, pUnkOuter: ?*anyopaque, dwClsContext: u32, riid: *const GUID, ppv: *?*anyopaque) callconv(.winapi) HRESULT;
extern "oleaut32" fn SysAllocStringLen(str: ?[*]const u16, ui: u32) callconv(.winapi) ?[*:0]u16;
extern "oleaut32" fn SysFreeString(bstr: ?[*:0]u16) callconv(.winapi) void;
extern "oleaut32" fn VariantClear(v: *Variant) callconv(.winapi) HRESULT;
extern "oleaut32" fn SafeArrayDestroy(psa: ?*SAFEARRAY) callconv(.winapi) HRESULT;
extern "oleaut32" fn SafeArrayCreate(vt: u16, cDims: u32, rgsabound: [*]SAFEARRAYBOUND) callconv(.winapi) ?*SAFEARRAY;
extern "oleaut32" fn SafeArrayAccessData(psa: *SAFEARRAY, ppvData: *?*anyopaque) callconv(.winapi) HRESULT;
extern "oleaut32" fn SafeArrayUnaccessData(psa: *SAFEARRAY) callconv(.winapi) HRESULT;
extern "oleaut32" fn SafeArrayGetDim(psa: *SAFEARRAY) callconv(.winapi) u32;
extern "oleaut32" fn SafeArrayGetLBound(psa: *SAFEARRAY, nDim: u32, plLbound: *i32) callconv(.winapi) HRESULT;
extern "oleaut32" fn SafeArrayGetUBound(psa: *SAFEARRAY, nDim: u32, plUbound: *i32) callconv(.winapi) HRESULT;
extern "oleaut32" fn SafeArrayGetElement(psa: *SAFEARRAY, rgIndices: [*]i32, pv: *anyopaque) callconv(.winapi) HRESULT;

var last_error_buf: [1024]u8 = undefined;
var last_error_len: usize = 0;

pub fn lastError() []const u8 {
    return last_error_buf[0..last_error_len];
}

pub fn noteError(text: []const u8) void {
    setLastErrorText(text);
}

fn setLastError(comptime fmt: []const u8, args: anytype) void {
    const s = std.fmt.bufPrint(&last_error_buf, fmt, args) catch blk: {
        break :blk last_error_buf[0..@min(last_error_len, last_error_buf.len)];
    };
    last_error_len = s.len;
}

fn setLastErrorText(text: []const u8) void {
    const n = @min(text.len, last_error_buf.len);
    @memcpy(last_error_buf[0..n], text[0..n]);
    last_error_len = n;
}

fn setComDetailError(hr: HRESULT, scode: i32) void {
    const hr_u: u32 = @bitCast(hr);
    if (hr_u == 0x80020009) {
        const sc = if (scode != 0) scode else @as(i32, @bitCast(@as(u32, 0x80004005)));
        setLastError("(-2147352567, '发生意外。', (0, None, None, None, 0, {d}), None)", .{sc});
    } else {
        setLastError("({d}, '发生意外。', (0, None, None, None, 0, {d}), None)", .{ @as(i32, @bitCast(hr)), scode });
    }
}

pub fn initCom() void {
    _ = CoInitializeEx(null, 0x2); // COINIT_APARTMENTTHREADED
}

pub fn uninitCom() void {
    CoUninitialize();
}

fn hrFailed(hr: HRESULT) bool {
    return hr < 0;
}

fn toWideAlloc(a: Allocator, s: []const u8) ![:0]const u16 {
    return std.unicode.utf8ToUtf16LeAllocZ(a, s) catch return error.OutOfMemory;
}

fn bstrToUtf8(a: Allocator, b: ?[*:0]u16) ![]const u8 {
    const p = b orelse return "";
    const slice = std.mem.span(p);
    return std.unicode.utf16LeToUtf8Alloc(a, slice) catch return error.OutOfMemory;
}

fn freeBstr(b: ?[*:0]u16) void {
    if (b != null) SysFreeString(b);
}

fn variantFromString(a: Allocator, s: []const u8) !Variant {
    const w = try toWideAlloc(a, s);
    const b = SysAllocStringLen(w.ptr, @intCast(w.len));
    if (b == null) return error.OutOfMemory;
    var v = Variant{ .vt = VT_BSTR };
    v.payload.bstr = b;
    return v;
}

pub const Obj = struct {
    p: *IDispatch,
    a: Allocator,
    owned: bool = true,

    pub fn release(self: Obj) void {
        if (self.owned) _ = self.p.lpVtbl.Release(self.p);
    }

    pub fn addRef(self: Obj) Obj {
        _ = self.p.lpVtbl.AddRef(self.p);
        return .{ .p = self.p, .a = self.a, .owned = true };
    }

    fn getDispid(self: Obj, name: []const u8) !i32 {
        const w = try toWideAlloc(self.a, name);
        var names = [1]?[*:0]const u16{w.ptr};
        var dispid: i32 = 0;
        const hr = self.p.lpVtbl.GetIDsOfNames(self.p, &IID_NULL, names[0..].ptr, 1, 0, @ptrCast(&dispid));
        if (hrFailed(hr)) {
            setLastError("member not found: {s} (0x{x})", .{ name, @as(u32, @bitCast(hr)) });
            return error.ComFailed;
        }
        return dispid;
    }

    fn tryGetDispid(self: Obj, name: []const u8) ?i32 {
        const w = toWideAlloc(self.a, name) catch return null;
        var names = [1]?[*:0]const u16{w.ptr};
        var dispid: i32 = 0;
        const hr = self.p.lpVtbl.GetIDsOfNames(self.p, &IID_NULL, names[0..].ptr, 1, 0, @ptrCast(&dispid));
        if (hrFailed(hr)) return null;
        return dispid;
    }

    fn getParamDispid(self: Obj, method: []const u8, param_name: []const u8) !i32 {
        const wm = try toWideAlloc(self.a, method);
        const wp = try toWideAlloc(self.a, param_name);
        var names = [2]?[*:0]const u16{ wm.ptr, wp.ptr };
        var ids: [2]i32 = .{ 0, 0 };
        var hr = self.p.lpVtbl.GetIDsOfNames(self.p, &IID_NULL, names[0..].ptr, 2, 0, @ptrCast(&ids));
        if (hrFailed(hr)) {
            // try single-name lookup as fallback
            var single = [1]?[*:0]const u16{wp.ptr};
            var one: i32 = 0;
            hr = self.p.lpVtbl.GetIDsOfNames(self.p, &IID_NULL, single[0..].ptr, 1, 0, @ptrCast(&one));
            if (!hrFailed(hr)) return one;
            setLastError("parameter not found: {s}.{s} (0x{x})", .{ method, param_name, @as(u32, @bitCast(hr)) });
            return error.ComFailed;
        }
        return ids[1];
    }

    fn invokeFull(self: Obj, method: []const u8, dispid: i32, flags: u16, pos: []const Arg, named: []const Named) !Value {
        const total = pos.len + named.len;
        var vars: []Variant = try self.a.alloc(Variant, total);
        defer self.a.free(vars);
        for (vars) |*v| v.* = Variant{};

        var named_ids: []i32 = try self.a.alloc(i32, named.len);
        defer self.a.free(named_ids);

        var cleanup_named: usize = 0;
        errdefer {
            var i: usize = 0;
            while (i < cleanup_named) : (i += 1) _ = VariantClear(&vars[i]);
        }

        for (named, 0..) |n, i| {
            const id = if (method.len > 0) try self.getParamDispid(method, n.name) else try self.getDispid(n.name);
            named_ids[i] = id;
            vars[i] = try argToVariant(self.a, n.arg);
            cleanup_named += 1;
        }
        var cleanup_pos: usize = 0;
        errdefer {
            var i: usize = named.len;
            while (i < named.len + cleanup_pos) : (i += 1) _ = VariantClear(&vars[i]);
        }
        for (pos, 0..) |arg, i| {
            const idx = named.len + (pos.len - 1 - i);
            vars[idx] = try argToVariant(self.a, arg);
            cleanup_pos += 1;
        }

        var params = DISPPARAMS{
            .rgvarg = if (total > 0) vars.ptr else null,
            .rgdispidNamedArgs = if (named.len > 0) named_ids.ptr else null,
            .cArgs = @intCast(total),
            .cNamedArgs = @intCast(named.len),
        };
        var result = Variant{};
        var ex = EXCEPINFO{};
        var arg_err: u32 = 0;
        const hr = self.p.lpVtbl.Invoke(self.p, dispid, &IID_NULL, 0, flags, &params, &result, &ex, &arg_err);
        // clear input variants
        for (vars) |*v| _ = VariantClear(v);
        if (hrFailed(hr)) {
            if (ex.bstrDescription) |desc| {
                const msg = bstrToUtf8(self.a, desc) catch "COM exception";
                if (msg.len > 0) {
                    setLastErrorText(msg);
                } else {
                    setComDetailError(hr, ex.scode);
                }
                freeBstr(ex.bstrDescription);
            } else if (hr == @as(i32, @bitCast(@as(u32, 0x80020009)))) {
                setComDetailError(hr, ex.scode);
            } else if (ex.bstrSource) |src| {
                const msg = bstrToUtf8(self.a, src) catch "COM exception";
                setLastErrorText(msg);
                freeBstr(ex.bstrSource);
            } else {
                setLastError("COM invoke failed: 0x{x} (argErr={d})", .{ @as(u32, @bitCast(hr)), arg_err });
            }
            if (ex.bstrSource != null and ex.bstrDescription != null) freeBstr(ex.bstrSource);
            if (ex.bstrHelpFile != null) freeBstr(ex.bstrHelpFile);
            return error.ComFailed;
        }
        if (ex.bstrSource != null) freeBstr(ex.bstrSource);
        if (ex.bstrDescription != null) freeBstr(ex.bstrDescription);
        if (ex.bstrHelpFile != null) freeBstr(ex.bstrHelpFile);
        return variantToValue(self.a, &result);
    }

    pub fn get(self: Obj, name: []const u8) !Value {
        const id = try self.getDispid(name);
        return self.invokeFull(name, id, DISPATCH_PROPERTYGET, &.{}, &.{});
    }

    pub fn getObj(self: Obj, name: []const u8) !Obj {
        const v = try self.get(name);
        return switch (v) {
            .obj => |o| o,
            else => {
                setLastError("property {s} is not an object", .{name});
                return error.ComFailed;
            },
        };
    }

    pub fn getWith(self: Obj, name: []const u8, pos: []const Arg, named: []const Named) !Value {
        const id = try self.getDispid(name);
        return self.invokeFull(name, id, DISPATCH_PROPERTYGET, pos, named);
    }

    pub fn call(self: Obj, name: []const u8, pos: []const Arg) !Value {
        const id = try self.getDispid(name);
        return self.invokeFull(name, id, DISPATCH_METHOD | DISPATCH_PROPERTYGET, pos, &.{});
    }

    pub fn callNamed(self: Obj, name: []const u8, named: []const Named) !Value {
        const id = try self.getDispid(name);
        return self.invokeFull(name, id, DISPATCH_METHOD | DISPATCH_PROPERTYGET, &.{}, named);
    }

    pub fn callFull(self: Obj, name: []const u8, pos: []const Arg, named: []const Named) !Value {
        const id = try self.getDispid(name);
        return self.invokeFull(name, id, DISPATCH_METHOD | DISPATCH_PROPERTYGET, pos, named);
    }

    pub fn callObj(self: Obj, name: []const u8, pos: []const Arg) !Obj {
        const v = try self.call(name, pos);
        return switch (v) {
            .obj => |o| o,
            else => {
                setLastError("method {s} did not return an object", .{name});
                return error.ComFailed;
            },
        };
    }

    pub fn callNamedObj(self: Obj, name: []const u8, named: []const Named) !Obj {
        const v = try self.callNamed(name, named);
        return switch (v) {
            .obj => |o| o,
            else => {
                setLastError("method {s} did not return an object", .{name});
                return error.ComFailed;
            },
        };
    }

    pub fn set(self: Obj, name: []const u8, val: Arg) !void {
        return self.setWith(name, val, &.{});
    }

    pub fn setWith(self: Obj, name: []const u8, val: Arg, pos: []const Arg) !void {
        const id = try self.getDispid(name);
        const total = pos.len + 1;
        var vars: []Variant = try self.a.alloc(Variant, total);
        defer self.a.free(vars);
        for (vars) |*v| v.* = Variant{};
        var ids: [1]i32 = .{DISPID_PROPERTYPUT};
        vars[0] = try argToVariant(self.a, val);
        for (pos, 0..) |arg, i| {
            vars[1 + (pos.len - 1 - i)] = try argToVariant(self.a, arg);
        }
        var params = DISPPARAMS{
            .rgvarg = vars.ptr,
            .rgdispidNamedArgs = &ids,
            .cArgs = @intCast(total),
            .cNamedArgs = 1,
        };
        var result = Variant{};
        var ex = EXCEPINFO{};
        var arg_err: u32 = 0;
        const hr = self.p.lpVtbl.Invoke(self.p, id, &IID_NULL, 0, DISPATCH_PROPERTYPUT, &params, &result, &ex, &arg_err);
        for (vars) |*v| _ = VariantClear(v);
        if (hrFailed(hr)) {
            if (hr == -2147352570) { // DISP_E_MEMBERNOTFOUND
                // some props require PROPERTYPUTREF
                const hr2 = self.p.lpVtbl.Invoke(self.p, id, &IID_NULL, 0, DISPATCH_PROPERTYPUTREF, &params, &result, &ex, &arg_err);
                if (!hrFailed(hr2)) return;
            }
            if (ex.bstrDescription) |desc| {
                const msg = bstrToUtf8(self.a, desc) catch "COM exception";
                setLastErrorText(msg);
                freeBstr(desc);
            } else setLastError("COM property put failed: {s} (0x{x})", .{ name, @as(u32, @bitCast(hr)) });
            if (ex.bstrSource != null) freeBstr(ex.bstrSource);
            if (ex.bstrHelpFile != null) freeBstr(ex.bstrHelpFile);
            return error.ComFailed;
        }
        if (ex.bstrSource != null) freeBstr(ex.bstrSource);
        if (ex.bstrDescription != null) freeBstr(ex.bstrDescription);
        if (ex.bstrHelpFile != null) freeBstr(ex.bstrHelpFile);
    }

    pub fn item(self: Obj, args: []const Arg) !Obj {
        const v = try self.itemVal(args);
        return switch (v) {
            .obj => |o| o,
            else => {
                setLastError("item is not an object", .{});
                return error.ComFailed;
            },
        };
    }

    pub fn itemVal(self: Obj, args: []const Arg) !Value {
        var id: i32 = undefined;
        if (self.tryGetDispid("Item")) |d| {
            id = d;
        } else {
            id = DISPID_VALUE;
        }
        return self.invokeFull(if (id == DISPID_VALUE) "" else "Item", id, DISPATCH_PROPERTYGET | DISPATCH_METHOD, args, &.{});
    }

    pub fn count(self: Obj) !i64 {
        const v = try self.get("Count");
        return valueAsInt(v);
    }

    pub fn text(self: Obj) ![]const u8 {
        const v = try self.get("Text");
        return valueAsString(self.a, v);
    }

    pub fn toStringVal(self: Obj) ![]const u8 {
        return self.text();
    }
};

pub const Arg = union(enum) {
    empty,
    null_,
    int: i64,
    float: f64,
    boolean: bool,
    string: []const u8,
    obj: Obj,
    arr: []const Arg,
};

pub fn ai(v: i64) Arg {
    return .{ .int = v };
}
pub fn af(v: f64) Arg {
    return .{ .float = v };
}
pub fn ab(v: bool) Arg {
    return .{ .boolean = v };
}
pub fn as(v: []const u8) Arg {
    return .{ .string = v };
}
pub fn ao(v: Obj) Arg {
    return .{ .obj = v };
}

pub const Named = struct {
    name: []const u8,
    arg: Arg,
};

pub fn narg(name: []const u8, arg: Arg) Named {
    return .{ .name = name, .arg = arg };
}

fn argToVariant(a: Allocator, arg: Arg) !Variant {
    switch (arg) {
        .empty => return Variant{ .vt = VT_EMPTY },
        .null_ => return Variant{ .vt = VT_NULL },
        .int => |i| {
            var v = Variant{};
            if (i >= std.math.minInt(i32) and i <= std.math.maxInt(i32)) {
                v.vt = VT_I4;
                v.payload.i32_ = @intCast(i);
            } else {
                v.vt = VT_R8;
                v.payload.f64_ = @floatFromInt(i);
            }
            return v;
        },
        .float => |f| {
            var v = Variant{ .vt = VT_R8 };
            v.payload.f64_ = f;
            return v;
        },
        .boolean => |b| {
            var v = Variant{ .vt = VT_BOOL };
            v.payload.bool_ = if (b) -1 else 0;
            return v;
        },
        .string => |s| return variantFromString(a, s),
        .obj => |o| {
            var v = Variant{ .vt = VT_DISPATCH };
            _ = o.p.lpVtbl.AddRef(o.p);
            v.payload.ptr = @ptrCast(o.p);
            return v;
        },
        .arr => |items| {
            // nested arrays: detect 2D (rows of arrays)
            const rows: usize = items.len;
            var cols: usize = 0;
            var is_2d = false;
            if (rows > 0) {
                switch (items[0]) {
                    .arr => |r| {
                        cols = r.len;
                        is_2d = true;
                    },
                    else => {},
                }
            }
            if (is_2d) {
                if (rows == 0 or cols == 0) return Variant{ .vt = VT_EMPTY };
                var bounds = [2]SAFEARRAYBOUND{
                    .{ .cElements = @intCast(cols), .lLbound = 0 },
                    .{ .cElements = @intCast(rows), .lLbound = 0 },
                };
                const psa = SafeArrayCreate(VT_VARIANT, 2, &bounds) orelse return error.OutOfMemory;
                var data: ?*anyopaque = null;
                _ = SafeArrayAccessData(psa, &data);
                const pdata: [*]Variant = @ptrCast(@alignCast(data.?));
                var r: usize = 0;
                while (r < rows) : (r += 1) {
                    const row = items[r].arr;
                    var c: usize = 0;
                    while (c < cols) : (c += 1) {
                        const inner = if (c < row.len) row[c] else Arg{ .empty = {} };
                        pdata[c * rows + r] = try argToVariant(a, inner);
                    }
                }
                _ = SafeArrayUnaccessData(psa);
                var v = Variant{ .vt = VT_ARRAY | VT_VARIANT };
                v.payload.ptr = @ptrCast(psa);
                return v;
            }
            if (rows == 0) return Variant{ .vt = VT_EMPTY };
            var bounds = [1]SAFEARRAYBOUND{.{ .cElements = @intCast(rows), .lLbound = 0 }};
            const psa = SafeArrayCreate(VT_VARIANT, 1, &bounds) orelse return error.OutOfMemory;
            var data: ?*anyopaque = null;
            _ = SafeArrayAccessData(psa, &data);
            const pdata: [*]Variant = @ptrCast(@alignCast(data.?));
            for (items, 0..) |item_arg, i| {
                pdata[i] = try argToVariant(a, item_arg);
            }
            _ = SafeArrayUnaccessData(psa);
            var v = Variant{ .vt = VT_ARRAY | VT_VARIANT };
            v.payload.ptr = @ptrCast(psa);
            return v;
        },
    }
}

pub const Value = union(enum) {
    empty,
    null,
    int: i64,
    float: f64,
    boolean: bool,
    string: []const u8,
    obj: Obj,
    array: []Value,

    pub fn asInt(self: Value) ?i64 {
        return switch (self) {
            .int => |i| i,
            .float => |f| @intFromFloat(f),
            .boolean => |b| if (b) @as(i64, -1) else 0,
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
            .boolean => |b| b,
            .int => |i| i != 0,
            .float => |f| f != 0,
            else => null,
        };
    }

    pub fn asString(self: Value) ?[]const u8 {
        return switch (self) {
            .string => |s| s,
            else => null,
        };
    }

    pub fn asObj(self: Value) ?Obj {
        return switch (self) {
            .obj => |o| o,
            else => null,
        };
    }
};

pub fn valueAsInt(v: Value) !i64 {
    return v.asInt() orelse {
        setLastError("expected integer value", .{});
        return error.ComFailed;
    };
}

pub fn valueAsFloat(v: Value) !f64 {
    return v.asFloat() orelse {
        setLastError("expected numeric value", .{});
        return error.ComFailed;
    };
}

pub fn valueAsString(a: Allocator, v: Value) ![]const u8 {
    return switch (v) {
        .string => |s| s,
        .int => |i| std.fmt.allocPrint(a, "{d}", .{i}) catch return error.OutOfMemory,
        .float => |f| blk: {
            if (f == @floor(f) and @abs(f) < 1e15) break :blk std.fmt.allocPrint(a, "{d}", .{@as(i64, @intFromFloat(f))}) catch return error.OutOfMemory;
            break :blk std.fmt.allocPrint(a, "{d}", .{f}) catch return error.OutOfMemory;
        },
        .boolean => |b| if (b) "True" else "False",
        .empty, .null => "",
        else => {
            setLastError("value cannot be converted to string", .{});
            return error.ComFailed;
        },
    };
}

pub fn valueToJson(a: Allocator, v: Value) !@import("json.zig").Value {
    const J = @import("json.zig");
    switch (v) {
        .empty, .null => return .null,
        .int => |i| return .{ .int = i },
        .float => |f| return .{ .float = f },
        .boolean => |b| return .{ .bool = b },
        .string => |s| return .{ .string = s },
        .array => |arr| {
            var list: std.ArrayList(J.Value) = .empty;
            for (arr) |item| try list.append(a, try valueToJson(a, item));
            return .{ .array = list.items };
        },
        .obj => |o| {
            const name = o.get("Name") catch return .{ .string = "<object>" };
            const ns = valueAsString(a, name) catch return .{ .string = "<object>" };
            return .{ .string = ns };
        },
    }
}

fn civilFromDays(days_in: i64) struct { y: i64, m: i64, d: i64 } {
    const z = days_in + 719468;
    const era = @divFloor(if (z >= 0) z else z - 146096, 146097);
    const doe = z - era * 146097;
    const yoe = @divFloor(doe - @divFloor(doe, 1460) + @divFloor(doe, 36524) - @divFloor(doe, 146096), 365);
    var y = yoe + era * 400;
    const doy = doe - (365 * yoe + @divFloor(yoe, 4) - @divFloor(yoe, 100));
    const mp = @divFloor(5 * doy + 2, 153);
    const d = doy - @divFloor(153 * mp + 2, 5) + 1;
    const m = mp + (if (mp < 10) @as(i64, 3) else -9);
    if (m <= 2) y += 1;
    return .{ .y = y, .m = m, .d = d };
}

fn formatOleDate(a: Allocator, f: f64) ![]const u8 {
    if (!std.math.isFinite(f)) return std.fmt.allocPrint(a, "{d}", .{f});
    var days: i64 = @intFromFloat(@floor(f));
    const frac = f - @floor(f);
    var total_us: i64 = @intFromFloat(@round(frac * 86400.0 * 1000000.0));
    if (total_us >= 86400 * 1000000) {
        days += 1;
        total_us -= 86400 * 1000000;
    }
    if (total_us < 0) total_us = 0;
    const days_1970 = days - 25569;
    const civ = civilFromDays(days_1970);
    const total_sec = @divFloor(total_us, 1000000);
    const micro = @mod(total_us, 1000000);
    const hh = @divFloor(total_sec, 3600);
    const mm = @divFloor(@mod(total_sec, 3600), 60);
    const ss = @mod(total_sec, 60);
    const yy: u64 = @intCast(@max(civ.y, 0));
    const mo: u64 = @intCast(@max(civ.m, 0));
    const dd: u64 = @intCast(@max(civ.d, 0));
    const hh_u: u64 = @intCast(@max(hh, 0));
    const mm_u: u64 = @intCast(@max(mm, 0));
    const ss_u: u64 = @intCast(@max(ss, 0));
    const us_u: u64 = @intCast(@max(micro, 0));
    if (micro != 0) {
        return std.fmt.allocPrint(a, "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}.{d:0>6}+00:00", .{ yy, mo, dd, hh_u, mm_u, ss_u, us_u });
    }
    return std.fmt.allocPrint(a, "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}+00:00", .{ yy, mo, dd, hh_u, mm_u, ss_u });
}

fn variantToValue(a: Allocator, v: *Variant) anyerror!Value {
    const base = v.vt & ~@as(u16, 0x4000);
    if ((v.vt & VT_ARRAY) != 0) {
        const psa: *SAFEARRAY = @ptrCast(@alignCast(v.payload.ptr orelse return .empty));
        return safeArrayToValue(a, psa);
    }
    switch (base) {
        VT_EMPTY => return .empty,
        VT_NULL => return .null,
        VT_I2 => return .{ .int = v.payload.i16_ },
        VT_I4, VT_INT => return .{ .int = v.payload.i32_ },
        VT_UI2 => return .{ .int = @as(i64, @as(u16, @bitCast(v.payload.i16_))) },
        VT_UI4, VT_UINT => return .{ .int = @as(i64, @as(u32, @bitCast(v.payload.i32_))) },
        VT_UI1 => return .{ .int = @as(u8, @truncate(v.payload.u64_)) },
        VT_I8, VT_CY => return .{ .int = v.payload.i64_ },
        VT_R4 => return .{ .float = @as(f32, @bitCast(@as(u32, @truncate(v.payload.u64_)))) },
        VT_R8 => return .{ .float = v.payload.f64_ },
        VT_DATE => return .{ .string = try formatOleDate(a, v.payload.f64_) },
        VT_BOOL => return .{ .boolean = v.payload.bool_ != 0 },
        VT_BSTR => {
            const s = try bstrToUtf8(a, v.payload.bstr);
            freeBstr(v.payload.bstr);
            v.payload.bstr = null;
            v.vt = VT_EMPTY;
            return .{ .string = s };
        },
        VT_DISPATCH, VT_UNKNOWN => {
            const raw = v.payload.ptr orelse return .null;
            const p: *IDispatch = @ptrCast(@alignCast(raw));
            v.payload.ptr = null;
            v.vt = VT_EMPTY;
            return .{ .obj = .{ .p = p, .a = a, .owned = true } };
        },
        VT_ERROR => {
            const scode: u32 = @bitCast(v.payload.i32_);
            const err_text = switch (scode) {
                0x800A07D0 => "#NULL!",
                0x800A07D1 => "#DIV/0!",
                0x800A07D2 => "#VALUE!",
                0x800A07D3 => "#REF!",
                0x800A07D4 => "#NAME?",
                0x800A07D5 => "#NUM!",
                0x800A07D6 => "#N/A",
                else => null,
            };
            if (err_text) |t| return .{ .string = t };
            return .{ .int = v.payload.i32_ };
        },
        else => {
            setLastError("unsupported VARIANT type: {d}", .{v.vt});
            return error.ComFailed;
        },
    }
}

fn scalarFromVariant(a: Allocator, v: *Variant) !Value {
    return variantToValue(a, v);
}

fn safeArrayToValue(a: Allocator, psa: *SAFEARRAY) anyerror!Value {
    const dims = psa.cDims;
    const bounds_ptr: [*]SAFEARRAYBOUND = @ptrCast(&psa.rgsabound);
    var total: usize = 1;
    var i: usize = 0;
    while (i < dims) : (i += 1) total *= bounds_ptr[i].cElements;
    var data: ?*anyopaque = null;
    const hr = SafeArrayAccessData(psa, &data);
    if (hrFailed(hr)) {
        setLastError("SafeArrayAccessData failed", .{});
        return error.ComFailed;
    }
    defer _ = SafeArrayUnaccessData(psa);
    const pdata: [*]Variant = @ptrCast(@alignCast(data.?));
    if (dims <= 1) {
        var list: std.ArrayList(Value) = .empty;
        i = 0;
        while (i < total) : (i += 1) {
            var tmp = pdata[i];
            // do not free underlying SAFEARRAY elements here; copy scalar
            const val = try variantToValue(a, &tmp);
            try list.append(a, val);
        }
        return .{ .array = list.items };
    }
    if (dims == 2) {
        const n0 = bounds_ptr[0].cElements;
        const n1 = bounds_ptr[1].cElements;
        // WPS/Excel 2D SAFEARRAY stores data column-major: bounds[0]=cols, bounds[1]=rows
        var rows_list: std.ArrayList(Value) = .empty;
        var r: usize = 0;
        while (r < n1) : (r += 1) {
            var row_list: std.ArrayList(Value) = .empty;
            var c: usize = 0;
            while (c < n0) : (c += 1) {
                var tmp = pdata[c * n1 + r];
                const val = try variantToValue(a, &tmp);
                try row_list.append(a, val);
            }
            try rows_list.append(a, .{ .array = row_list.items });
        }
        return .{ .array = rows_list.items };
    }
    return .null;
}

pub fn createApp(a: Allocator, progid: []const u8) !Obj {
    var clsid = GUID{ .Data1 = 0, .Data2 = 0, .Data3 = 0, .Data4 = .{ 0, 0, 0, 0, 0, 0, 0, 0 } };
    const w = try toWideAllocZ(a, progid);
    const hr = CLSIDFromProgID(w.ptr, &clsid);
    if (hrFailed(hr)) {
        setLastError("CLSIDFromProgID failed for {s}: 0x{x}", .{ progid, @as(u32, @bitCast(hr)) });
        return error.ComFailed;
    }
    var raw: ?*anyopaque = null;
    const hr2 = CoCreateInstance(&clsid, null, 0x17, &IID_IDISPATCH, &raw);
    if (hrFailed(hr2)) {
        setLastError("CoCreateInstance failed for {s}: 0x{x}", .{ progid, @as(u32, @bitCast(hr2)) });
        return error.ComFailed;
    }
    const p: *IDispatch = @ptrCast(@alignCast(raw.?));
    return .{ .p = p, .a = a, .owned = true };
}

fn toWideAllocZ(a: Allocator, s: []const u8) ![:0]const u16 {
    return std.unicode.utf8ToUtf16LeAllocZ(a, s) catch return error.OutOfMemory;
}

comptime {
    if (@sizeOf(Variant) != 24) @compileError("Variant size mismatch");
    if (@sizeOf(DISPPARAMS) != 24) @compileError("DISPPARAMS size mismatch");
}
