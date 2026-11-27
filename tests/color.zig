//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const h = @import("harness.zig");

test "hsv: round trip and hex" {
    const rgb = (bevel.Hsv{ .h = 1.0 / 3.0, .s = 1, .v = 1 }).toRgb();
    try std.testing.expectApproxEqAbs(0, rgb[0], 1e-5);
    try std.testing.expectApproxEqAbs(1, rgb[1], 1e-5);
    const back = bevel.Hsv.fromRgb(.{ 0.2, 0.4, 0.8 });
    const again = back.toRgb();
    try std.testing.expectApproxEqAbs(0.2, again[0], 1e-5);
    try std.testing.expectApproxEqAbs(0.8, again[2], 1e-5);
    try std.testing.expectEqual([3]f32{ 1, 0, 0 }, bevel.parseHex("#ff0000").?);
    try std.testing.expectEqual(null, bevel.parseHex("nope"));
}

test "picker: sliders and the square change the colour together" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const picker = bevel.colorPicker(txn, t.page, .{ .color = .{ 1, 0, 0, 1 }, .kind = .square });
    siv.on(txn, picker, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    // The bottom-left corner of the square is black.
    const sq = (try t.find(.slider, "Saturation and Value")).bounds;
    try siv.testClick(t.window, sq.x + 1, sq.y + sq.height - 1, .primary);
    try t.settle();
    try std.testing.expect(rec.count > 0);
    var c = bevel.colorOf(picker);
    try std.testing.expect(c[0] < 0.02 and c[1] < 0.02 and c[2] < 0.02);
    try std.testing.expect((try t.find(.slider, "Red")).value_now < 0.02);

    // The middle of the top edge is the hue at half saturation.
    try siv.testClick(t.window, sq.x + sq.width / 2, sq.y, .primary);
    try t.settle();
    c = bevel.colorOf(picker);
    try std.testing.expectApproxEqAbs(1, c[0], 0.01);
    try std.testing.expectApproxEqAbs(0.5, c[1], 0.02);
    try std.testing.expectApproxEqAbs((try t.find(.slider, "Green")).value_now, c[1], 1e-6);

    // Setting it from code moves the sliders and reports nothing.
    const before = rec.count;
    const txn2 = try siv.txnBegin(t.window);
    bevel.setColor(txn2, picker, .{ 0, 0, 1, 1 });
    try siv.txnCommit(txn2);
    try t.settle();
    try std.testing.expectEqual(before, rec.count);
    try std.testing.expectEqual(1, (try t.find(.slider, "Blue")).value_now);
}

test "swatch: opens a picker whose changes reach the swatch" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const swatch = bevel.colorSwatch(txn, t.page, .{ .color = .{ 1, 1, 1, 1 }, .label = "Base Color", .kind = .square });
    siv.on(txn, swatch, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.button, "Base Color");
    const popup = siv.testGetPopup(t.app);
    try std.testing.expect(popup != .null);
    const sq = (try h.findIn(popup, .slider, "Saturation and Value")).bounds;
    try siv.testClick(popup, sq.x + 1, sq.y + sq.height - 1, .primary);
    try t.settle();
    try std.testing.expect(rec.count > 0);
    try std.testing.expect(bevel.colorOf(swatch)[0] < 0.02);
}
