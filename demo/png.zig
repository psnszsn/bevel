//! A minimal PNG writer for screenshots: 8-bit RGBA, stored (uncompressed).
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");

fn chunk(w: *std.Io.Writer, tag: *const [4]u8, parts: []const []const u8) !void {
    var len: u32 = 0;
    for (parts) |p| len += @intCast(p.len);
    try w.writeInt(u32, len, .big);
    var crc: std.hash.Crc32 = .init();
    crc.update(tag);
    try w.writeAll(tag);
    for (parts) |p| {
        crc.update(p);
        try w.writeAll(p);
    }
    try w.writeInt(u32, crc.final(), .big);
}

/// Writes `pixels` (RGBA rows, premultiplied alpha as siv captures them) as
/// a PNG.  Captures of opaque windows need no conversion.
pub fn write(w: *std.Io.Writer, pixels: []const u8, width: u32, height: u32) !void {
    try w.writeAll("\x89PNG\r\n\x1a\n");
    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], width, .big);
    std.mem.writeInt(u32, ihdr[4..8], height, .big);
    ihdr[8..13].* = .{ 8, 6, 0, 0, 0 };
    try chunk(w, "IHDR", &.{&ihdr});

    // One IDAT per row: a zlib stream of stored blocks, split across chunks.
    const stride = @as(usize, width) * 4;
    var adler: std.hash.Adler32 = .{};
    for (0..height) |y| {
        const row = pixels[y * stride ..][0..stride];
        const block_len: u16 = @intCast(stride + 1);
        var head: [8]u8 = undefined;
        var n: usize = 0;
        if (y == 0) {
            head[0..2].* = .{ 0x78, 0x01 };
            n = 2;
        }
        head[n] = if (y + 1 == height) 1 else 0;
        std.mem.writeInt(u16, head[n + 1 ..][0..2], block_len, .little);
        std.mem.writeInt(u16, head[n + 3 ..][0..2], ~block_len, .little);
        head[n + 5] = 0; // filter: none
        n += 6;
        adler.update(&.{0});
        adler.update(row);
        var tail: [4]u8 = undefined;
        var tail_len: usize = 0;
        if (y + 1 == height) {
            std.mem.writeInt(u32, &tail, adler.adler, .big);
            tail_len = 4;
        }
        try chunk(w, "IDAT", &.{ head[0..n], row, tail[0..tail_len] });
    }
    try chunk(w, "IEND", &.{});
}
