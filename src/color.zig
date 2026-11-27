//! Colour widgets: the swatch that opens a picker, and the picker itself
//! (wheel or square, value or hue strip, RGB / HSV / hex fields, alpha).
//!
//! Both report `change` on their node; read the colour with `colorOf` and
//! set it with `setColor`.
//!
//! Ported from BUI kit/intern/kit_color.c, which follows Blender's
//! interface_templates.cc (uiTemplateColorPicker) and
//! interface_widgets.cc (ui_draw_but_HSVCIRCLE, ui_draw_but_HSVCUBE,
//! widget_swatch).  The eyedropper is not ported.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const basic = @import("basic.zig");
const number = @import("number.zig");
const face = @import("face.zig");
const text_mod = @import("text.zig");
const menu = @import("menu.zig");

const Core = widget.Core;
const Rect = draw.Rect;
const Point = draw.Point;
const Ctx = draw.Ctx;

/// Red, green, blue and alpha, each from 0 to 1.
pub const Rgba = [4]f32;

pub const Hsv = struct {
    h: f32 = 0,
    s: f32 = 0,
    v: f32 = 0,

    pub fn toRgb(self: Hsv) [3]f32 {
        const h = (self.h - @floor(self.h)) * 6;
        const i: u32 = @intFromFloat(@floor(h));
        const f = h - @floor(h);
        const p = self.v * (1 - self.s);
        const q = self.v * (1 - self.s * f);
        const t = self.v * (1 - self.s * (1 - f));
        return switch (i % 6) {
            0 => .{ self.v, t, p },
            1 => .{ q, self.v, p },
            2 => .{ p, self.v, t },
            3 => .{ p, q, self.v },
            4 => .{ t, p, self.v },
            else => .{ self.v, p, q },
        };
    }

    pub fn fromRgb(rgb: [3]f32) Hsv {
        const max = @max(rgb[0], rgb[1], rgb[2]);
        const min = @min(rgb[0], rgb[1], rgb[2]);
        const d = max - min;
        var h: f32 = 0;
        if (d > 1e-6) {
            if (max == rgb[0]) {
                h = (rgb[1] - rgb[2]) / d;
            } else if (max == rgb[1]) {
                h = 2 + (rgb[2] - rgb[0]) / d;
            } else {
                h = 4 + (rgb[0] - rgb[1]) / d;
            }
            h /= 6;
            if (h < 0) h += 1;
        }
        return .{ .h = h, .s = if (max > 1e-6) d / max else 0, .v = max };
    }

    /// Follows `rgb`, keeping the hue of a grey and the saturation of black,
    /// which RGB cannot hold.
    fn follow(self: *Hsv, rgb: [3]f32) void {
        const back = self.toRgb();
        if (@abs(back[0] - rgb[0]) <= 0.002 and @abs(back[1] - rgb[1]) <= 0.002 and @abs(back[2] - rgb[2]) <= 0.002) return;
        const fresh: Hsv = .fromRgb(rgb);
        self.* = .{
            .h = if (fresh.s < 1e-4 or fresh.v < 1e-4) self.h else fresh.h,
            .s = if (fresh.v < 1e-4) self.s else fresh.s,
            .v = fresh.v,
        };
    }
};

pub fn toColor(rgb: [3]f32, alpha: f32) draw.Color {
    const f = struct {
        fn f(v: f32) u8 {
            return @intFromFloat(std.math.clamp(v, 0, 1) * 255 + 0.5);
        }
    }.f;
    return .{ .r = f(rgb[0]), .g = f(rgb[1]), .b = f(rgb[2]), .a = f(alpha) };
}

/// "#rrggbb", "rrggbb" or "rgb".
pub fn parseHex(text_in: []const u8) ?[3]f32 {
    var text = std.mem.trim(u8, text_in, " \t\x00");
    if (text.len > 0 and text[0] == '#') text = text[1..];
    var rgb: [3]f32 = undefined;
    if (text.len == 6) {
        for (0..3) |i| {
            const v = std.fmt.parseInt(u8, text[i * 2 ..][0..2], 16) catch return null;
            rgb[i] = @as(f32, @floatFromInt(v)) / 255;
        }
        return rgb;
    }
    if (text.len == 3) {
        for (0..3) |i| {
            const v = std.fmt.parseInt(u8, text[i..][0..1], 16) catch return null;
            rgb[i] = @as(f32, @floatFromInt(v * 17)) / 255;
        }
        return rgb;
    }
    return null;
}

