const std = @import("std");
const ctxmod = @import("ctx.zig");
const com = @import("com.zig");
const J = @import("json.zig");
const win = @import("win.zig");
const pathmod = @import("path.zig");
const common = @import("services/common.zig");
const writer = @import("services/writer.zig");
const calc = @import("services/calc.zig");
const impress = @import("services/impress.zig");
const pdf = @import("services/pdf.zig");
const export_svc = @import("services/export.zig");
const Ctx = ctxmod.Ctx;

const VERSION = "0.2.0";
const MCP_VERSION = "2024-11-05";

const Prop = struct {
    name: []const u8,
    typ: []const u8,
    desc: []const u8,
};

const ToolSpec = struct {
    name: []const u8,
    desc: []const u8,
    props: []const Prop,
    required: []const []const u8,
};

const writer_info_props = [_]Prop{.{ .name = "file", .typ = "string", .desc = "Word 文档路径 (.doc/.docx/.wps/.rtf/.txt/.html)" }};
const writer_replace_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Word 文档路径" },
    .{ .name = "old_text", .typ = "string", .desc = "要查找的文本" },
    .{ .name = "new_text", .typ = "string", .desc = "替换为的文本" },
    .{ .name = "wildcard", .typ = "boolean", .desc = "是否启用通配符模式（* ? [abc]），默认 false" },
    .{ .name = "case_sensitive", .typ = "boolean", .desc = "是否区分大小写，默认 false" },
};
const writer_file_props = [_]Prop{.{ .name = "file", .typ = "string", .desc = "Word 文档路径" }};
const writer_table_get_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Word 文档路径" },
    .{ .name = "index", .typ = "integer", .desc = "表格序号（从 1 开始），默认 1" },
};
const writer_table_insert_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Word 文档路径" },
    .{ .name = "rows", .typ = "integer", .desc = "行数" },
    .{ .name = "cols", .typ = "integer", .desc = "列数" },
    .{ .name = "data_json", .typ = "string", .desc = "表格数据的 JSON 二维数组，如 '[[\"A\",\"B\"],[\"C\",\"D\"]]'" },
};
const writer_export_pdf_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Word 文档路径" },
    .{ .name = "output", .typ = "string", .desc = "输出 PDF 路径（可选，默认同目录同名 .pdf）" },
};
const writer_image_insert_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Word 文档路径" },
    .{ .name = "image", .typ = "string", .desc = "图片文件路径" },
    .{ .name = "width", .typ = "number", .desc = "图片宽度（磅），可选" },
    .{ .name = "height", .typ = "number", .desc = "图片高度（磅），可选" },
};
const writer_page_setup_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Word 文档路径" },
    .{ .name = "width_mm", .typ = "number", .desc = "纸张宽度 mm，默认 210" },
    .{ .name = "height_mm", .typ = "number", .desc = "纸张高度 mm，默认 297" },
    .{ .name = "margin_top", .typ = "number", .desc = "上边距 mm，默认 25.4" },
    .{ .name = "margin_bottom", .typ = "number", .desc = "下边距 mm，默认 25.4" },
    .{ .name = "margin_left", .typ = "number", .desc = "左边距 mm，默认 31.75" },
    .{ .name = "margin_right", .typ = "number", .desc = "右边距 mm，默认 31.75" },
};
const calc_info_props = [_]Prop{.{ .name = "file", .typ = "string", .desc = "Excel 文件路径 (.xls/.xlsx/.xlsm/.et/.csv)" }};
const calc_cell_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Excel 文件路径" },
    .{ .name = "ref", .typ = "string", .desc = "单元格引用，如 A1 或 B3" },
    .{ .name = "sheet", .typ = "string", .desc = "工作表名称（可选，默认活动工作表）" },
};
const calc_cell_set_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Excel 文件路径" },
    .{ .name = "ref", .typ = "string", .desc = "单元格引用，如 A1" },
    .{ .name = "value", .typ = "string", .desc = "要设置的值" },
    .{ .name = "sheet", .typ = "string", .desc = "工作表名称（可选）" },
};
const calc_range_get_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Excel 文件路径" },
    .{ .name = "ref", .typ = "string", .desc = "区域引用，如 A1:D10" },
    .{ .name = "sheet", .typ = "string", .desc = "工作表名称（可选）" },
};
const calc_formula_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Excel 文件路径" },
    .{ .name = "ref", .typ = "string", .desc = "单元格引用，如 A1" },
    .{ .name = "formula", .typ = "string", .desc = "公式，如 =SUM(A1:A10)" },
    .{ .name = "sheet", .typ = "string", .desc = "工作表名称（可选）" },
};
const calc_chart_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "Excel 文件路径" },
    .{ .name = "data_range", .typ = "string", .desc = "数据区域，如 A1:C10" },
    .{ .name = "chart_type", .typ = "string", .desc = "图表类型: bar/line/pie/scatter/area，默认 bar" },
    .{ .name = "title", .typ = "string", .desc = "图表标题（可选）" },
    .{ .name = "sheet", .typ = "string", .desc = "工作表名称（可选）" },
};
const calc_file_props = [_]Prop{.{ .name = "file", .typ = "string", .desc = "Excel 文件路径" }};
const impress_file_props = [_]Prop{.{ .name = "file", .typ = "string", .desc = "PPT 文件路径 (.ppt/.pptx/.dps)" }};
const impress_text_get_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "PPT 文件路径" },
    .{ .name = "slide_idx", .typ = "integer", .desc = "幻灯片索引（从 1 开始）" },
};
const impress_text_set_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "PPT 文件路径" },
    .{ .name = "slide_idx", .typ = "integer", .desc = "幻灯片索引（从 1 开始）" },
    .{ .name = "placeholder", .typ = "string", .desc = "占位符类型: title / body / subtitle，默认 title" },
    .{ .name = "text", .typ = "string", .desc = "要设置的文本内容" },
};
const impress_export_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "PPT 文件路径" },
    .{ .name = "output", .typ = "string", .desc = "输出 PDF 路径（可选）" },
};
const pdf_info_props = [_]Prop{.{ .name = "file", .typ = "string", .desc = "PDF 文件路径" }};
const pdf_merge_props = [_]Prop{
    .{ .name = "files_json", .typ = "string", .desc = "要合并的 PDF 文件路径 JSON 数组，如 '[\"a.pdf\",\"b.pdf\"]'" },
    .{ .name = "output", .typ = "string", .desc = "输出路径" },
};
const pdf_extract_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "PDF 文件路径" },
    .{ .name = "pages", .typ = "string", .desc = "页码范围，如 1-3,5,7-9" },
    .{ .name = "output", .typ = "string", .desc = "输出路径" },
};
const pdf_watermark_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "PDF 文件路径" },
    .{ .name = "text", .typ = "string", .desc = "水印文字（最多 100 字符）" },
    .{ .name = "output", .typ = "string", .desc = "输出路径" },
};
const pdf_split_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "PDF 文件路径" },
    .{ .name = "every", .typ = "integer", .desc = "每 N 页拆分为一个文件" },
    .{ .name = "output_dir", .typ = "string", .desc = "输出目录" },
};
const export_convert_props = [_]Prop{
    .{ .name = "file", .typ = "string", .desc = "源文件路径" },
    .{ .name = "output_format", .typ = "string", .desc = "目标格式: docx/pdf/html/txt/csv/xlsx/pptx" },
    .{ .name = "output", .typ = "string", .desc = "输出路径（可选）" },
};

