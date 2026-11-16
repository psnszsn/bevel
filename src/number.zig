//! Number fields and sliders.
//!
//! - Drag sideways to change the value (Shift finer, Ctrl snaps).  A number
//!   field locks the pointer while dragged, so the drag never hits a screen
//!   edge; Escape or a secondary click cancels.
//! - Click an arrow to step, click the middle or press Enter to type a
//!   value; Ctrl+click types at once.
//! - Ctrl+wheel steps.  With focus, Backspace resets to the default and
//!   minus negates.
//!
//! Both report `change` with the new value on the returned node and answer
//! `siv.widgetGetValue` and `siv.widgetSetValue`.
//!
//! Ported from BUI kit/intern/kit_widgets.c, which follows Blender's
//! interface_handlers.cc (ui_do_but_NUM, ui_do_but_SLI) and
//! interface_widgets.cc (widget_numbut, widget_numslider).  Blender's
//! multi-value drag (dragging down over several fields) is not ported.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const input = @import("input.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const edit = @import("edit.zig");

const Core = widget.Core;
const Rect = draw.Rect;
const Ctx = draw.Ctx;

pub const NumberOptions = struct {
    value: f64 = 0,
    min: ?f64 = null,
    max: ?f64 = null,
    /// Change per pixel dragged and per arrow click.  Integers step by 1.
    step: ?f64 = null,
    /// Decimals shown.
    precision: u8 = 3,
    integer: bool = false,
    /// Shown at the left; also the accessible name.
    label: []const u8 = "",
    /// A unit after the value, such as " m" or "°".
    suffix: []const u8 = "",
    /// Backspace resets to this.
    default: ?f64 = null,
    disabled: bool = false,
};

const Zone = enum(u2) { middle, left, right };