// ---------------------------------------------------------------------------
// Picker

pub const PickerKind = enum { circle, square };

pub const PickerOptions = struct {
    color: Rgba = .{ 1, 1, 1, 1 },
    alpha: bool = true,
    kind: PickerKind = .circle,
};

const PartKind = enum { circle, square, hue_strip, value_strip };
const Field = enum(u8) { red, green, blue, hue, saturation, value, alpha, hex, mode };

const Slot = struct {
    picker: *Picker = undefined,
    field: Field = .red,
};

const Picker = struct {
    core: Core = .{},
    color: Rgba = .{ 1, 1, 1, 1 },
    hsv: Hsv = .{},
    parts: [2]siv.Node = @splat(.null),
    sliders: [7]siv.Node = @splat(.null),
    groups: [3]siv.Node = @splat(.null),
    hex: siv.Node = .null,
    slots: [9]Slot = @splat(.{}),
    /// Told about changes, for a picker opened by a swatch.
    owner_ctx: ?*anyopaque = null,
    owner_fn: ?*const fn (ctx: ?*anyopaque, color: Rgba) void = null,

    fn rgb(self: *const Picker) [3]f32 {
        return .{ self.color[0], self.color[1], self.color[2] };
    }

    /// Brings every part in line with `color` and `hsv`, except the field
    /// the user is changing.
    fn sync(self: *Picker, txn: siv.Txn, except: ?Field) void {
        for (self.parts) |p| if (p != .null) siv.invalidate(txn, p);
        const values = [7]f32{ self.color[0], self.color[1], self.color[2], self.hsv.h, self.hsv.s, self.hsv.v, self.color[3] };
        for (self.sliders, values, 0..) |node, v, i| {
            if (node == .null) continue;
            if (except) |f| if (@backingInt(f) == i) continue;
            siv.widgetSetValue(txn, node, v);
        }
        if (self.hex != .null and except != .hex) {
            var buf: [8]u8 = undefined;
            const c = toColor(self.rgb(), 1);
            const hex = std.fmt.bufPrint(&buf, "{x:0>2}{x:0>2}{x:0>2}", .{ c.r, c.g, c.b }) catch return;
            text_mod.setFieldText(txn, self.hex, hex);
        }
    }

    fn changed(self: *Picker, window: siv.Window, except: ?Field) void {
        const txn = siv.txnBegin(window) catch return;
        self.sync(txn, except);
        siv.txnCommit(txn) catch return;
        if (self.owner_fn) |f| f(self.owner_ctx, self.color);
        widget.emitChange(self.core.node, 0, 0);
    }

    fn applyHsv(self: *Picker) void {
        const c = self.hsv.toRgb();
        self.color[0] = c[0];
        self.color[1] = c[1];
        self.color[2] = c[2];
    }

    fn onSlider(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const slot: *Slot = @ptrCast(@alignCast(user_data));
        const self = slot.picker;
        const v: f32 = @floatCast(e.value);
        switch (slot.field) {
            .red, .green, .blue => {
                self.color[@backingInt(slot.field)] = v;
                self.hsv.follow(self.rgb());
            },
            .hue => self.hsv.h = v,
            .saturation => self.hsv.s = v,
            .value => self.hsv.v = v,
            .alpha => self.color[3] = v,
            else => return .pass,
        }
        switch (slot.field) {
            .hue, .saturation, .value => self.applyHsv(),
            else => {},
        }
        self.changed(e.window, slot.field);
        return .handled;
    }

    fn onHex(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const slot: *Slot = @ptrCast(@alignCast(user_data));
        const self = slot.picker;
        const c = parseHex(widget.eventText(e)) orelse return .handled;
        self.color[0] = c[0];
        self.color[1] = c[1];
        self.color[2] = c[2];
        self.hsv = .fromRgb(c);
        self.changed(e.window, .hex);
        return .handled;
    }

    fn onMode(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const slot: *Slot = @ptrCast(@alignCast(user_data));
        const self = slot.picker;
        const txn = siv.txnBegin(e.window) catch return .handled;
        for (self.groups, 0..) |g, i| siv.setHidden(txn, g, i != e.index);
        siv.txnCommit(txn) catch {};
        return .handled;
    }
};