const tools = [_]ToolSpec{
    .{ .name = "writer_info", .desc = "获取 Word 文档元信息（页数、字数、字符数、段落数、作者、创建/修改时间）", .props = &writer_info_props, .required = &[_][]const u8{"file"} },
    .{ .name = "writer_replace", .desc = "在 Word 文档中查找替换文本，返回替换次数", .props = &writer_replace_props, .required = &[_][]const u8{ "file", "old_text", "new_text" } },
    .{ .name = "writer_count", .desc = "统计 Word 文档的字数、字符数、段落数、页数", .props = &writer_file_props, .required = &[_][]const u8{"file"} },
    .{ .name = "writer_table_get", .desc = "读取 Word 文档中的指定表格，返回二维数组", .props = &writer_table_get_props, .required = &[_][]const u8{"file"} },
    .{ .name = "writer_table_insert", .desc = "在 Word 文档中插入表格，可附带 JSON 二维数组数据", .props = &writer_table_insert_props, .required = &[_][]const u8{ "file", "rows", "cols" } },
    .{ .name = "writer_export_pdf", .desc = "将 Word 文档导出为 PDF", .props = &writer_export_pdf_props, .required = &[_][]const u8{"file"} },
    .{ .name = "writer_image_insert", .desc = "在 Word 文档当前光标位置插入图片", .props = &writer_image_insert_props, .required = &[_][]const u8{ "file", "image" } },
    .{ .name = "writer_page_setup", .desc = "设置 Word 文档的页面布局（纸张大小、页边距）", .props = &writer_page_setup_props, .required = &[_][]const u8{"file"} },
    .{ .name = "calc_info", .desc = "获取 Excel 工作簿元信息（路径、工作表数量、工作表名称列表、作者）", .props = &calc_info_props, .required = &[_][]const u8{"file"} },
    .{ .name = "calc_cell_get", .desc = "读取 Excel 单元格的值", .props = &calc_cell_props, .required = &[_][]const u8{ "file", "ref" } },
    .{ .name = "calc_cell_set", .desc = "设置 Excel 单元格的值（不能以 = 开头，公式请用 calc_cell_formula）", .props = &calc_cell_set_props, .required = &[_][]const u8{ "file", "ref", "value" } },
    .{ .name = "calc_range_get", .desc = "读取 Excel 单元格区域的值，返回二维数组", .props = &calc_range_get_props, .required = &[_][]const u8{ "file", "ref" } },
    .{ .name = "calc_cell_formula", .desc = "在 Excel 单元格中设置公式（已内置安全防护，禁止 SHELL/DDE/HYPERLINK 等危险函数）", .props = &calc_formula_props, .required = &[_][]const u8{ "file", "ref", "formula" } },
    .{ .name = "calc_chart_create", .desc = "在 Excel 中创建图表（支持 bar/line/pie/scatter/area）", .props = &calc_chart_props, .required = &[_][]const u8{ "file", "data_range" } },
    .{ .name = "calc_sheet_list", .desc = "列出 Excel 工作簿中的所有工作表", .props = &calc_file_props, .required = &[_][]const u8{"file"} },
    .{ .name = "impress_info", .desc = "获取 PPT 演示文稿元信息（路径、幻灯片数量、标题、作者）", .props = &impress_file_props, .required = &[_][]const u8{"file"} },
    .{ .name = "impress_slide_list", .desc = "列出 PPT 中所有幻灯片的索引、标题、版式信息", .props = &impress_file_props, .required = &[_][]const u8{"file"} },
    .{ .name = "impress_text_get", .desc = "提取 PPT 某张幻灯片中的所有文本内容", .props = &impress_text_get_props, .required = &[_][]const u8{ "file", "slide_idx" } },
    .{ .name = "impress_text_set", .desc = "设置 PPT 某张幻灯片中指定占位符的文本（title/body/subtitle）", .props = &impress_text_set_props, .required = &[_][]const u8{ "file", "slide_idx", "text" } },
    .{ .name = "impress_export_pdf", .desc = "将 PPT 演示文稿导出为 PDF", .props = &impress_export_props, .required = &[_][]const u8{"file"} },
    .{ .name = "pdf_info", .desc = "获取 PDF 文件元信息（路径、文件大小、修改时间）", .props = &pdf_info_props, .required = &[_][]const u8{"file"} },
    .{ .name = "pdf_merge", .desc = "合并多个 PDF 文件为一个", .props = &pdf_merge_props, .required = &[_][]const u8{ "files_json", "output" } },
    .{ .name = "pdf_extract_pages", .desc = "从 PDF 中提取指定页面，页码范围格式如 '1-3,5,7-9'", .props = &pdf_extract_props, .required = &[_][]const u8{ "file", "pages", "output" } },
    .{ .name = "pdf_watermark", .desc = "给 PDF 添加文字水印", .props = &pdf_watermark_props, .required = &[_][]const u8{ "file", "text", "output" } },
    .{ .name = "pdf_split", .desc = "按每 N 页拆分 PDF", .props = &pdf_split_props, .required = &[_][]const u8{ "file", "every", "output_dir" } },
    .{ .name = "export_convert", .desc = "通用格式转换（支持 Word/Excel/PPT 之间的格式转换）", .props = &export_convert_props, .required = &[_][]const u8{ "file", "output_format" } },
};

