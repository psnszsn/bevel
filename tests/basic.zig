//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const h = @import("harness.zig");

test "button: a click activates it, a disabled one does not" {
    var t = try h.Harness.init();
    defer t.deinit();
    var ok: h.Recorder = .{};
    var off: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    siv.on(txn, bevel.button(txn, t.page, .{ .label = "Render" }), .activate, h.Recorder.handler, null, &ok);
    siv.on(txn, bevel.button(txn, t.page, .{ .label = "Bake", .disabled = true }), .activate, h.Recorder.handler, null, &off);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.button, "Render");
    try std.testing.expectEqual(1, ok.count);
    try t.click(.button, "Bake");
    try std.testing.expectEqual(0, off.count);
}

test "button: disabling one later stops it, and the theme can change under it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    var txn = try siv.txnBegin(t.window);
    const render = bevel.button(txn, t.page, .{ .label = "Render", .icon = .add });
    siv.on(txn, render, .activate, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try bevel.setTheme(t.app, bevel.Theme.light);
    try t.settle();
    try t.click(.button, "Render");
    try std.testing.expectEqual(1, rec.count);

    txn = try siv.txnBegin(t.window);
    siv.widgetSetDisabled(txn, render, true);
    try siv.txnCommit(txn);
    try t.settle();
    try std.testing.expect((try t.find(.button, "Render")).flags.disabled);
    try t.click(.button, "Render");
    try std.testing.expectEqual(1, rec.count);
}

test "toggle and checkbox: a click flips the value and reports it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const snap = bevel.toggle(txn, t.page, .{ .label = "Snap" });
    siv.on(txn, snap, .change, h.Recorder.handler, null, &rec);
    const overlays = bevel.checkbox(txn, t.page, .{ .label = "Overlays", .value = true });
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
    const shading = bevel.enumRow(txn, t.page, .{ .options = &.{ "Wire", "Solid", "Rendered" }, .label = "Shading" });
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
    const shading = bevel.enumRow(txn, t.page, .{ .options = &.{ "Wire", "Solid", "Rendered" }, .label = "Shading" });
    siv.on(txn, shading, .change, h.Recorder.handler, null, &rec);
    siv.widgetSetDisabled(txn, siv.widgetGetPart(shading, .item, 1), true);
    try std.testing.expectEqual(siv.Node.null, siv.widgetGetPart(shading, .item, 3));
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
    siv.widgetSetDisabled(txn2, siv.widgetGetPart(shading, .item, 1), false);
    try siv.txnCommit(txn2);
    try t.settle();
    try t.click(.radio, "Solid");
    try std.testing.expectEqual(1, rec.index);
}

test "joined row: widgets share the width and touch" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    const r = bevel.row(txn, t.page, .{ .joined = true });
    _ = bevel.button(txn, r, .{ .label = "A" });
    _ = bevel.button(txn, r, .{ .label = "B" });
    _ = bevel.button(txn, r, .{ .label = "C" });
    try siv.txnCommit(txn);
    try t.settle();

    const a = (try t.find(.button, "A")).bounds;
    const b = (try t.find(.button, "B")).bounds;
    try std.testing.expectApproxEqAbs(100, a.width, 0.01);
    try std.testing.expectApproxEqAbs(a.x + a.width, b.x, 0.01);
    try std.testing.expectApproxEqAbs(bevel.metrics.unit + 1, a.height, 0.01);
}

test "progress: the value can be set and read" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    const bar = bevel.progress(txn, t.page, .{ .fraction = 0.25, .label = "Render" });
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
    const p = bevel.panel(txn, t.page, .{ .label = "Panel" });
    for (0..30) |_| _ = bevel.button(txn, siv.widgetGetPart(p, .content, 0), .{ .label = "Row" });
    _ = bevel.button(txn, t.page, .{ .label = "Last" });
    try siv.txnCommit(txn);
    try t.settle();
    // Thirty rows need more than the window's 400 pixels.
    const first = (try t.find(.button, "Row")).bounds;
    try std.testing.expectApproxEqAbs(bevel.metrics.unit + 1, first.height, 0.01);
    try std.testing.expectApproxEqAbs(bevel.metrics.unit + 1, (try t.find(.button, "Last")).bounds.height, 0.01);
}

