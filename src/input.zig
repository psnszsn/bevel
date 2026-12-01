//! Number-field drag rules: how pointer motion and modifiers map to a value.
//!
//! Ported from BUI kit/intern/kit_widgets.c (snap, number_drag_value,
//! slider_drag_value, scrub_value, multi_drag), which follow Blender's
//! interface_handlers.cc (ui_numedit_but_NUM, ui_numedit_but_SLI,
//! ui_numedit_apply_snapf), and from interface_utils.cc
//! (UI_calc_float_precision).
//!
//! This file has no drawing or event code so it can be tested on its own.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");

pub const Mods = bitpack struct {
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,

    pub fn from(m: siv.Modifiers) Mods {
        return .{ .shift = m.shift, .ctrl = m.ctrl, .alt = m.alt };
    }
};

/// What a number widget is, independent of its Zig value type.
pub const Spec = struct {
    min: f64 = -1e30,
    max: f64 = 1e30,
    /// Change per pixel dragged, and per arrow click.
    step: f64 = 0.1,
    integer: bool = false,
    slider: bool = false,
    /// Angles may snap coarsely even though their range is wide.
    degrees: bool = false,

    pub fn clamp(self: Spec, v: f64) f64 {
        const c = std.math.clamp(v, self.min, self.max);
        return if (self.integer) @round(c) else c;
    }
};

fn snapFloat(v: f64, range: f64, small: bool) f64 {
    const f: f64 = if (small) 0.1 else 1.0;
    if (range < 2.10) return @round(v * 10.0 / f) * 0.1 * f;
    if (range < 21.0) return @round(v / f) * f;
    return @round(v * 0.1 / f) * 10.0 * f;
}

/// Ctrl snaps the dragged value; Ctrl+Shift snaps ten times finer.
pub fn snap(spec: Spec, v: f64, mods: Mods) f64 {
    if (!mods.ctrl or v == spec.min or v == spec.max) return v;
    const small = mods.shift;
    if (spec.integer) {
        const m: f64 = if (small) 100 else 10;
        return m * @trunc(@trunc(v) / m);
    }
    var range = spec.max - spec.min;
    if (spec.slider) {
        if (!small) return snapFloat(v, range, false);
        if (range < 2.10) return @round(v * 100.0) * 0.01;
        if (range < 21.0) return @round(v * 10.0) * 0.1;
        return @round(v);
    }
    // Too coarse for unbounded floats (location, scale), but fine for degrees.
    if (range >= 21.0 and !spec.degrees) range = 20.0;
    return snapFloat(v, range, small);
}

pub const Mode = enum {
    /// Pressed, the pointer has not left the drag threshold.
    pending,
    /// Dragging this field horizontally.
    single,
    /// Dragging vertically, collecting other fields.
    multi_collect,
    /// Dragging horizontally, changing every collected field.
    multi_edit,
    /// Escape or right click during the drag; ignore the rest of it.
    cancelled,
};

