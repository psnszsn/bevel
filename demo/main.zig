//! bevel demo: BUI's component demo (examples/components_demo.py), every
//! component laid out like Blender's properties editor.  Q opens a pie
//! menu.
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

fn onPage(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    const txn = siv.txnBegin(e.window) catch return .handled;
    pages.show(demo, txn, e.index);
    siv.txnCommit(txn) catch {};
    return .handled;
}

/// Remembers where the pointer is, for the pie menu.
fn onPointer(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    if (e.phase == .move or e.phase == .enter) demo.pointer = .{ e.x, e.y };
    return .pass;
}

/// Q opens the mode pie at the pointer; Ctrl+O and Ctrl+Q are the File
/// menu's.
fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    if (!e.flags.pressed) return .pass;
    const key = @backingInt(if (e.shortcut_key != .none) e.shortcut_key else e.keysym);
    if (key == 'q' and !e.modifiers.ctrl) {
        bevel.openPie(e.window, &pages.pie_items, "Mode", demo.pointer[0], demo.pointer[1], demo.pie_owner);
        return .handled;
    }
    if (e.modifiers.ctrl and (key == 'o' or key == 'q')) {
        pages.run(demo, if (key == 'o') .open else .quit);
        return .handled;
    }
    return .pass;
}

var side_tabs: siv.Node = .null;

fn build(demo: *Demo) !void {
    const txn = try siv.txnBegin(demo.window);
    errdefer siv.txnAbort(txn);
    const root = siv.windowGetRoot(demo.window);
    siv.setVisual(txn, root, .{ .background_token = .window_bg });
    // On the root: keys reach it when no widget has the focus.
    siv.on(txn, root, .pointer, onPointer, null, demo);
    siv.on(txn, root, .key, onKey, null, demo);
    const outer = siv.flex(txn, root, .{ .axis = .column, .align_items = .stretch });

    // The menu bar, with the theme switch at its end.
    const header = bevel.areaHeader(txn, outer);
    const bar = bevel.menuBar(txn, header);
    inline for (.{ .{ "File", &pages.file_menu }, .{ "Edit", &pages.edit_menu } }) |m| {
        siv.on(txn, bevel.menuButton(txn, bar, .{ .label = m[0], .items = m[1] }), .select, pages.onCommand, null, demo);
    }
    const spacer = siv.box(txn, header);
    siv.setLayout(txn, spacer, .{ .grow = 1 });
    demo.theme_switch = bevel.enumRow(txn, header, .{ .options = &.{ "Dark", "Light" }, .label = "Theme" });
    siv.setLayout(txn, demo.theme_switch, .{ .width = .{ .unit = .px, .value = 120 } });
    siv.on(txn, demo.theme_switch, .change, pages.onTheme, null, demo);

    // Side tabs choose the page beside them.
    const middle = siv.flex(txn, outer, .{ .axis = .row, .align_items = .stretch });
    siv.setLayout(txn, middle, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 } });
    side_tabs = bevel.sideTabs(txn, middle, .{ .items = &pages.tabs, .selected = 0 });
    demo.side_tabs = side_tabs;
    siv.on(txn, side_tabs, .change, onPage, null, demo);
    const stack = siv.stack(txn, middle, .{ .align_x = .stretch, .align_y = .stretch });
    siv.setLayout(txn, stack, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 } });
    pages.build(demo, txn, stack);

    // The status line under the pages.
    const bottom = bevel.column(txn, outer, .{});
    siv.setLayout(txn, bottom, .{ .padding = .{ .start = 8, .end = 8, .top = 8, .bottom = 8 } });
    demo.status = bevel.label(txn, bottom, .{ .label = "Q: pie menu · click a dot to key a value", .icon = .info });
    demo.pie_owner = demo.status;
    siv.on(txn, demo.pie_owner, .select, pages.onPie, null, demo);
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
    demo.window = try siv.windowCreate(app, .{ .title = "bevel: Blender components", .width = 680, .height = 900, .min_width = 400, .min_height = 300 });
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
    try showPage(demo, .object);
    try clickNode(demo, .radio, "Light");
    try capture(io, gpa, demo, demo.window, dir, "theme-switched.png");
    try clickNode(demo, .radio, "Dark");

    // The File menu.
    try showPage(demo, .object);
    try clickNode(demo, .button, "File");
    const menu = siv.testGetPopup(demo.app);
    if (menu != .null) {
        try capture(io, gpa, demo, menu, dir, "popup-menu.png");
        try siv.testKey(menu, .escape, .{}, "");
        _ = try siv.testSettle(demo.app, 5000);
    }

    // The pie menu: Q in the middle of the page, the pointer moved right.
    try showPage(demo, .object);
    try siv.testPointerMove(demo.window, 260, 420);
    _ = try siv.testSettle(demo.app, 5000);
    try siv.testKey(demo.window, @fromBackingInt('q'), .{}, "q");
    _ = try siv.testSettle(demo.app, 5000);
    try siv.testPointerMove(demo.window, 330, 420);
    _ = try siv.testSettle(demo.app, 5000);
    try capture(io, gpa, demo, demo.window, dir, "pie.png");
    try siv.testKey(demo.window, .escape, .{}, "");
    _ = try siv.testSettle(demo.app, 5000);
}

fn showPage(demo: *Demo, page: pages.Page) !void {
    const txn = try siv.txnBegin(demo.window);
    siv.widgetSetValue(txn, side_tabs, @floatFromInt(@backingInt(page)));
    pages.show(demo, txn, @backingInt(page));
    try siv.txnCommit(txn);
    _ = try siv.testSettle(demo.app, 5000);
}

/// Clicks the middle of the node with this role and name.
fn clickNode(demo: *Demo, role: siv.Role, name: []const u8) !void {
    var found = false;
    var node: siv.TestNode = .{};
    try siv.testFind(demo.window, .{ .role = role, .name = name }, &found, &node);
    if (!found) {
        std.debug.print("no {s} named {s}\n", .{ @tagName(role), name });
        return error.NodeNotFound;
    }
    try siv.testClick(demo.window, node.bounds.x + node.bounds.width / 2, node.bounds.y + node.bounds.height / 2, .primary);
    _ = try siv.testSettle(demo.app, 5000);
}
