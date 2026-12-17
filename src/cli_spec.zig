const std = @import("std");
const ctxmod = @import("ctx.zig");
const Ctx = ctxmod.Ctx;
const help_text = @import("help_text.zig");

const OptKind = enum { flag, str, int, float };
const ArgKind = enum { str, int, float, list };

const OptSpec = struct {
    long: []const u8,
    short: ?[]const u8 = null,
    kind: OptKind,
    required: bool = false,
    default: ?[]const u8 = null,
    desc: []const u8 = "",
};

const ArgSpec = struct {
    name: []const u8,
    typ: []const u8 = "<str>",
    kind: ArgKind = .str,
    desc: []const u8 = "",
    variadic: bool = false,
};

const CmdSpec = struct {
    group: []const u8,
    name: []const u8,
    desc: []const u8,
    args: []const ArgSpec,
    opts: []const OptSpec,
};

const help_opt = OptSpec{ .long = "help", .kind = .flag, .desc = "Show this message and exit." };
const json_opt = OptSpec{ .long = "json", .short = "j", .kind = .flag, .desc = "JSON 输出" };

const cmd_specs = [_]CmdSpec{
    // ── writer ──
    .{ .group = "writer", .name = "new", .desc = "新建空白 Word 文档", .args = &.{}, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .desc = "输出路径" },
        json_opt,
    } },
    .{ .group = "writer", .name = "info", .desc = "输出文档元信息", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
    }, .opts = &.{json_opt} },
    .{ .group = "writer", .name = "replace", .desc = "查找替换文本", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
        .{ .name = "old", .desc = "查找文本" },
        .{ .name = "new_text", .desc = "替换文本" },
    }, .opts = &.{
        .{ .long = "wildcard", .short = "w", .kind = .flag, .desc = "通配符模式（* ? [abc]）" },
        .{ .long = "case", .kind = .flag, .desc = "区分大小写" },
        json_opt,
    } },
    .{ .group = "writer", .name = "count", .desc = "统计字数、段落、页数", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
    }, .opts = &.{json_opt} },
    .{ .group = "writer", .name = "table-insert", .desc = "插入表格", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
    }, .opts = &.{
        .{ .long = "rows", .short = "r", .kind = .int, .required = true, .desc = "行数" },
        .{ .long = "cols", .short = "c", .kind = .int, .required = true, .desc = "列数" },
        .{ .long = "data", .short = "d", .kind = .str, .desc = "JSON 数据，二维数组" },
        json_opt,
    } },
    .{ .group = "writer", .name = "table-get", .desc = "读取表格数据", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
    }, .opts = &.{
        .{ .long = "index", .short = "i", .kind = .int, .default = "1", .desc = "表格序号" },
        json_opt,
    } },
    .{ .group = "writer", .name = "image-insert", .desc = "插入图片", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
    }, .opts = &.{
        .{ .long = "image", .short = "i", .kind = .str, .required = true, .desc = "图片路径" },
        .{ .long = "width", .short = "w", .kind = .float, .default = "0", .desc = "宽度（磅）" },
        .{ .long = "height", .short = "h", .kind = .float, .default = "0", .desc = "高度（磅）" },
        json_opt,
    } },
    .{ .group = "writer", .name = "page-setup", .desc = "设置页面布局", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
    }, .opts = &.{
        .{ .long = "width", .kind = .float, .default = "210", .desc = "纸张宽度 mm" },
        .{ .long = "height", .kind = .float, .default = "297", .desc = "纸张高度 mm" },
        .{ .long = "margin-top", .kind = .float, .default = "25.4", .desc = "上边距 mm" },
        .{ .long = "margin-bottom", .kind = .float, .default = "25.4", .desc = "下边距 mm" },
        .{ .long = "margin-left", .kind = .float, .default = "31.75", .desc = "左边距 mm" },
        .{ .long = "margin-right", .kind = .float, .default = "31.75", .desc = "右边距 mm" },
        json_opt,
    } },
    .{ .group = "writer", .name = "export-pdf", .desc = "导出为 PDF", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
    }, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .desc = "输出路径" },
        json_opt,
    } },
    .{ .group = "writer", .name = "style-apply", .desc = "应用预设样式到文档当前选区", .args = &.{
        .{ .name = "file", .desc = "文档路径" },
        .{ .name = "preset", .desc = "样式预设名称" },
    }, .opts = &.{
        .{ .long = "list", .short = "l", .kind = .flag, .desc = "列出所有可用预设" },
        json_opt,
    } },
    // ── calc ──
    .{ .group = "calc", .name = "new", .desc = "新建空白 Excel 工作簿", .args = &.{}, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .desc = "输出路径" },
        json_opt,
    } },
    .{ .group = "calc", .name = "info", .desc = "输出工作簿元信息", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{json_opt} },
    .{ .group = "calc", .name = "sheet-list", .desc = "列出所有工作表", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{json_opt} },
    .{ .group = "calc", .name = "cell-get", .desc = "读取单元格值", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
        .{ .name = "ref", .desc = "单元格引用，如 A1 或 B3" },
    }, .opts = &.{
        .{ .long = "sheet", .short = "s", .kind = .str, .desc = "工作表名" },
        json_opt,
    } },
    .{ .group = "calc", .name = "cell-set", .desc = "写入单元格", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
        .{ .name = "ref", .desc = "单元格引用" },
        .{ .name = "value", .desc = "值（不能以 = 开头，公式请用 cell-formula）" },
    }, .opts = &.{
        .{ .long = "sheet", .short = "s", .kind = .str, .desc = "工作表名" },
        json_opt,
    } },
    .{ .group = "calc", .name = "cell-range", .desc = "读取单元格区域", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
        .{ .name = "ref", .desc = "区域引用，如 A1:D10" },
    }, .opts = &.{
        .{ .long = "sheet", .short = "s", .kind = .str, .desc = "工作表名" },
        json_opt,
    } },
    .{ .group = "calc", .name = "cell-formula", .desc = "设置公式（拒绝 SHELL/DDE/HYPERLINK 等危险函数）", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
        .{ .name = "ref", .desc = "单元格引用" },
        .{ .name = "formula", .desc = "公式，如 =SUM(A1:A10)" },
    }, .opts = &.{
        .{ .long = "sheet", .short = "s", .kind = .str, .desc = "工作表名" },
        json_opt,
    } },
    .{ .group = "calc", .name = "chart-create", .desc = "创建图表", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{
        .{ .long = "data", .short = "d", .kind = .str, .required = true, .desc = "数据区域，如 A1:C10" },
        .{ .long = "type", .short = "t", .kind = .str, .default = "bar", .desc = "图表类型: bar/line/pie/scatter/area" },
        .{ .long = "title", .kind = .str, .desc = "图表标题" },
        .{ .long = "sheet", .short = "s", .kind = .str, .desc = "工作表名" },
        json_opt,
    } },
    .{ .group = "calc", .name = "sort", .desc = "排序", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{
        .{ .long = "by", .short = "b", .kind = .str, .required = true, .desc = "排序列" },
        .{ .long = "order", .kind = .str, .default = "asc", .desc = "排序方向: asc/desc" },
        .{ .long = "range", .short = "r", .kind = .str, .desc = "数据区域" },
        .{ .long = "sheet", .short = "s", .kind = .str, .desc = "工作表名" },
        json_opt,
    } },
    .{ .group = "calc", .name = "export-csv", .desc = "导出为 CSV", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .desc = "输出路径" },
        json_opt,
    } },
    // ── impress ──
    .{ .group = "impress", .name = "new", .desc = "新建空白演示文稿", .args = &.{}, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .desc = "输出路径" },
        json_opt,
    } },
    .{ .group = "impress", .name = "info", .desc = "输出演示文稿元信息", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{json_opt} },
    .{ .group = "impress", .name = "slide-list", .desc = "列出所有幻灯片", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{json_opt} },
    .{ .group = "impress", .name = "slide-add", .desc = "新增幻灯片", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{
        .{ .long = "layout", .short = "l", .kind = .int, .default = "1", .desc = "版式编号" },
        .{ .long = "at", .short = "a", .kind = .int, .default = "0", .desc = "插入位置" },
        .{ .long = "title", .short = "t", .kind = .str, .desc = "标题文本" },
        json_opt,
    } },
    .{ .group = "impress", .name = "slide-delete", .desc = "删除幻灯片", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
        .{ .name = "index", .typ = "<int>", .kind = .int, .desc = "幻灯片编号" },
    }, .opts = &.{json_opt} },
    .{ .group = "impress", .name = "text-set", .desc = "设置幻灯片文本", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{
        .{ .long = "slide", .short = "s", .kind = .int, .required = true, .desc = "幻灯片编号" },
        .{ .long = "placeholder", .short = "p", .kind = .str, .default = "title", .desc = "占位符: title/body/subtitle" },
        .{ .long = "text", .short = "t", .kind = .str, .required = true, .desc = "文本内容" },
        json_opt,
    } },
    .{ .group = "impress", .name = "text-get", .desc = "提取幻灯片文本", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{
        .{ .long = "slide", .short = "s", .kind = .int, .required = true, .desc = "幻灯片编号" },
        json_opt,
    } },
    .{ .group = "impress", .name = "image-insert", .desc = "插入图片", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{
        .{ .long = "slide", .short = "s", .kind = .int, .required = true, .desc = "幻灯片编号" },
        .{ .long = "image", .short = "i", .kind = .str, .required = true, .desc = "图片路径" },
        .{ .long = "left", .kind = .float, .default = "100", .desc = "左边距" },
        .{ .long = "top", .kind = .float, .default = "100", .desc = "上边距" },
        json_opt,
    } },
    .{ .group = "impress", .name = "export-pdf", .desc = "导出为 PDF", .args = &.{
        .{ .name = "file", .desc = "文件路径" },
    }, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .desc = "输出路径" },
        json_opt,
    } },
    // ── pdf ──
    .{ .group = "pdf", .name = "info", .desc = "输出 PDF 元信息", .args = &.{
        .{ .name = "file", .desc = "PDF 文件路径" },
    }, .opts = &.{json_opt} },
    .{ .group = "pdf", .name = "merge", .desc = "合并多个 PDF", .args = &.{
        .{ .name = "files", .typ = "<list[str]>", .kind = .list, .desc = "要合并的 PDF 文件", .variadic = true },
    }, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .required = true, .desc = "输出路径" },
        json_opt,
    } },
    .{ .group = "pdf", .name = "extract-pages", .desc = "提取指定页面", .args = &.{
        .{ .name = "file", .desc = "PDF 文件路径" },
        .{ .name = "pages", .desc = "页码范围，如 1-3,5,7-9" },
    }, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .required = true, .desc = "输出路径" },
        json_opt,
    } },
    .{ .group = "pdf", .name = "split", .desc = "按每 N 页拆分", .args = &.{
        .{ .name = "file", .desc = "PDF 文件路径" },
    }, .opts = &.{
        .{ .long = "every", .short = "e", .kind = .int, .required = true, .desc = "每 N 页拆分" },
        .{ .long = "output-dir", .short = "d", .kind = .str, .required = true, .desc = "输出目录" },
        json_opt,
    } },
    .{ .group = "pdf", .name = "watermark", .desc = "添加文字水印", .args = &.{
        .{ .name = "file", .desc = "PDF 文件路径" },
        .{ .name = "text", .desc = "水印文字" },
    }, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .required = true, .desc = "输出路径" },
        json_opt,
    } },
    // ── export ──
    .{ .group = "export", .name = "convert", .desc = "格式转换", .args = &.{
        .{ .name = "file", .desc = "源文件路径" },
        .{ .name = "FORMAT", .desc = "目标格式: docx/pdf/html/txt/csv/xlsx/pptx" },
    }, .opts = &.{
        .{ .long = "output", .short = "o", .kind = .str, .desc = "输出路径" },
        json_opt,
    } },
    .{ .group = "export", .name = "batch", .desc = "批量格式转换", .args = &.{
        .{ .name = "glob_pattern", .desc = "文件模式（相对路径），如 *.docx 或 docs/**/*.docx" },
    }, .opts = &.{
        .{ .long = "to", .short = "t", .kind = .str, .required = true, .desc = "目标格式" },
        .{ .long = "output-dir", .short = "d", .kind = .str, .required = true, .desc = "输出目录" },
        json_opt,
    } },
};