const Part = struct {
    core: Core = .{},
    picker: *Picker = undefined,
    kind: PartKind = .circle,
    width: f32 = 0,

    fn measure(user_data: ?*anyopaque, _: siv.Node, c: *const siv.Constraints) callconv(.c) siv.Size {
        const self = widget.cast(Part, user_data);
        const stretch = self.kind == .square or self.kind == .hue_strip;
        const w = if (stretch and !std.math.isInf(c.max_width)) @max(self.width, c.max_width) else self.width;
        return .{ .width = w, .height = self.core.height };
    }

    fn set(self: *Part, window: siv.Window, x: f32, y: f32, w: f32, h: f32) void {
        const hsv = &self.picker.hsv;
        switch (self.kind) {
            .circle => {
                const radius = @min(w, h) * 0.5 - 1;
                const dx = x - w / 2;
                const dy = h / 2 - y;
                var hue = std.math.atan2(dx, dy) / (2 * std.math.pi) + 0.5;
                hue -= @floor(hue);
                hsv.h = hue;
                hsv.s = @min(1, @sqrt(dx * dx + dy * dy) / @max(1, radius));
            },
            .square => {
                hsv.s = std.math.clamp(x / @max(1, w), 0, 1);
                hsv.v = std.math.clamp(1 - y / @max(1, h), 0, 1);
            },
            .hue_strip => hsv.h = std.math.clamp(x / @max(1, w), 0, 0.9999),
            .value_strip => hsv.v = std.math.clamp(1 - y / @max(1, h), 0, 1),
        }
        self.picker.applyHsv();
        self.picker.changed(window, null);
    }

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Part, user_data);
        const rect = siv.nodeGetRect(node) catch return .pass;
        const was = self.core.pressed;
        _ = self.core.track(e);
        if (self.core.pressed and (e.phase == .down or e.phase == .move)) {
            self.set(e.window, e.x, e.y, rect.width, rect.height);
            return .handled;
        }
        if (was != self.core.pressed) self.core.redraw(e.window);
        return .pass;
    }

    fn onScroll(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Part, user_data);
        if (e.dy == 0) return .pass;
        const p = self.picker;
        p.hsv.v = std.math.clamp(p.hsv.v + @as(f32, if (e.dy < 0) 0.05 else -0.05), 0, 1);
        p.applyHsv();
        p.changed(e.window, null);
        return .handled;
    }

    /// The ringed dot that marks the picked colour.
    fn cursor(self: *const Part, ctx: Ctx, p: Point) void {
        const hsv = self.picker.hsv;
        const radius = ((if (self.core.pressed) @as(f32, 20) else 12) + 1) * 0.5;
        ctx.circle(p, radius + 1, draw.Color.black.opacity(hsv.v / 2));
        ctx.circle(p, radius, draw.Color.white.opacity(@min(1 - hsv.v + 0.2, 0.8)));
        ctx.circle(p, radius - 1, toColor(hsv.toRgb(), 1));
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Part, user_data);
        const ctx: Ctx = .{ .d = d };
        const hsv = self.picker.hsv;
        const outline = state.theme.regular.outline;
        const r: Rect = .{ .x = 0, .y = 0, .w = w, .h = h };
        const pi = std.math.pi;
        switch (self.kind) {
            .circle => {
                // Hue runs around the rim; saturation grows from the grey
                // at the centre, which is a blend along the radius.
                const c = r.center();
                const radius = @min(w, h) * 0.5 - 1;
                // Hue 0 is at the bottom and grows clockwise; the sweep
                // starts at the right, a quarter turn earlier.
                var stops: [13]siv.GradientStop = undefined;
                for (&stops, 0..) |*s, i| {
                    const f = @as(f32, @floatFromInt(i)) / 12;
                    const hue = @mod(f - 0.25, 1.0);
                    s.* = .{ .offset = f, .color = toColor((Hsv{ .h = hue, .s = 1, .v = hsv.v }).toRgb(), 1).toSiv() };
                }
                const circle: siv.Rect = .{ .x = c.x - radius, .y = c.y - radius, .width = 2 * radius, .height = 2 * radius };
                siv.drawEllipse(d, circle);
                siv.drawFill(d, .{ .type = .sweep, .stops = &stops, .x0 = c.x, .y0 = c.y, .start_angle = 0, .end_angle = 2 * pi }, .{});
                const grey = toColor(.{ hsv.v, hsv.v, hsv.v }, 1);
                const fade = [_]siv.GradientStop{
                    .{ .offset = 0, .color = grey.toSiv() },
                    .{ .offset = 1, .color = grey.opacity(0).toSiv() },
                };
                siv.drawEllipse(d, circle);
                siv.drawFill(d, .{ .type = .radial, .stops = &fade, .x0 = c.x, .y0 = c.y, .x1 = c.x, .y1 = c.y, .r0 = 0, .r1 = radius }, .{});
                ctx.ring(c, radius, outline, 1);
                const ang = 2 * pi * hsv.h + pi / 2.0;
                const rad = std.math.clamp(hsv.s, 0, 1) * radius;
                self.cursor(ctx, .{ .x = c.x + @cos(ang) * rad, .y = c.y + @sin(ang) * rad });
            },
            .square => {
                const hue = toColor((Hsv{ .h = hsv.h, .s = 1, .v = 1 }).toRgb(), 1);
                ctx.gradientRect(r, 0, .none, .white, hue, true);
                ctx.gradientRect(r, 0, .none, draw.Color.black.opacity(0), .black, false);
                ctx.strokeRound(r.inset(0.5), 0, .none, outline, 1);
                self.cursor(ctx, .{ .x = hsv.s * w, .y = (1 - hsv.v) * h });
            },
            .hue_strip => {
                var stops: [7]siv.GradientStop = undefined;
                for (&stops, 0..) |*s, i| {
                    const f = @as(f32, @floatFromInt(i)) / 6;
                    s.* = .{ .offset = f, .color = toColor((Hsv{ .h = f, .s = 1, .v = 1 }).toRgb(), 1).toSiv() };
                }
                siv.drawRect(d, r.toSiv());
                siv.drawFill(d, .{ .type = .linear, .stops = &stops, .x0 = 0, .y0 = 0, .x1 = w, .y1 = 0 }, .{});
                ctx.strokeRound(r.inset(0.5), 0, .none, outline, 1);
                self.cursor(ctx, .{ .x = hsv.h * w, .y = h * 0.5 });
            },
            .value_strip => {
                const top = toColor((Hsv{ .h = hsv.h, .s = hsv.s, .v = 1 }).toRgb(), 1);
                ctx.gradientRect(r, 0, .none, top, .black, false);
                ctx.strokeRound(r.inset(0.5), 0, .none, outline, 1);
                self.cursor(ctx, .{ .x = w * 0.5, .y = (1 - hsv.v) * h });
            },
        }
    }

    fn build(txn: siv.Txn, parent: siv.Node, picker: *Picker, kind: PartKind, width: f32, height: f32, name: []const u8) siv.Node {
        const node = siv.canvas(txn, parent, .{});
        const self = widget.create(Part, txn, node, name) orelse return .null;
        self.picker = picker;
        self.kind = kind;
        self.width = width;
        self.core.height = height;
        siv.setCanvas(txn, node, .{ .user_data = self, .draw = drawFn, .measure = measure });
        widget.rigid(txn, node);
        widget.semantics(txn, &self.core, .slider, .{ .flags = .{ .focusable = false } });
        siv.setCursor(txn, node, .crosshair);
        siv.onDefault(txn, node, .pointer, onPointer, null, self);
        siv.onDefault(txn, node, .scroll, onScroll, null, self);
        return node;
    }
};