test "generic widget calls: relabel, change the icon, disable" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    var txn = try siv.txnBegin(t.window);
    const render = bevel.button(txn, t.page, .{ .label = "Render" });
    siv.on(txn, render, .activate, h.Recorder.handler, null, &rec);
    const shading = bevel.enumRow(txn, t.page, .{ .options = &.{ "Wire", "Solid" }, .label = "Shading" });
    const snap = bevel.checkbox(txn, t.page, .{ .label = "Snap" });
    try siv.txnCommit(txn);
    try t.settle();

    txn = try siv.txnBegin(t.window);
    siv.widgetSetLabel(txn, render, "Bake");
    siv.widgetSetIcon(txn, render, "add");
    siv.widgetSetLabel(txn, siv.widgetGetPart(shading, .item, 1), "Rendered");
    siv.widgetSetLabel(txn, snap, "Snap to Grid");
    try siv.txnCommit(txn);
    try t.settle();
    try std.testing.expectError(error.NodeNotFound, t.find(.button, "Render"));
    try t.click(.button, "Bake");
    try std.testing.expectEqual(1, rec.count);
    try t.click(.radio, "Rendered");
    try std.testing.expectEqual(1, try siv.widgetGetValue(shading));
    _ = try t.find(.checkbox, "Snap to Grid");

    // A checkbox has no icon, and an unknown icon name is refused.
    txn = try siv.txnBegin(t.window);
    siv.widgetSetIcon(txn, snap, "add");
    try std.testing.expectError(error.Unsupported, siv.txnCommit(txn));
    txn = try siv.txnBegin(t.window);
    siv.widgetSetIcon(txn, render, "no-such-icon");
    try std.testing.expectError(error.InvalidArgument, siv.txnCommit(txn));

    // The whole row disabled: no option can be chosen.
    txn = try siv.txnBegin(t.window);
    siv.widgetSetDisabled(txn, shading, true);
    try siv.txnCommit(txn);
    try t.settle();
    try t.click(.radio, "Wire");
    try std.testing.expectEqual(1, try siv.widgetGetValue(shading));
}

test "a relabel in a transaction that fails leaves the widget usable" {
    var t = try h.Harness.init();
    defer t.deinit();
    var txn = try siv.txnBegin(t.window);
    const render = bevel.button(txn, t.page, .{ .label = "Render" });
    try siv.txnCommit(txn);
    try t.settle();

    txn = try siv.txnBegin(t.window);
    siv.widgetSetLabel(txn, render, "A label longer than the one before it");
    siv.widgetSetIcon(txn, render, "no-such-icon");
    try std.testing.expectError(error.InvalidArgument, siv.txnCommit(txn));
    // Hover and press restyle it, reading its label.
    try t.click(.button, "Render");
    txn = try siv.txnBegin(t.window);
    siv.widgetSetLabel(txn, render, "Bake");
    try siv.txnCommit(txn);
    try t.settle();
    _ = try t.find(.button, "Bake");
}

test "an icon-only button is named by its label" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    _ = bevel.button(txn, t.page, .{ .label = "Refresh", .icon = .file_refresh, .icon_only = true });
    try siv.txnCommit(txn);
    try t.settle();
    // Hovering restyles it; the name stays.
    try t.click(.button, "Refresh");
    _ = try t.find(.button, "Refresh");
}

test "a label longer than a widget holds fails the transaction" {
    var t = try h.Harness.init();
    defer t.deinit();
    var txn = try siv.txnBegin(t.window);
    const render = bevel.button(txn, t.page, .{ .label = "Render" });
    try siv.txnCommit(txn);
    try t.settle();
    const long: [bevel.widget.Core.max_label + 1]u8 = @splat('x');
    txn = try siv.txnBegin(t.window);
    siv.widgetSetLabel(txn, render, &long);
    try std.testing.expectError(error.LimitExceeded, siv.txnCommit(txn));
    _ = try t.find(.button, "Render");
}

test "decorator: a click keys it and reports it; it keeps its own width in a row" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const r = bevel.row(txn, t.page, .{});
    _ = bevel.number(txn, r, .{ .label = "Scale" });
    const dot = bevel.decorator(txn, r, .{ .label = "Animate Scale" });
    siv.on(txn, dot, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try std.testing.expectApproxEqAbs(bevel.metrics.unit, (try t.find(.toggle_button, "Animate Scale")).bounds.width, 0.01);
    try t.click(.toggle_button, "Animate Scale");
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expectEqual(1, try siv.widgetGetValue(dot));
    try std.testing.expectEqual(.on, (try t.find(.toggle_button, "Animate Scale")).pressed);
}

test "split: the first child takes its factor of the width, the second the rest" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    const s = bevel.split(txn, t.page, .{ .factor = 0.4 });
    _ = bevel.label(txn, s, .{ .label = "Scale", .alignment = .right });
    _ = bevel.button(txn, s, .{ .label = "Value" });
    try siv.txnCommit(txn);
    try t.settle();
    const l = (try t.find(.label, "Scale")).bounds;
    const v = (try t.find(.button, "Value")).bounds;
    const gap = 0.4 * bevel.metrics.unit;
    try std.testing.expectApproxEqAbs((l.width + v.width) * 0.4, l.width, 1);
    try std.testing.expectApproxEqAbs(l.x + l.width + gap, v.x, 1);
}

test "grid: checkboxes two to a row, in equal columns" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    const g = bevel.grid(txn, t.page, .{ .columns = 2 });
    inline for (.{ "Camera", "Diffuse", "Glossy" }) |name| _ = bevel.checkbox(txn, g, .{ .label = name });
    try siv.txnCommit(txn);
    try t.settle();
    const a = (try t.find(.checkbox, "Camera")).bounds;
    const b = (try t.find(.checkbox, "Diffuse")).bounds;
    const c = (try t.find(.checkbox, "Glossy")).bounds;
    try std.testing.expectApproxEqAbs(a.y, b.y, 0.01);
    try std.testing.expectApproxEqAbs(a.width, b.width, 1);
    try std.testing.expectApproxEqAbs(a.x, c.x, 0.01);
    try std.testing.expect(c.y > a.y);
}