const top_opts = [_]OptSpec{
    .{ .long = "install-completion", .kind = .flag, .desc = "Install completion for the current shell." },
    .{ .long = "show-completion", .kind = .flag, .desc = "Show completion for the current shell, to copy it or customize the installation." },
    help_opt,
};

const top_cmds = [_]struct { name: []const u8, desc: []const u8 }{
    .{ .name = "version", .desc = "输出版本信息" },
    .{ .name = "doctor", .desc = "诊断环境" },
    .{ .name = "writer", .desc = "Word 文档操作" },
    .{ .name = "calc", .desc = "Excel 电子表格操作" },
    .{ .name = "impress", .desc = "PPT 演示文稿操作" },
    .{ .name = "pdf", .desc = "PDF 文档操作" },
    .{ .name = "export", .desc = "格式转换与导出" },
};

const GroupInfo = struct { name: []const u8, desc: []const u8 };
const groups = [_]GroupInfo{
    .{ .name = "writer", .desc = "Word 文档操作" },
    .{ .name = "calc", .desc = "Excel 电子表格操作" },
    .{ .name = "impress", .desc = "PPT 演示文稿操作" },
    .{ .name = "pdf", .desc = "PDF 文档操作" },
    .{ .name = "export", .desc = "格式转换与导出" },
};

