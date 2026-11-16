//! The demo's pages: every widget, one page per category.
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bws = @import("bws");

const N = bws.nodes;

pub const Page = enum { basics, numbers, text, menus, panels, views, color, nodes, files, icons };

pub const tabs = [_]bws.SideTab{
    .{ .icon = .checkbox_hlt, .name = "Basics" },
    .{ .icon = .driver_distance, .name = "Numbers" },
    .{ .icon = .font_data, .name = "Text" },
    .{ .icon = .collapsemenu, .name = "Menus" },
    .{ .icon = .menu_panel, .name = "Panels" },
    .{ .icon = .outliner, .name = "Views" },
    .{ .icon = .color, .name = "Colour" },
    .{ .icon = .nodetree, .name = "Nodes" },
    .{ .icon = .file_folder, .name = "Files" },
    .{ .icon = .image_data, .name = "Icons" },
};

pub const Demo = struct {
    app: siv.App,
    window: siv.Window = .null,
    gpa: std.mem.Allocator,
    status: siv.Node = .null,
    pages: [tabs.len]siv.Node = @splat(.null),
    files: bws.FileBrowser = undefined,
    home: []const u8 = "/",
    context_area: siv.Node = .null,
    theme_switch: siv.Node = .null,
    pie_owner: siv.Node = .null,

    pub fn setStatus(demo: *Demo, comptime fmt: []const u8, args: anytype) void {
        var buf: [256]u8 = undefined;
        const text = std.fmt.bufPrint(&buf, fmt, args) catch return;
        const txn = siv.txnBegin(demo.window) catch return;
        siv.setText(txn, demo.status, text);
        siv.txnCommit(txn) catch {};
    }
};

fn demoOf(user_data: ?*anyopaque) *Demo {
    return @ptrCast(@alignCast(user_data));
}

fn onButton(user_data: ?*anyopaque, node: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    var buf: [64]u8 = undefined;
    const n = siv.nodeGetLabel(node, &buf) catch 0;
    demoOf(user_data).setStatus("Pressed {s}", .{buf[0..@min(n, buf.len)]});
    return .handled;
}

fn onValue(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    var buf: [64]u8 = undefined;
    const n = siv.nodeGetLabel(e.target, &buf) catch 0;
    _ = node;
    demoOf(user_data).setStatus("{s}: {d:.3}", .{ if (n > 0) buf[0..@min(n, buf.len)] else "Value", e.value });
    return .handled;
}

fn onIndex(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("Chose option {d}", .{e.index});
    return .handled;
}

fn onText(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("Text: {s}", .{bws.widget.eventText(e)});
    return .handled;
}

fn heading(txn: siv.Txn, parent: siv.Node, text: []const u8) void {
    _ = bws.separator(txn, parent, .{});
    _ = bws.label(txn, parent, text, .{ .dim = true });
}

/// A page's column: `width` wide, inside the page's scroll node.
fn column(txn: siv.Txn, page: siv.Node, width: f32) siv.Node {
    const col = bws.column(txn, page, .{ .gap = 2 });
    siv.setLayout(txn, col, .{ .width = .{ .unit = .px, .value = width }, .padding = .{ .start = 12, .end = 12, .top = 4, .bottom = 12 } });
    return col;
}

// ---------------------------------------------------------------------------

const Shading = enum { wireframe, solid, material, rendered };

