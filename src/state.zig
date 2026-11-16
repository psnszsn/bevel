//! What every widget shares: the Blender theme in use and text metrics.
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const theme_mod = @import("theme.zig");
const draw = @import("draw.zig");

pub const Theme = theme_mod.Theme;

/// The theme widgets draw with.  Change it with `setTheme`.
pub var theme: Theme = Theme.dark;

var app_handle: ?siv.App = null;
var line_height: f32 = 0;

pub const InitOptions = struct {
    theme: Theme = Theme.dark,
    /// Directory holding Blender's icons (this package's assets/icons).
    /// Without it, widgets draw no icons.
    icon_dir: ?[]const u8 = null,
};

/// Call once after creating the application: adds the interface font and
/// icons, and applies the theme.
pub fn init(app: siv.App, opts: InitOptions) !void {
    app_handle = app;
    try siv.appAddFont(app, theme_mod.font_family, theme_mod.font_bytes);
    if (opts.icon_dir) |dir| try siv.appAddIconPath(app, dir);
    line_height = 0;
    try setTheme(app, opts.theme);
}

/// Switches every widget to `new_theme`.  siv's own colours follow, so stock
/// siv nodes (editors, scroll bars, focus rings) match, and every canvas
/// draws again.
pub fn setTheme(app: siv.App, new_theme: Theme) !void {
    theme = new_theme;
    const t = &theme;
    const map = [_]struct { siv.ColorToken, theme_mod.Color }{
        .{ .window_bg, t.region_bg },
        .{ .window_fg, t.text },
        .{ .view_bg, t.textfield.inner },
        .{ .view_fg, t.textfield.text },
        .{ .card_bg, t.panel_back },
        .{ .card_fg, t.text },
        .{ .muted_fg, t.text.opacity(0.6) },
        .{ .border, t.regular.outline },
        .{ .separator, t.text.opacity(0.15) },
        .{ .control_bg, t.regular.inner },
        .{ .control_fg, t.regular.text },
        .{ .accent, t.regular.inner_sel },
        .{ .accent_fg, t.regular.text_sel },
        .{ .selection_bg, t.selection },
        .{ .selection_fg, t.text_hi },
        .{ .focus_ring, t.cursor },
        .{ .track, t.scroll.inner },
        .{ .knob, t.scroll.item },
        // Tooltips are siv's own, drawn in its inverse colours.
        .{ .inverse_bg, t.tooltip.inner },
        .{ .inverse_fg, t.tooltip.text },
    };
    for (map) |m| try siv.appSetThemeColor(app, .all, m[0], m[1].toSiv());
}

/// Height of one line of widget text.
pub fn lineHeight() f32 {
    if (line_height == 0) {
        const a = app_handle orelse return theme_mod.font_size * 1.2;
        const m = siv.appMeasureText(a, "Ag", 0, draw.textStyle(.white, .left)) catch return theme_mod.font_size * 1.2;
        line_height = m.height;
    }
    return line_height;
}

/// Width of `str` in logical pixels.
pub fn textWidth(str: []const u8) f32 {
    if (str.len == 0) return 0;
    const a = app_handle orelse return 0;
    const m = siv.appMeasureText(a, str, 0, draw.textStyle(.white, .left)) catch return 0;
    return @ceil(m.width);
}