fn findGroup(name: []const u8) ?GroupInfo {
    for (groups) |g| if (std.mem.eql(u8, g.name, name)) return g;
    return null;
}

fn findSpec(group: []const u8, name: []const u8) ?CmdSpec {
    for (cmd_specs) |s| {
        if (std.mem.eql(u8, s.group, group) and std.mem.eql(u8, s.name, name)) return s;
    }
    return null;
}

fn findOpt(spec: CmdSpec, long: []const u8) ?OptSpec {
    for (spec.opts) |o| {
        if (std.mem.eql(u8, o.long, long)) return o;
    }
    return null;
}
fn findShort(spec: CmdSpec, short: []const u8) ?OptSpec {
    for (spec.opts) |o| {
        if (o.short) |s| if (std.mem.eql(u8, s, short)) return o;
    }
    return null;
}

fn writeOptLine(c: *Ctx, o: OptSpec) void {
    var buf: std.ArrayList(u8) = .empty;
    if (o.required) buf.appendSlice(c.a, "  * ") catch {} else buf.appendSlice(c.a, "  ") catch {};
    buf.print(c.a, "--{s}", .{o.long}) catch {};
    if (o.short) |s| buf.print(c.a, "  -{s}", .{s}) catch {};
    if (o.kind != .flag) {
        const typ = switch (o.kind) { .int => "<int>", .float => "<float>", .str => "<str>", else => "<str>" };
        buf.print(c.a, "  {s}", .{typ}) catch {};
    } else {
        buf.appendSlice(c.a, "  <bool>") catch {};
    }
    if (o.desc.len > 0) buf.print(c.a, "  {s}", .{o.desc}) catch {};
    if (o.default) |d| buf.print(c.a, " [default: {s}]", .{d}) catch {};
    if (o.required) buf.appendSlice(c.a, " [required]") catch {};
    buf.append(c.a, '\n') catch {};
    c.out(buf.items);
}

