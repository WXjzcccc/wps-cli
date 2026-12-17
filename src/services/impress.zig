const std = @import("std");
const ctxmod = @import("../ctx.zig");
const com = @import("../com.zig");
const J = @import("../json.zig");
const common = @import("common.zig");
const Ctx = ctxmod.Ctx;
const Session = common.Session;

fn comErr(c: *Ctx, e: anyerror, op: []const u8) anyerror {
    if (e == error.Cli) return e;
    return common.comFail(c, op);
}

pub fn newPres(c: *Ctx, output: ?[]const u8) ![]const u8 {
    var s = try common.start(c, "impress");
    defer common.stop(c, &s);
    const pres_col = s.app.getObj("Presentations") catch |e| return comErr(c, e, "Presentations");
    defer pres_col.release();
    const pres_v = pres_col.call("Add", &.{}) catch |e| return comErr(c, e, "Presentations.Add");
    const pres = switch (pres_v) { .obj => |o| o, else => return c.fail("ComCallError", 30, "", "WPS 操作失败: Presentations.Add", .{}) };
    defer pres.release();
    if (output) |out| _ = pres.call("SaveAs", &.{com.as(out)}) catch |e| return comErr(c, e, "SaveAs");
    const full = pres.get("FullName") catch |e| return comErr(c, e, "FullName");
    const res = common.valueText(c.a, full) catch |e| return comErr(c, e, "FullName");
    _ = pres.call("Close", &.{}) catch {};
    return res;
}

pub fn openSession(c: *Ctx, path: []const u8, readonly: bool) !Session {
    var s = try common.start(c, "impress");
    errdefer common.stop(c, &s);
    const pres = common.openImpressPres(s.app, path, readonly) catch |e| return comErr(c, e, "Presentations.Open");
    pres.release();
    return s;
}

pub fn savePres(c: *Ctx, app: com.Obj, path: ?[]const u8) ![]const u8 {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    if (path) |p| {
        _ = pres.call("SaveAs", &.{com.as(p)}) catch |e| return comErr(c, e, "SaveAs");
    } else {
        _ = pres.call("Save", &.{}) catch |e| return comErr(c, e, "Save");
    }
    const full = pres.get("FullName") catch |e| return comErr(c, e, "FullName");
    return common.valueText(c.a, full) catch |e| return comErr(c, e, "FullName");
}

fn presProp(c: *Ctx, pres: com.Obj, name: []const u8) !com.Value {
    const prop = pres.call("BuiltInDocumentProperties", &.{com.as(name)}) catch {
        return pres.call("BuiltinDocumentProperties", &.{com.as(name)}) catch |e| return comErr(c, e, "BuiltInDocumentProperties");
    };
    const obj = switch (prop) { .obj => |o| o, else => return .null };
    defer obj.release();
    return obj.get("Value") catch |e| return comErr(c, e, "Value");
}

pub fn info(c: *Ctx, path: []const u8) !J.Value {
    var s = try common.start(c, "impress");
    defer common.stop(c, &s);
    const pres = common.openImpressPres(s.app, path, true) catch |e| return comErr(c, e, "Presentations.Open");
    defer {
        _ = pres.call("Close", &.{}) catch {};
        pres.release();
    }
    const out = try J.newObj(c.a);
    const full = pres.get("FullName") catch |e| return comErr(c, e, "FullName");
    try out.put(c.a, "path", .{ .string = try common.valueText(c.a, full) });
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    try out.put(c.a, "slides", .{ .int = slides.count() catch |e| return comErr(c, e, "Slides.Count") });
    const title = try presProp(c, pres, "Title");
    try out.put(c.a, "title", .{ .string = common.valueText(c.a, title) catch "" });
    const author = try presProp(c, pres, "Author");
    try out.put(c.a, "author", .{ .string = common.valueText(c.a, author) catch "" });
    return out;
}