const Number = struct {
    core: Core = .{},
    spec: input.Spec = .{},
    precision: u8 = 3,
    value: f64 = 0,
    suffix: []const u8 = "",
    default: ?f64 = null,
    zone: Zone = .middle,
    dragging: bool = false,
    drag: input.Drag = .{},
    /// The pointer is locked and reports relative motion.
    locked: bool = false,
    saw_relative: bool = false,
    editor: edit.Overlay = .{},

    fn format(self: *const Number, buf: []u8, suffix: bool) []const u8 {
        return input.formatValue(buf, self.value, self.spec.integer, self.precision, if (suffix) self.suffix else "");
    }

    fn handleWidth(self: *const Number, w: f32) f32 {
        return @min(@floor(w / 3), @floor(self.core.height * 0.7));
    }

    fn apply(self: *Number, txn: siv.Txn) void {
        var buf: [64]u8 = undefined;
        widget.semantics(txn, &self.core, if (self.spec.slider) .slider else .spin_button, .{
            .value_min = self.spec.min,
            .value_max = self.spec.max,
            .value_now = self.value,
            .value_step = if (self.spec.slider) 0 else self.spec.step,
            .value_text = self.format(&buf, true),
            .flags = .{ .focusable = true, .has_value = true },
        });
        siv.invalidate(txn, self.core.node);
    }

    /// Sets the value as the user did: redraws and reports the change.
    fn userSet(self: *Number, window: siv.Window, v: f64) void {
        const c = self.spec.clamp(v);
        if (c == self.value) return;
        const txn = siv.txnBegin(window) catch return;
        self.value = c;
        self.apply(txn);
        siv.txnCommit(txn) catch return;
        widget.emitChange(self.core.root, c, 0);
    }

    fn endDrag(self: *Number, window: siv.Window) void {
        self.dragging = false;
        if (self.locked) {
            self.locked = false;
            siv.windowSetPointerConstraint(window, self.core.node, .none, .{}) catch {};
            const txn = siv.txnBegin(window) catch return;
            siv.setCursor(txn, self.core.node, .ew_resize);
            siv.invalidate(txn, self.core.node);
            siv.txnCommit(txn) catch {};
        } else {
            self.core.redraw(window);
        }
    }

    fn cancel(self: *Number, window: siv.Window) void {
        self.drag.mode = .cancelled;
        self.userSet(window, self.drag.orig);
        if (self.locked) {
            self.locked = false;
            siv.windowSetPointerConstraint(window, self.core.node, .none, .{}) catch {};
        }
        self.core.redraw(window);
    }

    /// One step of a drag, after `drag.x` and `drag.y` moved.
    fn dragStep(self: *Number, window: siv.Window, mods: input.Mods, width: f32) void {
        const d = &self.drag;
        switch (d.mode) {
            .cancelled, .multi_collect, .multi_edit => return,
            .pending => {
                const dx = d.x - d.press_x;
                const dy = d.y - d.press_y;
                const margin = 0.25 * theme.unit;
                if (dx * dx + dy * dy <= margin * margin) return;
                // Start a few pixels back, so the value does not jump by
                // the distance the pointer needed to start the drag.
                const th: f64 = @max(3.0, 0.15 * theme.unit);
                d.x0 = d.press_x + std.math.clamp(dx, -th, th);
                const span = self.spec.max - self.spec.min;
                d.f0 = if (span != 0) (self.value - self.spec.min) / span else 0;
                d.start = self.value;
                d.mods = mods;
                d.mode = .single;
                if (!self.spec.slider) {
                    // Blender's continuous grab: the pointer stays put and
                    // reports how far the device moved.
                    if (siv.windowSetPointerConstraint(window, self.core.node, .lock, .{ .relative = true })) |_| {
                        self.locked = true;
                        if (siv.txnBegin(window)) |txn| {
                            siv.setCursor(txn, self.core.node, .hidden);
                            siv.txnCommit(txn) catch {};
                        } else |_| {}
                    } else |_| {}
                }
            },
            .single => {},
        }
        self.userSet(window, d.scrub(self.spec, self.value, mods, width));
        self.core.redraw(window);
    }

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Number, user_data);
        if (self.core.disabled) return .pass;
        const rect = siv.nodeGetRect(node) catch return .pass;
        const mods: input.Mods = .from(e.modifiers);
        var changed = self.core.track(e);
        switch (e.phase) {
            .down => if (e.button == .primary) {
                if (self.editor.active()) return .pass;
                if (mods.ctrl) {
                    self.beginText(e.window);
                    return .handled;
                }
                self.dragging = true;
                self.saw_relative = false;
                self.drag = .{ .orig = self.value, .start = self.value, .x = e.x, .y = e.y, .press_x = e.x, .press_y = e.y, .mods = mods };
                changed = true;
            } else if (self.dragging and self.drag.mode != .cancelled) {
                self.cancel(e.window);
                return .handled;
            },
            .move => if (self.dragging) {
                if (e.flags.relative) {
                    self.saw_relative = true;
                    self.drag.x += e.dx;
                    self.drag.y += e.dy;
                } else if (!self.saw_relative) {
                    self.drag.x = e.x;
                    self.drag.y = e.y;
                }
                self.dragStep(e.window, mods, rect.width);
                return .handled;
            } else if (!self.spec.slider) {
                const hw = self.handleWidth(rect.width);
                const zone: Zone = if (e.x < hw) .left else if (e.x >= rect.width - hw) .right else .middle;
                if (zone != self.zone) {
                    self.zone = zone;
                    changed = true;
                }
            },
            .up, .cancel => if (self.dragging and e.button == .primary) {
                const mode = self.drag.mode;
                self.endDrag(e.window);
                if (mode == .pending and e.phase == .up) {
                    const hw = self.handleWidth(rect.width);
                    if (!self.spec.slider and e.x < hw) {
                        self.userSet(e.window, self.value - self.spec.step);
                    } else if (!self.spec.slider and e.x >= rect.width - hw) {
                        self.userSet(e.window, self.value + self.spec.step);
                    } else {
                        self.beginText(e.window);
                    }
                }
                return .handled;
            },
            .leave => self.zone = .middle,
            else => {},
        }
        if (changed) self.core.redraw(e.window);
        return .pass;
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Number, user_data);
        if (self.core.disabled or !e.flags.pressed) return .pass;
        const step: f64 = if (!self.spec.slider) self.spec.step else if (self.spec.integer) 1 else 0.01;
        switch (e.keysym) {
            .@"return", .kp_enter => self.beginText(e.window),
            .escape => {
                if (!self.dragging or self.drag.mode == .cancelled) return .pass;
                self.cancel(e.window);
            },
            .backspace => self.userSet(e.window, self.default orelse return .pass),
            .right, .up => self.userSet(e.window, self.value + step),
            .left, .down => self.userSet(e.window, self.value - step),
            else => {
                if (@backingInt(e.keysym) == '-') {
                    self.userSet(e.window, -self.value);
                } else if (e.modifiers.ctrl and @backingInt(e.shortcut_key) == 'c') {
                    var buf: [64]u8 = undefined;
                    const text = input.formatValue(&buf, self.value, self.spec.integer, @max(self.precision, 6), "");
                    siv.clipboardWrite(e.window, .clipboard, text) catch {};
                } else return .pass;
            },
        }
        return .handled;
    }

    fn onScroll(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Number, user_data);
        if (self.core.disabled or !e.modifiers.ctrl or e.dy == 0) return .pass;
        const dir: f64 = if (e.dy < 0) 1 else -1;
        const step: f64 = if (!self.spec.slider) self.spec.step else if (self.spec.integer) 1 else 0.01;
        self.userSet(e.window, self.value + dir * step);
        return .handled;
    }

    /// Assistive technology sets the value.
    fn onSetValue(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Number, user_data);
        if (!self.core.disabled) self.userSet(e.window, e.value);
        return .handled;
    }

    fn beginText(self: *Number, window: siv.Window) void {
        self.dragging = false;
        var buf: [64]u8 = undefined;
        self.editor.begin(window, &self.core, self.format(&buf, false), state.theme.textfield.text_sel, self, endText);
    }

    fn endText(ctx: ?*anyopaque, window: siv.Window, text: ?[]const u8) void {
        const self = widget.cast(Number, ctx);
        self.core.redraw(window);
        const typed = text orelse return;
        if (input.parseValue(typed, self.suffix)) |v| self.userSet(window, v);
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(Number, user_data);
        self.value = self.spec.clamp(value);
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return widget.cast(Number, user_data).value;
    }

    fn setRange(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, min: f64, max: f64, step: f64) callconv(.c) void {
        const self = widget.cast(Number, user_data);
        if (!(min <= max)) {
            siv.txnFail(txn, .error_invalid_argument);
            return;
        }
        self.spec.min = min;
        self.spec.max = max;
        if (step > 0) self.spec.step = step;
        self.value = self.spec.clamp(self.value);
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Number, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    fn focusNode(user_data: ?*anyopaque, _: siv.Node) callconv(.c) siv.Node {
        return widget.cast(Number, user_data).core.node;
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Number, user_data);
        const ctx: Ctx = .{ .d = d };
        const t = &state.theme;
        const p = widget.placement(&self.core);
        const r = widget.baseRect(&self.core, p, w, h);
        const emboss = !p.joined_down;

        if (self.editor.active()) {
            // The field being typed in looks like a text field
            // (`widget_state` with UI_STATE_TEXT_INPUT).
            var colors = draw.widgetState(t.textfield, .{ .select = true });
            colors.swapShade();
            var base: draw.Base = .init(r, colors.radius(), p.corners);
            base.emboss = emboss;
            base.draw(ctx, colors);
            return;
        }

        const flags: draw.Flags = .{
            .hover = (self.core.hover or self.dragging) and !self.core.disabled,
            .select = self.dragging and self.drag.mode != .pending,
            .disabled = self.core.disabled,
        };
        var buf: [64]u8 = undefined;
        const shown = self.format(&buf, true);
        if (self.spec.slider) {
            const span = self.spec.max - self.spec.min;
            const factor: f32 = if (span != 0) @floatCast((self.value - self.spec.min) / span) else 0;
            const colors = draw.widgetState(t.numslider, flags);
            drawSlider(ctx, r, p.corners, emboss, colors, flags, factor);
            self.texts(ctx, w, shown, colors.text);
        } else {
            const colors = draw.widgetState(t.num, flags);
            self.drawNumber(ctx, r, w, p.corners, emboss, colors, flags);
            self.texts(ctx, w, shown, colors.text);
        }
    }

    /// `widget_numbut`: on hover the field splits into two arrow zones and
    /// the middle, and the one under the pointer lights up.
    fn drawNumber(self: *const Number, ctx: Ctx, r: Rect, w: f32, corners: draw.Corners, emboss: bool, colors_in: theme.WidgetColors, flags: draw.Flags) void {
        var colors = colors_in;
        const rad = colors.radius();
        if (flags.select) colors.swapShade();
        var base: draw.Base = .init(r, rad, corners);
        base.emboss = emboss;
        if (!flags.hover) {
            base.draw(ctx, colors);
            return;
        }
        const handle_w = self.handleWidth(w);
        const arrow_color: draw.Color = .{ .r = colors.text.r, .g = colors.text.g, .b = colors.text.b, .a = colors.item.a };

        var zc = colors;
        if (self.zone == .left) draw.activeColor(&zc);
        var rz: Rect = .{ .x = r.x, .y = r.y, .w = handle_w + 1, .h = r.h };
        var zone: draw.Base = .init(rz, rad, corners.intersect(.left));
        zone.outline = false;
        zone.emboss = false;
        zone.draw(ctx, zc);
        ctx.numberArrow(rz, 0.6, .left, arrow_color);

        zc = colors;
        if (self.zone == .right) draw.activeColor(&zc);
        rz = .{ .x = r.x + r.w - handle_w - 1, .y = r.y, .w = handle_w + 1, .h = r.h };
        zone = .init(rz, rad, corners.intersect(.right));
        zone.outline = false;
        zone.emboss = false;
        zone.draw(ctx, zc);
        ctx.numberArrow(rz, 0.6, .right, arrow_color);

        zc = colors;
        if (self.zone == .middle) draw.activeColor(&zc);
        rz = .{ .x = r.x + handle_w - 1, .y = r.y, .w = r.w - 2 * handle_w + 2, .h = r.h };
        zone = .init(rz, 0, .none);
        zone.outline = false;
        zone.emboss = false;
        zone.draw(ctx, zc);

        base.inner = false;
        base.draw(ctx, colors);
    }

    /// Label at the left and value at the right, or the value centred.
    fn texts(self: *const Number, ctx: Ctx, w: f32, value: []const u8, color: draw.Color) void {
        const num_but_padding_factor = 0.425;
        const height = self.core.height;
        const padding = @floor(num_but_padding_factor * height) + theme.pad;
        const tr: Rect = .{ .x = padding, .y = 0, .w = @max(0, w - 2 * padding), .h = height };
        if (self.core.label.len == 0) {
            ctx.text(tr, value, color, .center);
            return;
        }
        const vw = state.textWidth(value);
        const lr: Rect = .{ .x = tr.x, .y = tr.y, .w = @max(0, tr.w - vw - theme.pad), .h = tr.h };
        ctx.text(lr, self.core.label, color, .left);
        ctx.text(tr, value, color, .right);
    }
};