fn printTopHelp(c: *Ctx) void {
    c.out("Usage: wps [OPTIONS] COMMAND [ARGS]...\n\n");
    c.out(" WPS Office 全量 CLI 工具 — 通过 COM 自动化驱动 WPS 桌面端\n\n");
    c.out("Options:\n");
    for (top_opts) |o| writeOptLine(c, o);
    c.out("\nCommands:\n");
    for (top_cmds) |cmd| c.outf("  {s: <9} {s}\n", .{ cmd.name, cmd.desc });
}

fn printGroupHelp(c: *Ctx, g: GroupInfo) void {
    c.outf("Usage: wps {s} [OPTIONS] COMMAND [ARGS]...\n\n", .{g.name});
    c.outf(" {s}\n\n", .{g.desc});
    c.out("Options:\n");
    writeOptLine(c, help_opt);
    c.out("\nCommands:\n");
    for (cmd_specs) |s| {
        if (std.mem.eql(u8, s.group, g.name)) {
            c.outf("  {s: <14} {s}\n", .{ s.name, s.desc });
        }
    }
}

fn printCmdHelp(c: *Ctx, prefix: []const u8, spec: CmdSpec) void {
    c.outf("Usage: wps {s} [OPTIONS]", .{prefix});
    for (spec.args) |a| {
        if (a.variadic) c.outf(" {{{s}}}...", .{a.name}) else c.outf(" {{{s}}}", .{a.name});
    }
    c.out("\n\n");
    c.outf(" {s}\n\n", .{spec.desc});
    if (spec.args.len > 0) {
        c.out("Arguments:\n");
        for (spec.args) |a| {
            c.outf("  * {s}  {s}  {s} [required]\n", .{ a.name, a.typ, a.desc });
        }
        c.out("\n");
    }
    c.out("Options:\n");
    for (spec.opts) |o| writeOptLine(c, o);
    writeOptLine(c, help_opt);
}