fn shapeTitleText(c: *Ctx, shape: com.Obj) []const u8 {
    const tf = shape.getObj("TextFrame") catch return "";
    defer tf.release();
    const tr = tf.getObj("TextRange") catch return "";
    defer tr.release();
    const tv = tr.get("Text") catch return "";
    return common.valueText(c.a, tv) catch "";
}

fn shapePlaceholderType(shape: com.Obj) ?i64 {
    const has_tf = shape.get("HasTextFrame") catch return null;
    if (!(has_tf.asBool() orelse false)) return null;
    const phf = shape.getObj("PlaceholderFormat") catch return null;
    defer phf.release();
    const tv = phf.get("Type") catch return null;
    return tv.asInt();
}

fn shapeIsTitlePlaceholder(shape: com.Obj) bool {
    const t = shapePlaceholderType(shape) orelse return false;
    return t == 1;
}

pub fn slideList(c: *Ctx, app: com.Obj) !J.Value {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const cnt = slides.count() catch |e| return comErr(c, e, "Slides.Count");
    var list: std.ArrayList(J.Value) = .empty;
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        const sl = slides.item(&.{com.ai(i)}) catch |e| return comErr(c, e, "Slides(Item)");
        defer sl.release();
        var title: []const u8 = "";
        if (sl.getObj("Shapes")) |shapes| {
            defer shapes.release();
            const sc = shapes.count() catch 0;
            var j: i64 = 1;
            while (j <= sc) : (j += 1) {
                const shape = shapes.item(&.{com.ai(j)}) catch continue;
                defer shape.release();
                if (shapeIsTitlePlaceholder(shape)) {
                    title = try common.slicePrefix(c.a, shapeTitleText(c, shape), 50);
                    break;
                }
            }
        } else |_| {}
        var has_notes = false;
        if (notesText(c, sl)) |nt| has_notes = common.trimWs(nt).len > 0 else |_| {}
        const o = try J.newObj(c.a);
        try o.put(c.a, "index", .{ .int = i });
        try o.put(c.a, "title", .{ .string = title });
        const layout_v = sl.get("Layout") catch null;
        try o.put(c.a, "layout", if (layout_v) |lv| try com.valueToJson(c.a, lv) else .null);
        try o.put(c.a, "has_notes", .{ .bool = has_notes });
        try list.append(c.a, o);
    }
    return .{ .array = list.items };
}

fn notesText(c: *Ctx, sl: com.Obj) ![]const u8 {
    const np = try sl.getObj("NotesPage");
    defer np.release();
    const shapes = try np.getObj("Shapes");
    defer shapes.release();
    const ph_v = try shapes.call("Placeholders", &.{com.ai(2)});
    const ph = switch (ph_v) { .obj => |o| o, else => return "" };
    defer ph.release();
    const tf = try ph.getObj("TextFrame");
    defer tf.release();
    const tr = try tf.getObj("TextRange");
    defer tr.release();
    const tv = try tr.get("Text");
    return common.valueText(c.a, tv) catch "";
}

pub fn slideAdd(c: *Ctx, app: com.Obj, layout: i64, at: ?i64, title: []const u8) !i64 {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const cnt = slides.count() catch |e| return comErr(c, e, "Slides.Count");
    const idx: i64 = if (at) |a| (if (a != 0) a else cnt + 1) else cnt + 1;
    const sl_v = slides.call("Add", &.{ com.ai(idx), com.ai(layout) }) catch |e| return comErr(c, e, "Slides.Add");
    const sl = switch (sl_v) { .obj => |o| o, else => return c.fail("ComCallError", 30, "", "WPS 操作失败: Slides.Add", .{}) };
    defer sl.release();
    if (title.len > 0) {
        if (sl.getObj("Shapes")) |shapes| {
            defer shapes.release();
            const sc = shapes.count() catch 0;
            var j: i64 = 1;
            while (j <= sc) : (j += 1) {
                const shape = shapes.item(&.{com.ai(j)}) catch continue;
                defer shape.release();
                if (shapeIsTitlePlaceholder(shape)) {
                    setShapeText(shape, title) catch {};
                    break;
                }
            }
        } else |_| {}
    }
    return idx;
}

