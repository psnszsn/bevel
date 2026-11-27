//! The colour ramp and the curve mapping widget.
//!
//! Both edit a model the application owns (it must outlive the widget) and
//! report `change`.  After changing the model from code, invalidate the
//! widget (`siv.invalidate`).
//!
//! - Colour ramp: click selects the nearest stop and drags it, Ctrl+click
//!   adds a stop, Ctrl while dragging snaps to tenths, X or Delete removes
//!   the active stop.
//! - Curve: drag a point; click the curve (or Ctrl+click anywhere) to add
//!   one, Ctrl while dragging snaps to eighths, X or Delete removes the
//!   selected point.
//!
//! Ported from BUI kit/intern/kit_color.c, which follows Blender's
//! interface_draw.cc (ui_draw_but_COLORBAND, ui_draw_but_CURVE) and
//! interface_handlers.cc.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const color = @import("color.zig");

const Core = widget.Core;
const Rect = draw.Rect;
const Point = draw.Point;
const Ctx = draw.Ctx;
const Rgba = color.Rgba;

fn rgbaColor(c: Rgba) draw.Color {
    return color.toColor(.{ c[0], c[1], c[2] }, c[3]);
}

fn isDeleteKey(e: *const siv.Event) bool {
    if (e.modifiers.ctrl) return false;
    const k = @backingInt(e.shortcut_key);
    return e.keysym == .delete or k == 'x' or k == 'X';
}

fn emit(node: siv.Node) void {
    widget.emitChange(node, 0, 0);
}

pub const Interpolation = enum { linear, ease, constant };

/// A gradient defined by colour stops (Blender's ColorBand).
pub const ColorRamp = struct {
    pub const max = 32;

    pos: [max]f32 = undefined,
    col: [max]Rgba = undefined,
    len: usize = 0,
    active: usize = 0,
    interpolation: Interpolation = .linear,

    /// Black to white.
    pub const default: ColorRamp = blk: {
        var r: ColorRamp = .{};
        r.pos[0] = 0;
        r.col[0] = .{ 0, 0, 0, 1 };
        r.pos[1] = 1;
        r.col[1] = .{ 1, 1, 1, 1 };
        r.len = 2;
        break :blk r;
    };

    /// Indices of the stops, sorted by position.
    fn sorted(self: *const ColorRamp, order: *[max]u8) []const u8 {
        for (0..self.len) |i| order[i] = @intCast(i);
        for (1..@max(1, self.len)) |i| {
            const k = order[i];
            var j = i;
            while (j > 0 and self.pos[order[j - 1]] > self.pos[k]) : (j -= 1) order[j] = order[j - 1];
            order[j] = k;
        }
        return order[0..self.len];
    }

    pub fn evaluate(self: *const ColorRamp, t: f32) Rgba {
        if (self.len == 0) return .{ 0, 0, 0, 1 };
        var buf: [max]u8 = undefined;
        const order = self.sorted(&buf);
        if (t <= self.pos[order[0]]) return self.col[order[0]];
        for (0..order.len - 1) |i| {
            const a = order[i];
            const b = order[i + 1];
            if (t > self.pos[b]) continue;
            if (self.interpolation == .constant) return self.col[a];
            var f = (t - self.pos[a]) / @max(1e-9, self.pos[b] - self.pos[a]);
            if (self.interpolation == .ease) f = f * f * (3 - 2 * f);
            var out: Rgba = undefined;
            for (0..4) |k| out[k] = self.col[a][k] + (self.col[b][k] - self.col[a][k]) * f;
            return out;
        }
        return self.col[order[order.len - 1]];
    }

    /// Adds a stop with the ramp's colour at `pos` and makes it active.
    pub fn add(self: *ColorRamp, pos: f32) ?usize {
        if (self.len == max) return null;
        const c = self.evaluate(pos);
        self.pos[self.len] = pos;
        self.col[self.len] = c;
        self.active = self.len;
        self.len += 1;
        return self.active;
    }

    /// Removes the active stop; the last stop stays.
    pub fn removeActive(self: *ColorRamp) bool {
        if (self.len <= 1 or self.active >= self.len) return false;
        for (self.active..self.len - 1) |i| {
            self.pos[i] = self.pos[i + 1];
            self.col[i] = self.col[i + 1];
        }
        self.len -= 1;
        self.active = @min(self.active, self.len - 1);
        return true;
    }
};