fn usageError(c: *Ctx, usage: []const u8, try_cmd: []const u8, msg: []const u8) u8 {
    c.errOutf("Usage: {s}\nTry '{s} --help' for help.\n", .{ usage, try_cmd });
    c.errOut("┌─ Error ─────────────────────────────────────────────────────────────────────┐\n");
    // wrap message at 75 columns (Rich default panel width 80 -> box 79, inner 75)
    var line: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, msg, ' ');
    while (it.next()) |word| {
        const extra: usize = if (line.items.len == 0) word.len else word.len + 1;
        if (line.items.len > 0 and line.items.len + extra > 75) {
            c.errOutf("│ {s}", .{line.items});
            if (line.items.len < 75) {
                var pad: usize = 75 - line.items.len;
                while (pad > 0) : (pad -= 1) c.errOut(" ");
            }
            c.errOut(" │\n");
            line.clearRetainingCapacity();
        }
        if (line.items.len > 0) line.append(c.a, ' ') catch {};
        line.appendSlice(c.a, word) catch {};
    }
    if (line.items.len > 0 or msg.len == 0) {
        c.errOutf("│ {s}", .{line.items});
        if (line.items.len < 75) {
            var pad: usize = 75 - line.items.len;
            while (pad > 0) : (pad -= 1) c.errOut(" ");
        }
        c.errOut(" │\n");
    }
    c.errOut("└─────────────────────────────────────────────────────────────────────────────┘\n");
    return 2;
}

fn usagePrefixFor(c: *Ctx, prefix: []const u8, spec: CmdSpec) []const u8 {
    var buf: std.ArrayList(u8) = .empty;
    buf.print(c.a, "wps {s} [OPTIONS]", .{prefix}) catch {};
    for (spec.args) |a| {
        if (a.variadic) buf.print(c.a, " {{{s}}}...", .{a.name}) catch {} else buf.print(c.a, " {{{s}}}", .{a.name}) catch {};
    }
    return buf.items;
}

fn specForName(name: []const u8) ?CmdSpec {
    if (std.mem.eql(u8, name, "version")) return .{ .group = "", .name = "version", .desc = "输出版本信息", .args = &.{}, .opts = &.{} };
    if (std.mem.eql(u8, name, "doctor")) return .{ .group = "", .name = "doctor", .desc = "诊断环境", .args = &.{}, .opts = &.{
        .{ .long = "report", .kind = .flag, .desc = "输出可粘贴到 GitHub Issue 的脱敏 markdown 报告" },
    } };
    return null;
}

fn isNegNumber(s: []const u8) bool {
    return s.len >= 2 and s[0] == '-' and ((s[1] >= '0' and s[1] <= '9') or s[1] == '.');
}

