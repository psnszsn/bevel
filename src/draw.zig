//! Blender's widget drawing on a siv canvas: the rounded widget base with
//! its outline and emboss line, state colours, and the small shapes widgets
//! share (arrows, chevrons, the checkmark).
//!
//! Ported from BUI kit/intern/kit_draw.c, which follows Blender's
//! interface_widgets.cc.  Coordinates are the canvas's logical pixels; siv
//! scales them to the display.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const theme_mod = @import("theme.zig");
const state = @import("state.zig");
const icons = @import("icons.zig");

pub const Color = theme_mod.Color;
pub const WidgetColors = theme_mod.WidgetColors;

pub const Point = struct { x: f32 = 0, y: f32 = 0 };

pub const Rect = struct {
    x: f32 = 0,
    y: f32 = 0,
    w: f32 = 0,
    h: f32 = 0,

    pub fn inset(r: Rect, d: f32) Rect {
        return .{ .x = r.x + d, .y = r.y + d, .w = @max(0, r.w - 2 * d), .h = @max(0, r.h - 2 * d) };
    }

    pub fn insetX(r: Rect, d: f32) Rect {
        return .{ .x = r.x + d, .y = r.y, .w = @max(0, r.w - 2 * d), .h = r.h };
    }

    pub fn center(r: Rect) Point {
        return .{ .x = r.x + r.w / 2, .y = r.y + r.h / 2 };
    }

    pub fn contains(r: Rect, p: Point) bool {
        return p.x >= r.x and p.x < r.x + r.w and p.y >= r.y and p.y < r.y + r.h;
    }

    pub fn toSiv(r: Rect) siv.Rect {
        return .{ .x = r.x, .y = r.y, .width = r.w, .height = r.h };
    }
};

/// Which corners of a widget are rounded.  Widgets joined in an align group
/// keep only their outer corners.
pub const Corners = bitpack struct {
    tl: bool = true,
    tr: bool = true,
    br: bool = true,
    bl: bool = true,

    pub const all: Corners = .{};
    pub const none: Corners = .{ .tl = false, .tr = false, .br = false, .bl = false };
    pub const left: Corners = .{ .tr = false, .br = false };
    pub const right: Corners = .{ .tl = false, .bl = false };
    pub const top: Corners = .{ .bl = false, .br = false };
    pub const bottom: Corners = .{ .tl = false, .tr = false };

    pub fn intersect(a: Corners, b: Corners) Corners {
        return .{ .tl = a.tl and b.tl, .tr = a.tr and b.tr, .br = a.br and b.br, .bl = a.bl and b.bl };
    }

    /// The radii as a node's visual takes them (logical corners).
    pub fn visual(c: Corners, rad: f32) siv.Corners {
        return .{
            .top_start = if (c.tl) rad else 0,
            .top_end = if (c.tr) rad else 0,
            .bottom_end = if (c.br) rad else 0,
            .bottom_start = if (c.bl) rad else 0,
        };
    }

    fn radii(c: Corners, rad: f32) siv.Radii {
        return .{
            .top_left = if (c.tl) rad else 0,
            .top_right = if (c.tr) rad else 0,
            .bottom_right = if (c.br) rad else 0,
            .bottom_left = if (c.bl) rad else 0,
        };
    }
};

/// Blender's `UI_STATE_*` / `UI_SELECT` button flags.
pub const Flags = bitpack struct {
    hover: bool = false,
    select: bool = false,
    disabled: bool = false,
    active_default: bool = false,
    no_emboss: bool = false,
    /// Another widget is joined below this one, so the emboss line is skipped.
    align_down: bool = false,
    indeterminate: bool = false,
};

fn clampU8(v: f32) u8 {
    return @intFromFloat(std.math.clamp(v, 0, 255));
}

/// Blends `c` towards `to` by `fac`, keeping alpha (`color_blend_v3_v3`).
pub fn blend3(c: Color, to: Color, fac: f32) Color {
    if (fac == 0) return c;
    return .{
        .r = clampU8((1 - fac) * @as(f32, @floatFromInt(c.r)) + fac * @as(f32, @floatFromInt(to.r))),
        .g = clampU8((1 - fac) * @as(f32, @floatFromInt(c.g)) + fac * @as(f32, @floatFromInt(to.g))),
        .b = clampU8((1 - fac) * @as(f32, @floatFromInt(c.b)) + fac * @as(f32, @floatFromInt(to.b))),
        .a = c.a,
    };
}