/// One field's drag, kept while the button is down.
pub const Drag = struct {
    mode: Mode = .pending,
    /// Pointer x the value is measured from.  Moves when the value hits a
    /// limit or Shift changes, so the value never jumps.
    x0: f64 = 0,
    /// Value at `x0`.
    start: f64 = 0,
    /// Slider fraction at `x0`.
    f0: f64 = 0,
    /// Value when the button went down, restored on cancel.
    orig: f64 = 0,
    mods: Mods = .{},
    /// Pointer position accumulated since the press.  With a pointer grab the
    /// real pointer does not move, so this is the position the drag uses.
    x: f64 = 0,
    y: f64 = 0,
    press_x: f64 = 0,
    press_y: f64 = 0,

    /// Start measuring from the current pointer position.
    pub fn origin(self: *Drag, spec: Spec, value: f64, mods: Mods) void {
        const span = spec.max - spec.min;
        self.x0 = self.x;
        self.f0 = if (span != 0) (value - spec.min) / span else 0;
        self.start = value;
        self.mods = mods;
    }

    /// A number field moves one `step` per pixel (Shift: a tenth).  Integers
    /// move 1, 1/2 or 1/16 per pixel depending on their range.
    pub fn numberValue(self: *Drag, spec: Spec, mods: Mods) f64 {
        const range = spec.max - spec.min;
        if (spec.integer) {
            const fac: f64 = if (range > 256) 1.0 else if (range > 32) 0.5 else 1.0 / 16.0;
            var t = snap(spec, @trunc(self.start + (self.x - self.x0) * fac), mods);
            if (t < spec.min) {
                self.x0 -= (spec.min - t) / fac;
                t = spec.min;
            } else if (t > spec.max) {
                self.x0 += (t - spec.max) / fac;
                t = spec.max;
            }
            return t;
        }
        const base: f64 = if (spec.step > 0) spec.step else 0.01;
        const fac = base * @as(f64, if (mods.shift) 0.1 else 1.0);
        var t = snap(spec, self.start + (self.x - self.x0) * fac, mods);
        if (t < spec.min) {
            self.x0 -= (spec.min - t) / fac;
            t = spec.min;
        } else if (t > spec.max) {
            self.x0 -= (spec.max - t) / fac;
            t = spec.max;
        }
        return t;
    }

    /// A slider follows the pointer across its width, relative to where the
    /// drag began (Shift: a twentieth of the speed).
    pub fn sliderValue(self: *Drag, spec: Spec, mods: Mods, width: f64) f64 {
        const w = @max(1.0, width);
        const fac: f64 = if (mods.shift) 0.05 else 1.0;
        const mx = self.x0 * (1.0 - fac) + self.x * fac;
        const f = std.math.clamp((mx - self.x0) / w + self.f0, 0.0, 1.0);
        var t = spec.min + f * (spec.max - spec.min);
        if (spec.integer) t = @round(t);
        return snap(spec, t, mods);
    }

    /// The value for the current pointer position.  `value` is the field's
    /// value now, used to restart when Shift is pressed or released.
    pub fn scrub(self: *Drag, spec: Spec, value: f64, mods: Mods, width: f64) f64 {
        if (mods.shift != self.mods.shift) self.origin(spec, value, mods);
        self.mods = mods;
        return if (spec.slider) self.sliderValue(spec, mods, width) else self.numberValue(spec, mods);
    }
};

/// Decimals needed to show `value`, so 0.00001 does not read "0.000".
pub fn floatPrecision(prec_in: u8, value_in: f64) u8 {
    const float_max = 6;
    const pow10_neg = [_]f64{ 1e0, 1e-1, 1e-2, 1e-3, 1e-4, 1e-5, 1e-6 };
    const max_pow: f64 = 10000000.0;

    var prec: i32 = @min(prec_in, float_max);
    const value = @abs(value_in);
    if (value < pow10_neg[@intCast(prec)] and value > 1.0 / max_pow) {
        var value_i: i64 = @intFromFloat(@round(value * max_pow));
        if (value_i != 0) {
            const prec_span = 3;
            var prec_min: i32 = -1;
            var dec_flag: u32 = 0;
            var i: i32 = float_max;
            while (i != 0 and value_i != 0) {
                if (@rem(value_i, 10) != 0) {
                    dec_flag |= @as(u32, 1) << @intCast(i);
                    prec_min = i;
                }
                value_i = @divTrunc(value_i, 10);
                i -= 1;
            }
            var test_prec = prec_min;
            dec_flag = (dec_flag >> @intCast(prec_min + 1)) & ((1 << prec_span) - 1);
            while (dec_flag != 0) {
                test_prec += 1;
                dec_flag >>= 1;
            }
            prec = @max(test_prec, prec);
        }
    }
    return @intCast(std.math.clamp(prec, 0, float_max));
}

/// Writes the value as a number field shows it.
pub fn formatValue(buf: []u8, value: f64, integer: bool, precision: u8, suffix: []const u8) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    if (integer) {
        w.print("{d}", .{@as(i64, @intFromFloat(@floor(value + 0.5)))}) catch {};
    } else if (suffix.len > 0) {
        // Values with a unit: up to five decimals, trailing zeros stripped.
        var tmp: [64]u8 = undefined;
        var s = std.fmt.bufPrint(&tmp, "{d:.[1]}", .{ value, @max(precision, 5) }) catch "";
        if (std.mem.indexOfScalar(u8, s, '.') != null) {
            s = std.mem.trimEnd(u8, s, "0");
            s = std.mem.trimEnd(u8, s, ".");
        }
        if (std.mem.eql(u8, s, "-0")) s = "0";
        w.writeAll(s) catch {};
    } else {
        const prec = if (precision > 6) precision else floatPrecision(precision, value);
        w.print("{d:.[1]}", .{ value, prec }) catch {};
    }
    w.writeAll(suffix) catch {};
    return w.buffered();
}