fn basics(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    const col = column(txn, page, 360);
    heading(txn, col, "Buttons");
    const buttons = bws.row(txn, col, .{});
    inline for (.{ "Render", "Bake" }) |name| siv.on(txn, bws.button(txn, buttons, name, .{}), .activate, onButton, null, demo);
    _ = bws.button(txn, buttons, "Disabled", .{ .disabled = true });
    const joined = bws.row(txn, col, .{ .joined = true });
    inline for (.{ .{ "Add", bws.Icon.add }, .{ "Remove", bws.Icon.remove }, .{ "Copy", bws.Icon.copydown } }) |item| {
        siv.on(txn, bws.button(txn, joined, item[0], .{ .icon = item[1] }), .activate, onButton, null, demo);
    }
    const more = bws.row(txn, col, .{});
    const tip = bws.button(txn, more, "Hover for a Tooltip", .{});
    bws.tooltip(txn, tip, "Tooltips are siv's own popups, in Blender's colours");
    _ = bws.button(txn, more, "Default", .{ .active_default = true });
    _ = bws.button(txn, more, "No Emboss", .{ .emboss = false, .icon = .preferences });

    heading(txn, col, "Toggles");
    const toggles = bws.column(txn, col, .{ .joined = true });
    inline for (.{ "Snap", "Proportional Editing", "Auto Merge" }, 0..) |name, i| {
        siv.on(txn, bws.toggle(txn, toggles, name, .{ .value = i == 0 }), .change, onValue, null, demo);
    }
    inline for (.{ "Show Overlays", "Backface Culling" }, 0..) |name, i| {
        siv.on(txn, bws.checkbox(txn, col, name, .{ .value = i == 0 }), .change, onValue, null, demo);
    }
    _ = bws.checkbox(txn, col, "Mixed", .{ .indeterminate = true });
    _ = bws.checkbox(txn, col, "Disabled", .{ .value = true, .disabled = true });

    heading(txn, col, "Viewport Shading");
    siv.on(txn, bws.enumRow(txn, col, bws.enumNames(Shading), .{ .label = "Viewport Shading", .selected = 1 }), .change, onIndex, null, demo);
    siv.on(txn, bws.enumRow(txn, col, &.{ "Global", "Local", "Normal" }, .{ .label = "Orientation", .axis = .column }), .change, onIndex, null, demo);

    heading(txn, col, "Progress and Separators");
    _ = bws.progress(txn, col, .{ .fraction = 0.35, .text = "35%", .label = "Render" });
    _ = bws.separator(txn, col, .{ .line = true });
    _ = bws.label(txn, col, "A label with an icon", .{ .icon = .info });
    _ = bws.label(txn, col, "Right aligned", .{ .alignment = .right });
}

fn numbers(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    const col = column(txn, page, 360);
    heading(txn, col, "Number Fields");
    const loc = bws.column(txn, col, .{ .joined = true });
    inline for (.{ "Location X", "Y", "Z" }, .{ 0.0, 1.5, -2.25 }) |axis, v| {
        siv.on(txn, bws.number(txn, loc, .{ .label = axis, .value = v, .suffix = " m", .default = 0 }), .change, onValue, null, demo);
    }
    siv.on(txn, bws.number(txn, col, .{ .label = "Samples", .value = 64, .integer = true, .min = 1, .max = 4096 }), .change, onValue, null, demo);
    siv.on(txn, bws.number(txn, col, .{ .label = "Rotation", .value = 45, .suffix = "°", .step = 1, .min = -360, .max = 360 }), .change, onValue, null, demo);
    _ = bws.number(txn, col, .{ .value = 0.001, .precision = 5 });
    _ = bws.number(txn, col, .{ .label = "Disabled", .value = 1, .disabled = true });

    heading(txn, col, "Sliders");
    siv.on(txn, bws.slider(txn, col, .{ .label = "Roughness", .value = 0.5 }), .change, onValue, null, demo);
    siv.on(txn, bws.slider(txn, col, .{ .label = "Subdivisions", .value = 2, .integer = true, .min = 0, .max = 6 }), .change, onValue, null, demo);
    _ = bws.slider(txn, col, .{ .label = "Full", .value = 1 });
    _ = bws.slider(txn, col, .{ .label = "Nearly Empty", .value = 0.02 });

    heading(txn, col, "In a Row");
    const r = bws.row(txn, col, .{ .joined = true });
    inline for (.{ "X", "Y", "Z" }) |axis| _ = bws.number(txn, r, .{ .label = axis, .value = 1 });
    _ = bws.label(txn, col, "Drag to change, click the arrows to step, click the middle or press Enter to type. Ctrl snaps, Shift is finer, Backspace resets.", .{ .dim = true });
}