/// `widget_numslider`: the part up to the value is filled with the item
/// colour.
fn drawSlider(ctx: Ctx, r: Rect, corners_in: draw.Corners, emboss: bool, colors_in: theme.WidgetColors, flags: draw.Flags, factor_in: f32) void {
    var colors = colors_in;
    const rad = colors.radius();
    var base: draw.Base = .init(r, rad, corners_in);
    base.outline = false;
    base.emboss = emboss;
    base.draw(ctx, colors);
    {
        var corners = corners_in;
        const outline = colors.outline;
        colors.outline = .{ .r = colors.item.r, .g = colors.item.g, .b = colors.item.b, .a = colors.outline.a };
        colors.inner = .{ .r = colors.item.r, .g = colors.item.g, .b = colors.item.b, .a = colors.inner.a };
        if (!flags.select) colors.swapShade();
        var r1 = r;
        var keep: f32 = 1.0;
        const factor = std.math.clamp(factor_in, 0, 1);
        const factor_ui = factor * r.w;
        const min_width = 2 * rad;
        if (factor_ui > r.w - rad) {
            // Nearly full: the fill has both ends rounded and is cut off.
            keep = factor;
        } else if (factor_ui > min_width) {
            corners = corners.intersect(.left);
            r1.w = @floor(factor_ui);
        } else {
            // Too narrow to draw rounded: draw the least width and cut it.
            corners = corners.intersect(.left);
            r1.w = @floor(min_width);
            keep = if (min_width > 0) factor_ui / min_width else 0;
        }
        var fill: draw.Base = .init(r1, rad, corners);
        fill.outline = false;
        fill.emboss = false;
        ctx.clip(.{ .x = r1.x, .y = r1.y - 1, .w = @ceil(r1.w * keep), .h = r1.h + 2 });
        fill.draw(ctx, colors);
        ctx.unclip();
        colors.outline = outline;
        if (!flags.select) colors.swapShade();
    }
    base.outline = true;
    base.inner = false;
    base.emboss = false;
    base.draw(ctx, colors);
}

