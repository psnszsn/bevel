//! Blender's icon set, looked up through siv's icon theme.
//!
//! The SVG files in assets/icons are named `bw-<name>-symbolic.svg` (drawn
//! in the colour given) or `bw-<name>.svg` (their own colours); `init` adds
//! their directory to the application's icon path.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const gen = @import("icons_gen.zig");
const theme = @import("theme.zig");

pub const Icon = gen.Icon;

/// Theme icon colours by kind (Blender's userdef_default_theme.c): scene,
/// collection, object, object data, modifier, shading, folder, fund.
const tints = [_]theme.Color{
    .{ .r = 0xe6, .g = 0xe6, .b = 0xe6 },
    .{ .r = 0xf4, .g = 0xf4, .b = 0xf4 },
    .{ .r = 0xee, .g = 0x9e, .b = 0x5d },
    .{ .r = 0x00, .g = 0xd4, .b = 0xa3 },
    .{ .r = 0x74, .g = 0xa2, .b = 0xff },
    .{ .r = 0xcc, .g = 0x64, .b = 0x70 },
    .{ .r = 0xe3, .g = 0xc1, .b = 0x6c },
    .{ .r = 0xfb, .g = 0x32, .b = 0x56 },
};

/// The colour `icon` is drawn in when the widget's text colour is `color`.
pub fn tint(icon: Icon, color: theme.Color) theme.Color {
    const kind = gen.kind[@backingInt(icon)];
    if (kind <= 0) return color;
    return tints[@intCast(kind - 1)].opacity(@as(f32, @floatFromInt(color.a)) / 255.0);
}

/// The icon's name in the icon theme.
pub fn themeName(icon: Icon, buf: []u8) []const u8 {
    const tag = @tagName(icon);
    const symbolic = gen.kind[@backingInt(icon)] >= 0;
    var w: std.Io.Writer = .fixed(buf);
    w.writeAll("bw-") catch return "";
    for (tag) |c| w.writeByte(if (c == '_') '-' else c) catch return "";
    if (symbolic) w.writeAll("-symbolic") catch return "";
    return w.buffered();
}