fn textPage(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    const col = column(txn, page, 360);
    heading(txn, col, "Text Fields");
    siv.on(txn, bws.textField(txn, col, .{ .label = "Name", .text = "Cube" }), .change, onText, null, demo);
    siv.on(txn, bws.searchField(txn, col, .{}), .change, onText, null, demo);
    _ = bws.textField(txn, col, .{ .label = "Password", .placeholder = "Password", .masked = true });
    _ = bws.textField(txn, col, .{ .label = "File", .text = "/tmp/render.png", .icon = .file_folder });
    _ = bws.textField(txn, col, .{ .label = "Notes", .placeholder = "Notes", .lines = 4 });
    heading(txn, col, "Shortcut");
    _ = bws.hotkey(txn, col, .{ .hotkey = .{ .key = @enumFromInt('s'), .ctrl = true } });
    _ = bws.label(txn, col, "Click, then press a key. Backspace clears.", .{ .dim = true });
}

pub const Command = enum(u32) { new, open, save, export_obj, export_gltf, quit, overlays, wireframe, cut, copy, paste, theme_dark, theme_light };

const export_menu = [_]bws.MenuItem{
    .{ .label = "Wavefront (.obj)", .id = @intFromEnum(Command.export_obj) },
    .{ .label = "glTF 2.0 (.glb)", .id = @intFromEnum(Command.export_gltf) },
};
pub const file_menu = [_]bws.MenuItem{
    .{ .label = "New", .icon = .file_new, .shortcut = "Ctrl N", .id = @intFromEnum(Command.new) },
    .{ .label = "Open...", .icon = .file_folder, .shortcut = "Ctrl O", .id = @intFromEnum(Command.open) },
    .separator,
    .{ .label = "Save", .icon = .file_tick, .shortcut = "Ctrl S", .id = @intFromEnum(Command.save) },
    .{ .label = "Export", .icon = .@"export", .submenu = &export_menu },
    .separator,
    .{ .label = "Quit", .icon = .quit, .shortcut = "Ctrl Q", .id = @intFromEnum(Command.quit) },
};
/// Mutable: choosing a checkable item flips its tick for the next opening.
pub var view_menu = [_]bws.MenuItem{
    .title("Viewport"),
    .{ .label = "Overlays", .checked = true, .id = @intFromEnum(Command.overlays) },
    .{ .label = "Wireframe", .checked = false, .id = @intFromEnum(Command.wireframe) },
    .{ .label = "Unavailable", .disabled = true },
    .separator,
    .title("Theme"),
    .{ .label = "Dark", .checked = true, .id = @intFromEnum(Command.theme_dark) },
    .{ .label = "Light", .checked = false, .id = @intFromEnum(Command.theme_light) },
};