/// Parses typed text; a trailing `suffix` is ignored.
pub fn parseValue(text_in: []const u8, suffix: []const u8) ?f64 {
    var text = std.mem.trim(u8, text_in, " \t\r\n");
    if (suffix.len > 0 and std.mem.endsWith(u8, text, suffix)) {
        text = std.mem.trimEnd(u8, text[0 .. text.len - suffix.len], " ");
    }
    const v = std.fmt.parseFloat(f64, text) catch return null;
    return if (std.math.isFinite(v)) v else null;
}

test "float drag moves one step per pixel, a tenth with shift" {
    const spec: Spec = .{ .step = 0.1 };
    var d: Drag = .{};
    d.origin(spec, 1.0, .{});
    d.x = 10;
    try std.testing.expectApproxEqAbs(2.0, d.scrub(spec, 1.0, .{}, 100), 1e-9);
    // Shift restarts from the current value, so there is no jump.
    const v = d.scrub(spec, 2.0, .{ .shift = true }, 100);
    try std.testing.expectApproxEqAbs(2.0, v, 1e-9);
    d.x = 20;
    try std.testing.expectApproxEqAbs(2.1, d.scrub(spec, v, .{ .shift = true }, 100), 1e-9);
}

test "drag past a limit responds at once on the way back" {
    const spec: Spec = .{ .min = 0, .max = 1, .step = 0.1 };
    var d: Drag = .{};
    d.origin(spec, 0.5, .{});
    d.x = 100;
    try std.testing.expectEqual(1.0, d.scrub(spec, 0.5, .{}, 100));
    d.x = 99;
    try std.testing.expectApproxEqAbs(0.9, d.scrub(spec, 1.0, .{}, 100), 1e-9);
}

test "ctrl snaps" {
    const unbounded: Spec = .{};
    try std.testing.expectEqual(3.0, snap(unbounded, 3.4, .{ .ctrl = true }));
    try std.testing.expectApproxEqAbs(3.4, snap(unbounded, 3.42, .{ .ctrl = true, .shift = true }), 1e-9);
    const unit: Spec = .{ .min = 0, .max = 1 };
    try std.testing.expectApproxEqAbs(0.3, snap(unit, 0.34, .{ .ctrl = true }), 1e-9);
    const int: Spec = .{ .min = 0, .max = 1000, .integer = true };
    try std.testing.expectEqual(120.0, snap(int, 127, .{ .ctrl = true }));
}

test "slider follows the pointer across its width" {
    const spec: Spec = .{ .min = 0, .max = 10, .slider = true };
    var d: Drag = .{};
    d.origin(spec, 5, .{});
    d.x = 20;
    try std.testing.expectApproxEqAbs(6.0, d.scrub(spec, 5, .{}, 200), 1e-9);
}

test "precision grows for small values" {
    try std.testing.expectEqual(3, floatPrecision(3, 1.5));
    try std.testing.expectEqual(4, floatPrecision(3, 0.00012));
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("1.500", formatValue(&buf, 1.5, false, 3, ""));
    try std.testing.expectEqualStrings("90°", formatValue(&buf, 90, false, 3, "°"));
    try std.testing.expectEqualStrings("1.25 m", formatValue(&buf, 1.25, false, 3, " m"));
    try std.testing.expectEqualStrings("7", formatValue(&buf, 7.2, true, 3, ""));
}

test "parse typed values" {
    try std.testing.expectEqual(2.5, parseValue(" 2.5 ", "").?);
    try std.testing.expectEqual(90.0, parseValue("90°", "°").?);
    try std.testing.expectEqual(null, parseValue("2*pi", ""));
}