/// A curve through control points, x and y from 0 to 1 (one channel of
/// Blender's CurveMapping).
pub const Curve = struct {
    pub const max = 64;

    pts: [max][2]f32 = undefined,
    len: usize = 0,
    selected: ?usize = null,

    /// The identity: (0,0) to (1,1).
    pub const default: Curve = blk: {
        var c: Curve = .{};
        c.pts[0] = .{ 0, 0 };
        c.pts[1] = .{ 1, 1 };
        c.len = 2;
        break :blk c;
    };

    fn sorted(self: *const Curve, out: *[max][2]f32) [][2]f32 {
        @memcpy(out[0..self.len], self.pts[0..self.len]);
        const s = out[0..self.len];
        for (1..@max(1, s.len)) |i| {
            const p = s[i];
            var j = i;
            while (j > 0 and s[j - 1][0] > p[0]) : (j -= 1) s[j] = s[j - 1];
            s[j] = p;
        }
        return s;
    }

    /// Monotone cubic interpolation (Fritsch-Carlson): smooth, and never
    /// overshoots the control points.
    pub fn evaluate(self: *const Curve, x: f32) f32 {
        var buf: [max][2]f32 = undefined;
        const p = self.sorted(&buf);
        const n = p.len;
        if (n == 0) return x;
        if (x <= p[0][0]) return p[0][1];
        if (n < 2 or x >= p[n - 1][0]) return p[n - 1][1];
        var dd: [max]f32 = @splat(0);
        var m: [max]f32 = undefined;
        for (0..n - 1) |i| dd[i] = (p[i + 1][1] - p[i][1]) / @max(1e-9, p[i + 1][0] - p[i][0]);
        m[0] = dd[0];
        m[n - 1] = dd[n - 2];
        for (1..n - 1) |i| m[i] = (dd[i - 1] + dd[i]) * 0.5;
        for (0..n - 1) |i| {
            if (dd[i] == 0) {
                m[i] = 0;
                m[i + 1] = 0;
            } else {
                const a = m[i] / dd[i];
                const b = m[i + 1] / dd[i];
                const s = a * a + b * b;
                if (s > 9) {
                    const t = 3 / @sqrt(s);
                    m[i] = t * a * dd[i];
                    m[i + 1] = t * b * dd[i];
                }
            }
        }
        for (0..n - 1) |i| {
            if (x > p[i + 1][0]) continue;
            const h = @max(1e-9, p[i + 1][0] - p[i][0]);
            const t = (x - p[i][0]) / h;
            const t2 = t * t;
            const t3 = t2 * t;
            return (2 * t3 - 3 * t2 + 1) * p[i][1] + (t3 - 2 * t2 + t) * h * m[i] +
                (-2 * t3 + 3 * t2) * p[i + 1][1] + (t3 - t2) * h * m[i + 1];
        }
        return p[n - 1][1];
    }
};

const band_h: f32 = 1.1 * theme.unit;

