//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bws = @import("bws");
const h = @import("harness.zig");

test "panel: clicking the header hides and shows the body" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const p = bws.panel(txn, t.page, "Transform", .{});
    _ = bws.button(txn, p.body, "Apply", .{});
    siv.on(txn, p.root, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    _ = try t.find(.button, "Apply");
    try t.click(.button, "Transform");
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expectEqual(0, rec.value);
    try std.testing.expectError(error.NodeNotFound, t.find(.button, "Apply"));
    try std.testing.expectEqual(.off, (try t.find(.button, "Transform")).expanded);

    try t.click(.button, "Transform");
    _ = try t.find(.button, "Apply");
    try std.testing.expectEqual(1, try siv.widgetGetValue(p.root));
}

test "tabs: clicking a tab selects it and reports its index" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const tabs = bws.tabRow(txn, t.page, &.{ "Layout", "Shading" }, .{ .label = "Workspace" });
    siv.on(txn, tabs, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.tab, "Shading");
    try std.testing.expectEqual(1, rec.index);
    try std.testing.expectEqual(.on, (try t.find(.tab, "Shading")).selected);
    try std.testing.expectEqual(.off, (try t.find(.tab, "Layout")).selected);
    try t.key(.left);
    try std.testing.expectEqual(0, try siv.widgetGetValue(tabs));
}

test "list: a click selects, arrows move, a double click opens" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const list = bws.listBox(txn, t.page, .{ .label = "Slots" });
    _ = bws.listItem(txn, list.content, "Steel", .{ .id = 10 });
    _ = bws.listItem(txn, list.content, "Glass", .{ .id = 11 });
    _ = bws.listItem(txn, list.content, "Rubber", .{ .id = 12 });
    siv.on(txn, list.root, .select, h.Recorder.handler, null, &sel);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.list_item, "Glass");
    try std.testing.expectEqual(11, sel.index);
    try std.testing.expectEqual(.on, (try t.find(.list_item, "Glass")).selected);
    try t.key(.down);
    try std.testing.expectEqual(12, sel.index);
    try std.testing.expectEqual(.off, (try t.find(.list_item, "Glass")).selected);
    try t.key(.down);
    try std.testing.expectEqual(12, sel.index);

    const c = try t.center(.list_item, "Steel");
    try siv.testClick(t.window, c[0], c[1], .primary);
    try siv.testClick(t.window, c[0], c[1], .primary);
    try t.settle();
    try std.testing.expectEqual(10, sel.index);
    try std.testing.expectEqual(2, sel.clicks);
}

test "tree: the arrow hides and shows children, arrows skip hidden rows" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const list = bws.listBox(txn, t.page, .{ .label = "Scene", .rows = 6 });
    const coll = bws.treeItem(txn, list.content, "Collection", .{ .id = 1 });
    _ = bws.listItem(txn, coll.children, "Cube", .{ .id = 2 });
    _ = bws.listItem(txn, list.content, "World", .{ .id = 3 });
    siv.on(txn, list.root, .select, h.Recorder.handler, null, &sel);
    try siv.txnCommit(txn);
    try t.settle();

    const cube = try t.find(.tree_item, "Cube");
    try std.testing.expectEqual(2, cube.level);
    const row = (try t.find(.tree_item, "Collection")).bounds;
    // The arrow is at the start of the row.
    try siv.testClick(t.window, row.x + 6, row.y + row.height / 2, .primary);
    try t.settle();
    try std.testing.expectError(error.NodeNotFound, t.find(.tree_item, "Cube"));
    try std.testing.expectEqual(.off, (try t.find(.tree_item, "Collection")).expanded);
    try std.testing.expectEqual(0, sel.count);

    // Selecting the collapsed row and pressing Down goes to World.
    try siv.testClick(t.window, row.x + 80, row.y + row.height / 2, .primary);
    try t.settle();
    try std.testing.expectEqual(1, sel.index);
    try t.key(.down);
    try std.testing.expectEqual(3, sel.index);
}