fn buildTools(c: *Ctx) !J.Value {
    var list: std.ArrayList(J.Value) = .empty;
    for (tools) |t| {
        const to = try J.newObj(c.a);
        try to.put(c.a, "name", .{ .string = t.name });
        try to.put(c.a, "description", .{ .string = t.desc });
        const schema = try J.newObj(c.a);
        try schema.put(c.a, "type", .{ .string = "object" });
        const props = try J.newObj(c.a);
        for (t.props) |p| {
            const po = try J.newObj(c.a);
            try po.put(c.a, "type", .{ .string = p.typ });
            try po.put(c.a, "description", .{ .string = p.desc });
            try props.put(c.a, p.name, po);
        }
        try schema.put(c.a, "properties", props);
        var req: std.ArrayList(J.Value) = .empty;
        for (t.required) |r| try req.append(c.a, .{ .string = r });
        try schema.put(c.a, "required", .{ .array = req.items });
        try to.put(c.a, "inputSchema", schema);
        try list.append(c.a, to);
    }
    return .{ .array = list.items };
}

fn argStr(c: *Ctx, args: J.Value, key: []const u8) ![]const u8 {
    const v = args.get(key) orelse return c.fail("KeyError", 1, "", "'{s}'", .{key});
    return switch (v) {
        .string => |s| s,
        else => c.fail("KeyError", 1, "", "'{s}'", .{key}),
    };
}