fn buildPicker(txn: siv.Txn, parent: siv.Node, opts: PickerOptions) ?*Picker {
    const root = siv.flex(txn, parent, .{ .axis = .column, .gap = 1, .align_items = .stretch });
    if (root == .null) return null;
    const self = widget.create(Picker, txn, root, "Color") orelse return null;
    const l = widget.create(widget.Layout, txn, root, "") orelse return null;
    l.axis = .column;
    siv.setDefaultLayout(txn, root, .{ .width = .{ .unit = .px, .value = 10 * theme.unit }, .flags = .{ .no_shrink = true } });
    self.color = opts.color;
    self.hsv = .fromRgb(self.rgb());
    for (&self.slots, 0..) |*slot, i| slot.* = .{ .picker = self, .field = @fromBackingInt(@intCast(i)) };

    const area = 7.5 * theme.unit;
    switch (opts.kind) {
        .circle => {
            const top = siv.flex(txn, root, .{ .axis = .row, .justify = .space_between, .align_items = .start });
            widget.rigid(txn, top);
            siv.setLayout(txn, top, .{ .padding = .{ .start = 0.5 * theme.unit, .bottom = 6 } });
            self.parts[0] = Part.build(txn, top, self, .circle, area, area, "Hue and Saturation");
            self.parts[1] = Part.build(txn, top, self, .value_strip, theme.unit, area, "Value");
        },
        .square => {
            self.parts[0] = Part.build(txn, root, self, .square, area, area, "Saturation and Value");
            siv.setLayout(txn, self.parts[0], .{ .padding = .{ .bottom = 6 } });
            self.parts[1] = Part.build(txn, root, self, .hue_strip, area, theme.unit, "Hue");
        },
    }
    _ = basic.separator(txn, root, .{});
    const mode = basic.enumRow(txn, root, .{ .options = &.{ "RGB", "HSV", "Hex" }, .label = "Colour Model" });
    siv.on(txn, mode, .change, Picker.onMode, null, &self.slots[@backingInt(Field.mode)]);
    _ = basic.separator(txn, root, .{});

    const names = [_][]const u8{ "Red", "Green", "Blue", "Hue", "Saturation", "Value" };
    const values = [_]f32{ self.color[0], self.color[1], self.color[2], self.hsv.h, self.hsv.s, self.hsv.v };
    for (0..2) |g| {
        const group = basic.column(txn, root, .{ .joined = true });
        self.groups[g] = group;
        for (0..3) |k| {
            const i = g * 3 + k;
            const s = number.slider(txn, group, .{ .label = names[i], .value = values[i] });
            self.sliders[i] = s;
            siv.on(txn, s, .change, Picker.onSlider, null, &self.slots[i]);
        }
    }
    self.groups[2] = basic.column(txn, root, .{});
    var buf: [8]u8 = undefined;
    const c = toColor(self.rgb(), 1);
    const hex = std.fmt.bufPrint(&buf, "{x:0>2}{x:0>2}{x:0>2}", .{ c.r, c.g, c.b }) catch "";
    self.hex = text_mod.textField(txn, self.groups[2], .{ .label = "Hex", .text = hex });
    siv.on(txn, self.hex, .change, Picker.onHex, null, &self.slots[@backingInt(Field.hex)]);
    siv.setHidden(txn, self.groups[1], true);
    siv.setHidden(txn, self.groups[2], true);

    if (opts.alpha) {
        _ = basic.separator(txn, root, .{});
        const a = number.slider(txn, root, .{ .label = "Alpha", .value = self.color[3] });
        self.sliders[@backingInt(Field.alpha)] = a;
        siv.on(txn, a, .change, Picker.onSlider, null, &self.slots[@backingInt(Field.alpha)]);
    }
    return self;
}