/// Switches the theme, and keeps the View menu's ticks and the switch in
/// the menu bar in step with it.
pub fn setTheme(demo: *Demo, light: bool) void {
    bws.setTheme(demo.app, if (light) bws.Theme.light else bws.Theme.dark) catch return;
    for (&view_menu) |*item| {
        if (item.id == @intFromEnum(Command.theme_dark)) item.checked = !light;
        if (item.id == @intFromEnum(Command.theme_light)) item.checked = light;
    }
    const txn = siv.txnBegin(demo.window) catch return;
    siv.widgetSetValue(txn, demo.theme_switch, @floatFromInt(@intFromBool(light)));
    siv.txnCommit(txn) catch {};
}
const context_menu = [_]bws.MenuItem{
    .{ .label = "Cut", .shortcut = "Ctrl X", .id = @intFromEnum(Command.cut) },
    .{ .label = "Copy", .icon = .copydown, .shortcut = "Ctrl C", .id = @intFromEnum(Command.copy) },
    .{ .label = "Paste", .icon = .pastedown, .shortcut = "Ctrl V", .id = @intFromEnum(Command.paste) },
};
const pie_items = [_]bws.PieItem{
    .{ .label = "Left", .icon = .tria_left },
    .{ .label = "Right", .icon = .tria_right },
    .{ .label = "Bottom", .icon = .tria_down },
    .{ .label = "Top", .icon = .tria_up },
    .{ .label = "Front" },
    .{ .label = "Back" },
    .{ .label = "Camera", .icon = .camera_data },
    .{ .label = "Disabled", .disabled = true },
};
const search_items = [_][]const u8{
    "File " ++ bws.search.arrow ++ " New",
    "File " ++ bws.search.arrow ++ " Open...",
    "File " ++ bws.search.arrow ++ " Save",
    "File " ++ bws.search.arrow ++ " Export " ++ bws.search.arrow ++ " Wavefront (.obj)",
    "File " ++ bws.search.arrow ++ " Export " ++ bws.search.arrow ++ " glTF 2.0 (.glb)",
    "Edit " ++ bws.search.arrow ++ " Undo",
    "Edit " ++ bws.search.arrow ++ " Redo",
    "Edit " ++ bws.search.arrow ++ " Preferences...",
    "Render " ++ bws.search.arrow ++ " Render Image",
    "Render " ++ bws.search.arrow ++ " Render Animation",
    "Window " ++ bws.search.arrow ++ " New Window",
    "Window " ++ bws.search.arrow ++ " Toggle Fullscreen",
    "Object " ++ bws.search.arrow ++ " Shade Smooth",
    "Object " ++ bws.search.arrow ++ " Shade Flat",
    "Object " ++ bws.search.arrow ++ " Duplicate Objects",
};

pub fn onCommand(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo = demoOf(user_data);
    const command: Command = @enumFromInt(e.index);
    if (command == .quit) {
        siv.appQuit(demo.app) catch {};
        return .handled;
    }
    if (command == .theme_dark or command == .theme_light) {
        setTheme(demo, command == .theme_light);
        demo.setStatus("Theme: {s}", .{if (command == .theme_light) "Light" else "Dark"});
        return .handled;
    }
    // The menu shows the items as they are when it opens, so a checkable
    // item is toggled by changing the item itself.
    for (&view_menu) |*item| {
        if (item.kind == .item and item.id == e.index) if (item.checked) |on| {
            item.checked = !on;
            demo.setStatus("{s}: {s}", .{ item.label, if (!on) "on" else "off" });
            return .handled;
        };
    }
    demo.setStatus("Menu: {s}", .{@tagName(command)});
    return .handled;
}

fn buildPopover(_: ?*anyopaque, txn: siv.Txn, content: siv.Node) void {
    _ = bws.label(txn, content, "Snapping", .{ .dim = true });
    _ = bws.enumRow(txn, content, &.{ "Increment", "Vertex", "Edge" }, .{ .label = "Snap To" });
    _ = bws.checkbox(txn, content, "Align Rotation", .{});
    _ = bws.slider(txn, content, .{ .label = "Strength", .value = 0.8 });
}

fn onContext(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo = demoOf(user_data);
    if (e.phase != .down or e.button != .secondary) return .pass;
    bws.openMenu(e.window, node, e.x, e.y, &context_menu, node);
    _ = demo;
    return .handled;
}

fn onPieButton(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo = demoOf(user_data);
    const rect = siv.nodeGetRect(node) catch return .handled;
    bws.openPie(e.window, &pie_items, "View", rect.x + rect.width / 2, rect.y + 160, demo.pie_owner);
    return .handled;
}

fn onPie(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("Pie: {s}", .{pie_items[@min(e.index, pie_items.len - 1)].label});
    return .handled;
}