const RampWidget = struct {
    core: Core = .{},
    ramp: *ColorRamp = undefined,
    dragging: bool = false,

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(RampWidget, user_data);
        const ramp = self.ramp;
        const rect = siv.nodeGetRect(node) catch return .pass;
        const pos = std.math.clamp(e.x / @max(1, rect.width), 0, 1);
        var changed = false;
        switch (e.phase) {
            .down => if (e.button == .primary) {
                if (e.modifiers.ctrl or ramp.len == 0) {
                    if (ramp.add(pos) != null) changed = true;
                } else {
                    var best: usize = 0;
                    for (1..ramp.len) |i| {
                        if (@abs(ramp.pos[i] - pos) < @abs(ramp.pos[best] - pos)) best = i;
                    }
                    changed = ramp.active != best;
                    ramp.active = best;
                }
                self.dragging = true;
                siv.nodeFocus(node) catch {};
            } else return .pass,
            .move => if (self.dragging and ramp.active < ramp.len) {
                var p = pos;
                if (e.modifiers.ctrl) p = @floor(p * 10 + 0.5) / 10;
                if (ramp.pos[ramp.active] != p) {
                    ramp.pos[ramp.active] = p;
                    changed = true;
                }
            } else return .pass,
            .up, .cancel => {
                if (!self.dragging) return .pass;
                self.dragging = false;
            },
            else => return .pass,
        }
        if (changed) {
            self.core.redraw(e.window);
            emit(node);
        }
        return .handled;
    }

    fn onKey(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(RampWidget, user_data);
        if (!e.flags.pressed or !isDeleteKey(e)) return .pass;
        if (self.ramp.removeActive()) {
            self.core.redraw(e.window);
            emit(node);
        }
        return .handled;
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, _: f32) callconv(.c) void {
        const self = widget.cast(RampWidget, user_data);
        const ramp = self.ramp;
        const ctx: Ctx = .{ .d = d };
        const band: Rect = .{ .x = 0, .y = 0, .w = w, .h = band_h };
        ctx.checker(band, 0, .none, 4);
        if (ramp.interpolation == .constant) {
            // Flat spans between stops.
            const slices: usize = @intFromFloat(@max(1, @ceil(w / 2)));
            for (0..slices) |i| {
                const x = @as(f32, @floatFromInt(i)) * 2;
                ctx.fillRect(.{ .x = x, .y = 0, .w = @min(2, w - x) + 0.5, .h = band_h }, rgbaColor(ramp.evaluate((x + 1) / w)));
            }
        } else {
            var stops: [49]siv.GradientStop = undefined;
            for (&stops, 0..) |*s, i| {
                const f = @as(f32, @floatFromInt(i)) / 48;
                s.* = .{ .offset = f, .color = rgbaColor(ramp.evaluate(f)).toSiv() };
            }
            siv.drawRect(d, band.toSiv());
            siv.drawFill(d, .{ .type = .linear, .stops = &stops, .x0 = 0, .y0 = 0, .x1 = w, .y1 = 0 }, .{});
        }
        ctx.strokeRound(band.inset(0.5), 0, .none, state.theme.regular.outline, 1);

        // A line through the band and a triangle under it for each stop.
        var buf: [ColorRamp.max]u8 = undefined;
        for (ramp.sorted(&buf)) |i| {
            const sx = @floor(std.math.clamp(ramp.pos[i], 0, 1) * (w - 1) + 0.5);
            const active = i == ramp.active;
            ctx.fillRect(.{ .x = sx - 1, .y = 0, .w = 3, .h = band_h }, draw.Color.black.opacity(0.6));
            ctx.fillRect(.{ .x = sx, .y = 0, .w = 1, .h = band_h }, if (active) draw.Color.white else draw.Color.black.opacity(0.8));
            const ty = band_h + 1;
            const ts = 0.28 * theme.unit;
            ctx.polygon(&.{ .{ .x = sx - ts, .y = ty + ts * 1.6 }, .{ .x = sx + ts, .y = ty + ts * 1.6 }, .{ .x = sx, .y = ty } }, if (active) draw.Color.white else draw.Color.gray(26));
            const c = ramp.col[i];
            ctx.polygon(&.{ .{ .x = sx - ts * 0.55, .y = ty + ts * 1.35 }, .{ .x = sx + ts * 0.55, .y = ty + ts * 1.35 }, .{ .x = sx, .y = ty + ts * 0.5 } }, color.toColor(.{ c[0], c[1], c[2] }, 1));
        }
    }
};

/// A gradient with draggable colour stops.  Change the active stop's colour
/// through `ramp.col[ramp.active]`, then invalidate the widget.
pub const RampOptions = struct {
    /// The ramp it shows and edits.  Borrowed: must outlive the widget.
    ramp: *ColorRamp,
};

pub fn colorRamp(txn: siv.Txn, parent: siv.Node, opts: RampOptions) siv.Node {
    const ramp = opts.ramp;
    const self = widget.leaf(RampWidget, txn, parent, "Color Ramp", 6 * theme.unit, RampWidget.drawFn, .{ .interactive = false }) orelse return .null;
    self.ramp = ramp;
    self.core.height = 1.6 * theme.unit;
    self.core.emboss = false;
    const node = self.core.node;
    widget.semantics(txn, &self.core, .slider, .{ .flags = .{ .focusable = true } });
    siv.setVisual(txn, node, .{ .flags = .{ .no_focus_ring = true } });
    siv.onDefault(txn, node, .pointer, RampWidget.onPointer, null, self);
    siv.onDefault(txn, node, .key, RampWidget.onKey, null, self);
    return node;
}

pub const CurveOptions = struct {
    /// The curve it shows and edits.  Borrowed: must outlive the widget.
    curve: *Curve,
    /// Height in units.
    height: f32 = 8,
};

