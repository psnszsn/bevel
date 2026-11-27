//! bevel demo: every widget, one page per category.
//!
//!   bevel-demo                      run the app
//!   bevel-demo --screenshot <dir>   write a PNG per page and theme, and exit
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const build_options = @import("build_options");
const png = @import("png.zig");
const pages = @import("pages.zig");

const Demo = pages.Demo;

fn onTheme(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    pages.setTheme(demo, e.index == 1);
    return .handled;
}

fn onPage(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    const txn = siv.txnBegin(e.window) catch return .handled;
    pages.show(demo, txn, e.index);
    siv.txnCommit(txn) catch {};
    return .handled;
}

var side_tabs: siv.Node = .null;

fn build(demo: *Demo) !void {
    const txn = try siv.txnBegin(demo.window);
    errdefer siv.txnAbort(txn);
    const root = siv.windowGetRoot(demo.window);
    siv.setVisual(txn, root, .{ .background_token = .window_bg });
    const outer = siv.flex(txn, root, .{ .axis = .column, .align_items = .stretch });

    // The menu bar, with the theme switch at its end.
    const header = bevel.areaHeader(txn, outer);
    const bar = bevel.menuBar(txn, header);
    siv.on(txn, bevel.menuButton(txn, bar, .{ .label = "File", .items = &pages.file_menu }), .select, pages.onCommand, null, demo);
    siv.on(txn, bevel.menuButton(txn, bar, .{ .label = "View", .items = &pages.view_menu }), .select, pages.onCommand, null, demo);
    const spacer = siv.box(txn, header);
    siv.setLayout(txn, spacer, .{ .grow = 1 });
    const theme_row = bevel.enumRow(txn, header, .{ .options = &.{ "Dark", "Light" }, .label = "Theme" });
    siv.setLayout(txn, theme_row, .{ .width = .{ .unit = .px, .value = 120 } });
    siv.on(txn, theme_row, .change, onTheme, null, demo);
    demo.theme_switch = theme_row;

    // Side tabs choose the page beside them.
    const middle = siv.flex(txn, outer, .{ .axis = .row, .align_items = .stretch });
    siv.setLayout(txn, middle, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 } });
    side_tabs = bevel.sideTabs(txn, middle, .{ .items = &pages.tabs, .selected = 0 });
    siv.on(txn, side_tabs, .change, onPage, null, demo);
    const stack = siv.stack(txn, middle, .{ .align_x = .stretch, .align_y = .stretch });
    siv.setLayout(txn, stack, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 } });
    pages.build(demo, txn, stack);

    const status_bar = bevel.areaHeader(txn, outer);
    demo.status = siv.text(txn, status_bar, "Ready");
    siv.setTextStyle(txn, demo.status, .{ .family = bevel.metrics.font_family, .font_size = bevel.metrics.font_size, .color_token = .muted_fg });
    try siv.txnCommit(txn);
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const shot_dir: ?[]const u8 = if (args.len >= 3 and std.mem.eql(u8, args[1], "--screenshot")) args[2] else null;

    const app = try siv.appCreate(if (shot_dir != null) .{
        .backend = .headless,
        .flags = .{ .no_system_fonts = true, .no_system_icons = true, .reduced_motion = true },
    } else .{ .name = "bevel demo", .app_id = "org.bevel.demo" });
    defer siv.appDestroy(app);
    try bevel.init(app, .{ .icon_dir = build_options.icon_dir });
    try siv.appSetDefaultFont(app, bevel.metrics.font_family);

    var demo: Demo = .{ .app = app, .gpa = init.gpa, .home = init.environ_map.get("HOME") orelse "/" };
    // Screenshots show the same folder on every machine.
    demo.files = try bevel.FileBrowser.init(init.gpa, init.io, if (shot_dir != null) build_options.icon_dir else demo.home);
    defer demo.files.deinit();
    demo.window = try siv.windowCreate(app, .{ .title = "bevel: Blender-style widgets for siv", .width = 900, .height = 680, .min_width = 480, .min_height = 300 });
    try build(&demo);

    if (shot_dir) |dir| return screenshots(init.io, init.gpa, &demo, dir);
    try siv.appRun(app);
}

fn capture(io: std.Io, gpa: std.mem.Allocator, demo: *Demo, window: siv.Window, dir: std.Io.Dir, name: []const u8) !void {
    if (!try siv.testSettle(demo.app, 5000)) return error.NotSettled;
    var len: usize = 0;
    var width: u32 = 0;
    var height: u32 = 0;
    try siv.testCapture(window, &.{}, &len, &width, &height);
    const pixels = try gpa.alloc(u8, len);
    defer gpa.free(pixels);
    try siv.testCapture(window, pixels, &len, &width, &height);

    const file = try dir.createFile(io, name, .{});
    defer file.close(io);
    var buf: [4096]u8 = undefined;
    var writer = file.writer(io, &buf);
    try png.write(&writer.interface, pixels, width, height);
    try writer.end();
    std.debug.print("wrote {s} ({d}x{d})\n", .{ name, width, height });
}

