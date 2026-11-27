//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const build_options = @import("build_options");
const h = @import("harness.zig");

test "side tabs: a click selects and reports the index" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const tabs = bevel.sideTabs(txn, t.page, .{ .items = &.{ .{ .icon = .tool_settings, .label = "Tool" }, .{ .icon = .render_still, .label = "Render" } }, .selected = 0 });
    siv.on(txn, tabs, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();
    try t.click(.tab, "Render");
    try std.testing.expectEqual(1, rec.index);
    try std.testing.expectEqual(.on, (try t.find(.tab, "Render")).selected);
    try std.testing.expectEqual(1, try siv.widgetGetValue(tabs));

    // Pressing one tab and dragging onto another switches to it.
    const from = try t.center(.tab, "Render");
    const to = try t.center(.tab, "Tool");
    try siv.testPointerMove(t.window, from[0], from[1]);
    try siv.testPointerButton(t.window, .primary, true);
    try siv.testPointerMove(t.window, to[0], to[1]);
    try siv.testPointerButton(t.window, .primary, false);
    try t.settle();
    try std.testing.expectEqual(0, try siv.widgetGetValue(tabs));
}

test "hotkey: records the next key with its modifiers, Escape keeps the old one" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const field = bevel.hotkey(txn, t.page, .{ .label = "Save" });
    siv.on(txn, field, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.button, "Save");
    try siv.testKey(t.window, @fromBackingInt(@intCast('k')), .{ .ctrl = true, .shift = true }, "");
    try t.settle();
    const got = bevel.hotkeyOf(field);
    try std.testing.expect(got.ctrl and got.shift and !got.alt);
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("Ctrl Shift K", got.format(&buf));
    try std.testing.expectEqual(1, rec.count);

    try t.click(.button, "Save");
    try t.key(.escape);
    try std.testing.expectEqualStrings("Ctrl Shift K", bevel.hotkeyOf(field).format(&buf));
    try std.testing.expectEqual(1, rec.count);
}

test "normal ball: dragging aims the direction" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    const ball = bevel.normalBall(txn, t.page, .{ .label = "Light" });
    try siv.txnCommit(txn);
    try t.settle();
    const b = (try t.find(.slider, "Light")).bounds;
    // Far to the right of the centre: the direction lies along +x.
    try siv.testClick(t.window, b.x + b.width - 3, b.y + b.height / 2, .primary);
    try t.settle();
    const d = bevel.directionOf(ball);
    try std.testing.expect(d[0] > 0.9);
    try std.testing.expectApproxEqAbs(0, d[1], 0.05);
}

const commands = [_][]const u8{
    "File " ++ bevel.search.arrow ++ " Save",
    "File " ++ bevel.search.arrow ++ " Open",
    "Render " ++ bevel.search.arrow ++ " Render Image",
};

test "menu search: typing finds items, arrows and Enter choose" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const node = bevel.menuSearch(txn, t.page, .{ .items = &commands });
    siv.on(txn, node, .select, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.text_input, "Search menus");
    try siv.testType(t.window, "rend");
    try t.settle();
    _ = try t.find(.menu_item, commands[2]);
    try std.testing.expectError(error.NodeNotFound, t.find(.menu_item, commands[0]));
    try siv.testKey(t.window, .@"return", .{}, "\r");
    try t.settle();
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expectEqual(2, rec.index);
}

const pie_items = [_]bevel.PieItem{ .{ .label = "Left" }, .{ .label = "Right" }, .{ .label = "Bottom" }, .{ .label = "Top" } };

test "pie menu: moving towards an item and clicking chooses it, Escape closes" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const owner = bevel.button(txn, t.page, .{ .label = "Owner" });
    siv.on(txn, owner, .select, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    bevel.openPie(t.window, &pie_items, "View", 200, 200, owner);
    try t.settle();
    _ = try t.find(.menu, "View");
    try siv.testPointerMove(t.window, 260, 200);
    try siv.testClick(t.window, 260, 200, .primary);
    try t.settle();
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expectEqual(1, rec.index);
    try std.testing.expectError(error.NodeNotFound, t.find(.menu, "View"));

    bevel.openPie(t.window, &pie_items, "View", 200, 200, owner);
    try t.settle();
    try t.key(.escape);
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expectError(error.NodeNotFound, t.find(.menu, "View"));
}