fn argStrOpt(args: J.Value, key: []const u8) ?[]const u8 {
    const v = args.get(key) orelse return null;
    return switch (v) {
        .string => |s| s,
        .null => null,
        else => null,
    };
}

fn argInt(c: *Ctx, args: J.Value, key: []const u8) !i64 {
    return args.getInt(key) orelse c.fail("KeyError", 1, "", "'{s}'", .{key});
}

fn openWriter(c: *Ctx, path: []const u8, readonly: bool) !common.Session {
    var s = try common.start(c, "writer");
    errdefer common.stop(c, &s);
    const doc = common.openWriterDoc(s.app, path, readonly) catch |e| if (e == error.Cli) return e else return common.comFail(c, "Documents.Open");
    doc.release();
    return s;
}

fn openImpress(c: *Ctx, path: []const u8, readonly: bool) !common.Session {
    var s = try common.start(c, "impress");
    errdefer common.stop(c, &s);
    const pres = common.openImpressPres(s.app, path, readonly) catch |e| if (e == error.Cli) return e else return common.comFail(c, "Presentations.Open");
    pres.release();
    return s;
}

fn callTool(c: *Ctx, name: []const u8, args: J.Value) !J.Value {
    const eq = std.mem.eql;
    if (eq(u8, name, "writer_info")) {
        const file = try argStr(c, args, "file");
        const res = try writer.info(c, file);
        return toolContent(c, res, false);
    }
    if (eq(u8, name, "writer_replace")) {
        const file = try argStr(c, args, "file");
        const old = try argStr(c, args, "old_text");
        const new = try argStr(c, args, "new_text");
        var s = try openWriter(c, file, false);
        defer common.stop(c, &s);
        const count = try writer.textReplace(c, s.app, old, new, args.getBool("wildcard") orelse false, args.getBool("case_sensitive") orelse false);
        _ = try writer.saveDoc(c, s.app, null);
        const o = try J.newObj(c.a);
        try o.put(c.a, "replaced", .{ .int = count });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "writer_count")) {
        const file = try argStr(c, args, "file");
        var s = try openWriter(c, file, true);
        defer common.stop(c, &s);
        return toolContent(c, try writer.textCount(c, s.app), false);
    }
    if (eq(u8, name, "writer_table_get")) {
        const file = try argStr(c, args, "file");
        const index = args.getInt("index") orelse 1;
        var s = try openWriter(c, file, true);
        defer common.stop(c, &s);
        const data = try writer.tableGet(c, s.app, index);
        const o = try J.newObj(c.a);
        try o.put(c.a, "table_index", .{ .int = index });
        try o.put(c.a, "data", data);
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "writer_table_insert")) {
        const file = try argStr(c, args, "file");
        const rows = try argInt(c, args, "rows");
        const cols = try argInt(c, args, "cols");
        var data: ?J.Value = null;
        if (argStrOpt(args, "data_json")) |dj| {
            data = J.parse(c.a, dj) catch return c.fail("JSONDecodeError", 1, "", "Invalid JSON", .{});
        }
        var s = try openWriter(c, file, false);
        defer common.stop(c, &s);
        const idx = try writer.tableInsert(c, s.app, rows, cols, data);
        _ = try writer.saveDoc(c, s.app, null);
        const o = try J.newObj(c.a);
        try o.put(c.a, "table_index", .{ .int = idx });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "writer_export_pdf")) {
        const file = try argStr(c, args, "file");
        const output = argStrOpt(args, "output") orelse try pathmod.withSuffix(c.a, file, "pdf");
        var s = try openWriter(c, file, true);
        defer common.stop(c, &s);
        try writer.exportPdf(c, s.app, output);
        const o = try J.newObj(c.a);
        try o.put(c.a, "path", .{ .string = output });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "writer_image_insert")) {
        const file = try argStr(c, args, "file");
        const image = try argStr(c, args, "image");
        var s = try openWriter(c, file, false);
        defer common.stop(c, &s);
        try writer.imageInsert(c, s.app, image, args.getFloat("width"), args.getFloat("height"));
        _ = try writer.saveDoc(c, s.app, null);
        const o = try J.newObj(c.a);
        try o.put(c.a, "image", .{ .string = image });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "writer_page_setup")) {
        const file = try argStr(c, args, "file");
        var s = try openWriter(c, file, false);
        defer common.stop(c, &s);
        try writer.pageSetup(c, s.app, args.getFloat("width_mm"), args.getFloat("height_mm"), args.getFloat("margin_top"), args.getFloat("margin_bottom"), args.getFloat("margin_left"), args.getFloat("margin_right"));
        _ = try writer.saveDoc(c, s.app, null);
        const o = try J.newObj(c.a);
        try o.put(c.a, "status", .{ .string = "ok" });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "calc_info")) {
        return toolContent(c, try calc.info(c, try argStr(c, args, "file")), false);
    }
    if (eq(u8, name, "calc_cell_get")) {
        const file = try argStr(c, args, "file");
        const ref = try argStr(c, args, "ref");
        var s = try calc.openSession(c, file, true);
        defer common.stop(c, &s);
        const val = try calc.cellGet(c, s.app, ref, argStrOpt(args, "sheet"));
        const o = try J.newObj(c.a);
        try o.put(c.a, "ref", .{ .string = ref });
        try o.put(c.a, "value", val);
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "calc_cell_set")) {
        const file = try argStr(c, args, "file");
        const ref = try argStr(c, args, "ref");
        const value = args.get("value") orelse return c.fail("KeyError", 1, "", "'value'", .{});
        var s = try calc.openSession(c, file, false);
        defer common.stop(c, &s);
        try calc.cellSet(c, s.app, ref, value, argStrOpt(args, "sheet"));
        _ = try calc.saveWorkbook(c, s.app, null);
        const o = try J.newObj(c.a);
        try o.put(c.a, "ref", .{ .string = ref });
        try o.put(c.a, "value", value);
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "calc_range_get")) {
        const file = try argStr(c, args, "file");
        const ref = try argStr(c, args, "ref");
        var s = try calc.openSession(c, file, true);
        defer common.stop(c, &s);
        const values = try calc.rangeGet(c, s.app, ref, argStrOpt(args, "sheet"));
        var rows: i64 = 0;
        var cols: i64 = 0;
        if (values == .array) {
            rows = @intCast(values.array.len);
            if (rows > 0 and values.array[0] == .array) cols = @intCast(values.array[0].array.len);
        }
        const o = try J.newObj(c.a);
        try o.put(c.a, "range", .{ .string = ref });
        try o.put(c.a, "values", values);
        try o.put(c.a, "rows", .{ .int = rows });
        try o.put(c.a, "cols", .{ .int = cols });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "calc_cell_formula")) {
        const file = try argStr(c, args, "file");
        const ref = try argStr(c, args, "ref");
        const formula = try argStr(c, args, "formula");
        var s = try calc.openSession(c, file, false);
        defer common.stop(c, &s);
        try calc.cellFormula(c, s.app, ref, formula, argStrOpt(args, "sheet"));
        _ = try calc.saveWorkbook(c, s.app, null);
        const o = try J.newObj(c.a);
        try o.put(c.a, "ref", .{ .string = ref });
        try o.put(c.a, "formula", .{ .string = formula });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "calc_chart_create")) {
        const file = try argStr(c, args, "file");
        const data_range = try argStr(c, args, "data_range");
        const chart_type = argStrOpt(args, "chart_type") orelse "bar";
        const title = argStrOpt(args, "title") orelse "";
        var s = try calc.openSession(c, file, false);
        defer common.stop(c, &s);
        const idx = try calc.chartCreate(c, s.app, data_range, chart_type, title, argStrOpt(args, "sheet"));
        _ = try calc.saveWorkbook(c, s.app, null);
        const o = try J.newObj(c.a);
        try o.put(c.a, "chart_index", .{ .int = idx });
        try o.put(c.a, "chart_type", .{ .string = chart_type });
        try o.put(c.a, "title", .{ .string = title });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "calc_sheet_list")) {
        const file = try argStr(c, args, "file");
        var s = try calc.openSession(c, file, true);
        defer common.stop(c, &s);
        const sheets = try calc.sheetList(c, s.app);
        const o = try J.newObj(c.a);
        try o.put(c.a, "sheets", sheets);
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "impress_info")) {
        return toolContent(c, try impress.info(c, try argStr(c, args, "file")), false);
    }
    if (eq(u8, name, "impress_slide_list")) {
        const file = try argStr(c, args, "file");
        var s = try openImpress(c, file, true);
        defer common.stop(c, &s);
        const slides = try impress.slideList(c, s.app);
        const o = try J.newObj(c.a);
        try o.put(c.a, "slides", slides);
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "impress_text_get")) {
        const file = try argStr(c, args, "file");
        const slide_idx = try argInt(c, args, "slide_idx");
        var s = try openImpress(c, file, true);
        defer common.stop(c, &s);
        const text = try impress.textGet(c, s.app, slide_idx);
        const o = try J.newObj(c.a);
        try o.put(c.a, "slide", .{ .int = slide_idx });
        try o.put(c.a, "text", .{ .string = text });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "impress_text_set")) {
        const file = try argStr(c, args, "file");
        const slide_idx = try argInt(c, args, "slide_idx");
        const placeholder = argStrOpt(args, "placeholder") orelse "title";
        const text = try argStr(c, args, "text");
        var s = try openImpress(c, file, false);
        defer common.stop(c, &s);
        try impress.textSet(c, s.app, slide_idx, placeholder, text);
        _ = try impress.savePres(c, s.app, null);
        const o = try J.newObj(c.a);
        try o.put(c.a, "slide", .{ .int = slide_idx });
        try o.put(c.a, "placeholder", .{ .string = placeholder });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "impress_export_pdf")) {
        const file = try argStr(c, args, "file");
        const output = argStrOpt(args, "output") orelse try pathmod.withSuffix(c.a, file, "pdf");
        var s = try openImpress(c, file, true);
        defer common.stop(c, &s);
        try impress.exportPdf(c, s.app, output);
        const o = try J.newObj(c.a);
        try o.put(c.a, "path", .{ .string = output });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "pdf_info")) {
        return toolContent(c, try pdf.info(c, try argStr(c, args, "file")), false);
    }
    if (eq(u8, name, "pdf_merge")) {
        const files_json = try argStr(c, args, "files_json");
        const output = try argStr(c, args, "output");
        const parsed = J.parse(c.a, files_json) catch return c.fail("JSONDecodeError", 1, "", "Invalid JSON", .{});
        if (parsed != .array) return c.fail("ValidationError", 50, "", "files_json 必须是数组", .{});
        var paths: std.ArrayList([]const u8) = .empty;
        for (parsed.array) |v| {
            if (v == .string) try paths.append(c.a, v.string);
        }
        const res = try pdf.merge(c, paths.items, output);
        const o = try J.newObj(c.a);
        try o.put(c.a, "path", .{ .string = res });
        try o.put(c.a, "merged", .{ .int = @intCast(paths.items.len) });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "pdf_extract_pages")) {
        const file = try argStr(c, args, "file");
        const pages = try argStr(c, args, "pages");
        const output = try argStr(c, args, "output");
        const res = try pdf.extractPages(c, file, pages, output);
        const o = try J.newObj(c.a);
        try o.put(c.a, "path", .{ .string = res });
        try o.put(c.a, "pages", .{ .string = pages });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "pdf_watermark")) {
        const file = try argStr(c, args, "file");
        const text = try argStr(c, args, "text");
        const output = try argStr(c, args, "output");
        const res = try pdf.watermark(c, file, text, output);
        const o = try J.newObj(c.a);
        try o.put(c.a, "path", .{ .string = res });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "pdf_split")) {
        const file = try argStr(c, args, "file");
        const every = try argInt(c, args, "every");
        const output_dir = try argStr(c, args, "output_dir");
        std.Io.Dir.cwd().createDirPath(c.io, output_dir) catch {};
        const results = try pdf.split(c, file, every, output_dir);
        var list: std.ArrayList(J.Value) = .empty;
        for (results) |r| try list.append(c.a, .{ .string = r });
        const o = try J.newObj(c.a);
        try o.put(c.a, "parts", .{ .int = @intCast(results.len) });
        try o.put(c.a, "files", .{ .array = list.items });
        return toolContent(c, o, false);
    }
    if (eq(u8, name, "export_convert")) {
        const file = try argStr(c, args, "file");
        const fmt = try argStr(c, args, "output_format");
        const output = argStrOpt(args, "output");
        const res = try export_svc.convert(c, file, fmt, output);
        const o = try J.newObj(c.a);
        try o.put(c.a, "path", .{ .string = res });
        try o.put(c.a, "format", .{ .string = fmt });
        return toolContent(c, o, false);
    }
    return c.fail("ToolNotFound", 1, "", "未知工具: {s}", .{name});
}