fn validateTokens(c: *Ctx, prefix: []const u8, spec: CmdSpec, tokens: []const []const u8) ?u8 {
    var seen_req: [32]bool = undefined;
    for (&seen_req) |*bseen| bseen.* = false;

    var pos_count: usize = 0;
    var extras: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    var stop_opts = false;
    const usage = usagePrefixFor(c, prefix, spec);
    while (i < tokens.len) : (i += 1) {
        const tok = tokens[i];
        if (!stop_opts and std.mem.eql(u8, tok, "--")) {
            stop_opts = true;
            continue;
        }
        if (!stop_opts and std.mem.startsWith(u8, tok, "--")) {
            const body = tok[2..];
            var name = body;
            var val: ?[]const u8 = null;
            if (std.mem.indexOfScalar(u8, body, '=')) |eq| {
                name = body[0..eq];
                val = body[eq + 1 ..];
            }
            const o = findOpt(spec, name) orelse {
                const m = std.fmt.allocPrint(c.a, "No such option: --{s}", .{name}) catch "";
                return usageError(c, usage, tryCmd(c, c.a, prefix), m);
            };
            if (o.kind == .flag) {
                if (val != null) {
                    const m = std.fmt.allocPrint(c.a, "Option '--{s}' does not take a value.", .{o.long}) catch "";
                    return usageError(c, usage, tryCmd(c, c.a, prefix), m);
                }
            } else {
                var v: []const u8 = undefined;
                if (val) |vv| {
                    v = vv;
                } else {
                    if (i + 1 >= tokens.len) {
                        const m = std.fmt.allocPrint(c.a, "Option '--{s}' requires an argument.", .{o.long}) catch "";
                        return usageError(c, usage, tryCmd(c, c.a, prefix), m);
                    }
                    const nxt = tokens[i + 1];
                    if (nxt.len > 1 and nxt[0] == '-' and !isNegNumber(nxt)) {
                        const m = std.fmt.allocPrint(c.a, "Option '--{s}' requires an argument.", .{o.long}) catch "";
                        return usageError(c, usage, tryCmd(c, c.a, prefix), m);
                    }
                    v = nxt;
                    i += 1;
                }
                if (validateValue(c, usage, tryCmd(c, c.a, prefix), o, v)) |code| return code;
            }
            for (spec.opts, 0..) |oo, oi| {
                if (std.mem.eql(u8, oo.long, o.long) and oo.required) seen_req[oi] = true;
            }
            continue;
        }
        if (!stop_opts and tok.len >= 2 and tok[0] == '-' and tok[1] != '-' and !(tok[1] >= '0' and tok[1] <= '9')) {
            const short = tok[1..2];
            const o = findShort(spec, short) orelse {
                const m = std.fmt.allocPrint(c.a, "No such option: -{s}", .{short}) catch "";
                return usageError(c, usage, tryCmd(c, c.a, prefix), m);
            };
            if (o.kind == .flag) {
                if (tok.len > 2) {
                    // combined short flags: process rest as further short flags is rare; reject unknown
                    const m = std.fmt.allocPrint(c.a, "No such option: -{s}", .{tok[1..]}) catch "";
                    return usageError(c, usage, tryCmd(c, c.a, prefix), m);
                }
            } else {
                var v: []const u8 = undefined;
                if (tok.len > 2) {
                    v = tok[2..];
                } else if (i + 1 < tokens.len and !(tokens[i + 1].len > 1 and tokens[i + 1][0] == '-' and !isNegNumber(tokens[i + 1]))) {
                    v = tokens[i + 1];
                    i += 1;
                } else {
                    const m = std.fmt.allocPrint(c.a, "Option '-{s}' requires an argument.", .{short}) catch "";
                    return usageError(c, usage, tryCmd(c, c.a, prefix), m);
                }
                if (validateValue(c, usage, tryCmd(c, c.a, prefix), o, v)) |code| return code;
            }
            for (spec.opts, 0..) |oo, oi| {
                if (oo.short) |os| {
                    if (std.mem.eql(u8, os, short) and oo.required) seen_req[oi] = true;
                }
            }
            continue;
        }
        // positional
        const is_variadic_last = spec.args.len > 0 and spec.args[spec.args.len - 1].variadic;
        if (pos_count < spec.args.len) {
            const a = spec.args[pos_count];
            if (a.kind == .int) {
                _ = std.fmt.parseInt(i64, tok, 10) catch {
                    const m = std.fmt.allocPrint(c.a, "Invalid value for '{s}': Input should be a valid integer, unable to parse string as an integer", .{a.name}) catch "";
                    return usageError(c, usage, tryCmd(c, c.a, prefix), m);
                };
            }
            pos_count += 1;
        } else if (is_variadic_last) {
            pos_count += 1;
        } else {
            extras.append(c.a, tok) catch {};
        }
    }
    // required positionals
    var req_args_count: usize = 0;
    for (spec.args) |a| {
        if (a.variadic) req_args_count += 1 else req_args_count += 1;
    }
    if (pos_count < req_args_count) {
        const missing = spec.args[pos_count];
        const m = std.fmt.allocPrint(c.a, "Missing argument '{s}'.", .{missing.name}) catch "";
        return usageError(c, usage, tryCmd(c, c.a, prefix), m);
    }
    // required options
    for (spec.opts, 0..) |o, oi| {
        if (o.required and !seen_req[oi]) {
            const m = if (o.short) |s|
                std.fmt.allocPrint(c.a, "Missing option '--{s}' / '-{s}'.", .{ o.long, s }) catch ""
            else
                std.fmt.allocPrint(c.a, "Missing option '--{s}'.", .{o.long}) catch "";
            return usageError(c, usage, tryCmd(c, c.a, prefix), m);
        }
    }
    if (extras.items.len > 0) {
        var joined: std.ArrayList(u8) = .empty;
        for (extras.items, 0..) |e, idx| {
            if (idx > 0) joined.append(c.a, ' ') catch {};
            joined.appendSlice(c.a, e) catch {};
        }
        const m = std.fmt.allocPrint(c.a, "Got unexpected extra argument(s) ({s})", .{joined.items}) catch "";
        return usageError(c, usage, tryCmd(c, c.a, prefix), m);
    }
    return null;
}