fn setShapeText(shape: com.Obj, text: []const u8) !void {
    const tf = try shape.getObj("TextFrame");
    defer tf.release();
    const tr = try tf.getObj("TextRange");
    defer tr.release();
    try tr.set("Text", com.as(text));
}

pub fn slideDelete(c: *Ctx, app: com.Obj, index: i64) !void {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const sl = slides.item(&.{com.ai(index)}) catch |e| return comErr(c, e, "Slides(Item)");
    defer sl.release();
    _ = sl.call("Delete", &.{}) catch |e| return comErr(c, e, "Slide.Delete");
}

pub fn textSet(c: *Ctx, app: com.Obj, slide_idx: i64, placeholder: []const u8, text: []const u8) !void {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const sl = slides.item(&.{com.ai(slide_idx)}) catch |e| return comErr(c, e, "Slides(Item)");
    defer sl.release();
    const ph_type: i64 = if (std.mem.eql(u8, placeholder, "body")) 2 else if (std.mem.eql(u8, placeholder, "subtitle")) 3 else 1;
    const shapes = sl.getObj("Shapes") catch |e| return comErr(c, e, "Slide.Shapes");
    defer shapes.release();
    const sc = shapes.count() catch 0;
    var j: i64 = 1;
    while (j <= sc) : (j += 1) {
        const shape = shapes.item(&.{com.ai(j)}) catch continue;
        defer shape.release();
        const t = shapePlaceholderType(shape) orelse continue;
        if (t == ph_type) {
            setShapeText(shape, text) catch |e| return comErr(c, e, "TextRange.Text");
            break;
        }
    }
}

pub fn textGet(c: *Ctx, app: com.Obj, slide_idx: i64) ![]const u8 {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const sl = slides.item(&.{com.ai(slide_idx)}) catch |e| return comErr(c, e, "Slides(Item)");
    defer sl.release();
    const shapes = sl.getObj("Shapes") catch |e| return comErr(c, e, "Slide.Shapes");
    defer shapes.release();
    const sc = shapes.count() catch 0;
    var texts: std.ArrayList([]const u8) = .empty;
    var j: i64 = 1;
    while (j <= sc) : (j += 1) {
        const shape = shapes.item(&.{com.ai(j)}) catch continue;
        defer shape.release();
        const has_tf = shape.get("HasTextFrame") catch continue;
        if (!(has_tf.asBool() orelse false)) continue;
        const tf = shape.getObj("TextFrame") catch continue;
        defer tf.release();
        const tr = tf.getObj("TextRange") catch continue;
        defer tr.release();
        const tv = tr.get("Text") catch continue;
        try texts.append(c.a, common.valueText(c.a, tv) catch "");
    }
    return std.mem.join(c.a, "\n", texts.items);
}

pub fn imageInsert(c: *Ctx, app: com.Obj, slide_idx: i64, image_path: []const u8, left: f64, top: f64, width: ?f64, height: ?f64) !void {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const sl = slides.item(&.{com.ai(slide_idx)}) catch |e| return comErr(c, e, "Slides(Item)");
    defer sl.release();
    const shapes = sl.getObj("Shapes") catch |e| return comErr(c, e, "Slide.Shapes");
    defer shapes.release();
    const shape_v = shapes.call("AddPicture", &.{ com.as(image_path), com.ab(true), com.ab(true), com.af(left), com.af(top) }) catch |e| return comErr(c, e, "Shapes.AddPicture");
    const shape = switch (shape_v) { .obj => |o| o, else => return };
    defer shape.release();
    if (width) |w| shape.set("Width", com.af(w)) catch {};
    if (height) |h| shape.set("Height", com.af(h)) catch {};
}