const ToolNotFound = error{ToolNotFound};

fn toolContent(c: *Ctx, result: J.Value, is_error: bool) !J.Value {
    const text = J.stringify(c.a, result, false) catch "";
    const item = try J.newObj(c.a);
    try item.put(c.a, "type", .{ .string = "text" });
    try item.put(c.a, "text", .{ .string = text });
    const content_arr = try c.a.alloc(J.Value, 1);
    content_arr[0] = item;
    const out = try J.newObj(c.a);
    try out.put(c.a, "content", .{ .array = content_arr });
    if (is_error) try out.put(c.a, "isError", .{ .bool = true });
    return out;
}

fn toolErrorContent(c: *Ctx, err_type: []const u8, message: []const u8, suggestion: ?[]const u8) !J.Value {
    const err = try J.newObj(c.a);
    try err.put(c.a, "error", .{ .string = err_type });
    try err.put(c.a, "message", .{ .string = message });
    if (suggestion) |s| try err.put(c.a, "suggestion", .{ .string = s });
    return toolContent(c, err, true);
}

fn makeResponse(c: *Ctx, id: J.Value, result: J.Value) !J.Value {
    const o = try J.newObj(c.a);
    try o.put(c.a, "jsonrpc", .{ .string = "2.0" });
    try o.put(c.a, "id", id);
    try o.put(c.a, "result", result);
    return o;
}

