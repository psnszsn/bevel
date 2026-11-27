//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const h = @import("harness.zig");

test "colour ramp: evaluates between stops" {
    var ramp: bevel.ColorRamp = .default;
    try std.testing.expectApproxEqAbs(0.25, ramp.evaluate(0.25)[0], 1e-6);
    ramp.interpolation = .constant;
    try std.testing.expectEqual(0, ramp.evaluate(0.9)[0]);
}

test "colour ramp: a click selects the nearest stop, dragging moves it, X removes it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var ramp: bevel.ColorRamp = .default;
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const node = bevel.colorRamp(txn, t.page, .{ .ramp = &ramp });
    siv.on(txn, node, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();
    const b = (try t.find(.slider, "Color Ramp")).bounds;

    // A stop added at the middle takes the colour found there.  (The test
    // input cannot hold Ctrl during a click, so it is added in code.)
    _ = ramp.add(0.5);
    const txn2 = try siv.txnBegin(t.window);
    siv.invalidate(txn2, node);
    try siv.txnCommit(txn2);
    try t.settle();
    try std.testing.expectEqual(3, ramp.len);
    try std.testing.expectApproxEqAbs(0.5, ramp.col[2][0], 0.01);

    // A click near the middle selects that stop; dragging moves it.
    try siv.testPointerMove(t.window, b.x + b.width / 2 + 2, b.y + 5);
    try siv.testPointerButton(t.window, .primary, true);
    try siv.testPointerMove(t.window, b.x + b.width * 0.75, b.y + 5);
    try siv.testPointerButton(t.window, .primary, false);
    try t.settle();
    try std.testing.expectEqual(2, ramp.active);
    try std.testing.expectApproxEqAbs(0.75, ramp.pos[2], 0.01);
    try std.testing.expect(rec.count > 0);

    try siv.testKey(t.window, @fromBackingInt('x'), .{}, "x");
    try t.settle();
    try std.testing.expectEqual(2, ramp.len);
}

test "curve: evaluates smoothly, a click on it adds a point that drags" {
    var t = try h.Harness.init();
    defer t.deinit();
    var curve: bevel.Curve = .default;
    try std.testing.expectApproxEqAbs(0.5, curve.evaluate(0.5), 1e-5);
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const node = bevel.curveMapping(txn, t.page, .{ .curve = &curve, .height = 6 });
    siv.on(txn, node, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();
    const b = (try t.find(.canvas, "Curve")).bounds;

    // The middle of the diagonal is on the curve.
    try siv.testPointerMove(t.window, b.x + b.width / 2, b.y + b.height / 2);
    try siv.testPointerButton(t.window, .primary, true);
    try siv.testPointerMove(t.window, b.x + b.width / 2, b.y + b.height / 4);
    try siv.testPointerButton(t.window, .primary, false);
    try t.settle();
    try std.testing.expectEqual(3, curve.len);
    try std.testing.expectApproxEqAbs(0.5, curve.pts[2][0], 0.01);
    try std.testing.expectApproxEqAbs(0.75, curve.pts[2][1], 0.01);
    try std.testing.expect(curve.evaluate(0.5) > 0.7);
    try std.testing.expect(rec.count > 0);
}