fn onSearch(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("Search: {s}", .{search_items[@min(e.index, search_items.len - 1)]});
    return .handled;
}

fn menusPage(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    const col = column(txn, page, 360);
    heading(txn, col, "Dropdown and Popover");
    const r = bws.row(txn, col, .{});
    siv.on(txn, bws.dropdown(txn, r, &.{ "Eevee", "Workbench", "Cycles" }, .{ .label = "Render Engine", .selected = 2 }), .change, onIndex, null, demo);
    _ = bws.popover(txn, r, "Snapping", .{ .icon = .snap_on, .build = buildPopover });
    _ = bws.dropdown(txn, col, &.{ "Disabled", "Other" }, .{ .label = "Disabled", .disabled = true });

    heading(txn, col, "Context Menu");
    demo.context_area = bws.button(txn, col, "Right-click here", .{ .emboss = false, .icon = .mouse_rmb });
    siv.on(txn, demo.context_area, .pointer, onContext, null, demo);
    siv.on(txn, demo.context_area, .select, onCommand, null, demo);

    heading(txn, col, "Pie Menu");
    demo.pie_owner = bws.button(txn, col, "Open Pie Menu", .{});
    siv.on(txn, demo.pie_owner, .activate, onPieButton, null, demo);
    siv.on(txn, demo.pie_owner, .select, onPie, null, demo);

    heading(txn, col, "Menu Search");
    siv.on(txn, bws.menuSearch(txn, col, .{ .items = &search_items }), .select, onSearch, null, demo);
}

fn panelsPage(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    const col = column(txn, page, 360);
    _ = demo;
    _ = bws.separator(txn, col, .{});
    _ = bws.tabRow(txn, col, &.{ "Layout", "Modeling", "Shading" }, .{ .label = "Workspace" });
    const header = bws.areaHeader(txn, col);
    _ = bws.label(txn, header, "Area Header", .{ .icon = .properties });
    _ = bws.button(txn, header, "Options", .{});
    _ = bws.separator(txn, col, .{});

    const transform = bws.panel(txn, col, "Transform", .{ .icon = .orientation_global });
    const loc = bws.column(txn, transform.body, .{ .joined = true });
    inline for (.{ "Location X", "Y", "Z" }) |axis| _ = bws.number(txn, loc, .{ .label = axis, .suffix = " m" });
    const delta = bws.panel(txn, transform.body, "Delta Transform", .{ .sub = true });
    _ = bws.number(txn, delta.body, .{ .label = "Scale", .value = 1 });
    _ = bws.separator(txn, col, .{});
    const closed = bws.panel(txn, col, "Relations", .{ .icon = .linked, .open = false });
    _ = bws.label(txn, closed.body, "Hidden while closed", .{});
    _ = bws.separator(txn, col, .{});
    const vis = bws.panel(txn, col, "Visibility", .{ .icon = .hide_off });
    _ = bws.checkbox(txn, vis.body, "Show in Viewports", .{ .value = true });
    _ = bws.checkbox(txn, vis.body, "Show in Renders", .{ .value = true });
    const frame = bws.box(txn, vis.body);
    _ = bws.label(txn, frame, "A box", .{ .dim = true });
    _ = bws.slider(txn, frame, .{ .label = "Opacity", .value = 1 });
}

fn onListSelect(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("{s} item {d}", .{ if (e.clicks >= 2) "Opened" else "Selected", e.index });
    return .handled;
}