fn screenshots(io: std.Io, gpa: std.mem.Allocator, demo: *Demo, dir_path: []const u8) !void {
    var dir = try std.Io.Dir.cwd().createDirPathOpen(io, dir_path, .{});
    defer dir.close(io);
    for ([_]bool{ false, true }) |light| {
        try bevel.setTheme(demo.app, if (light) bevel.Theme.light else bevel.Theme.dark);
        for (std.enums.values(pages.Page), 0..) |page, i| {
            const txn = try siv.txnBegin(demo.window);
            siv.widgetSetValue(txn, side_tabs, @floatFromInt(i));
            pages.show(demo, txn, i);
            try siv.txnCommit(txn);
            var name_buf: [64]u8 = undefined;
            const name = try std.fmt.bufPrint(&name_buf, "{s}-{s}.png", .{ @tagName(page), if (light) "light" else "dark" });
            try capture(io, gpa, demo, demo.window, dir, name);
        }
    }
    try bevel.setTheme(demo.app, bevel.Theme.dark);

    // The theme switch at the end of the menu bar.
    {
        var found = false;
        var node: siv.TestNode = .{};
        try siv.testFind(demo.window, .{ .role = .radio, .name = "Light" }, &found, &node);
        if (!found) return error.ThemeSwitchNotFound;
        std.debug.print("Light at {d:.0},{d:.0} {d:.0}x{d:.0}\n", .{ node.bounds.x, node.bounds.y, node.bounds.width, node.bounds.height });
        try siv.testClick(demo.window, node.bounds.x + node.bounds.width / 2, node.bounds.y + node.bounds.height / 2, .primary);
        try capture(io, gpa, demo, demo.window, dir, "theme-switched.png");
        try siv.testFind(demo.window, .{ .role = .radio, .name = "Dark" }, &found, &node);
        try siv.testClick(demo.window, node.bounds.x + node.bounds.width / 2, node.bounds.y + node.bounds.height / 2, .primary);
        _ = try siv.testSettle(demo.app, 5000);
    }

    // The File menu with its Export submenu open.
    const txn = try siv.txnBegin(demo.window);
    siv.widgetSetValue(txn, side_tabs, 0);
    pages.show(demo, txn, 0);
    try siv.txnCommit(txn);
    _ = try siv.testSettle(demo.app, 5000);
    try siv.testClick(demo.window, 24, 14, .primary);
    _ = try siv.testSettle(demo.app, 5000);
    const menu = siv.testGetPopup(demo.app);
    if (menu != .null) {
        try siv.testPointerMove(menu, 40, 4 + 20 * 3 + 12 + 10);
        _ = try siv.testSettle(demo.app, 5000);
        try capture(io, gpa, demo, menu, dir, "popup-menu.png");
        const sub = siv.testGetPopup(demo.app);
        if (sub != menu) try capture(io, gpa, demo, sub, dir, "popup-submenu.png");
        try siv.testKey(sub, .escape, .{}, "");
        try siv.testKey(menu, .escape, .{}, "");
        _ = try siv.testSettle(demo.app, 5000);
    }

    // View > Wireframe, then the View menu again: its tick has flipped.
    for (0..2) |round| {
        try siv.testClick(demo.window, 58, 14, .primary);
        _ = try siv.testSettle(demo.app, 5000);
        const view = siv.testGetPopup(demo.app);
        if (view == .null) {
            std.debug.print("the View menu did not open\n", .{});
            break;
        }
        if (round == 1) {
            try capture(io, gpa, demo, view, dir, "popup-view-after.png");
            break;
        }
        try siv.testClick(view, 40, 4 + 20 * 2 + 10, .primary);
        _ = try siv.testSettle(demo.app, 5000);
        try capture(io, gpa, demo, demo.window, dir, "after-wireframe.png");
    }

    // The pie menu, the pointer moved towards its right item.
    {
        const open_menu = siv.testGetPopup(demo.app);
        if (open_menu != .null) {
            try siv.testKey(open_menu, .escape, .{}, "");
            _ = try siv.testSettle(demo.app, 5000);
        }
        const t = try siv.txnBegin(demo.window);
        const menus: u32 = @backingInt(pages.Page.menus);
        siv.widgetSetValue(t, side_tabs, @floatFromInt(menus));
        pages.show(demo, t, menus);
        try siv.txnCommit(t);
        _ = try siv.testSettle(demo.app, 5000);
        var found = false;
        var node: siv.TestNode = .{};
        try siv.testFind(demo.window, .{ .role = .button, .name = "Open Pie Menu" }, &found, &node);
        if (!found) return error.PieButtonNotFound;
        const cx = node.bounds.x + node.bounds.width / 2;
        try siv.testClick(demo.window, cx, node.bounds.y + node.bounds.height / 2, .primary);
        _ = try siv.testSettle(demo.app, 5000);
        try siv.testPointerMove(demo.window, cx + 60, node.bounds.y + 160);
        _ = try siv.testSettle(demo.app, 5000);
        try capture(io, gpa, demo, demo.window, dir, "pie.png");
        try siv.testKey(demo.window, .escape, .{}, "");
        _ = try siv.testSettle(demo.app, 5000);
    }
}
