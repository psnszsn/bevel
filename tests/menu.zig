//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const h = @import("harness.zig");

const deep = [_]bevel.MenuItem{.{ .label = "Deep", .id = 7 }};
const items = [_]bevel.MenuItem{
    .{ .label = "Save", .shortcut = "Ctrl S", .id = 1 },
    .{ .label = "Greyed", .disabled = true, .id = 2 },
    .separator,
    .{ .label = "More", .submenu = &deep },
};
const other = [_]bevel.MenuItem{.{ .label = "Zoom", .id = 3 }};

const Selected = struct {
    count: u32 = 0,
    id: u32 = 0,

    fn handler(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self: *Selected = @ptrCast(@alignCast(user_data));
        self.count += 1;
        self.id = e.index;
        return .handled;
    }
};

fn clickIn(t: *h.Harness, window: siv.Window, role: siv.Role, name: []const u8) !void {
    const b = (try h.findIn(window, role, name)).bounds;
    try siv.testClick(window, b.x + b.width / 2, b.y + b.height / 2, .primary);
    try t.settle();
}

fn setup(t: *h.Harness, sel: *Selected) !void {
    const txn = try siv.txnBegin(t.window);
    const bar = bevel.menuBar(txn, t.page);
    siv.on(txn, bevel.menuButton(txn, bar, .{ .label = "File", .items = &items }), .select, Selected.handler, null, sel);
    siv.on(txn, bevel.menuButton(txn, bar, .{ .label = "View", .items = &other }), .select, Selected.handler, null, sel);
    try siv.txnCommit(txn);
    try t.settle();
}

test "menu: a title opens its menu, choosing an item reports its id and closes it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: Selected = .{};
    try setup(&t, &sel);

    try t.click(.button, "File");
    const popup = siv.testGetPopup(t.app);
    try std.testing.expect(popup != .null);
    try std.testing.expectEqual(.on, (try t.find(.button, "File")).expanded);

    // A disabled item does nothing and keeps the menu open.
    try clickIn(&t, popup, .menu_item, "Greyed");
    try std.testing.expectEqual(0, sel.count);
    try std.testing.expect(siv.testGetPopup(t.app) == popup);

    try clickIn(&t, popup, .menu_item, "Save");
    try std.testing.expectEqual(1, sel.count);
    try std.testing.expectEqual(1, sel.id);
    try std.testing.expect(siv.testGetPopup(t.app) == .null);
    try std.testing.expectEqual(.off, (try t.find(.button, "File")).expanded);
}

test "menu: a submenu opens beside its row and its item can be chosen" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: Selected = .{};
    try setup(&t, &sel);

    try t.click(.button, "File");
    const popup = siv.testGetPopup(t.app);
    const more = (try h.findIn(popup, .menu_item, "More")).bounds;
    try siv.testPointerMove(popup, more.x + 10, more.y + 10);
    try t.settle();
    const sub = siv.testGetPopup(t.app);
    try std.testing.expect(sub != popup and sub != .null);
    try clickIn(&t, sub, .menu_item, "Deep");
    try std.testing.expectEqual(7, sel.id);
    try std.testing.expect(siv.testGetPopup(t.app) == .null);
}

test "menu: arrow keys and Enter choose, Escape closes" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: Selected = .{};
    try setup(&t, &sel);

    try t.click(.button, "File");
    var popup = siv.testGetPopup(t.app);
    try siv.testKey(popup, .escape, .{}, "");
    try t.settle();
    try std.testing.expect(siv.testGetPopup(t.app) == .null);
    try std.testing.expectEqual(0, sel.count);

    try t.click(.button, "File");
    popup = siv.testGetPopup(t.app);
    // Down lands on Save; the next Down skips the disabled row and the
    // separator and lands on More, whose submenu Right opens.
    try siv.testKey(popup, .down, .{}, "");
    try siv.testKey(popup, .down, .{}, "");
    try siv.testKey(popup, .right, .{}, "");
    try t.settle();
    const sub = siv.testGetPopup(t.app);
    try std.testing.expect(sub != popup);
    try siv.testKey(sub, .@"return", .{}, "\r");
    try t.settle();
    try std.testing.expectEqual(7, sel.id);
}

test "menu: moving to another title switches menus" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: Selected = .{};
    try setup(&t, &sel);

    try t.click(.button, "File");
    const first = siv.testGetPopup(t.app);
    const view = try t.center(.button, "View");
    try siv.testPointerMove(t.window, view[0], view[1]);
    try t.settle();
    const second = siv.testGetPopup(t.app);
    try std.testing.expect(second != .null and second != first);
    _ = try h.findIn(second, .menu_item, "Zoom");
    try std.testing.expectEqual(.off, (try t.find(.button, "File")).expanded);
}

