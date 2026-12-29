//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const h = @import("harness.zig");

const Field = struct {
    t: h.Harness,
    node: siv.Node,
    rec: h.Recorder = .{},
    role: siv.Role,

    fn init(self: *Field, opts: bevel.NumberOptions, slider: bool) !void {
        self.t = try h.Harness.init();
        self.rec = .{};
        self.role = if (slider) .slider else .spin_button;
        const txn = try siv.txnBegin(self.t.window);
        self.node = if (slider) bevel.slider(txn, self.t.page, opts) else bevel.number(txn, self.t.page, opts);
        siv.on(txn, self.node, .change, h.Recorder.handler, null, &self.rec);
        try siv.txnCommit(txn);
        try self.t.settle();
    }

    fn bounds(self: *Field, name: []const u8) !siv.Rect {
        return (try self.t.find(self.role, name)).bounds;
    }

    fn value(self: *Field) !f64 {
        return siv.widgetGetValue(self.node);
    }

    /// Presses at `x` (from the field's left edge) and drags by `dx`.
    fn drag(self: *Field, name: []const u8, x: f32, dx: f32, release: bool) !void {
        const b = try self.bounds(name);
        const y = b.y + b.height / 2;
        const win = self.t.window;
        try siv.testPointerMove(win, b.x + x, y);
        try siv.testPointerButton(win, .primary, true);
        const steps: usize = 8;
        for (1..steps + 1) |i| {
            const f = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
            try siv.testPointerMove(win, b.x + x + dx * f, y);
        }
        if (release) try siv.testPointerButton(win, .primary, false);
        try self.t.settle();
    }

    /// Turns the wheel over the field with Ctrl held; negative `dy` is up.
    fn ctrlWheel(self: *Field, name: []const u8, dy: f32) !void {
        const c = try self.t.center(self.role, name);
        const win = self.t.window;
        try siv.testPointerMove(win, c[0], c[1]);
        try siv.testModifiers(win, .{ .ctrl = true });
        try siv.testScroll(win, 0, dy);
        try siv.testModifiers(win, .{});
        try self.t.settle();
    }

    /// Every arrow key and both directions of Ctrl+wheel move by `step`.
    fn expectStep(self: *Field, name: []const u8, step: f64) !void {
        const start = try self.value();
        const count = self.rec.count;
        try siv.nodeFocus(self.node);
        const keys = [_]struct { siv.Key, f64 }{ .{ .right, 1 }, .{ .up, 2 }, .{ .left, 1 }, .{ .down, 0 } };
        for (keys) |k| {
            try self.t.key(k[0]);
            try std.testing.expectApproxEqAbs(start + k[1] * step, try self.value(), 1e-9);
        }
        try self.ctrlWheel(name, -1);
        try std.testing.expectApproxEqAbs(start + step, try self.value(), 1e-9);
        try self.ctrlWheel(name, 1);
        try std.testing.expectApproxEqAbs(start, try self.value(), 1e-9);
        try std.testing.expectEqual(count + 6, self.rec.count);
    }
};

test "number: dragging changes the value by one step per pixel" {
    var f: Field = undefined;
    try f.init(.{ .label = "X", .value = 1, .step = 0.1 }, false);
    defer f.t.deinit();
    try f.drag("X", 150, 40, true);
    // The first three pixels start the drag without moving the value.
    try std.testing.expectApproxEqAbs(1 + 3.7, try f.value(), 0.001);
    try std.testing.expect(f.rec.count > 0);
    try std.testing.expectApproxEqAbs(try f.value(), f.rec.value, 1e-9);
}

test "number: clicking the arrows steps, limits hold" {
    var f: Field = undefined;
    try f.init(.{ .label = "Count", .value = 9, .integer = true, .min = 0, .max = 10 }, false);
    defer f.t.deinit();
    const b = try f.bounds("Count");
    const y = b.y + b.height / 2;
    try siv.testClick(f.t.window, b.x + b.width - 5, y, .primary);
    try f.t.settle();
    try std.testing.expectEqual(10, try f.value());
    try siv.testClick(f.t.window, b.x + b.width - 5, y, .primary);
    try f.t.settle();
    try std.testing.expectEqual(10, try f.value());
    try siv.testClick(f.t.window, b.x + 5, y, .primary);
    try f.t.settle();
    try std.testing.expectEqual(9, try f.value());
    try std.testing.expectEqual(2, f.rec.count);
}

test "number: clicking the middle types a value, Escape keeps the old one" {
    var f: Field = undefined;
    try f.init(.{ .label = "Depth", .value = 2, .suffix = " m" }, false);
    defer f.t.deinit();
    const b = try f.bounds("Depth");
    const win = f.t.window;
    try siv.testClick(win, b.x + b.width / 2, b.y + b.height / 2, .primary);
    try f.t.settle();
    // The editor holds the value selected, so typing replaces it.
    _ = try h.findIn(win, .text_input, "Depth");
    try siv.testType(win, "7.25");
    try siv.testKey(win, .@"return", .{}, "\r");
    try f.t.settle();
    try std.testing.expectEqual(7.25, try f.value());
    try std.testing.expectEqual(1, f.rec.count);
    try std.testing.expectError(error.NodeNotFound, h.findIn(win, .text_input, "Depth"));

    try siv.testClick(win, b.x + b.width / 2, b.y + b.height / 2, .primary);
    try f.t.settle();
    try siv.testType(win, "99");
    try siv.testKey(win, .escape, .{}, "");
    try f.t.settle();
    try std.testing.expectEqual(7.25, try f.value());
    try std.testing.expectEqual(1, f.rec.count);
}