fn makeError(c: *Ctx, id: J.Value, code: i64, message: []const u8) !J.Value {
    const o = try J.newObj(c.a);
    try o.put(c.a, "jsonrpc", .{ .string = "2.0" });
    try o.put(c.a, "id", id);
    const e = try J.newObj(c.a);
    try e.put(c.a, "code", .{ .int = code });
    try e.put(c.a, "message", .{ .string = message });
    try o.put(c.a, "error", e);
    return o;
}

fn handleRequest(c: *Ctx, raw: J.Value) !?J.Value {
    const id = raw.get("id") orelse J.Value{ .int = 0 };
    const method = raw.getStr("method") orelse "";
    if (std.mem.eql(u8, method, "initialize")) {
        const res = try J.newObj(c.a);
        try res.put(c.a, "protocolVersion", .{ .string = MCP_VERSION });
        const caps = try J.newObj(c.a);
        const tools_cap = try J.newObj(c.a);
        try caps.put(c.a, "tools", tools_cap);
        try res.put(c.a, "capabilities", caps);
        const info = try J.newObj(c.a);
        try info.put(c.a, "name", .{ .string = "wps-cli" });
        try info.put(c.a, "version", .{ .string = VERSION });
        try res.put(c.a, "serverInfo", info);
        return try makeResponse(c, id, res);
    }
    if (std.mem.eql(u8, method, "tools/list")) {
        const res = try J.newObj(c.a);
        try res.put(c.a, "tools", try buildTools(c));
        return try makeResponse(c, id, res);
    }
    if (std.mem.eql(u8, method, "tools/call")) {
        const params = raw.get("params") orelse J.Value{ .null = {} };
        const name = params.getStr("name") orelse "";
        const args = params.get("arguments") orelse J.Value{ .null = {} };
        // validate known tool
        var known = false;
        for (tools) |t| if (std.mem.eql(u8, t.name, name)) {
            known = true;
            break;
        };
        if (!known) return try makeError(c, id, -32000, try std.fmt.allocPrint(c.a, "未知工具: {s}", .{name}));
        const result = callTool(c, name, args);
        if (result) |res| {
            return try makeResponse(c, id, res);
        } else |e| {
            var err_type: []const u8 = @errorName(e);
            var message: []const u8 = @errorName(e);
            var suggestion: ?[]const u8 = null;
            if (e == error.Cli) {
                err_type = if (c.err_type.len > 0) c.err_type else "Error";
                message = pathmod.redact(c, if (c.err_msg.len > 0) c.err_msg else @errorName(e));
                if (c.err_suggestion.len > 0) suggestion = pathmod.redact(c, c.err_suggestion);
            } else if (e == error.ComFailed) {
                err_type = "ComCallError";
                message = pathmod.redact(c, com.lastError());
            }
            c.err_type = "";
            c.err_msg = "";
            c.err_code = 1;
            c.err_suggestion = "";
            const content = try toolErrorContent(c, err_type, message, suggestion);
            return try makeResponse(c, id, content);
        }
    }
    if (std.mem.eql(u8, method, "notifications/initialized")) {
        return null;
    }
    return try makeError(c, id, -32601, try std.fmt.allocPrint(c.a, "未知方法: {s}", .{method}));
}