fn build(txn: siv.Txn, parent: siv.Node, o: NumberOptions, is_slider: bool) siv.Node {
    var spec: input.Spec = .{ .integer = o.integer, .slider = is_slider };
    if (o.integer) spec.step = 1;
    if (is_slider) {
        spec.min = 0;
        spec.max = if (o.integer) 100 else 1;
    }
    if (o.min) |m| spec.min = m;
    if (o.max) |m| spec.max = m;
    if (!o.integer) if (o.step) |s| {
        spec.step = s;
    };
    spec.degrees = std.mem.indexOf(u8, o.suffix, "°") != null;

    var buf: [64]u8 = undefined;
    const value = spec.clamp(o.value);
    const shown = input.formatValue(&buf, value, spec.integer, o.precision, o.suffix);
    var min_w = state.textWidth(shown) + 2 * theme.pad + theme.unit;
    if (o.label.len > 0) min_w += state.textWidth(o.label) + theme.pad;

    var tail: [256]u8 = undefined;
    const both = std.fmt.bufPrint(&tail, "{s}{s}", .{ o.label, o.suffix }) catch {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    };
    const self = widget.leaf(Number, txn, parent, both, min_w, Number.drawFn, .{ .stacked = true, .interactive = false }) orelse return .null;
    self.suffix = self.core.label[o.label.len..];
    self.core.label = self.core.label[0..o.label.len];
    self.spec = spec;
    self.precision = o.precision;
    self.value = value;
    self.default = o.default;
    self.core.disabled = o.disabled;

    const node = self.core.node;
    siv.onDefault(txn, node, .pointer, Number.onPointer, null, self);
    siv.onDefault(txn, node, .key, Number.onKey, null, self);
    siv.onDefault(txn, node, .scroll, Number.onScroll, null, self);
    siv.onDefault(txn, node, .set_value, Number.onSetValue, null, self);
    siv.setCursor(txn, node, .ew_resize);
    siv.setWidget(txn, self.core.root, .{
        .user_data = self,
        .set_value = Number.setValue,
        .get_value = Number.getValue,
        .set_range = Number.setRange,
        .set_disabled = Number.setDisabled,
        .focus = Number.focusNode,
    });
    self.apply(txn);
    return self.core.root;
}

/// A number field with arrows at its ends.
pub fn number(txn: siv.Txn, parent: siv.Node, opts: NumberOptions) siv.Node {
    return build(txn, parent, opts, false);
}

/// A number field whose fill shows the value within its range (0 to 1, or
/// 0 to 100 for integers, unless given).
pub fn slider(txn: siv.Txn, parent: siv.Node, opts: NumberOptions) siv.Node {
    return build(txn, parent, opts, true);
}