pub fn exportPdf(c: *Ctx, app: com.Obj, output: []const u8) !void {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    _ = pres.call("SaveAs", &.{ com.as(output), com.ai(32) }) catch |e| return comErr(c, e, "SaveAs");
}

pub fn refresh(c: *Ctx, app: com.Obj) !J.Value {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const out = try J.newObj(c.a);
    var actions: std.ArrayList(J.Value) = .empty;
    const act = try J.newObj(c.a);
    try act.put(c.a, "action", .{ .string = "update_links" });
    if (pres.call("UpdateLinks", &.{})) |_| {
        try act.put(c.a, "status", .{ .string = "ok" });
    } else |_| {
        try act.put(c.a, "status", .{ .string = "error" });
        try act.put(c.a, "message", .{ .string = com.lastError() });
    }
    try actions.append(c.a, act);
    try out.put(c.a, "actions", .{ .array = actions.items });
    return out;
}

pub fn summarize(c: *Ctx, app: com.Obj) !J.Value {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const out = try J.newObj(c.a);
    const meta = try J.newObj(c.a);
    const title_v = try presProp(c, pres, "Title");
    try meta.put(c.a, "title", .{ .string = common.valueText(c.a, title_v) catch "" });
    const author_v = try presProp(c, pres, "Author");
    try meta.put(c.a, "author", .{ .string = common.valueText(c.a, author_v) catch "" });
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const cnt = slides.count() catch 0;
    try meta.put(c.a, "slides", .{ .int = cnt });
    try out.put(c.a, "metadata", meta);

    var slides_list: std.ArrayList(J.Value) = .empty;
    var total_shapes: i64 = 0;
    var total_notes: i64 = 0;
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        const sl = slides.item(&.{com.ai(i)}) catch continue;
        defer sl.release();
        var title: []const u8 = "";
        var shape_count: i64 = 0;
        if (sl.getObj("Shapes")) |shapes| {
            defer shapes.release();
            shape_count = shapes.count() catch 0;
            total_shapes += shape_count;
            var j: i64 = 1;
            while (j <= shape_count) : (j += 1) {
                const shape = shapes.item(&.{com.ai(j)}) catch continue;
                defer shape.release();
                if (shapeIsTitlePlaceholder(shape)) {
                    title = try common.slicePrefix(c.a, common.trimWs(shapeTitleText(c, shape)), 80);
                    break;
                }
            }
        } else |_| {}
        var has_notes = false;
        var notes_preview: []const u8 = "";
        if (notesText(c, sl)) |nt| {
            const trimmed = common.trimWs(nt);
            if (trimmed.len > 0) {
                has_notes = true;
                total_notes += 1;
                notes_preview = try common.slicePrefix(c.a, trimmed, 100);
            }
        } else |_| {}
        const transition = try J.newObj(c.a);
        if (sl.getObj("SlideShowTransition")) |tr| {
            defer tr.release();
            const eff = tr.get("EntryEffect") catch null;
            const dur = tr.get("Duration") catch null;
            if (eff) |ev| try transition.put(c.a, "effect", try com.valueToJson(c.a, ev));
            if (dur) |dv_| try transition.put(c.a, "duration", try com.valueToJson(c.a, dv_));
        } else |_| {}
        const so = try J.newObj(c.a);
        try so.put(c.a, "index", .{ .int = i });
        try so.put(c.a, "title", .{ .string = title });
        try so.put(c.a, "shapes", .{ .int = shape_count });
        try so.put(c.a, "has_notes", .{ .bool = has_notes });
        try so.put(c.a, "notes_preview", .{ .string = notes_preview });
        try so.put(c.a, "transition", transition);
        try slides_list.append(c.a, so);
    }
    try out.put(c.a, "slides", .{ .array = slides_list.items });
    const stats = try J.newObj(c.a);
    try stats.put(c.a, "total_shapes", .{ .int = total_shapes });
    try stats.put(c.a, "slides_with_notes", .{ .int = total_notes });
    try out.put(c.a, "stats", stats);
    return out;
}