/// The colour picker, as it appears under a swatch.  Reports `change`.
pub fn colorPicker(txn: siv.Txn, parent: siv.Node, opts: PickerOptions) siv.Node {
    const self = buildPicker(txn, parent, opts) orelse return .null;
    return self.core.node;
}

// ---------------------------------------------------------------------------
// Swatch

pub const SwatchOptions = struct {
    color: Rgba = .{ 1, 1, 1, 1 },
    alpha: bool = true,
    kind: PickerKind = .circle,
    /// The accessible name.
    label: []const u8 = "Color",
    disabled: bool = false,
};

const Swatch = struct {
    core: Core = .{},
    face: face.Face = .{},
    color: Rgba = .{ 1, 1, 1, 1 },
    alpha: bool = true,
    kind: PickerKind = .circle,
    window: siv.Window = .null,
    open: bool = false,
    /// In the base: the colour, drawn; the outline over it; and the ring
    /// shown while hovered or open.
    fill: siv.Node = .null,
    outline: siv.Node = .null,
    ring: siv.Node = .null,

    pub fn apply(self: *Swatch, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .button, .{ .flags = .{ .focusable = true } });
        const colors = draw.widgetState(state.theme.regular, .{ .disabled = self.core.disabled });
        const p = face.place(txn, &self.core, self.face, .{});
        const rad = face.baseRadius(&self.core, p, colors.radius(), p.corners);
        const outline = colors.outline.a != 0;
        siv.setVisual(txn, self.face.base, .{
            .radius = p.corners.visual(rad),
            .flags = .{ .clip = true },
            .shadows = face.embossLine(outline and !p.joined_down),
        });
        siv.setVisual(txn, self.outline, .{
            .border_color = colors.outline.toSiv(),
            .border_width = if (outline) 1 else 0,
            .radius = p.corners.visual(rad),
            .flags = .{ .no_hit_test = true },
        });
        siv.setVisual(txn, self.ring, .{
            .border_color = state.theme.text.opacity(0.35).toSiv(),
            .border_width = 1,
            .radius = p.corners.visual(rad),
            .flags = .{ .no_hit_test = true },
        });
        siv.setHidden(txn, self.ring, !((self.core.hover or self.open) and !self.core.disabled));
        siv.invalidate(txn, self.fill);
    }

    /// The accessible name.
    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Swatch, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Swatch, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    /// The colour; with alpha below one, the left half opaque and the
    /// right half over a checkerboard.  The base's rounding cuts it.
    fn drawFill(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Swatch, user_data);
        const ctx: Ctx = .{ .d = d };
        const r: Rect = .{ .w = w, .h = h };
        var shown = toColor(.{ self.color[0], self.color[1], self.color[2] }, self.color[3]);
        if (self.core.disabled) shown = shown.opacity(0.5);
        if (self.alpha and self.color[3] < 1) {
            const half_x = @floor(w / 2);
            // Inside the outline, where Blender starts the checkerboard.
            const right: Rect = (Rect{ .x = half_x, .y = 0, .w = w - half_x, .h = h }).inset(1);
            ctx.checker(right, 0, .none, 4);
            ctx.fillRect(.{ .w = half_x, .h = h }, toColor(.{ self.color[0], self.color[1], self.color[2] }, 1));
            ctx.fillRect(right, shown);
        } else {
            ctx.fillRect(r, shown);
        }
    }

    fn buildPanel(ctx: ?*anyopaque, txn: siv.Txn, content: siv.Node) void {
        const self = widget.cast(Swatch, ctx);
        const picker = buildPicker(txn, content, .{ .color = self.color, .alpha = self.alpha, .kind = self.kind }) orelse return;
        picker.owner_ctx = self;
        picker.owner_fn = picked;
        siv.setLayout(txn, content, .{ .padding = .{ .start = 8, .end = 8, .top = 8, .bottom = 8 } });
    }

    fn picked(ctx: ?*anyopaque, color: Rgba) void {
        const self = widget.cast(Swatch, ctx);
        self.color = color;
        self.core.redraw(self.window);
        widget.emitChange(self.core.node, 0, 0);
    }

    fn closed(ctx: ?*anyopaque, window: siv.Window) void {
        const self = widget.cast(Swatch, ctx);
        self.open = false;
        self.core.redraw(window);
    }

    fn onActivate(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Swatch, user_data);
        if (self.core.disabled or self.open) return .handled;
        self.window = e.window;
        self.open = menu.openPanel(e.window, node, self, buildPanel, closed);
        self.core.redraw(e.window);
        return .handled;
    }
};