/// `color_blend_v4_v4v4`: `fac` of `a`, the rest of `b`.
pub fn blend4(a: Color, b: Color, fac: f32) Color {
    const faci: u32 = @intFromFloat(std.math.clamp(fac * 255.0 + 0.5, 0, 255));
    const facm = 255 - faci;
    return .{
        .r = @intCast((faci * a.r + facm * b.r) / 256),
        .g = @intCast((faci * a.g + facm * b.g) / 256),
        .b = @intCast((faci * a.b + facm * b.b) / 256),
        .a = @intCast((faci * a.a + facm * b.a) / 256),
    };
}

fn grayscale(c: Color) u32 {
    return (54 * @as(u32, c.r) + 182 * @as(u32, c.g) + 19 * @as(u32, c.b)) / 255;
}

const Hsl = struct { h: f32, s: f32, l: f32 };

fn rgbToHsl(c: Color) Hsl {
    const r = @as(f32, @floatFromInt(c.r)) / 255.0;
    const g = @as(f32, @floatFromInt(c.g)) / 255.0;
    const b = @as(f32, @floatFromInt(c.b)) / 255.0;
    const cmax = @max(r, g, b);
    const cmin = @min(r, g, b);
    const l = @min(1.0, (cmax + cmin) / 2.0);
    var h: f32 = 0;
    var s: f32 = 0;
    if (cmax != cmin) {
        const d = cmax - cmin;
        s = if (l > 0.5) d / (2.0 - cmax - cmin) else d / (cmax + cmin);
        if (cmax == r) {
            h = (g - b) / d + @as(f32, if (g < b) 6.0 else 0.0);
        } else if (cmax == g) {
            h = (b - r) / d + 2.0;
        } else {
            h = (r - g) / d + 4.0;
        }
        h /= 6.0;
    }
    return .{ .h = h, .s = s, .l = l };
}

fn hslToRgb(hsl: Hsl, a: u8) Color {
    const h = hsl.h;
    const s = std.math.clamp(hsl.s, 0, 1);
    const l = std.math.clamp(hsl.l, 0, 1);
    const nr = std.math.clamp(@abs(h * 6.0 - 3.0) - 1.0, 0.0, 1.0);
    const ng = std.math.clamp(2.0 - @abs(h * 6.0 - 2.0), 0.0, 1.0);
    const nb = std.math.clamp(2.0 - @abs(h * 6.0 - 4.0), 0.0, 1.0);
    const chroma = (1.0 - @abs(2.0 * l - 1.0)) * s;
    return .{
        .r = clampU8(((nr - 0.5) * chroma + l) * 255.0 + 0.5),
        .g = clampU8(((ng - 0.5) * chroma + l) * 255.0 + 0.5),
        .b = clampU8(((nb - 0.5) * chroma + l) * 255.0 + 0.5),
        .a = a,
    };
}

fn mulHsl(c: Color, h: f32, s: f32, l: f32) Color {
    var hsl = rgbToHsl(c);
    hsl.h *= h;
    hsl.s *= s;
    hsl.l *= l;
    return hslToRgb(hsl, c.a);
}

pub fn shade(c: Color, amount: i16) Color {
    const add = struct {
        fn f(v: u8, d: i16) u8 {
            return @intCast(std.math.clamp(@as(i16, v) + d, 0, 255));
        }
    }.f;
    return .{ .r = add(c.r, amount), .g = add(c.g, amount), .b = add(c.b, amount), .a = c.a };
}

/// The hover highlight (BUI's bk_widget_active_color).
pub fn activeColor(w: *WidgetColors) void {
    const dark = grayscale(w.text) > grayscale(w.inner);
    w.inner = mulHsl(w.inner, 1.0, 1.15, if (dark) 1.2 else 1.1);
    w.outline = blend4(w.outline, w.outline_sel, 0.5);
    w.outline_sel = mulHsl(w.outline_sel, 1.0, 1.15, 1.15);
    w.text = mulHsl(w.text, 1.0, 1.15, if (dark) 1.25 else 0.8);
}

fn halveAlpha(c: Color) Color {
    return .{ .r = c.r, .g = c.g, .b = c.b, .a = c.a / 2 };
}

