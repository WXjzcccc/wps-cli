const std = @import("std");

pub const HelpEntry = struct { key: []const u8, data: []const u8 };

pub const entries = [_]HelpEntry{
    .{ .key = "top_noargs", .data = @embedFile("help_texts/44.txt") },
    .{ .key = "top", .data = @embedFile("help_texts/00.txt") },
    .{ .key = "version", .data = @embedFile("help_texts/01.txt") },
    .{ .key = "doctor", .data = @embedFile("help_texts/02.txt") },
    .{ .key = "writer", .data = @embedFile("help_texts/03.txt") },
    .{ .key = "writer new", .data = @embedFile("help_texts/04.txt") },
    .{ .key = "writer info", .data = @embedFile("help_texts/05.txt") },
    .{ .key = "writer replace", .data = @embedFile("help_texts/06.txt") },
    .{ .key = "writer count", .data = @embedFile("help_texts/07.txt") },
    .{ .key = "writer table-insert", .data = @embedFile("help_texts/08.txt") },
    .{ .key = "writer table-get", .data = @embedFile("help_texts/09.txt") },
    .{ .key = "writer image-insert", .data = @embedFile("help_texts/10.txt") },
    .{ .key = "writer page-setup", .data = @embedFile("help_texts/11.txt") },
    .{ .key = "writer export-pdf", .data = @embedFile("help_texts/12.txt") },
    .{ .key = "writer style-apply", .data = @embedFile("help_texts/13.txt") },
    .{ .key = "calc", .data = @embedFile("help_texts/14.txt") },
    .{ .key = "calc new", .data = @embedFile("help_texts/15.txt") },
    .{ .key = "calc info", .data = @embedFile("help_texts/16.txt") },
    .{ .key = "calc sheet-list", .data = @embedFile("help_texts/17.txt") },
    .{ .key = "calc cell-get", .data = @embedFile("help_texts/18.txt") },
    .{ .key = "calc cell-set", .data = @embedFile("help_texts/19.txt") },
    .{ .key = "calc cell-range", .data = @embedFile("help_texts/20.txt") },
    .{ .key = "calc cell-formula", .data = @embedFile("help_texts/21.txt") },
    .{ .key = "calc chart-create", .data = @embedFile("help_texts/22.txt") },
    .{ .key = "calc sort", .data = @embedFile("help_texts/23.txt") },
    .{ .key = "calc export-csv", .data = @embedFile("help_texts/24.txt") },
    .{ .key = "impress", .data = @embedFile("help_texts/25.txt") },
    .{ .key = "impress new", .data = @embedFile("help_texts/26.txt") },
    .{ .key = "impress info", .data = @embedFile("help_texts/27.txt") },
    .{ .key = "impress slide-list", .data = @embedFile("help_texts/28.txt") },
    .{ .key = "impress slide-add", .data = @embedFile("help_texts/29.txt") },
    .{ .key = "impress slide-delete", .data = @embedFile("help_texts/30.txt") },
    .{ .key = "impress text-set", .data = @embedFile("help_texts/31.txt") },
    .{ .key = "impress text-get", .data = @embedFile("help_texts/32.txt") },
    .{ .key = "impress image-insert", .data = @embedFile("help_texts/33.txt") },
    .{ .key = "impress export-pdf", .data = @embedFile("help_texts/34.txt") },
    .{ .key = "pdf", .data = @embedFile("help_texts/35.txt") },
    .{ .key = "pdf info", .data = @embedFile("help_texts/36.txt") },
    .{ .key = "pdf merge", .data = @embedFile("help_texts/37.txt") },
    .{ .key = "pdf extract-pages", .data = @embedFile("help_texts/38.txt") },
    .{ .key = "pdf split", .data = @embedFile("help_texts/39.txt") },
    .{ .key = "pdf watermark", .data = @embedFile("help_texts/40.txt") },
    .{ .key = "export", .data = @embedFile("help_texts/41.txt") },
    .{ .key = "export convert", .data = @embedFile("help_texts/42.txt") },
    .{ .key = "export batch", .data = @embedFile("help_texts/43.txt") },
};

pub fn get(key: []const u8) ?[]const u8 {
    for (entries) |e| {
        if (std.mem.eql(u8, e.key, key)) return e.data;
    }
    return null;
}