fn writeLine(c: *Ctx, value: J.Value) void {
    const s = J.stringify(c.a, value, false) catch return;
    const out = std.fmt.allocPrint(c.a, "{s}\n", .{s}) catch return;
    const file = std.Io.File.stdout();
    file.writeStreamingAll(c.io, out) catch {};
}

pub fn serve(init: std.process.Init) !void {
    const page = std.heap.page_allocator;
    var acc: std.ArrayList(u8) = .empty;
    defer acc.deinit(page);
    var buf: [8192]u8 = undefined;
    while (true) {
        const n = std.Io.File.stdin().readStreaming(init.io, &.{buf[0..]}) catch |e| switch (e) {
            error.EndOfStream => break,
            else => break,
        };
        if (n == 0) break;
        try acc.appendSlice(page, buf[0..n]);
        while (std.mem.indexOfScalar(u8, acc.items, '\n')) |nl| {
            const line = try page.dupe(u8, acc.items[0..nl]);
            defer page.free(line);
            const rem_len = acc.items.len - (nl + 1);
            std.mem.copyForwards(u8, acc.items[0..rem_len], acc.items[nl + 1 ..]);
            acc.shrinkRetainingCapacity(rem_len);
            const trimmed = std.mem.trim(u8, line, " \t\r\n");
            if (trimmed.len == 0) continue;
            var req_arena = std.heap.ArenaAllocator.init(page);
            defer req_arena.deinit();
            const a = req_arena.allocator();
            var c = Ctx{ .a = a, .io = init.io };
            const parsed = J.parse(a, trimmed) catch {
                const err = makeError(&c, .{ .int = 0 }, -32700, "JSON 解析错误: Invalid JSON") catch continue;
                writeLine(&c, err);
                continue;
            };
            const resp = handleRequest(&c, parsed) catch continue;
            if (resp) |r| writeLine(&c, r);
        }
    }
}