/// A widget type's colours for the given state (`widget_state`).
pub fn widgetState(base: WidgetColors, flags: Flags) WidgetColors {
    var w = base;
    if (flags.disabled) {
        inline for (.{ "outline", "outline_sel", "inner", "inner_sel", "item", "text", "text_sel" }) |f| {
            @field(w, f) = halveAlpha(@field(w, f));
        }
    }
    if (flags.select) {
        w.inner = w.inner_sel;
        w.outline = w.outline_sel;
        w.text = .{ .r = w.text_sel.r, .g = w.text_sel.g, .b = w.text_sel.b, .a = w.text.a };
        w.swapShade();
    } else {
        if (flags.active_default) {
            w.inner = w.inner_sel;
            w.outline = w.outline_sel;
            w.text = w.text_sel;
        }
        if (flags.hover) activeColor(&w);
    }
    return w;
}

/// Menu items highlight differently (`widget_state_menu_item`).
pub fn menuItemState(base: WidgetColors, flags: Flags) WidgetColors {
    var w = base;
    if (flags.disabled and flags.hover) {
        w.text.a = 128;
        w.inner = blend3(w.inner, w.text, 0.5);
        w.inner.a = 64;
    } else if (flags.disabled) {
        w.text.a = 128;
    } else if (flags.active_default or flags.select) {
        w.inner = w.inner_sel;
        w.outline = w.outline_sel;
        w.text = w.text_sel;
    } else if (flags.hover) {
        w.inner = blend3(w.inner, w.text, 0.2);
        w.outline = blend3(w.outline, w.outline_sel, 0.5);
        w.text = w.text_sel;
        w.inner.a = 255;
        w.text.a = 255;
    }
    return w;
}

pub const Align = enum { left, center, right };
pub const Side = enum { left, right, top, bottom };

