//! Blender's interface theme (uiWidgetColors / ThemeUI) and UI metrics.
//!
//! Ported from BUI kit/intern/kit_intern.h (BKWCol, BKTheme) and the metrics in
//! kit_draw.c, which follow Blender's DNA_userdef_types.h and wm_window.cc.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const presets = @import("theme_presets.zig");

/// An sRGB colour with straight alpha, as Blender's themes store them.
pub const Color = struct {
    r: u8 = 0,
    g: u8 = 0,
    b: u8 = 0,
    a: u8 = 0xff,

    pub const transparent: Color = .{ .a = 0 };
    pub const white: Color = .{ .r = 0xff, .g = 0xff, .b = 0xff };
    pub const black: Color = .{};

    pub fn toSiv(c: Color) siv.Color {
        return .{
            .r = @as(f32, @floatFromInt(c.r)) / 255.0,
            .g = @as(f32, @floatFromInt(c.g)) / 255.0,
            .b = @as(f32, @floatFromInt(c.b)) / 255.0,
            .a = @as(f32, @floatFromInt(c.a)) / 255.0,
        };
    }

    pub fn opacity(c: Color, f: f32) Color {
        var out = c;
        out.a = @intFromFloat(std.math.clamp(@as(f32, @floatFromInt(c.a)) * f, 0, 255));
        return out;
    }

    pub fn gray(v: u8) Color {
        return .{ .r = v, .g = v, .b = v };
    }
};

/// Blender's `U.widget_unit` at UI scale 1, in logical pixels.
pub const unit: f32 = 20;
/// Blender's `UI_TEXT_MARGIN_X` (0.4 of a unit).
pub const pad: f32 = 8;
/// Blender's default 11 point UI text.
pub const font_size: f32 = 11;
/// Icons are drawn at 16 pixels in a 20 pixel unit (`UI_ICON_SIZE`).
pub const icon_size: f32 = 16;

pub const font_family = "Inter";
pub const font_bytes = @embedFile("fonts/Inter.ttf");

/// One widget type's colours, Blender's `uiWidgetColors`.
pub const WidgetColors = struct {
    outline: Color,
    outline_sel: Color,
    inner: Color,
    inner_sel: Color,
    item: Color,
    text: Color,
    text_sel: Color,
    shaded: bool = false,
    shadetop: i16 = 0,
    shadedown: i16 = 0,
    roundness: f32 = 0.2,

    /// Corner radius for a widget one unit tall (`widget_radius_from_zoom`).
    pub fn radius(self: WidgetColors) f32 {
        return self.roundness * unit;
    }

    pub fn swapShade(self: *WidgetColors) void {
        std.mem.swap(i16, &self.shadetop, &self.shadedown);
    }
};

pub const Theme = struct {
    regular: WidgetColors,
    tool: WidgetColors,
    toggle: WidgetColors,
    radio: WidgetColors,
    option: WidgetColors,
    textfield: WidgetColors,
    num: WidgetColors,
    numslider: WidgetColors,
    menu: WidgetColors,
    pulldown: WidgetColors,
    menu_back: WidgetColors,
    menu_item: WidgetColors,
    list_item: WidgetColors,
    box: WidgetColors,
    scroll: WidgetColors,
    progress: WidgetColors,
    tooltip: WidgetColors,
    tab: WidgetColors,
    pie_menu: WidgetColors,
    curve: WidgetColors,

    region_bg: Color,
    header_bg: Color,
    tabs_bg: Color,
    panel_header: Color,
    panel_back: Color,
    panel_sub_back: Color,
    panel_outline: Color,
    text: Color,
    text_hi: Color,
    emboss: Color,
    cursor: Color,
    selection: Color,
    menu_shadow_fac: f32,
    menu_shadow_width: f32,
    panel_roundness: f32,

    file_back: Color,
    file_text: Color,
    file_header: Color,
    file_row_alternate: Color,

    node_back: Color,
    node_grid: Color,
    node_wire: Color,
    node_body: Color,
    node_outline: Color,
    node_selected: Color,
    node_active: Color,
    area_header: Color,

    pub const dark = presets.dark;
    pub const light = presets.light;
};