test "dropdown: choosing an option changes the value and reports it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var rec: h.Recorder = .{};
    const txn = try siv.txnBegin(t.window);
    const engine = bevel.dropdown(txn, t.page, .{ .options = &.{ "Eevee", "Workbench", "Cycles" }, .label = "Engine" });
    siv.on(txn, engine, .change, h.Recorder.handler, null, &rec);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.combo_box, "Engine");
    const popup = siv.testGetPopup(t.app);
    try clickIn(&t, popup, .menu_item, "Cycles");
    try std.testing.expectEqual(1, rec.count);
    try std.testing.expectEqual(2, rec.index);
    try std.testing.expectEqual(2, try siv.widgetGetValue(engine));
    try std.testing.expect(siv.testGetPopup(t.app) == .null);
}

fn buildPanel(_: ?*anyopaque, txn: siv.Txn, content: siv.Node) void {
    _ = bevel.checkbox(txn, content, .{ .label = "Inside" });
}

test "popover: the panel holds the application's widgets" {
    var t = try h.Harness.init();
    defer t.deinit();
    const txn = try siv.txnBegin(t.window);
    _ = bevel.popover(txn, t.page, .{ .label = "Options", .build = buildPanel });
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.button, "Options");
    const popup = siv.testGetPopup(t.app);
    try std.testing.expect(popup != .null);
    try clickIn(&t, popup, .checkbox, "Inside");
    try std.testing.expectEqual(.on, (try h.findIn(popup, .checkbox, "Inside")).checked);
    // Using a widget in the panel keeps it open.
    try std.testing.expect(siv.testGetPopup(t.app) == popup);
}

var checks = [_]bevel.MenuItem{.{ .label = "Wireframe", .checked = false, .id = 5 }};

fn toggleCheck(_: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    if (e.index == 5) checks[0].checked = !checks[0].checked.?;
    return .handled;
}

test "menu: a checkable item the application flips shows its tick when reopened" {
    var t = try h.Harness.init();
    defer t.deinit();
    checks[0].checked = false;
    const txn = try siv.txnBegin(t.window);
    const bar = bevel.menuBar(txn, t.page);
    siv.on(txn, bevel.menuButton(txn, bar, .{ .label = "View", .items = &checks }), .select, toggleCheck, null, null);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.button, "View");
    var popup = siv.testGetPopup(t.app);
    try std.testing.expectEqual(.off, (try h.findIn(popup, .menu_item, "Wireframe")).checked);
    try clickIn(&t, popup, .menu_item, "Wireframe");
    try t.click(.button, "View");
    popup = siv.testGetPopup(t.app);
    try std.testing.expectEqual(.on, (try h.findIn(popup, .menu_item, "Wireframe")).checked);
}

test "menu: press on a title, drag onto an item and release chooses it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: Selected = .{};
    try setup(&t, &sel);

    const title = (try t.find(.button, "File")).bounds;
    try siv.testPointerMove(t.window, title.x + 10, title.y + 10);
    try siv.testPointerButton(t.window, .primary, true);
    try t.settle();
    const popup = siv.testGetPopup(t.app);
    try std.testing.expect(popup != .null);
    // The held pointer keeps reporting to the window, in its coordinates:
    // Save is the first row, just under the title.
    const save = (try h.findIn(popup, .menu_item, "Save")).bounds;
    try siv.testPointerMove(t.window, title.x + save.x + 20, title.y + title.height + save.y + save.height / 2);
    try siv.testPointerButton(t.window, .primary, false);
    try t.settle();
    try std.testing.expectEqual(1, sel.count);
    try std.testing.expectEqual(1, sel.id);
    try std.testing.expect(siv.testGetPopup(t.app) == .null);
}

test "menu: a click on a title without dragging leaves the menu open" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: Selected = .{};
    try setup(&t, &sel);
    try t.click(.button, "File");
    try std.testing.expect(siv.testGetPopup(t.app) != .null);
    try std.testing.expectEqual(0, sel.count);
}

const radios = [_]bevel.MenuItem{ .{ .label = "Dark", .radio = true, .id = 1 }, .{ .label = "Light", .radio = false, .id = 2 } };
const with_radios = [_]bevel.MenuItem{.{ .label = "Theme", .submenu = &radios }};

test "menu: radio items in a submenu report their state and can be chosen" {
    var t = try h.Harness.init();
    defer t.deinit();
    var sel: Selected = .{};
    const txn = try siv.txnBegin(t.window);
    const bar = bevel.menuBar(txn, t.page);
    siv.on(txn, bevel.menuButton(txn, bar, .{ .label = "View", .items = &with_radios }), .select, Selected.handler, null, &sel);
    try siv.txnCommit(txn);
    try t.settle();

    try t.click(.button, "View");
    const popup = siv.testGetPopup(t.app);
    try clickIn(&t, popup, .menu_item, "Theme");
    const sub = siv.testGetPopup(t.app);
    try std.testing.expect(sub != popup);
    try std.testing.expectEqual(.on, (try h.findIn(sub, .menu_item, "Dark")).checked);
    try std.testing.expectEqual(.off, (try h.findIn(sub, .menu_item, "Light")).checked);
    try clickIn(&t, sub, .menu_item, "Light");
    try std.testing.expectEqual(2, sel.id);
}