/// What a draw callback draws with.
pub const Ctx = struct {
    d: siv.Draw,

    fn solid(c: Color) siv.PaintDesc.Options {
        return .{ .color = c.toSiv() };
    }

    pub fn fillRect(self: Ctx, r: Rect, color: Color) void {
        if (color.a == 0 or r.w <= 0 or r.h <= 0) return;
        siv.drawRect(self.d, r.toSiv());
        siv.drawFill(self.d, solid(color), .{});
    }

    pub fn fillRound(self: Ctx, r: Rect, rad: f32, corners: Corners, color: Color) void {
        if (color.a == 0 or r.w <= 0 or r.h <= 0) return;
        siv.drawRoundedRect(self.d, r.toSiv(), corners.radii(rad));
        siv.drawFill(self.d, solid(color), .{});
    }

    pub fn strokeRound(self: Ctx, r: Rect, rad: f32, corners: Corners, color: Color, thickness: f32) void {
        if (color.a == 0 or r.w <= 0 or r.h <= 0) return;
        siv.drawRoundedRect(self.d, r.toSiv(), corners.radii(rad));
        siv.drawStroke(self.d, .{ .width = thickness }, solid(color));
    }

    pub fn line(self: Ctx, a: Point, b: Point, color: Color, thickness: f32) void {
        siv.drawMoveTo(self.d, a.x, a.y);
        siv.drawLineTo(self.d, b.x, b.y);
        siv.drawStroke(self.d, .{ .width = thickness }, solid(color));
    }

    pub fn polyline(self: Ctx, points: []const Point, color: Color, thickness: f32) void {
        if (points.len < 2) return;
        siv.drawMoveTo(self.d, points[0].x, points[0].y);
        for (points[1..]) |p| siv.drawLineTo(self.d, p.x, p.y);
        siv.drawStroke(self.d, .{ .width = thickness, .join = .round, .cap = .round }, solid(color));
    }

    pub fn polygon(self: Ctx, points: []const Point, color: Color) void {
        if (points.len < 3) return;
        siv.drawMoveTo(self.d, points[0].x, points[0].y);
        for (points[1..]) |p| siv.drawLineTo(self.d, p.x, p.y);
        siv.drawClose(self.d);
        siv.drawFill(self.d, solid(color), .{});
    }

    pub fn circle(self: Ctx, c: Point, radius: f32, color: Color) void {
        siv.drawEllipse(self.d, .{ .x = c.x - radius, .y = c.y - radius, .width = 2 * radius, .height = 2 * radius });
        siv.drawFill(self.d, solid(color), .{});
    }

    pub fn ring(self: Ctx, c: Point, radius: f32, color: Color, thickness: f32) void {
        siv.drawEllipse(self.d, .{ .x = c.x - radius, .y = c.y - radius, .width = 2 * radius, .height = 2 * radius });
        siv.drawStroke(self.d, .{ .width = thickness }, solid(color));
    }

    /// A rectangle shaded between two colours, top to bottom or left to right.
    pub fn gradientRect(self: Ctx, r: Rect, rad: f32, corners: Corners, from: Color, to: Color, horizontal: bool) void {
        if (r.w <= 0 or r.h <= 0) return;
        const stops = [_]siv.GradientStop{
            .{ .offset = 0, .color = from.toSiv() },
            .{ .offset = 1, .color = to.toSiv() },
        };
        siv.drawRoundedRect(self.d, r.toSiv(), corners.radii(rad));
        siv.drawFill(self.d, .{
            .type = .linear,
            .stops = &stops,
            .x0 = r.x,
            .y0 = r.y,
            .x1 = if (horizontal) r.x + r.w else r.x,
            .y1 = if (horizontal) r.y else r.y + r.h,
        }, .{});
    }

    /// Draws one line of text inside `r`, vertically centred.  Text that
    /// does not fit is cut with an ellipsis.
    pub fn text(self: Ctx, r: Rect, str: []const u8, color: Color, alignment: Align) void {
        if (str.len == 0 or r.w <= 0 or color.a == 0) return;
        const y = r.y + @floor((r.h - state.lineHeight()) / 2);
        siv.drawText(self.d, r.x, y, r.w, str, textStyle(color, alignment));
    }

    /// As `text`, with the font scaled by `scale` (zoomed canvases).
    pub fn textScaled(self: Ctx, r: Rect, str: []const u8, color: Color, alignment: Align, scale: f32) void {
        if (str.len == 0 or r.w <= 0 or color.a == 0) return;
        var style = textStyle(color, alignment);
        style.font_size = theme_mod.font_size * scale;
        const y = r.y + (r.h - state.lineHeight() * scale) / 2;
        siv.drawText(self.d, r.x, y, r.w, str, style);
    }

    /// Draws `icon` centred in `r` at Blender's 16 pixel icon size.
    pub fn icon(self: Ctx, which: icons.Icon, r: Rect, color: Color) void {
        const size = theme_mod.icon_size;
        const c = r.center();
        self.iconIn(which, .{ .x = @round(c.x - size / 2), .y = @round(c.y - size / 2), .w = size, .h = size }, color);
    }

    /// Draws `icon` filling `r`.
    pub fn iconIn(self: Ctx, which: icons.Icon, r: Rect, color: Color) void {
        if (which == .none) return;
        var buf: [96]u8 = undefined;
        const name = icons.themeName(which, &buf);
        siv.drawIcon(self.d, name, r.toSiv(), icons.tint(which, color).toSiv(), .{ .no_fallbacks = true });
    }

    /// The small triangle at the end of a number field
    /// (`shape_preset_init_number_arrows`).
    pub fn numberArrow(self: Ctx, r: Rect, triasize: f32, where: Side, color: Color) void {
        const verts = [3][2]f32{ .{ -0.352077, 0.532607 }, .{ -0.352077, -0.549313 }, .{ 0.330000, -0.008353 } };
        const horizontal = where == .left or where == .right;
        const minsize = if (horizontal) r.h else r.w;
        var centx = r.x + 0.4 * minsize;
        var centy = r.y + r.h - 0.5 * minsize;
        var sizex = -0.5 * triasize * minsize;
        var sizey = sizex;
        var swap = false;
        switch (where) {
            .left => {},
            .right => {
                centx = r.x + r.w - 0.4 * minsize;
                sizex = -sizex;
            },
            .top => {
                centx = r.x + 0.5 * minsize;
                centy = r.y + 0.5 * minsize;
                sizey = -sizey;
                swap = true;
            },
            .bottom => {
                centx = r.x + 0.5 * minsize;
                sizex = -sizex;
                swap = true;
            },
        }
        var pts: [3]Point = undefined;
        for (verts, 0..) |v, i| {
            const vx = if (swap) v[1] else v[0];
            const vy = if (swap) v[0] else v[1];
            pts[i] = .{ .x = sizex * vx + centx, .y = centy - sizey * vy };
        }
        self.polygon(&pts, color);
    }

    /// The down chevron on menu buttons (`shape_preset_trias_from_rect_menu`).
    /// Returns false when the button is too narrow to show it.
    pub fn menuChevron(self: Ctx, r: Rect, color: Color) bool {
        if (r.w / r.h < 0.5) return false;
        var centx = r.x + 0.52 * r.h;
        const centy = r.y + 0.5 * r.h;
        const size = 0.4 * r.h;
        if (r.w > r.h * 1.1) centx = r.x + r.w - 0.32 * r.h;
        self.chevron(.{ .x = centx, .y = centy }, size, .bottom, color);
        return true;
    }

    /// A chevron pointing `dir`, as wide as `size * 0.84`.
    pub fn chevron(self: Ctx, c: Point, size: f32, dir: Side, color: Color) void {
        const s = size * 0.42;
        const lw = @max(1.0, 0.17 * 0.8 * size);
        const pts: [3]Point = switch (dir) {
            .bottom => .{ .{ .x = c.x - s, .y = c.y - s * 0.4 }, .{ .x = c.x, .y = c.y + s * 0.5 }, .{ .x = c.x + s, .y = c.y - s * 0.4 } },
            .top => .{ .{ .x = c.x - s, .y = c.y + s * 0.4 }, .{ .x = c.x, .y = c.y - s * 0.5 }, .{ .x = c.x + s, .y = c.y + s * 0.4 } },
            .right => .{ .{ .x = c.x - s * 0.4, .y = c.y - s }, .{ .x = c.x + s * 0.5, .y = c.y }, .{ .x = c.x - s * 0.4, .y = c.y + s } },
            .left => .{ .{ .x = c.x + s * 0.4, .y = c.y - s }, .{ .x = c.x - s * 0.5, .y = c.y }, .{ .x = c.x + s * 0.4, .y = c.y + s } },
        };
        self.polyline(&pts, color, lw);
    }

    /// The checkmark, as Blender's widget shader draws it
    /// (ROUNDBOX_TRIA_CHECK): two bars cut from a rotated triangle.  `r` is
    /// the square checkbox.
    pub fn checkmark(self: Ctx, r: Rect, color: Color) void {
        const h = r.h;
        const centx = r.x + 0.5 * h;
        const centy = r.y + r.h - 0.5 * h;
        const size = 0.5 * h * 1.7;
        const shift_x = [2]f32{ 0.08, 0.4 };
        for (shift_x, 0..) |sx, k| {
            const uvc_x = -sx;
            const uvc_y: f32 = -0.65;
            const cut = uvc_x - uvc_y;
            const uv = [4][2]f32{ .{ 0, 0 }, .{ cut, 0 }, .{ cut + 0.14, 0.14 }, .{ 0, 0.14 } };
            var pts: [4]Point = undefined;
            for (uv, 0..) |p, a| {
                const du = p[0] - uvc_x;
                const dv = p[1] - uvc_y;
                const px = -0.6 + 0.70588 * (du + dv);
                var py = 0.70588 * (dv - du);
                if (k == 1) py = -py;
                const rx = px * 0.0872 + py * 0.996 - 0.1;
                const ry = px * -0.996 + py * 0.0872 + 0.2;
                pts[a] = .{ .x = centx + rx * size, .y = centy - ry * size };
            }
            self.polygon(&pts, color);
        }
    }

    /// The dash of an indeterminate checkbox.
    pub fn dash(self: Ctx, r: Rect, color: Color) void {
        const s = 0.5 * r.h;
        const cx = r.x + 0.5 * r.h;
        const cy = r.y + 0.5 * r.h;
        self.fillRect(.{ .x = cx - 0.5 * s, .y = cy - 0.1 * s, .w = s, .h = 0.2 * s }, color);
    }

    /// Grey checkerboard shown behind translucent colours.
    pub fn checker(self: Ctx, r: Rect, rad: f32, corners: Corners, size: f32) void {
        siv.drawRoundedRect(self.d, r.toSiv(), corners.radii(rad));
        siv.drawPushClip(self.d, .{});
        defer siv.drawPop(self.d);
        self.fillRect(r, .gray(100));
        var row: usize = 0;
        var y = r.y;
        while (y < r.y + r.h) : (y += size) {
            var x = r.x + @as(f32, if (row % 2 == 0) 0 else size);
            while (x < r.x + r.w) : (x += 2 * size) {
                self.fillRect(.{ .x = x, .y = y, .w = size, .h = size }, .gray(160));
            }
            row += 1;
        }
    }

    /// Clips to `r` until `unclip`.
    pub fn clip(self: Ctx, r: Rect) void {
        siv.drawRect(self.d, r.toSiv());
        siv.drawPushClip(self.d, .{});
    }

    pub fn unclip(self: Ctx) void {
        siv.drawPop(self.d);
    }
};