fn tryCmd(c: *Ctx, a: std.mem.Allocator, prefix: []const u8) []const u8 {
    _ = c;
    var buf: std.ArrayList(u8) = .empty;
    buf.print(a, "wps {s}", .{prefix}) catch {};
    return buf.items;
}

fn validateValue(c: *Ctx, usage: []const u8, try_cmd: []const u8, o: OptSpec, v: []const u8) ?u8 {
    switch (o.kind) {
        .int => {
            _ = std.fmt.parseInt(i64, v, 10) catch {
                const opt = if (o.short) |s| std.fmt.allocPrint(c.a, "'--{s}' / '-{s}'", .{ o.long, s }) catch "" else std.fmt.allocPrint(c.a, "'--{s}'", .{o.long}) catch "";
                const m = std.fmt.allocPrint(c.a, "Invalid value for {s}: Input should be a valid integer, unable to parse string as an integer", .{opt}) catch "";
                return usageError(c, usage, try_cmd, m);
            };
        },
        .float => {
            _ = std.fmt.parseFloat(f64, v) catch {
                const opt = if (o.short) |s| std.fmt.allocPrint(c.a, "'--{s}' / '-{s}'", .{ o.long, s }) catch "" else std.fmt.allocPrint(c.a, "'--{s}'", .{o.long}) catch "";
                const m = std.fmt.allocPrint(c.a, "Invalid value for {s}: Input should be a valid number, unable to parse string as a number", .{opt}) catch "";
                return usageError(c, usage, try_cmd, m);
            };
        },
        else => {},
    }
    return null;
}