fn viewsPage(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    const col = column(txn, page, 360);
    heading(txn, col, "List");
    const list = bws.listBox(txn, col, .{ .rows = 5, .label = "Material Slots", .selected = 1 });
    inline for (.{ "Steel", "Glass", "Rubber", "Paint", "Emission", "Plastic", "Wood", "Fabric" }, 0..) |name, i| {
        _ = bws.listItem(txn, list.content, name, .{ .id = i, .icon = .material });
    }
    siv.on(txn, list.root, .select, onListSelect, null, demo);

    heading(txn, col, "Tree");
    const tree = bws.listBox(txn, col, .{ .rows = 9, .label = "Scene" });
    const coll = bws.treeItem(txn, tree.content, "Collection", .{ .id = 100, .icon = .outliner_collection });
    const cube = bws.treeItem(txn, coll.children, "Cube", .{ .id = 101, .icon = .outliner_ob_mesh });
    _ = bws.listItem(txn, cube.children, "Modifiers", .{ .id = 102, .icon = .modifier });
    _ = bws.listItem(txn, cube.children, "Material", .{ .id = 103, .icon = .material });
    _ = bws.listItem(txn, coll.children, "Camera", .{ .id = 104, .icon = .outliner_ob_camera });
    const lights = bws.treeItem(txn, tree.content, "Lights", .{ .id = 105, .icon = .outliner_collection, .expanded = false });
    _ = bws.listItem(txn, lights.children, "Sun", .{ .id = 106, .icon = .outliner_ob_light });
    _ = bws.listItem(txn, tree.content, "World", .{ .id = 107, .icon = .world, .detail = "1 user" });
    siv.on(txn, tree.root, .select, onListSelect, null, demo);
}

var demo_ramp: bws.ColorRamp = blk: {
    var r: bws.ColorRamp = .default;
    r.pos[2] = 0.45;
    r.col[2] = .{ 0.9, 0.35, 0.1, 1 };
    r.len = 3;
    r.active = 2;
    break :blk r;
};
var demo_curve: bws.Curve = blk: {
    var c: bws.Curve = .default;
    c.pts[2] = .{ 0.35, 0.6 };
    c.len = 3;
    break :blk c;
};
const histogram_bins = blk: {
    @setEvalBranchQuota(20000);
    var bins: [64 * 3]f32 = undefined;
    for (0..64) |i| {
        const x = @as(f32, @floatFromInt(i)) / 63.0;
        bins[i * 3 + 0] = 0.9 * @exp(-(x - 0.3) * (x - 0.3) * 30);
        bins[i * 3 + 1] = 0.8 * @exp(-(x - 0.5) * (x - 0.5) * 40);
        bins[i * 3 + 2] = 0.7 * @exp(-(x - 0.75) * (x - 0.75) * 25);
    }
    break :blk bins;
};

fn colorPage(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    _ = demo;
    const both = siv.flex(txn, page, .{ .axis = .row, .align_items = .start });
    const col = column(txn, both, 260);
    heading(txn, col, "Swatches");
    const swatches = bws.row(txn, col, .{});
    _ = bws.colorSwatch(txn, swatches, .{ .color = .{ 0.8, 0.25, 0.1, 1 }, .label = "Base Color" });
    _ = bws.colorSwatch(txn, swatches, .{ .color = .{ 0.1, 0.5, 0.9, 0.4 }, .label = "Tint", .kind = .square });
    heading(txn, col, "Picker");
    _ = bws.colorPicker(txn, col, .{ .color = .{ 0.2, 0.7, 0.4, 1 } });

    const right = column(txn, both, 300);
    heading(txn, right, "Colour Ramp");
    _ = bws.colorRamp(txn, right, &demo_ramp);
    heading(txn, right, "Curve");
    _ = bws.curveMapping(txn, right, &demo_curve, .{ .height = 6 });
    heading(txn, right, "Direction and Histogram");
    const r = siv.flex(txn, right, .{ .axis = .row, .gap = 8, .align_items = .start });
    _ = bws.normalBall(txn, r, .{ .direction = .{ 0.4, 0.5, 0.77 } });
    const hist = bws.histogram(txn, r, .{ .bins = &histogram_bins, .channels = 3, .height = 4 });
    siv.setLayout(txn, hist, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 } });
}

