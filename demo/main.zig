//! bw-siv demo.
//!
//!   bw-siv-demo                      run the app
//!   bw-siv-demo --screenshot <dir>   write PNGs of the demo and exit
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bws = @import("bws");
const build_options = @import("build_options");
const png = @import("png.zig");

const Demo = struct {
    app: siv.App,
    window: siv.Window,
    status: siv.Node = .null,
    pages: [2]siv.Node = @splat(.null),
    editor: siv.Node = .null,
    progress: siv.Node = .null,
    light: bool = false,
};

const Shading = enum { wireframe, solid, material, rendered };

fn setStatus(demo: *Demo, window: siv.Window, comptime fmt: []const u8, args: anytype) void {
    var buf: [128]u8 = undefined;
    const text = std.fmt.bufPrint(&buf, fmt, args) catch return;
    const txn = siv.txnBegin(window) catch return;
    siv.setText(txn, demo.status, text);
    siv.txnCommit(txn) catch {};
}

fn onButton(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    var buf: [64]u8 = undefined;
    const name = siv.nodeGetLabel(node, &buf) catch 0;
    setStatus(demo, e.window, "Pressed {s}", .{buf[0..@min(name, buf.len)]});
    return .handled;
}

fn onChange(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    setStatus(demo, e.window, "Value {d}", .{e.value});
    return .handled;
}

fn onTheme(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    demo.light = e.index == 1;
    bws.setTheme(demo.app, if (demo.light) bws.Theme.light else bws.Theme.dark) catch {};
    return .handled;
}

const Command = enum(u32) { new, open, save, export_obj, export_gltf, quit, overlays, wireframe };

const export_menu = [_]bws.MenuItem{
    .{ .label = "Wavefront (.obj)", .id = @intFromEnum(Command.export_obj) },
    .{ .label = "glTF 2.0 (.glb)", .id = @intFromEnum(Command.export_gltf) },
};
const file_menu = [_]bws.MenuItem{
    .{ .label = "New", .icon = .file_new, .shortcut = "Ctrl N", .id = @intFromEnum(Command.new) },
    .{ .label = "Open...", .icon = .file_folder, .shortcut = "Ctrl O", .id = @intFromEnum(Command.open) },
    .separator,
    .{ .label = "Save", .icon = .file_tick, .shortcut = "Ctrl S", .id = @intFromEnum(Command.save) },
    .{ .label = "Export", .icon = .@"export", .submenu = &export_menu },
    .separator,
    .{ .label = "Quit", .icon = .quit, .shortcut = "Ctrl Q", .id = @intFromEnum(Command.quit) },
};
const view_menu = [_]bws.MenuItem{
    .title("Viewport"),
    .{ .label = "Overlays", .checked = true, .id = @intFromEnum(Command.overlays) },
    .{ .label = "Wireframe", .checked = false, .id = @intFromEnum(Command.wireframe) },
    .{ .label = "Unavailable", .disabled = true },
};

fn onCommand(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    const command: Command = @enumFromInt(e.index);
    if (command == .quit) {
        siv.appQuit(demo.app) catch {};
        return .handled;
    }
    setStatus(demo, demo.window, "Menu: {s}", .{@tagName(command)});
    return .handled;
}

fn buildPopover(_: ?*anyopaque, txn: siv.Txn, content: siv.Node) void {
    _ = bws.label(txn, content, "Snapping", .{ .dim = true });
    _ = bws.enumRow(txn, content, &.{ "Increment", "Vertex", "Edge" }, .{ .label = "Snap To" });
    _ = bws.checkbox(txn, content, "Align Rotation", .{});
    _ = bws.slider(txn, content, .{ .label = "Strength", .value = 0.8 });
}

const N = bws.nodes;

var noise_in = [_]N.Socket{
    .{ .name = "Vector", .type = .vector },
    .{ .name = "Scale", .value = 5 },
    .{ .name = "Detail", .value = 2 },
};
var ramp_in = [_]N.Socket{.{ .name = "Fac", .value = 0.5 }};
var bump_in = [_]N.Socket{
    .{ .name = "Strength", .value = 1 },
    .{ .name = "Height", .value = 1 },
};
var bsdf_in = [_]N.Socket{
    .{ .name = "Base Color", .type = .color },
    .{ .name = "Metallic", .value = 0 },
    .{ .name = "Roughness", .value = 0.5 },
    .{ .name = "Normal", .type = .vector },
};
var out_in = [_]N.Socket{
    .{ .name = "Surface", .type = .shader },
    .{ .name = "Volume", .type = .shader },
};
var math_in = [_]N.Socket{
    .{ .name = "Value", .value = 0.5 },
    .{ .name = "Steps", .type = .int, .value = 4 },
};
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