pub fn preflight(c: *Ctx, argv: []const []const u8) ?u8 {
    if (argv.len == 0) {
        if (help_text.get("top_noargs")) |h| c.out(h) else printTopHelp(c);
        return 2;
    }
    const first = argv[0];
    if (std.mem.eql(u8, first, "--help")) {
        if (help_text.get("top")) |h| c.out(h) else printTopHelp(c);
        return 0;
    }
    if (std.mem.eql(u8, first, "--show-completion")) {
        c.out("Import-Module PSReadLine\n");
        c.out("Set-PSReadLineKeyHandler -Chord Tab -Function MenuComplete\n");
        c.out("$scriptblock = {\n");
        c.out("    param($wordToComplete, $commandAst, $cursorPosition)\n");
        c.out("    $Env:_WPS_COMPLETE = \"complete_powershell\"\n");
        c.out("    $Env:_WPS_COMPLETE_ARGS = $commandAst.ToString()\n");
        c.out("    $Env:_WPS_COMPLETE_WORD_TO_COMPLETE = $wordToComplete\n");
        c.out("    wps | ForEach-Object {\n");
        c.out("        $commandArray = $_ -Split \":::\"\n");
        c.out("        $command = $commandArray[0]\n");
        c.out("        $helpString = $commandArray[1]\n");
        c.out("        [System.Management.Automation.CompletionResult]::new(\n");
        c.out("            $command, $command, 'ParameterValue', $helpString)\n");
        c.out("    }\n");
        c.out("    $Env:_WPS_COMPLETE = \"\"\n");
        c.out("    $Env:_WPS_COMPLETE_ARGS = \"\"\n");
        c.out("    $Env:_WPS_COMPLETE_WORD_TO_COMPLETE = \"\"\n");
        c.out("}\n");
        c.out("Register-ArgumentCompleter -Native -CommandName wps -ScriptBlock $scriptblock\n");
        return 0;
    }
    if (std.mem.eql(u8, first, "--install-completion")) {
        const win = @import("win.zig");
        c.outf("pwsh completion installed in {s}\\Documents\\PowerShell\\Microsoft.PowerShell_profile.ps1\n", .{win.getHomeDir(c.a)});
        c.out("Completion will take effect once you restart the terminal\n");
        return 0;
    }
    if (std.mem.startsWith(u8, first, "-")) {
        const m = std.fmt.allocPrint(c.a, "No such option: {s}", .{first}) catch "";
        return usageError(c, "wps [OPTIONS] COMMAND [ARGS]...", "wps", m);
    }
    if (specForName(first)) |spec| {
        const tokens = argv[1..];
        for (tokens) |t| {
            if (std.mem.eql(u8, t, "--help")) {
                if (help_text.get(first)) |h| c.out(h) else printCmdHelp(c, first, spec);
                return 0;
            }
        }
        const usage = usagePrefixFor(c, first, spec);
        if (validateTokens(c, first, spec, tokens)) |code| return code;
        _ = usage;
        return null;
    }
    const g = findGroup(first) orelse {
        const m = std.fmt.allocPrint(c.a, "No such command '{s}'.", .{first}) catch "";
        return usageError(c, "wps [OPTIONS] COMMAND [ARGS]...", "wps", m);
    };
    if (argv.len == 1) {
        const gu = std.fmt.allocPrint(c.a, "wps {s} [OPTIONS] COMMAND [ARGS]...", .{g.name}) catch "";
        return usageError(c, gu, tryCmd(c, c.a, g.name), "Missing command.");
    }
    const second = argv[1];
    if (std.mem.eql(u8, second, "--help")) {
        if (help_text.get(g.name)) |h| c.out(h) else printGroupHelp(c, g);
        return 0;
    }
    const group_usage = std.fmt.allocPrint(c.a, "wps {s} [OPTIONS] COMMAND [ARGS]...", .{g.name}) catch "";
    if (std.mem.startsWith(u8, second, "-")) {
        const m = std.fmt.allocPrint(c.a, "No such option: {s}", .{second}) catch "";
        return usageError(c, group_usage, tryCmd(c, c.a, g.name), m);
    }
    const spec = findSpec(g.name, second) orelse {
        const m = std.fmt.allocPrint(c.a, "No such command '{s}'.", .{second}) catch "";
        return usageError(c, group_usage, tryCmd(c, c.a, g.name), m);
    };
    const tokens = argv[2..];
    for (tokens) |t| {
        if (std.mem.eql(u8, t, "--help")) {
            var prefix_buf: std.ArrayList(u8) = .empty;
            prefix_buf.print(c.a, "{s} {s}", .{ g.name, second }) catch {};
            if (help_text.get(prefix_buf.items)) |h| c.out(h) else printCmdHelp(c, prefix_buf.items, spec);
            return 0;
        }
    }
    const pref = tryPrefix(c, g.name, second) catch return 2;
    return validateTokens(c, pref, spec, tokens);
}

fn tryPrefix(c: *Ctx, group: []const u8, name: []const u8) ![]const u8 {
    return std.fmt.allocPrint(c.a, "{s} {s}", .{ group, name });
}