/// A colour shown in a button.  Clicking it opens the picker.
pub fn colorSwatch(txn: siv.Txn, parent: siv.Node, opts: SwatchOptions) siv.Node {
    const self = face.leaf(Swatch, txn, parent, opts.label, 3 * theme.unit, .{ .stack = true }) orelse return .null;
    self.color = opts.color;
    self.alpha = opts.alpha;
    self.kind = opts.kind;
    self.core.disabled = opts.disabled;
    self.fill = siv.canvas(txn, self.face.base, .{ .user_data = self, .draw = Swatch.drawFill });
    siv.setDefaultLayout(txn, self.fill, .{
        .inset_start = 0,
        .inset_end = 0,
        .inset_top = 0,
        .inset_bottom = 0,
        .flags = .{ .inset_start = true, .inset_end = true, .inset_top = true, .inset_bottom = true },
    });
    siv.setSemantics(txn, self.fill, .{ .role = .none });
    siv.setVisual(txn, self.fill, .{ .flags = .{ .no_hit_test = true } });
    self.outline = face.plate(txn, self.face.base, .{});
    self.ring = face.plate(txn, self.face.base, .{});
    self.apply(txn);
    siv.onDefault(txn, self.core.node, .activate, Swatch.onActivate, null, self);
    siv.setWidget(txn, self.core.node, .{ .user_data = self, .set_label = Swatch.setLabel, .set_disabled = Swatch.setDisabled });
    return self.core.node;
}

/// The colour a swatch or a picker holds.
pub fn colorOf(node: siv.Node) Rgba {
    if (widget.get(Swatch, node)) |s| return s.color;
    if (widget.get(Picker, node)) |p| return p.color;
    return .{ 0, 0, 0, 1 };
}

/// Sets a swatch's or a picker's colour, without a `change` report.
pub fn setColor(txn: siv.Txn, node: siv.Node, color: Rgba) void {
    if (widget.get(Swatch, node)) |s| {
        s.color = color;
        s.apply(txn);
    } else if (widget.get(Picker, node)) |p| {
        p.color = color;
        p.hsv.follow(p.rgb());
        p.sync(txn, null);
    } else siv.txnFail(txn, .error_invalid_argument);
}