const CurveWidget = struct {
    core: Core = .{},
    curve: *Curve = undefined,
    dragging: bool = false,

    fn toPx(w: f32, h: f32, x: f32, y: f32) Point {
        return .{ .x = x * w, .y = (1 - y) * h };
    }

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(CurveWidget, user_data);
        const curve = self.curve;
        const rect = siv.nodeGetRect(node) catch return .pass;
        const w = rect.width;
        const h = rect.height;
        const fx = std.math.clamp(e.x / @max(1, w), 0, 1);
        const fy = std.math.clamp(1 - e.y / @max(1, h), 0, 1);
        var changed = false;
        switch (e.phase) {
            .down => if (e.button == .primary) {
                var near: ?usize = null;
                var best = 0.45 * theme.unit;
                for (curve.pts[0..curve.len], 0..) |pt, i| {
                    const p = toPx(w, h, pt[0], pt[1]);
                    const dist = std.math.hypot(p.x - e.x, p.y - e.y);
                    if (dist < best) {
                        near = i;
                        best = dist;
                    }
                }
                if (near == null) {
                    const on_curve = @abs(toPx(w, h, fx, curve.evaluate(fx)).y - e.y) < 0.5 * theme.unit;
                    if ((on_curve or e.modifiers.ctrl) and curve.len < Curve.max) {
                        curve.pts[curve.len] = .{ fx, if (on_curve) curve.evaluate(fx) else fy };
                        near = curve.len;
                        curve.len += 1;
                        changed = true;
                    }
                }
                curve.selected = near;
                self.dragging = near != null;
                siv.nodeFocus(node) catch {};
                self.core.redraw(e.window);
            } else return .pass,
            .move => if (self.dragging) {
                if (curve.selected) |sel| {
                    var x = fx;
                    var y = fy;
                    if (e.modifiers.ctrl) {
                        x = @floor(x * 8 + 0.5) / 8;
                        y = @floor(y * 8 + 0.5) / 8;
                    }
                    curve.pts[sel] = .{ x, y };
                    changed = true;
                }
            } else return .pass,
            .up, .cancel => {
                if (!self.dragging) return .pass;
                self.dragging = false;
            },
            else => return .pass,
        }
        if (changed) {
            self.core.redraw(e.window);
            emit(node);
        }
        return .handled;
    }

    fn onKey(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(CurveWidget, user_data);
        const curve = self.curve;
        if (!e.flags.pressed or !isDeleteKey(e)) return .pass;
        const sel = curve.selected orelse return .handled;
        if (curve.len <= 2) return .handled;
        for (sel..curve.len - 1) |i| curve.pts[i] = curve.pts[i + 1];
        curve.len -= 1;
        curve.selected = null;
        self.core.redraw(e.window);
        emit(node);
        return .handled;
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(CurveWidget, user_data);
        const curve = self.curve;
        const ctx: Ctx = .{ .d = d };
        const wc = state.theme.curve;
        const r: Rect = .{ .x = 0, .y = 0, .w = w, .h = h };
        ctx.fillRect(r, wc.inner);
        for (0..5) |k| {
            const f = @as(f32, @floatFromInt(k)) / 4;
            var g = wc.outline_sel;
            g.a = if (k % 4 == 0) 92 else 64;
            ctx.fillRect(.{ .x = @floor((w - 1) * f + 0.5), .y = 0, .w = 1, .h = h }, g);
            ctx.fillRect(.{ .x = 0, .y = @floor((h - 1) * f + 0.5), .w = w, .h = 1 }, g);
        }
        const steps = 96;
        var line: [steps + 1]Point = undefined;
        for (0..steps + 1) |i| {
            const x = @as(f32, @floatFromInt(i)) / steps;
            line[i] = toPx(w, h, x, curve.evaluate(x));
        }
        // The area under the curve, then the curve.
        siv.drawMoveTo(d, 0, h);
        for (line) |p| siv.drawLineTo(d, p.x, p.y);
        siv.drawLineTo(d, w, h);
        siv.drawClose(d);
        siv.drawFill(d, .{ .color = wc.item.toSiv() }, .{});
        ctx.polyline(&line, wc.inner_sel, 1);
        for (curve.pts[0..curve.len], 0..) |pt, i| {
            const sel = curve.selected == i;
            var c = if (sel) wc.text_sel else wc.text;
            c.a = 255;
            ctx.circle(toPx(w, h, pt[0], pt[1]), 6 * (if (sel) @as(f32, 1.4) else 1.0) * 0.5, c);
        }
        ctx.strokeRound(r.inset(0.5), 0, .none, wc.outline, 1);
    }
};

/// Shows and edits `curve` in a `curveMapping` instead, such as another
/// channel's.
pub fn setCurve(txn: siv.Txn, node: siv.Node, curve: *Curve) void {
    const self = widget.get(CurveWidget, node) orelse return siv.txnFail(txn, .error_invalid_argument);
    self.curve = curve;
    self.dragging = false;
    siv.invalidate(txn, node);
}

/// A curve through draggable points, mapping 0..1 to 0..1.
pub fn curveMapping(txn: siv.Txn, parent: siv.Node, opts: CurveOptions) siv.Node {
    const curve = opts.curve;
    const self = widget.leaf(CurveWidget, txn, parent, "Curve", 6 * theme.unit, CurveWidget.drawFn, .{ .interactive = false }) orelse return .null;
    self.curve = curve;
    self.core.height = opts.height * theme.unit;
    self.core.emboss = false;
    const node = self.core.node;
    widget.semantics(txn, &self.core, .canvas, .{ .flags = .{ .focusable = true } });
    siv.setVisual(txn, node, .{ .flags = .{ .no_focus_ring = true } });
    siv.setCursor(txn, node, .crosshair);
    siv.onDefault(txn, node, .pointer, CurveWidget.onPointer, null, self);
    siv.onDefault(txn, node, .key, CurveWidget.onKey, null, self);
    return node;
}
