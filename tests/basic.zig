//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bws = @import("bws");
const h = @import("harness.zig");

test "button: a click activates it, a disabled one does not" {
    var t = try h.Harness.init();
    defer t.deinit();
    var ok: h.Recorder = .{};
    var off: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    siv.on(txn, bws.button(txn, t.page, "Render", .{}), .activate, h.Recorder.handler, null, &ok);
    siv.on(txn, bws.button(txn, t.page, "Bake", .{ .disabled = true }), .activate, h.Recorder.handler, null, &off);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.button, "Render");
    try std.testing.expectEqual(1, ok.count);
    try t.click(.button, "Bake");
    try std.testing.expectEqual(0, off.count);
}

test "toggle and checkbox: a click flips the value and reports it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const snap = bws.toggle(txn, t.page, "Snap", .{});
    siv.on(txn, snap, .change, h.Recorder.handler, null, &rec);
    const overlays = bws.checkbox(txn, t.page, "Overlays", .{ .value = true });
    siv.on(txn, overlays, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.toggle_button, "Snap");
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expectEqual(1, rec.value);
    try std.testing.expectEqual(1, try siv.widgetGetValue(snap));
    try std.testing.expectEqual(.on, (try t.find(.toggle_button, "Snap")).pressed);

    try t.click(.checkbox, "Overlays");
    try std.testing.expectEqual(2, rec.count);
    try std.testing.expectEqual(0, rec.value);
    try std.testing.expectEqual(.off, (try t.find(.checkbox, "Overlays")).checked);

    // Space on the focused checkbox turns it back on.
    try siv.testKey(t.window, .space, .{}, " ");
    try t.settle();
    try std.testing.expectEqual(1, try siv.widgetGetValue(overlays));
}

test "enum row: click and arrow keys choose, and report the index" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const shading = bws.enumRow(txn, t.page, &.{ "Wire", "Solid", "Rendered" }, .{ .label = "Shading" });
    siv.on(txn, shading, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.radio, "Rendered");
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expectEqual(2, rec.index);
    try std.testing.expectEqual(.on, (try t.find(.radio, "Rendered")).checked);
    try std.testing.expectEqual(.off, (try t.find(.radio, "Wire")).checked);

    try t.key(.left);
    try std.testing.expectEqual(1, rec.index);
    try std.testing.expectEqual(1, try siv.widgetGetValue(shading));

    // Setting the value from code reports nothing.
    const txn2 = try siv.txnBegin(t.window);
    siv.widgetSetValue(txn2, shading, 0);
    try siv.txnCommit(txn2);
    try t.settle();
    try std.testing.expectEqual(2, rec.count);
    try std.testing.expectEqual(.on, (try t.find(.radio, "Wire")).checked);
}

test "enum row: a disabled option cannot be chosen, and the arrow keys step over it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const shading = bws.enumRow(txn, t.page, &.{ "Wire", "Solid", "Rendered" }, .{ .label = "Shading" });
    siv.on(txn, shading, .change, h.Recorder.handler, null, &rec);
    siv.widgetSetDisabled(txn, bws.enumItem(shading, 1), true);
    try std.testing.expectEqual(siv.Node.null, bws.enumItem(shading, 3));
    try siv.txnCommit(txn);
    try t.settle();

    try std.testing.expect((try t.find(.radio, "Solid")).flags.disabled);
    try std.testing.expect(!(try t.find(.radio, "Rendered")).flags.disabled);
    try t.click(.radio, "Solid");
    try std.testing.expectEqual(0, rec.count);
    try std.testing.expectEqual(.off, (try t.find(.radio, "Solid")).checked);

    try t.click(.radio, "Wire");
    try t.key(.right);
    try std.testing.expectEqual(2, rec.index);
    try std.testing.expectEqual(2, try siv.widgetGetValue(shading));

    // Enabled again, it can be chosen.
    const txn2 = try siv.txnBegin(t.window);
    siv.widgetSetDisabled(txn2, bws.enumItem(shading, 1), false);
    try siv.txnCommit(txn2);
    try t.settle();
    try t.click(.radio, "Solid");
    try std.testing.expectEqual(1, rec.index);
}

test "joined row: widgets share the width and touch" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    const r = bws.row(txn, t.page, .{ .joined = true });
    _ = bws.button(txn, r, "A", .{});
    _ = bws.button(txn, r, "B", .{});
    _ = bws.button(txn, r, "C", .{});
    try siv.txnCommit(txn);
    try t.settle();

    const a = (try t.find(.button, "A")).bounds;
    const b = (try t.find(.button, "B")).bounds;
    try std.testing.expectApproxEqAbs(100, a.width, 0.01);
    try std.testing.expectApproxEqAbs(a.x + a.width, b.x, 0.01);
    try std.testing.expectApproxEqAbs(bws.metrics.unit + 1, a.height, 0.01);
}

test "progress: the value can be set and read" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    const bar = bws.progress(txn, t.page, .{ .fraction = 0.25, .label = "Render" });
    siv.widgetSetValue(txn, bar, 0.5);
    try siv.txnCommit(txn);
    try t.settle();
    try std.testing.expectEqual(0.5, try siv.widgetGetValue(bar));
    try std.testing.expectEqual(0.5, (try t.find(.progress_bar, "Render")).value_now);
}

test "a window too short for its widgets does not squeeze them" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    const p = bws.panel(txn, t.page, "Panel", .{});
    for (0..30) |_| _ = bws.button(txn, p.body, "Row", .{});
    _ = bws.button(txn, t.page, "Last", .{});
    try siv.txnCommit(txn);
    try t.settle();
    // Thirty rows need more than the window's 400 pixels.
    const first = (try t.find(.button, "Row")).bounds;
    try std.testing.expectApproxEqAbs(bws.metrics.unit + 1, first.height, 0.01);
    try std.testing.expectApproxEqAbs(bws.metrics.unit + 1, (try t.find(.button, "Last")).bounds.height, 0.01);
}