var noise_in = [_]N.Socket{ .{ .name = "Vector", .type = .vector }, .{ .name = "Scale", .value = 5 }, .{ .name = "Detail", .value = 2 } };
var ramp_in = [_]N.Socket{.{ .name = "Fac", .value = 0.5 }};
var bump_in = [_]N.Socket{ .{ .name = "Strength", .value = 1 }, .{ .name = "Height", .value = 1 } };
var bsdf_in = [_]N.Socket{
    .{ .name = "Base Color", .type = .color },
    .{ .name = "Metallic", .value = 0 },
    .{ .name = "Roughness", .value = 0.5 },
    .{ .name = "Normal", .type = .vector },
};
var out_in = [_]N.Socket{ .{ .name = "Surface", .type = .shader }, .{ .name = "Volume", .type = .shader } };
var math_in = [_]N.Socket{ .{ .name = "Value", .value = 0.5 }, .{ .name = "Steps", .type = .int, .value = 4 } };
var graph_nodes = [_]N.Node{
    .{ .label = "Noise Texture", .x = 0, .y = 60, .color = .{ .r = 0x79, .g = 0x46, .b = 0x1d }, .inputs = &noise_in, .outputs = &.{ .{ .name = "Fac" }, .{ .name = "Color", .type = .color } } },
    .{ .label = "Color Ramp", .x = 200, .y = 20, .color = .{ .r = 0x1f, .g = 0x5b, .b = 0x7f }, .inputs = &ramp_in, .outputs = &.{.{ .name = "Color", .type = .color }} },
    .{ .label = "Bump", .x = 200, .y = 150, .color = .{ .r = 0x3c, .g = 0x3c, .b = 0x83 }, .inputs = &bump_in, .outputs = &.{.{ .name = "Normal", .type = .vector }} },
    .{ .label = "Principled BSDF", .x = 400, .y = 40, .width = 170, .color = .{ .r = 0x2b, .g = 0x65, .b = 0x2b }, .inputs = &bsdf_in, .outputs = &.{.{ .name = "BSDF", .type = .shader }} },
    .{ .label = "Material Output", .x = 630, .y = 60, .color = .{ .r = 0x4d, .g = 0x12, .b = 0x12 }, .inputs = &out_in },
    .{ .label = "Math", .x = 0, .y = 240, .color = .{ .r = 0x1f, .g = 0x5b, .b = 0x7f }, .inputs = &math_in, .outputs = &.{.{ .name = "Value" }}, .selected = true },
};
var graph_links: [32]N.Link = blk: {
    var links: [32]N.Link = undefined;
    links[0] = .{ .from = 0, .out = 0, .to = 1, .in = 0 };
    links[1] = .{ .from = 0, .out = 0, .to = 2, .in = 1 };
    links[2] = .{ .from = 1, .out = 0, .to = 3, .in = 0 };
    links[3] = .{ .from = 2, .out = 0, .to = 3, .in = 3 };
    links[4] = .{ .from = 3, .out = 0, .to = 4, .in = 0 };
    break :blk links;
};
var graph: N.Graph = .{ .nodes = &graph_nodes, .links = &graph_links, .link_count = 5, .active = 5 };

fn onGraph(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const changed = N.changedOf(e);
    if (changed.links) demoOf(user_data).setStatus("{d} links", .{graph.link_count});
    return .handled;
}

fn nodesPage(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    const header = bws.areaHeader(txn, page);
    _ = bws.label(txn, header, "Drag nodes and sockets. Middle drag or two fingers pan, wheel or pinch zooms, Ctrl+right drag cuts links.", .{});
    const editor = bws.nodeEditor(txn, page, &graph);
    siv.setLayout(txn, editor, .{ .grow = 1 });
    siv.on(txn, editor, .change, onGraph, null, demo);
}

fn onFileChosen(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    const demo = demoOf(user_data);
    demo.setStatus("Open {s}", .{demo.files.chosen()});
    return .handled;
}