fn onTab(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    const txn = siv.txnBegin(e.window) catch return .handled;
    for (demo.pages, 0..) |page, i| siv.setHidden(txn, page, i != e.index);
    siv.txnCommit(txn) catch {};
    return .handled;
}

fn onGraph(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo: *Demo = @ptrCast(@alignCast(user_data));
    const changed = N.changedOf(e);
    if (changed.links) setStatus(demo, e.window, "{d} links", .{graph.link_count});
    return .handled;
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

fn buildSidebar(txn: siv.Txn, parent: siv.Node) !void {
    const side = siv.flex(txn, parent, .{ .axis = .column, .gap = 4, .align_items = .stretch });
    siv.setLayout(txn, side, .{
        .width = .{ .unit = .px, .value = 300 },
        .padding = .{ .end = 12, .top = 8, .bottom = 12 },
    });

    const transform = bws.panel(txn, side, "Transform", .{ .icon = .orientation_global });
    const loc = bws.column(txn, transform.body, .{ .joined = true });
    inline for (.{ "Location X", "Y", "Z" }) |axis| _ = bws.number(txn, loc, .{ .label = axis, .suffix = " m" });
    const delta = bws.panel(txn, transform.body, "Delta Transform", .{ .sub = true });
    _ = bws.number(txn, delta.body, .{ .label = "Scale", .value = 1 });

    const closed = bws.panel(txn, side, "Relations", .{ .icon = .linked, .open = false });
    _ = bws.label(txn, closed.body, "Hidden while closed", .{});

    const mats = bws.panel(txn, side, "Materials", .{ .icon = .material });
    const list = bws.listBox(txn, mats.body, .{ .rows = 4, .label = "Material Slots", .selected = 1 });
    inline for (.{ "Steel", "Glass", "Rubber", "Paint", "Emission", "Plastic" }, 0..) |name, i| {
        _ = bws.listItem(txn, list.content, name, .{ .id = i, .icon = .material });
    }
    const frame = bws.box(txn, mats.body);
    _ = bws.label(txn, frame, "Surface", .{ .dim = true });
    _ = bws.slider(txn, frame, .{ .label = "Metallic", .value = 1 });

    const colour = bws.panel(txn, side, "Colour", .{ .icon = .color });
    const swatches = bws.row(txn, colour.body, .{});
    _ = bws.colorSwatch(txn, swatches, .{ .color = .{ 0.8, 0.25, 0.1, 1 }, .label = "Base Color" });
    _ = bws.colorSwatch(txn, swatches, .{ .color = .{ 0.1, 0.5, 0.9, 0.4 }, .label = "Tint", .kind = .square });
    _ = bws.colorPicker(txn, colour.body, .{ .color = .{ 0.2, 0.7, 0.4, 1 }, .alpha = false });

    const ramps = bws.panel(txn, side, "Ramp and Curve", .{ .icon = .fcurve });
    _ = bws.colorRamp(txn, ramps.body, &demo_ramp);
    _ = bws.curveMapping(txn, ramps.body, &demo_curve, .{ .height = 5 });

    const outliner = bws.panel(txn, side, "Outliner", .{ .icon = .outliner });
    const tree = bws.listBox(txn, outliner.body, .{ .rows = 7, .label = "Scene" });
    const coll = bws.treeItem(txn, tree.content, "Collection", .{ .id = 100, .icon = .outliner_collection });
    const cube = bws.treeItem(txn, coll.children, "Cube", .{ .id = 101, .icon = .outliner_ob_mesh });
    _ = bws.listItem(txn, cube.children, "Modifiers", .{ .id = 102, .icon = .modifier });
    _ = bws.listItem(txn, cube.children, "Material", .{ .id = 103, .icon = .material });
    _ = bws.listItem(txn, coll.children, "Camera", .{ .id = 104, .icon = .outliner_ob_camera });
    const lights = bws.treeItem(txn, tree.content, "Lights", .{ .id = 105, .icon = .outliner_collection, .expanded = false });
    _ = bws.listItem(txn, lights.children, "Sun", .{ .id = 106, .icon = .outliner_ob_light });
}

fn build(demo: *Demo) !void {
    const txn = try siv.txnBegin(demo.window);
    errdefer siv.txnAbort(txn);
    const root = siv.windowGetRoot(demo.window);
    siv.setVisual(txn, root, .{ .background_token = .window_bg });

    const outer = siv.flex(txn, root, .{ .axis = .column, .align_items = .stretch });
    const bar = bws.menuBar(txn, outer);
    siv.setLayout(txn, bar, .{ .padding = .{ .start = 4, .end = 4, .top = 2, .bottom = 2 } });
    siv.on(txn, bws.menuButton(txn, bar, "File", &file_menu), .select, onCommand, null, demo);
    siv.on(txn, bws.menuButton(txn, bar, "View", &view_menu), .select, onCommand, null, demo);

    const tabs = bws.tabRow(txn, outer, &.{ "Widgets", "Nodes" }, .{ .label = "Workspace" });
    siv.on(txn, tabs, .change, onTab, null, demo);
    // The widgets page scrolls when the window is shorter than it.
    demo.pages[0] = siv.scroll(txn, outer, .vertical);
    siv.setLayout(txn, demo.pages[0], .{ .grow = 1 });
    const columns = siv.flex(txn, demo.pages[0], .{ .axis = .row, .align_items = .start });
    demo.pages[1] = siv.flex(txn, outer, .{ .axis = .column, .align_items = .stretch });
    siv.setLayout(txn, demo.pages[1], .{ .grow = 1 });
    siv.setHidden(txn, demo.pages[1], true);
    demo.editor = bws.nodeEditor(txn, demo.pages[1], &graph);
    siv.setLayout(txn, demo.editor, .{ .grow = 1 });
    siv.on(txn, demo.editor, .change, onGraph, null, demo);
    const page = bws.column(txn, columns, .{ .gap = 4 });
    siv.setLayout(txn, page, .{
        .width = .{ .unit = .px, .value = 320 },
        .padding = .{ .start = 12, .end = 12, .top = 8, .bottom = 12 },
    });
    try buildSidebar(txn, columns);

    _ = bws.label(txn, page, "Theme", .{ .dim = true });
    const th = bws.enumRow(txn, page, &.{ "Dark", "Light" }, .{ .label = "Theme", .selected = @intFromBool(demo.light) });
    siv.on(txn, th, .change, onTheme, null, demo);

    _ = bws.separator(txn, page, .{});
    _ = bws.label(txn, page, "Buttons", .{ .dim = true });
    const buttons = bws.row(txn, page, .{});
    inline for (.{ "Render", "Bake" }) |name| {
        const b = bws.button(txn, buttons, name, .{});
        siv.on(txn, b, .activate, onButton, null, demo);
    }
    _ = bws.button(txn, buttons, "Disabled", .{ .disabled = true });

    const joined = bws.row(txn, page, .{ .joined = true });
    inline for (.{ .{ "Add", bws.Icon.add }, .{ "Remove", bws.Icon.remove }, .{ "Copy", bws.Icon.copydown } }) |item| {
        const b = bws.button(txn, joined, item[0], .{ .icon = item[1] });
        siv.on(txn, b, .activate, onButton, null, demo);
    }

    _ = bws.separator(txn, page, .{ .line = true });
    _ = bws.label(txn, page, "Toggles", .{ .dim = true });
    const toggles = bws.column(txn, page, .{ .joined = true });
    inline for (.{ "Snap", "Proportional Editing", "Auto Merge" }, 0..) |name, i| {
        const t = bws.toggle(txn, toggles, name, .{ .value = i == 0 });
        siv.on(txn, t, .change, onChange, null, demo);
    }
    inline for (.{ "Show Overlays", "Backface Culling" }, 0..) |name, i| {
        const c = bws.checkbox(txn, page, name, .{ .value = i == 0 });
        siv.on(txn, c, .change, onChange, null, demo);
    }
    _ = bws.checkbox(txn, page, "Mixed", .{ .indeterminate = true });
    _ = bws.checkbox(txn, page, "Disabled", .{ .value = true, .disabled = true });

    _ = bws.separator(txn, page, .{});
    _ = bws.label(txn, page, "Viewport Shading", .{ .dim = true });
    const shading = bws.enumRow(txn, page, bws.enumNames(Shading), .{ .label = "Viewport Shading", .selected = 1 });
    siv.on(txn, shading, .change, onChange, null, demo);

    _ = bws.separator(txn, page, .{});
    _ = bws.label(txn, page, "Numbers", .{ .dim = true });
    const loc = bws.column(txn, page, .{ .joined = true });
    inline for (.{ "X", "Y", "Z" }, .{ 0.0, 1.5, -2.25 }) |axis, v| {
        const n = bws.number(txn, loc, .{ .label = axis, .value = v, .suffix = " m", .default = 0 });
        siv.on(txn, n, .change, onChange, null, demo);
    }
    const samples = bws.number(txn, page, .{ .label = "Samples", .value = 64, .integer = true, .min = 1, .max = 4096 });
    siv.on(txn, samples, .change, onChange, null, demo);
    const rough = bws.slider(txn, page, .{ .label = "Roughness", .value = 0.5 });
    siv.on(txn, rough, .change, onChange, null, demo);
    _ = bws.slider(txn, page, .{ .label = "Subdivisions", .value = 2, .integer = true, .min = 0, .max = 6 });
    _ = bws.number(txn, page, .{ .label = "Disabled", .value = 1, .disabled = true });

    _ = bws.separator(txn, page, .{});
    _ = bws.label(txn, page, "Menus", .{ .dim = true });
    const menus = bws.row(txn, page, .{});
    const engine = bws.dropdown(txn, menus, &.{ "Eevee", "Workbench", "Cycles" }, .{ .label = "Render Engine", .selected = 2 });
    siv.on(txn, engine, .change, onChange, null, demo);
    _ = bws.popover(txn, menus, "Snapping", .{ .icon = .snap_on, .build = buildPopover });

    _ = bws.separator(txn, page, .{});
    _ = bws.label(txn, page, "Text", .{ .dim = true });
    _ = bws.textField(txn, page, .{ .label = "Name", .text = "Cube" });
    _ = bws.searchField(txn, page, .{});
    _ = bws.textField(txn, page, .{ .label = "Notes", .placeholder = "Notes", .lines = 3 });

    _ = bws.separator(txn, page, .{});
    demo.progress = bws.progress(txn, page, .{ .fraction = 0.35, .text = "35%", .label = "Render" });

    _ = bws.separator(txn, page, .{});
    demo.status = siv.text(txn, page, "Ready");
    siv.setTextStyle(txn, demo.status, .{ .family = bws.metrics.font_family, .font_size = bws.metrics.font_size, .color_token = .muted_fg });
    try siv.txnCommit(txn);
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const shot_dir: ?[]const u8 = if (args.len >= 3 and std.mem.eql(u8, args[1], "--screenshot")) args[2] else null;

    const app = try siv.appCreate(if (shot_dir != null) .{
        .backend = .headless,
        .flags = .{ .no_system_fonts = true, .no_system_icons = true, .reduced_motion = true },
    } else .{ .name = "bw-siv demo", .app_id = "org.bw.siv.demo" });
    defer siv.appDestroy(app);
    try bws.init(app, .{ .icon_dir = build_options.icon_dir });
    try siv.appSetDefaultFont(app, bws.metrics.font_family);

    var demo: Demo = .{ .app = app, .window = undefined };
    demo.window = try siv.windowCreate(app, .{ .title = "bw-siv: Blender widgets for siv", .width = 660, .height = 760 });
    try build(&demo);

    if (shot_dir) |dir| return screenshots(init.io, init.gpa, &demo, dir);
    try siv.appRun(app);
}

fn capture(io: std.Io, gpa: std.mem.Allocator, demo: *Demo, dir: std.Io.Dir, name: []const u8) !void {
    return captureWindow(io, gpa, demo, demo.window, dir, name);
}

fn captureWindow(io: std.Io, gpa: std.mem.Allocator, demo: *Demo, window: siv.Window, dir: std.Io.Dir, name: []const u8) !void {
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
    try siv.testResize(demo.window, 644, 1180);
    try capture(io, gpa, demo, dir, "basics-dark.png");
    // A short window scrolls the page instead of squeezing the widgets.
    try siv.testResize(demo.window, 644, 420);
    try capture(io, gpa, demo, dir, "short-dark.png");
    try siv.testResize(demo.window, 644, 1180);
    // Open the File menu and its Export submenu, and capture the popups.
    try siv.testClick(demo.window, 20, 12, .primary);
    _ = try siv.testSettle(demo.app, 5000);
    const menu = siv.testGetPopup(demo.app);
    if (menu != .null) {
        try siv.testPointerMove(menu, 40, 4 + 20 * 3 + 12 + 10);
        _ = try siv.testSettle(demo.app, 5000);
        try captureWindow(io, gpa, demo, menu, dir, "menu-dark.png");
        const sub = siv.testGetPopup(demo.app);
        if (sub != menu) try captureWindow(io, gpa, demo, sub, dir, "submenu-dark.png");
        try siv.testKey(sub, .escape, .{}, "");
        try siv.testKey(menu, .escape, .{}, "");
        _ = try siv.testSettle(demo.app, 5000);
    }
    try bws.setTheme(demo.app, bws.Theme.light);
    try capture(io, gpa, demo, dir, "basics-light.png");
    try bws.setTheme(demo.app, bws.Theme.dark);

    // The Nodes tab.
    try siv.testClick(demo.window, 120, 38, .primary);
    try capture(io, gpa, demo, dir, "nodes-dark.png");
}
