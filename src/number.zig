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
const face = @import("face.zig");

const Core = widget.Core;
const Face = face.Face;
const Rect = draw.Rect;
const Ctx = draw.Ctx;

pub const NumberOptions = struct {
    value: f64 = 0,
    min: ?f64 = null,
    max: ?f64 = null,
    /// Change per pixel dragged, arrow click, arrow key and Ctrl+wheel; 0.1
    /// unless given.  A slider's drag follows the pointer instead, and its
    /// keys and wheel move by 0.01 unless given.  Integers step by 1.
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

pub const Zone = enum(u2) { middle, left, right };

/// `widget_numbut`: on hover the field splits into two arrow zones and the
/// middle, and the one under the pointer lights up.  Shared with the node
/// editor's input fields.
pub fn drawNumberBase(ctx: Ctx, r: Rect, rad: f32, corners: draw.Corners, emboss: bool, colors_in: theme.WidgetColors, flags: draw.Flags, hot: Zone, handle_w: f32) void {
    var colors = colors_in;
    if (flags.select) colors.swapShade();
    var base: draw.Base = .init(r, rad, corners);
    base.emboss = emboss;
    if (!flags.hover) {
        base.draw(ctx, colors);
        return;
    }
    const arrow_color: draw.Color = .{ .r = colors.text.r, .g = colors.text.g, .b = colors.text.b, .a = colors.item.a };

    var zc = colors;
    if (hot == .left) draw.activeColor(&zc);
    var rz: Rect = .{ .x = r.x, .y = r.y, .w = handle_w + 1, .h = r.h };
    var zone: draw.Base = .init(rz, rad, corners.intersect(.left));
    zone.outline = false;
    zone.emboss = false;
    zone.draw(ctx, zc);
    ctx.numberArrow(rz, 0.6, .left, arrow_color);

    zc = colors;
    if (hot == .right) draw.activeColor(&zc);
    rz = .{ .x = r.x + r.w - handle_w - 1, .y = r.y, .w = handle_w + 1, .h = r.h };
    zone = .init(rz, rad, corners.intersect(.right));
    zone.outline = false;
    zone.emboss = false;
    zone.draw(ctx, zc);
    ctx.numberArrow(rz, 0.6, .right, arrow_color);

    zc = colors;
    if (hot == .middle) draw.activeColor(&zc);
    rz = .{ .x = r.x + handle_w - 1, .y = r.y, .w = r.w - 2 * handle_w + 2, .h = r.h };
    zone = .init(rz, 0, .none);
    zone.outline = false;
    zone.emboss = false;
    zone.draw(ctx, zc);

    base.inner = false;
    base.draw(ctx, colors);
}

const Number = struct {
    core: Core = .{},
    face: Face = .{},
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
    /// In the base, back to front: the slider's fill, the number field's
    /// three zones (the end ones with their arrows), the texts, and the
    /// outline, which Blender draws over everything.
    fill: siv.Node = .null,
    /// The slider's fill sits in this, which cuts it to the rounded base.
    track: siv.Node = .null,
    zones: [3]siv.Node = @splat(.null),
    arrows: [2]siv.Node = @splat(.null),
    texts: siv.Node = .null,
    label_text: siv.Node = .null,
    value_text: siv.Node = .null,
    /// The least width for the value as first shown, without the label.
    value_w: f32 = 0,
    outline: siv.Node = .null,

    fn format(self: *const Number, buf: []u8, suffix: bool) []const u8 {
        return input.formatValue(buf, self.value, self.spec.integer, self.precision, if (suffix) self.suffix else "");
    }

    fn handleWidth(self: *const Number, w: f32) f32 {
        return @min(@floor(w / 3), @floor(self.core.height * 0.7));
    }

    pub fn apply(self: *Number, txn: siv.Txn) void {
        var buf: [64]u8 = undefined;
        widget.semantics(txn, &self.core, if (self.spec.slider) .slider else .spin_button, .{
            .value_min = self.spec.min,
            .value_max = self.spec.max,
            .value_now = self.value,
            .value_step = if (self.spec.slider) 0 else self.spec.step,
            .value_text = self.format(&buf, true),
            .flags = .{ .focusable = true, .has_value = true },
        });
        self.style(txn);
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
            self.style(txn);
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
        switch (e.keysym) {
            .@"return", .kp_enter => self.beginText(e.window),
            .escape => {
                if (!self.dragging or self.drag.mode == .cancelled) return .pass;
                self.cancel(e.window);
            },
            .backspace => self.userSet(e.window, self.default orelse return .pass),
            .right, .up => self.userSet(e.window, self.value + self.spec.step),
            .left, .down => self.userSet(e.window, self.value - self.spec.step),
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
        self.userSet(e.window, self.value + dir * self.spec.step);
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
        if (!std.math.isFinite(value)) {
            siv.txnFail(txn, .error_invalid_argument);
            return;
        }
        self.value = self.spec.clamp(value);
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return widget.cast(Number, user_data).value;
    }

    fn setRange(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, min: f64, max: f64, step: f64) callconv(.c) void {
        const self = widget.cast(Number, user_data);
        if (!(min <= max) or !std.math.isFinite(min) or !std.math.isFinite(max) or !(step >= 0) or !std.math.isFinite(step)) {
            siv.txnFail(txn, .error_invalid_argument);
            return;
        }
        self.spec.min = min;
        self.spec.max = max;
        // Less than 1 would round an integer back to the value it had.
        if (step > 0) self.spec.step = if (self.spec.integer) @max(1, step) else step;
        self.value = self.spec.clamp(self.value);
        self.apply(txn);
    }

    /// The label shown at the start, also the accessible name.
    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Number, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        face.setText(txn, self.label_text, self.core.label);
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

    fn flags(self: *const Number) draw.Flags {
        return .{
            .hover = (self.core.hover or self.dragging) and !self.core.disabled,
            .select = self.dragging and self.drag.mode != .pending,
            .disabled = self.core.disabled,
        };
    }

    fn colors(self: *const Number) theme.WidgetColors {
        return draw.widgetState(if (self.spec.slider) state.theme.numslider else state.theme.num, self.flags());
    }

    /// The arrow zones' width, from the height: Blender takes a third of
    /// the width when that is less, which a field this wide never is.
    fn zoneWidth(self: *const Number) f32 {
        return @floor(self.core.height * 0.7);
    }

    fn style(self: *Number, txn: siv.Txn) void {
        self.core.min_w = self.value_w + if (self.core.label.len > 0) state.textWidth(self.core.label) + theme.pad else 0;
        const t = &state.theme;
        const p = face.place(txn, &self.core, self.face, .{});
        const typing = self.editor.active();
        // The field being typed in looks like a text field
        // (`widget_state` with UI_STATE_TEXT_INPUT).
        const c = if (typing) draw.widgetState(t.textfield, .{ .select = true }) else self.colors();
        const f = self.flags();
        const rad = face.baseRadius(&self.core, p, c.radius(), p.corners);
        const zoned = !self.spec.slider and f.hover and !typing;
        const outline = c.outline.a != 0;
        siv.setVisual(txn, self.face.base, .{
            // Hovered, the zones cover the base.
            .background = if (zoned) .{} else c.inner.toSiv(),
            .radius = p.corners.visual(rad),
            .shadows = face.embossLine(outline and !p.joined_down),
        });
        siv.setVisual(txn, self.outline, .{
            .border_color = if (outline) c.outline.toSiv() else .{},
            .border_width = if (outline) 1 else 0,
            .radius = p.corners.visual(rad),
            .flags = .{ .no_hit_test = true },
        });
        siv.setHidden(txn, self.texts, typing);

        if (self.spec.slider) {
            // `widget_numslider`: the part up to the value in the item
            // colour, cut by the rounded base.
            const span = self.spec.max - self.spec.min;
            const factor: f32 = if (span != 0) @floatCast((self.value - self.spec.min) / span) else 0;
            siv.setHidden(txn, self.fill, typing);
            siv.setVisual(txn, self.track, .{ .radius = p.corners.visual(rad), .flags = .{ .clip = true, .no_hit_test = true } });
            siv.setVisual(txn, self.fill, .{ .background = (draw.Color{ .r = c.item.r, .g = c.item.g, .b = c.item.b, .a = c.inner.a }).toSiv(), .flags = .{ .no_hit_test = true } });
            siv.setDefaultLayout(txn, self.fill, .{
                .width = .{ .unit = .fraction, .value = std.math.clamp(factor, 0, 1) },
                .inset_start = 0,
                .inset_top = 0,
                .inset_bottom = 0,
                .flags = .{ .inset_start = true, .inset_top = true, .inset_bottom = true },
            });
        } else {
            // `widget_numbut`: hovered, the field splits into the arrow
            // zones and the middle, and the one under the pointer lights up.
            const zone_corners = [3]draw.Corners{ p.corners.intersect(.left), p.corners.intersect(.right), .none };
            const which = [3]Zone{ .left, .right, .middle };
            for (self.zones, 0..) |z, i| {
                siv.setHidden(txn, z, !zoned);
                var zc = c;
                if (self.zone == which[i]) draw.activeColor(&zc);
                siv.setVisual(txn, z, .{ .background = zc.inner.toSiv(), .radius = zone_corners[i].visual(rad), .flags = .{ .no_hit_test = true } });
            }
            for (self.arrows) |a| siv.invalidate(txn, a);
        }

        var buf: [64]u8 = undefined;
        face.setText(txn, self.value_text, self.format(&buf, true));
        // With a label, it takes the row and the value sits at the end;
        // without, the value is centred.
        const labelled = self.core.label.len > 0;
        siv.setDefaultLayout(txn, self.value_text, .{ .grow = if (labelled) 0 else 1, .shrink = if (labelled) 0 else 1, .flags = .{ .no_shrink = labelled } });
        face.setTextColor(txn, self.value_text, c.text, if (labelled) .right else .center);
        face.setTextColor(txn, self.label_text, c.text, .left);
    }

    fn drawArrow(self: *const Number, d: siv.Draw, w: f32, h: f32, side: draw.Side) void {
        const c = self.colors();
        const color: draw.Color = .{ .r = c.text.r, .g = c.text.g, .b = c.text.b, .a = c.item.a };
        (Ctx{ .d = d }).numberArrow(.{ .w = w, .h = h }, 0.6, side, color);
    }

    fn drawLeft(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        widget.cast(Number, user_data).drawArrow(d, w, h, .left);
    }

    fn drawRight(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        widget.cast(Number, user_data).drawArrow(d, w, h, .right);
    }

    /// The base's content, back to front.
    fn buildContent(self: *Number, txn: siv.Txn) void {
        const base = self.face.base;
        if (self.spec.slider) {
            self.track = siv.stack(txn, base, .{});
            siv.setDefaultLayout(txn, self.track, .{
                .inset_start = 0,
                .inset_end = 0,
                .inset_top = 0,
                .inset_bottom = 0,
                .flags = .{ .inset_start = true, .inset_end = true, .inset_top = true, .inset_bottom = true },
            });
            siv.setSemantics(txn, self.track, .{ .role = .none });
            self.fill = siv.box(txn, self.track);
            siv.setSemantics(txn, self.fill, .{ .role = .none });
        } else {
            const zw = self.zoneWidth();
            const at = [3]siv.LayoutDesc.Options{
                .{ .width = .{ .unit = .px, .value = zw + 1 }, .inset_start = 0, .flags = .{ .inset_start = true } },
                .{ .width = .{ .unit = .px, .value = zw + 1 }, .inset_end = 0, .flags = .{ .inset_end = true } },
                .{ .inset_start = zw - 1, .inset_end = zw - 1, .flags = .{ .inset_start = true, .inset_end = true } },
            };
            for (&self.zones, at) |*z, l_in| {
                var l = l_in;
                l.inset_top = 0;
                l.inset_bottom = 0;
                l.flags.inset_top = true;
                l.flags.inset_bottom = true;
                z.* = siv.box(txn, base);
                siv.setDefaultLayout(txn, z.*, l);
                siv.setSemantics(txn, z.*, .{ .role = .none });
            }
            self.arrows[0] = face.glyph(txn, self.zones[0], zw + 1, self.core.height, drawLeft, self);
            self.arrows[1] = face.glyph(txn, self.zones[1], zw + 1, self.core.height, drawRight, self);
        }
        // Label at the left and value at the right, or the value centred.
        const num_but_padding_factor = 0.425;
        const padding = @floor(num_but_padding_factor * self.core.height) + theme.pad;
        self.texts = siv.flex(txn, base, .{ .axis = .row, .align_items = .center, .gap = theme.pad });
        siv.setDefaultLayout(txn, self.texts, .{
            .height = .{ .unit = .px, .value = self.core.height },
            .padding = .{ .start = padding, .end = padding },
            .inset_start = 0,
            .inset_top = 0,
            .inset_end = 0,
            .flags = .{ .inset_start = true, .inset_top = true, .inset_end = true },
        });
        siv.setSemantics(txn, self.texts, .{ .role = .none });
        self.label_text = face.textGrow(txn, self.texts, self.core.label);
        self.value_text = face.text(txn, self.texts, "");
        self.outline = face.plate(txn, base, .{});
    }
};

fn build(txn: siv.Txn, parent: siv.Node, o: NumberOptions, is_slider: bool) siv.Node {
    var spec: input.Spec = .{ .integer = o.integer, .slider = is_slider };
    if (o.integer) spec.step = 1;
    if (is_slider) {
        spec.min = 0;
        spec.max = if (o.integer) 100 else 1;
        if (!o.integer) spec.step = 0.01;
    }
    if (o.min) |m| spec.min = m;
    if (o.max) |m| spec.max = m;
    if (!o.integer) if (o.step) |s| {
        // As in siv's sliders, 0 is no step.
        if (s > 0 or !is_slider) spec.step = s;
    };
    spec.degrees = std.mem.indexOf(u8, o.suffix, "°") != null;
    // As siv's own sliders: finite numbers, an ordered range, a step that
    // is not negative, and at most 15 decimals.
    var valid = std.math.isFinite(o.value) and spec.min <= spec.max and o.precision <= 15;
    for ([_]?f64{ o.min, o.max, o.step, o.default }) |given| {
        if (given) |v| valid = valid and std.math.isFinite(v);
    }
    if (o.step) |s| valid = valid and s >= 0;
    if (!valid) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }

    var buf: [64]u8 = undefined;
    const value = spec.clamp(o.value);
    const shown = input.formatValue(&buf, value, spec.integer, o.precision, o.suffix);

    var tail: [256]u8 = undefined;
    const both = std.fmt.bufPrint(&tail, "{s}{s}", .{ o.label, o.suffix }) catch {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    };
    const self = face.leaf(Number, txn, parent, both, 0, .{ .interactive = false, .stack = true }) orelse return .null;
    self.value_w = state.textWidth(shown) + 2 * theme.pad + theme.unit;
    self.suffix = self.core.label[o.label.len..];
    self.core.label = self.core.label[0..o.label.len];
    self.spec = spec;
    self.precision = o.precision;
    self.value = value;
    self.default = o.default;
    self.core.disabled = o.disabled;
    self.buildContent(txn);

    const node = self.core.node;
    siv.onDefault(txn, node, .pointer, Number.onPointer, null, self);
    siv.onDefault(txn, node, .key, Number.onKey, null, self);
    siv.onDefault(txn, node, .scroll, Number.onScroll, null, self);
    siv.onDefault(txn, node, .set_value, Number.onSetValue, null, self);
    siv.setCursor(txn, node, .ew_resize);
    siv.setWidget(txn, self.core.root, .{
        .user_data = self,
        .set_label = Number.setLabel,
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