fn onFileCancel(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("Cancelled", .{});
    return .handled;
}

var bookmarks: [3]bws.Bookmark = undefined;

fn filesPage(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    bookmarks = .{
        .{ .label = "Home", .path = demo.home, .icon = .home },
        .{ .label = "Root", .path = "/", .icon = .disk_drive },
        .{ .label = "Temporary", .path = "/tmp" },
    };
    const holder = siv.flex(txn, page, .{ .axis = .column, .align_items = .stretch });
    siv.setLayout(txn, holder, .{ .padding = .{ .start = 12, .end = 12, .top = 10, .bottom = 12 } });
    const browser = bws.fileBrowser(txn, holder, &demo.files, .{ .bookmarks = &bookmarks, .rows = 16 });
    siv.on(txn, browser, .select, onFileChosen, null, demo);
    siv.on(txn, browser, .close, onFileCancel, null, demo);
}

const icon_cell: f32 = 28;

fn iconsMeasure(_: ?*anyopaque, _: siv.Node, c: *const siv.Constraints) callconv(.c) siv.Size {
    const width = if (std.math.isInf(c.max_width)) 600 else c.max_width;
    const per_row = @max(1, @floor(width / icon_cell));
    const count: f32 = @floatFromInt(std.enums.values(bws.Icon).len);
    return .{ .width = width, .height = @ceil(count / per_row) * icon_cell };
}

fn iconsDraw(_: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, _: f32) callconv(.c) void {
    const ctx: bws.draw.Ctx = .{ .d = d };
    const per_row: usize = @intFromFloat(@max(1, @floor(w / icon_cell)));
    const color = bws.theme().text;
    for (std.enums.values(bws.Icon), 0..) |icon, i| {
        const x = @as(f32, @floatFromInt(i % per_row)) * icon_cell;
        const y = @as(f32, @floatFromInt(i / per_row)) * icon_cell;
        ctx.icon(icon, .{ .x = x, .y = y, .w = icon_cell, .h = icon_cell }, color);
    }
}

fn iconsPage(demo: *Demo, txn: siv.Txn, page: siv.Node) void {
    _ = demo;
    const holder = siv.flex(txn, page, .{ .axis = .column, .align_items = .stretch });
    siv.setLayout(txn, holder, .{ .padding = .{ .start = 12, .end = 12, .top = 10, .bottom = 12 } });
    const canvas = siv.canvas(txn, holder, .{ .draw = iconsDraw, .measure = iconsMeasure });
    siv.setSemantics(txn, canvas, .{ .role = .image, .label = "Blender's icons" });
}

/// Builds every page under `parent`, all but the first hidden.
pub fn build(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    inline for (comptime std.enums.values(Page), 0..) |page, i| {
        // The node editor and the file browser fill the page; the others
        // scroll when the window is shorter than they are.
        const node = if (page == .nodes)
            siv.flex(txn, parent, .{ .axis = .column, .align_items = .stretch })
        else
            siv.scroll(txn, parent, .vertical);
        siv.setLayout(txn, node, .{ .align_x = .stretch, .align_y = .stretch });
        siv.setHidden(txn, node, i != 0);
        demo.pages[i] = node;
        switch (page) {
            .basics => basics(demo, txn, node),
            .numbers => numbers(demo, txn, node),
            .text => textPage(demo, txn, node),
            .menus => menusPage(demo, txn, node),
            .panels => panelsPage(demo, txn, node),
            .views => viewsPage(demo, txn, node),
            .color => colorPage(demo, txn, node),
            .nodes => nodesPage(demo, txn, node),
            .files => filesPage(demo, txn, node),
            .icons => iconsPage(demo, txn, node),
        }
    }
}

pub fn show(demo: *Demo, txn: siv.Txn, index: usize) void {
    for (demo.pages, 0..) |page, i| siv.setHidden(txn, page, i != index);
}