test "file browser: lists a folder, filters, and reports the chosen file" {
    var t = try h.Harness.init();
    defer t.deinit();
    var fb = try bevel.FileBrowser.init(std.testing.allocator, std.testing.io, build_options.icon_dir);
    defer fb.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    siv.setLayout(txn, t.page, .{ .width = .{ .unit = .px, .value = 400 }, .align_x = .start, .align_y = .start });
    const browser = bevel.fileBrowser(txn, t.page, .{ .browser = &fb, .rows = 6 });
    siv.on(txn, browser, .select, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();
    try std.testing.expect(fb.entries.items.len > 100);

    try t.click(.text_input, "Filter");
    try siv.testType(t.window, "bevel-zoom-in");
    try t.settle();
    const c = try t.center(.list_item, "bevel-zoom-in-symbolic.svg");
    try siv.testClick(t.window, c[0], c[1], .primary);
    try t.settle();
    try t.click(.button, "Open");
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expect(std.mem.endsWith(u8, fb.chosen(), "/bevel-zoom-in-symbolic.svg"));
}

test "file browser: a one-character folder gets a separator" {
    var t = try h.Harness.init();
    defer t.deinit();
    var fb = try bevel.FileBrowser.init(std.testing.allocator, std.testing.io, ".");
    defer fb.deinit();
    const txn = try siv.txnBegin(t.window);
    _ = bevel.fileBrowser(txn, t.page, .{ .browser = &fb, .rows = 2 });
    try siv.txnCommit(txn);
    try t.settle();
    try t.click(.text_input, "File Name");
    try siv.testType(t.window, "a.zig");
    try t.settle();
    try t.click(.button, "Open");
    try std.testing.expectEqualStrings("./a.zig", fb.chosen());
}

test "vector field: a label over joined X, Y, Z fields; a field's change is the vector's" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    var txn = try siv.txnBegin(t.window);
    const v = bevel.vectorField(txn, t.page, .{ .label = "Location", .value = &.{ 0, 1.25, 0 }, .suffix = " m" });
    siv.on(txn, v, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();
    _ = try t.find(.label, "Location");
    const x = (try t.find(.spin_button, "X")).bounds;
    const y = (try t.find(.spin_button, "Y")).bounds;
    try std.testing.expectApproxEqAbs(x.y + x.height, y.y, 0.01); // joined
    try std.testing.expectEqual(1.25, try siv.widgetGetValue(siv.widgetGetPart(v, .item, 1)));

    txn = try siv.txnBegin(t.window);
    siv.widgetSetDisabled(txn, v, true);
    try siv.txnCommit(txn);
    try t.settle();
    try std.testing.expect((try t.find(.spin_button, "Z")).flags.disabled);
}

test "path field: typing reports the text, the folder button activates" {
    var t = try h.Harness.init();
    defer t.deinit();
    var changed: h.Recorder = .{};
    var browsed: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const p = bevel.pathField(txn, t.page, .{ .label = "Fonts", .text = "//fonts/" });
    siv.on(txn, p, .change, h.Recorder.handler, null, &changed);
    siv.on(txn, p, .activate, h.Recorder.handler, null, &browsed);
    try siv.txnCommit(txn);
    try t.settle();
    try t.click(.button, "Browse");
    try std.testing.expectEqual(1, browsed.count);
    try t.click(.text_input, "Fonts");
    try siv.testType(t.window, "a");
    try t.settle();
    try std.testing.expect(changed.count >= 1);
}

test "ID selector: picking an item names it; unlink empties the name" {
    var t = try h.Harness.init();
    defer t.deinit();
    var picked: h.Recorder = .{};
    var actions: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const id = bevel.idSelector(txn, t.page, .{ .items = &.{ "Material", "Metal", "Glass" }, .icon = .material });
    siv.on(txn, id, .change, h.Recorder.handler, null, &picked);
    siv.on(txn, id, .select, h.Recorder.handler, null, &actions);
    try siv.txnCommit(txn);
    try t.settle();

    var buf: [64]u8 = undefined;
    const name = siv.widgetGetPart(id, .item, 1);
    try std.testing.expectEqualStrings("Material", bevel.fieldText(name, &buf));
    // The browse button is as wide as its icon and chevron; the name takes the rest.
    try std.testing.expect((try t.find(.combo_box, "Browse")).bounds.width < 2 * bevel.metrics.unit);

    try t.click(.button, "Unlink");
    try std.testing.expectEqual(1, actions.count);
    try std.testing.expectEqual(@backingInt(bevel.IdAction.unlink), actions.index);
    try std.testing.expectEqualStrings("", bevel.fieldText(name, &buf));
}