pub fn annotate(c: *Ctx, app: com.Obj) !J.Value {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const cnt = slides.count() catch 0;
    var lines: std.ArrayList(J.Value) = .empty;
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        const sl = slides.item(&.{com.ai(i)}) catch continue;
        defer sl.release();
        const layout_v = sl.get("Layout") catch null;
        const layout_s = if (layout_v) |lv| common.valueText(c.a, lv) catch "" else "";
        try lines.append(c.a, .{ .string = try std.fmt.allocPrint(c.a, "[/presentation/slide[{d}] layout={s}]", .{ i, layout_s }) });
        const shapes = sl.getObj("Shapes") catch continue;
        defer shapes.release();
        const sc = shapes.count() catch 0;
        var j: i64 = 1;
        while (j <= sc) : (j += 1) {
            const sh = shapes.item(&.{com.ai(j)}) catch continue;
            defer sh.release();
            var stype: []const u8 = "unknown";
            if (sh.get("Type")) |tv| stype = common.valueText(c.a, tv) catch "unknown" else |_| {}
            var sname: []const u8 = "shape";
            if (sh.get("Name")) |nv| sname = common.valueText(c.a, nv) catch "shape" else |_| {}
            var alt: []const u8 = "(无)";
            if (sh.get("AlternativeText")) |av| {
                const s = common.valueText(c.a, av) catch "";
                if (s.len > 0) alt = s;
            } else |_| {}
            var preview: []const u8 = "";
            if (sh.get("HasTextFrame")) |htf| {
                if (htf.asBool() orelse false) {
                    preview = try common.slicePrefix(c.a, common.trimWs(shapeTitleText(c, sh)), 60);
                }
            } else |_| {}
            const line = try std.fmt.allocPrint(c.a, "[/presentation/slide[{d}]/shape[{d}] name={s} type={s} alt_text={s}] {s}", .{ i, j, sname, stype, alt, preview });
            try lines.append(c.a, .{ .string = line });
        }
    }
    return .{ .array = lines.items };
}

pub fn getStats(c: *Ctx, app: com.Obj) !J.Value {
    const pres = common.activePres(app) catch |e| return comErr(c, e, "ActivePresentation");
    defer pres.release();
    const out = try J.newObj(c.a);
    const slides = pres.getObj("Slides") catch |e| return comErr(c, e, "Slides");
    defer slides.release();
    const cnt = slides.count() catch 0;
    try out.put(c.a, "slides", .{ .int = cnt });
    var total_shapes: i64 = 0;
    var total_text_frames: i64 = 0;
    var total_images: i64 = 0;
    var slides_with_notes: i64 = 0;
    var i: i64 = 1;
    while (i <= cnt) : (i += 1) {
        const sl = slides.item(&.{com.ai(i)}) catch continue;
        defer sl.release();
        if (sl.getObj("Shapes")) |shapes| {
            defer shapes.release();
            const sc = shapes.count() catch 0;
            total_shapes += sc;
            var j: i64 = 1;
            while (j <= sc) : (j += 1) {
                const sh = shapes.item(&.{com.ai(j)}) catch continue;
                defer sh.release();
                const htf = sh.get("HasTextFrame") catch null;
                if (htf) |v| {
                    if (v.asBool() orelse false) total_text_frames += 1;
                }
                const tv = sh.get("Type") catch null;
                if (tv) |v| {
                    if ((v.asInt() orelse -1) == 13) total_images += 1;
                }
            }
        } else |_| {}
        if (notesText(c, sl)) |nt| {
            if (common.trimWs(nt).len > 0) slides_with_notes += 1;
        } else |_| {}
    }
    try out.put(c.a, "total_shapes", .{ .int = total_shapes });
    try out.put(c.a, "total_text_frames", .{ .int = total_text_frames });
    try out.put(c.a, "total_images", .{ .int = total_images });
    try out.put(c.a, "slides_with_notes", .{ .int = slides_with_notes });
    return out;
}