test "number: Backspace resets to the default, minus negates" {
    var f: Field = undefined;
    try f.init(.{ .label = "Scale", .value = 3, .default = 1 }, false);
    defer f.t.deinit();
    try siv.nodeFocus(f.node);
    try siv.testKey(f.t.window, @fromBackingInt('-'), .{}, "-");
    try f.t.settle();
    try std.testing.expectEqual(-3, try f.value());
    try f.t.key(.backspace);
    try std.testing.expectEqual(1, try f.value());
}

test "number: a secondary click during a drag restores the value" {
    var f: Field = undefined;
    try f.init(.{ .label = "X", .value = 5, .step = 0.1 }, false);
    defer f.t.deinit();
    try f.drag("X", 150, 30, false);
    try std.testing.expect(try f.value() != 5);
    try siv.testPointerButton(f.t.window, .secondary, true);
    try siv.testPointerButton(f.t.window, .secondary, false);
    try siv.testPointerButton(f.t.window, .primary, false);
    try f.t.settle();
    try std.testing.expectEqual(5, try f.value());
}

test "slider: dragging follows the pointer across the width" {
    var f: Field = undefined;
    try f.init(.{ .label = "Roughness", .value = 0.5 }, true);
    defer f.t.deinit();
    const b = try f.bounds("Roughness");
    try f.drag("Roughness", 150, 60, true);
    // 60 pixels less the 3 that start the drag, over the slider's width.
    try std.testing.expectApproxEqAbs(0.5 + 57.0 / b.width, try f.value(), 0.002);
    try std.testing.expectApproxEqAbs(try f.value(), (try f.t.find(.slider, "Roughness")).value_now, 1e-9);
}

test "slider: the arrow keys and Ctrl+wheel move by the given step" {
    var f: Field = undefined;
    try f.init(.{ .label = "Size", .value = 2, .min = 0, .max = 10, .step = 0.5 }, true);
    defer f.t.deinit();
    try f.expectStep("Size", 0.5);
    // A step given later counts as well.
    const txn = try siv.txnBegin(f.t.window);
    siv.widgetSetRange(txn, f.node, 0, 10, 0.25);
    try siv.txnCommit(txn);
    try f.expectStep("Size", 0.25);
}

test "slider: without a step, the arrow keys and Ctrl+wheel move by 0.01" {
    // As in siv's sliders, 0 is no step.
    for ([_]?f64{ null, 0 }) |step| {
        var f: Field = undefined;
        try f.init(.{ .label = "Roughness", .value = 0.5, .step = step }, true);
        defer f.t.deinit();
        try f.expectStep("Roughness", 0.01);
    }
}

test "slider: the arrow keys and Ctrl+wheel move an integer by 1" {
    var f: Field = undefined;
    try f.init(.{ .label = "Samples", .value = 50, .integer = true }, true);
    defer f.t.deinit();
    try f.expectStep("Samples", 1);
    // Less than 1 would round back to the same value.
    const txn = try siv.txnBegin(f.t.window);
    siv.widgetSetRange(txn, f.node, 0, 100, 0.25);
    try siv.txnCommit(txn);
    try f.expectStep("Samples", 1);
}

test "number: the value can be set from code without a report" {
    var f: Field = undefined;
    try f.init(.{ .label = "X", .value = 1, .min = 0, .max = 4 }, false);
    defer f.t.deinit();
    const txn = try siv.txnBegin(f.t.window);
    siv.widgetSetValue(txn, f.node, 9);
    try siv.txnCommit(txn);
    try std.testing.expectEqual(4, try f.value());
    try std.testing.expectEqual(0, f.rec.count);
}

test "number: invalid options fail the transaction, as siv's sliders do" {
    var t = try h.Harness.init();
    defer t.deinit();
    const bad = [_]bevel.NumberOptions{
        .{ .min = 2, .max = 1 },
        .{ .value = std.math.nan(f64) },
        .{ .max = std.math.inf(f64) },
        .{ .step = -1 },
        .{ .precision = 16 },
    };
    for (bad) |o| {
        const txn = try siv.txnBegin(t.window);
        _ = bevel.number(txn, t.page, o);
        try std.testing.expectError(error.InvalidArgument, siv.txnCommit(txn));
    }
    // A slider's own range applies when only one end is given.
    var txn = try siv.txnBegin(t.window);
    _ = bevel.slider(txn, t.page, .{ .min = 2 });
    try std.testing.expectError(error.InvalidArgument, siv.txnCommit(txn));

    txn = try siv.txnBegin(t.window);
    const n = bevel.number(txn, t.page, .{ .label = "Scale" });
    try siv.txnCommit(txn);
    txn = try siv.txnBegin(t.window);
    siv.widgetSetValue(txn, n, std.math.nan(f64));
    try std.testing.expectError(error.InvalidArgument, siv.txnCommit(txn));
    txn = try siv.txnBegin(t.window);
    siv.widgetSetRange(txn, n, 0, 1, -0.5);
    try std.testing.expectError(error.InvalidArgument, siv.txnCommit(txn));
}