/// The style all widget text is drawn and measured with.
pub fn textStyle(color: Color, alignment: Align) siv.TextStyleDesc.Options {
    return .{
        .family = theme_mod.font_family,
        .font_size = theme_mod.font_size,
        .color = color.toSiv(),
        .@"align" = switch (alignment) {
            .left => .start,
            .center => .center,
            .right => .end,
        },
        .flags = .{ .no_wrap = true, .ellipsize = true },
        .max_lines = 1,
        .direction = .ltr,
    };
}

/// One rounded box: inner fill, outline and the emboss line under it
/// (Blender's `uiWidgetBase`).
pub const Base = struct {
    r: Rect,
    rad: f32,
    corners: Corners = .all,
    inner: bool = true,
    outline: bool = true,
    emboss: bool = true,
    /// Shade left-to-right instead of top-to-bottom (vertical scrollbars).
    shade_horizontal: bool = false,

    /// `round_box_edges`: the radius never exceeds what the rect can hold.
    pub fn init(r: Rect, rad_in: f32, corners: Corners) Base {
        const hnum: f32 = if ((corners.tl and corners.tr) or (corners.bl and corners.br)) 1 else 2;
        const vnum: f32 = if ((corners.tl and corners.bl) or (corners.tr and corners.br)) 1 else 2;
        const minsize = @min(r.w * hnum, r.h * vnum);
        return .{ .r = r, .rad = @max(0, @min(rad_in, 0.5 * minsize)), .corners = corners };
    }

    pub fn draw(self: Base, ctx: Ctx, w: WidgetColors) void {
        self.drawEx(ctx, w, null);
    }

    /// Draws with `fill` in place of the theme's inner colour (swatches).
    pub fn drawEx(self: Base, ctx: Ctx, w: WidgetColors, fill: ?Color) void {
        const r = self.r;
        if (r.w <= 0 or r.h <= 0) return;

        // Emboss only if the outline is visible, otherwise it reads as a gap.
        if (self.emboss and w.outline.a != 0) {
            const emboss = state.theme.emboss;
            if (emboss.a != 0) self.embossLine(ctx, emboss);
        }

        // As in Blender, the outline is the ring left between the whole shape
        // and the inner one pixel in.  It needs an opaque inner to cover the
        // middle; otherwise the ring is stroked.
        const has_outline = self.outline and w.outline.a != 0;
        const inner_color = fill orelse w.inner;
        const ring_by_fill = has_outline and (self.inner or fill != null) and inner_color.a == 0xff;
        if (ring_by_fill) ctx.fillRound(r, self.rad, self.corners, w.outline);

        if (self.inner or fill != null) {
            const inset: f32 = if (ring_by_fill) 1 else if (self.outline) 0.5 else 0;
            const ir = r.inset(inset);
            const cr = @max(0, self.rad - inset);
            if (fill) |c| {
                ctx.fillRound(ir, cr, self.corners, c);
            } else if (w.shaded and (w.shadetop != 0 or w.shadedown != 0)) {
                ctx.gradientRect(ir, cr, self.corners, shade(w.inner, w.shadetop), shade(w.inner, w.shadedown), self.shade_horizontal);
            } else {
                ctx.fillRound(ir, cr, self.corners, w.inner);
            }
        }

        if (has_outline and !ring_by_fill) {
            ctx.strokeRound(r.inset(0.5), @max(0, self.rad - 0.5), self.corners, w.outline, 1);
        }
    }

    /// A one pixel line following the bottom edge, one pixel below it.
    fn embossLine(self: Base, ctx: Ctx, color: Color) void {
        const r = self.r;
        const y = r.y + r.h + 0.5;
        const pi = std.math.pi;
        const d = ctx.d;
        if (self.corners.bl and self.rad > 0) {
            siv.drawMoveTo(d, r.x, y - self.rad);
            siv.drawArc(d, r.x + self.rad, y - self.rad, self.rad, pi, pi * 0.5);
        } else {
            siv.drawMoveTo(d, r.x, y);
        }
        if (self.corners.br and self.rad > 0) {
            siv.drawLineTo(d, r.x + r.w - self.rad, y);
            siv.drawArc(d, r.x + r.w - self.rad, y - self.rad, self.rad, pi * 0.5, 0);
        } else {
            siv.drawLineTo(d, r.x + r.w, y);
        }
        siv.drawStroke(d, .{ .width = 1 }, .{ .color = color.toSiv() });
    }
};
