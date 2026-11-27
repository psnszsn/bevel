//! The demo's pages: BUI's component demo (examples/components_demo.py),
//! laid out like Blender's properties editor, then a file browser and the
//! icons.
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");

const N = bevel.nodes;

pub const Page = enum { object, modifiers, material, outliner, preferences, nodes, files, icons };

pub const tabs = [_]bevel.SideTab{
    .{ .icon = .object_data, .label = "Object" },
    .{ .icon = .modifier, .label = "Modifiers" },
    .{ .icon = .material, .label = "Material" },
    .{ .icon = .outliner, .label = "Outliner" },
    .{ .icon = .preferences, .label = "Preferences" },
    .{ .icon = .geometry_nodes, .label = "Nodes" },
    .{ .icon = .file_folder, .label = "Files" },
    .{ .icon = .image_data, .label = "Icons" },
};

pub const Demo = struct {
    app: siv.App,
    window: siv.Window = .null,
    gpa: std.mem.Allocator,
    status: siv.Node = .null,
    pages: [tabs.len]siv.Node = @splat(.null),
    files: bevel.FileBrowser = undefined,
    home: []const u8 = "/",
    theme_switch: siv.Node = .null,
    side_tabs: siv.Node = .null,
    pie_owner: siv.Node = .null,
    /// Where the pointer last was, for the pie menu.
    pointer: [2]f32 = .{ 260, 400 },
    tree: siv.Node = .null,
    ui_list: siv.Node = .null,
    ui_list_len: u32 = 0,

    pub fn setStatus(demo: *Demo, comptime fmt: []const u8, args: anytype) void {
        var buf: [256]u8 = undefined;
        const text = std.fmt.bufPrint(&buf, fmt, args) catch return;
        const txn = siv.txnBegin(demo.window) catch return;
        siv.widgetSetLabel(txn, demo.status, text);
        siv.txnCommit(txn) catch {};
    }
};

fn demoOf(user_data: ?*anyopaque) *Demo {
    return @ptrCast(@alignCast(user_data));
}

/// Shows the node's name in the status line: "Pressed Save".
fn onButton(user_data: ?*anyopaque, node: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    var buf: [64]u8 = undefined;
    const n = siv.nodeGetLabel(node, &buf) catch 0;
    demoOf(user_data).setStatus("{s}", .{buf[0..@min(n, buf.len)]});
    return .handled;
}

fn onValue(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    var buf: [64]u8 = undefined;
    const n = siv.nodeGetLabel(e.target, &buf) catch 0;
    demoOf(user_data).setStatus("{s}: {d:.3}", .{ if (n > 0) buf[0..@min(n, buf.len)] else "Value", e.value });
    return .handled;
}

/// A properties-editor page: a padded column of panels, as wide as the
/// window (`page` in components_demo.py).
fn page(txn: siv.Txn, parent: siv.Node) siv.Node {
    const col = bevel.column(txn, parent, .{ .gap = 2 });
    siv.setLayout(txn, col, .{ .padding = .{ .start = 8, .end = 8, .top = 8, .bottom = 8 } });
    return col;
}

/// A Blender property row: the label right-aligned in the first 0.4, the
/// value in the rest (`prop`).  Returns the row to put the value in; add a
/// `bevel.decorator` after it for the keyframe dot.
fn prop(txn: siv.Txn, parent: siv.Node, label: []const u8) siv.Node {
    const s = bevel.split(txn, parent, .{ .factor = 0.4 });
    _ = bevel.label(txn, s, .{ .label = label, .alignment = .right });
    return bevel.row(txn, s, .{});
}

/// The keyframe dot at the end of a property row.
fn decorate(txn: siv.Txn, row: siv.Node) void {
    _ = bevel.decorator(txn, row, .{});
}

fn content(node: siv.Node) siv.Node {
    return siv.widgetGetPart(node, .content, 0);
}

// ---------------------------------------------------------------------------
// Object

const modes = [_][]const u8{ "Object Mode", "Edit Mode", "Sculpt Mode", "Vertex Paint", "Weight Paint", "Texture Paint" };
const mode_icons = [_]bevel.Icon{ .object_datamode, .editmode_hlt, .sculptmode_hlt, .brush_data, .brush_data, .texture };

fn objectPage(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    const col = page(txn, parent);
    _ = bevel.idSelector(txn, col, .{ .items = &.{ "Cube", "Camera", "Light", "Suzanne" }, .icon = .object_data, .label = "Object" });

    const transform = bevel.panel(txn, col, .{ .label = "Transform", .icon = .object_data });
    const t = content(transform);
    siv.on(txn, bevel.vectorField(txn, t, .{ .label = "Location", .value = &.{ 0, 1.25, 0 }, .suffix = " m" }), .change, onValue, null, demo);
    siv.on(txn, bevel.vectorField(txn, t, .{ .label = "Rotation", .value = &.{ 0, 0, 90 }, .suffix = "°", .step = 5 }), .change, onValue, null, demo);
    var r = prop(txn, t, "Scale");
    _ = bevel.slider(txn, r, .{ .value = 1, .min = 0, .max = 4, .step = 0.1 });
    decorate(txn, r);
    r = prop(txn, t, "Mode");
    _ = bevel.dropdown(txn, r, .{ .options = &modes, .icons = &mode_icons, .label = "Mode" });
    decorate(txn, r);

    const visibility = bevel.panel(txn, col, .{ .label = "Visibility" });
    const v = content(visibility);
    const restrict = bevel.row(txn, v, .{ .joined = true });
    inline for (.{ .{ "Selectable", bevel.Icon.restrict_select_off }, .{ "Show in Viewports", bevel.Icon.hide_off }, .{ "Show in Renders", bevel.Icon.restrict_render_off } }) |item| {
        _ = bevel.toggle(txn, restrict, .{ .label = item[0], .icon = item[1], .value = true, .icon_only = true });
    }
    const g = bevel.grid(txn, v, .{ .columns = 2 });
    inline for (.{ .{ "Camera", true }, .{ "Diffuse", true }, .{ "Glossy", true }, .{ "Transmission", true }, .{ "Volume Scatter", false }, .{ "Shadow", true } }) |item| {
        _ = bevel.checkbox(txn, g, .{ .label = item[0], .value = item[1] });
    }
    const mask = bevel.panel(txn, v, .{ .label = "Mask", .sub = true });
    _ = bevel.checkbox(txn, content(mask), .{ .label = "Shadow Catcher" });
    _ = bevel.checkbox(txn, content(mask), .{ .label = "Holdout" });
    const blur = bevel.panel(txn, v, .{ .label = "Motion Blur", .sub = true });
    _ = bevel.checkbox(txn, siv.widgetGetPart(blur, .start, 0), .{ .label = "Use Motion Blur", .value = true, .icon_only = true });
    r = prop(txn, content(blur), "Steps");
    _ = bevel.number(txn, r, .{ .value = 1, .integer = true, .min = 1, .max = 7 });
    decorate(txn, r);

    const display = bevel.panel(txn, col, .{ .label = "Viewport Display", .open = false });
    const d = content(display);
    r = prop(txn, d, "Display As");
    _ = bevel.enumRow(txn, r, .{ .options = &.{ "Bounds", "Wire", "Solid", "Textured" }, .icons = &.{ .mesh_cube, .shading_rendered, .material, .texture }, .icon_only = true, .selected = 3, .label = "Display As" });
    decorate(txn, r);
    r = prop(txn, d, "Color");
    _ = bevel.colorSwatch(txn, r, .{ .color = .{ 0.28, 0.45, 0.70, 1 }, .label = "Viewport Display Color" });
    decorate(txn, r);
    r = prop(txn, d, "Shading");
    _ = bevel.enumRow(txn, r, .{ .options = &.{ "Flat", "Smooth", "Auto" }, .selected = 1, .label = "Shading" });
    decorate(txn, r);
    const axes = bevel.row(txn, d, .{ .joined = true });
    inline for (.{ "X", "Y", "Z" }, 0..) |axis, i| _ = bevel.toggle(txn, axes, .{ .label = axis, .value = i == 1 });
}

// ---------------------------------------------------------------------------
// Modifiers

var demo_ramp: bevel.ColorRamp = blk: {
    var ramp: bevel.ColorRamp = .default;
    ramp.pos[0] = 0;
    ramp.col[0] = .{ 0.05, 0.05, 0.2, 1 };
    ramp.pos[1] = 0.45;
    ramp.col[1] = .{ 0.9, 0.3, 0.1, 1 };
    ramp.pos[2] = 1;
    ramp.col[2] = .{ 1, 0.95, 0.6, 1 };
    ramp.len = 3;
    ramp.interpolation = .ease;
    break :blk ramp;
};

/// The C, R, G and B channels' curves.
var demo_curves: [4]bevel.Curve = blk: {
    var c: bevel.Curve = .default;
    c.pts[0] = .{ 0, 0 };
    c.pts[1] = .{ 0.3, 0.18 };
    c.pts[2] = .{ 0.7, 0.85 };
    c.pts[3] = .{ 1, 1 };
    c.len = 4;
    break :blk .{ c, .default, .default, .default };
};
var curve_node: siv.Node = .null;

fn onChannel(_: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const txn = siv.txnBegin(e.window) catch return .handled;
    bevel.setCurve(txn, curve_node, &demo_curves[@min(e.index, 3)]);
    siv.txnCommit(txn) catch {};
    return .handled;
}

fn modifiersPage(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    const col = page(txn, parent);
    const top = bevel.row(txn, col, .{});
    siv.on(txn, bevel.button(txn, top, .{ .label = "Add Modifier", .icon = .add }), .activate, onButton, null, demo);
    const options = bevel.button(txn, top, .{ .label = "Modifier Options", .icon = .preferences, .icon_only = true, .emboss = false });
    bevel.setWeight(txn, options, 0);

    const subdiv = bevel.panel(txn, col, .{ .label = "Subdivision", .icon = .modifier });
    const s = content(subdiv);
    _ = bevel.enumRow(txn, s, .{ .options = &.{ "Catmull-Clark", "Simple" }, .label = "Subdivision Type" });
    var r = prop(txn, s, "Levels Viewport");
    _ = bevel.number(txn, r, .{ .value = 1, .integer = true, .min = 0, .max = 6 });
    decorate(txn, r);
    r = prop(txn, s, "Render");
    _ = bevel.number(txn, r, .{ .value = 2, .integer = true, .min = 0, .max = 6 });
    decorate(txn, r);
    _ = bevel.checkbox(txn, s, .{ .label = "Optimal Display", .value = true });

    const ramp = bevel.panel(txn, col, .{ .label = "Color Ramp", .icon = .texture });
    _ = bevel.colorRamp(txn, content(ramp), .{ .ramp = &demo_ramp });

    const curves = bevel.panel(txn, col, .{ .label = "RGB Curves", .icon = .curve_data });
    siv.on(txn, bevel.enumRow(txn, content(curves), .{ .options = &.{ "C", "R", "G", "B" }, .label = "Channel" }), .change, onChannel, null, null);
    curve_node = bevel.curveMapping(txn, content(curves), .{ .curve = &demo_curves[0], .height = 8 });
}

// ---------------------------------------------------------------------------
// Material

const histogram_bins = blk: {
    @setEvalBranchQuota(20000);
    var bins: [48 * 3]f32 = undefined;
    for (0..48) |i| {
        const x = @as(f32, @floatFromInt(i)) / 47.0;
        bins[i * 3 + 0] = 0.25 + 0.7 * x * (1 - x) * 4 * @abs(@sin(x * 7)) * 0.5;
        bins[i * 3 + 1] = 0.2 + 0.6 * (1 - @abs(x - 0.45) * 2) * (1 - @abs(x - 0.45) * 2);
        bins[i * 3 + 2] = 0.15 + 0.5 * x * x;
    }
    break :blk bins;
};

fn materialPage(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    _ = demo;
    const col = page(txn, parent);
    _ = bevel.idSelector(txn, col, .{ .items = &.{ "Material", "Metal", "Glass" }, .icon = .material, .label = "Material" });

    const preview = bevel.panel(txn, col, .{ .label = "Preview" });
    _ = bevel.gridView(txn, content(preview), .{ .tile = 3.6, .rows = 2, .label = "Material Previews", .tiles = &.{
        .{ .label = "Metal", .color = .{ 0.7, 0.72, 0.75, 1 } },
        .{ .label = "Gold", .color = .{ 0.95, 0.75, 0.3, 1 } },
        .{ .label = "Glass", .color = .{ 0.6, 0.85, 0.95, 1 } },
        .{ .label = "Rubber", .color = .{ 0.15, 0.15, 0.15, 1 } },
        .{ .label = "Emission", .color = .{ 1, 0.5, 0.2, 1 } },
        .{ .label = "Wood", .color = .{ 0.5, 0.3, 0.15, 1 } },
        .{ .label = "World", .icon = .world },
        .{ .label = "Node", .icon = .node },
    } });

    const surface = bevel.panel(txn, col, .{ .label = "Surface", .icon = .material });
    const s = content(surface);
    var r = prop(txn, s, "Base Color");
    _ = bevel.colorSwatch(txn, r, .{ .color = .{ 0.8, 0.2, 0.15, 1 }, .label = "Base Color" });
    decorate(txn, r);
    r = prop(txn, s, "Emission");
    _ = bevel.colorSwatch(txn, r, .{ .color = .{ 1, 0.6, 0.2, 0.5 }, .kind = .square, .label = "Emission" });
    decorate(txn, r);
    r = prop(txn, s, "Metallic");
    _ = bevel.slider(txn, r, .{ .value = 0, .step = 0.05 });
    decorate(txn, r);
    r = prop(txn, s, "Roughness");
    _ = bevel.slider(txn, r, .{ .value = 0.5, .step = 0.05 });
    decorate(txn, r);
    r = prop(txn, s, "IOR");
    _ = bevel.number(txn, r, .{ .value = 1.45, .min = 1, .max = 4, .step = 0.01 });
    decorate(txn, r);

    const normal = bevel.panel(txn, col, .{ .label = "Normal" });
    const n = siv.flex(txn, content(normal), .{ .axis = .row, .gap = 8, .align_items = .center });
    _ = bevel.normalBall(txn, n, .{ .direction = .{ 0.3, 0.5, 0.8 } });
    const words = bevel.column(txn, n, .{});
    siv.setLayout(txn, words, .{ .grow = 1 });
    _ = bevel.label(txn, words, .{ .label = "Drag the ball to aim" });
    _ = bevel.label(txn, words, .{ .label = "the light direction." });

    const hist = bevel.panel(txn, col, .{ .label = "Histogram" });
    _ = bevel.histogram(txn, content(hist), .{ .bins = &histogram_bins, .channels = 3 });
}

// ---------------------------------------------------------------------------
// Outliner

const Row = struct { label: []const u8, node: siv.Node = .null };
var tree_rows: [16]Row = undefined;
var tree_row_count: usize = 0;

fn treeRow(txn: siv.Txn, parent: siv.Node, label: []const u8, icon: bevel.Icon, tree: bool, expanded: bool) siv.Node {
    const opts: bevel.ItemOptions = .{ .label = label, .icon = icon, .id = @intCast(tree_row_count), .expanded = expanded };
    const node = if (tree) bevel.treeItem(txn, parent, opts) else bevel.listItem(txn, parent, opts);
    tree_rows[tree_row_count] = .{ .label = label, .node = node };
    tree_row_count += 1;
    return node;
}

fn onTreeSelect(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    if (e.index < tree_row_count) demoOf(user_data).setStatus("Selected {s}", .{tree_rows[e.index].label});
    return .handled;
}

fn onTreeToggle(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const names = [_][]const u8{ "Hide", "Disable Selection", "Disable in Renders" };
    demoOf(user_data).setStatus("{s}: {s}", .{ names[@min(e.index, 2)], if (e.value != 0) "on" else "off" });
    return .handled;
}

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len > haystack.len) return false;
    for (0..haystack.len - needle.len + 1) |i| {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

/// Shows the rows whose names have the text in them.
fn onFilter(_: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const text = bevel.widget.eventText(e);
    const txn = siv.txnBegin(e.window) catch return .handled;
    for (tree_rows[0..tree_row_count]) |row| {
        siv.setHidden(txn, row.node, text.len > 0 and !containsIgnoreCase(row.label, text));
    }
    siv.txnCommit(txn) catch {};
    return .handled;
}

fn onListAdd(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo = demoOf(user_data);
    var buf: [32]u8 = undefined;
    const name = std.fmt.bufPrint(&buf, "Object.{d:0>3}", .{demo.ui_list_len}) catch return .handled;
    const txn = siv.txnBegin(e.window) catch return .handled;
    _ = bevel.listItem(txn, content(demo.ui_list), .{ .label = name, .icon = .object_data, .id = demo.ui_list_len });
    siv.txnCommit(txn) catch return .handled;
    demo.ui_list_len += 1;
    return .handled;
}

fn onListRemove(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const demo = demoOf(user_data);
    const last = siv.nodeGetRelated(content(demo.ui_list), .last_child);
    if (last == .null) return .handled;
    const txn = siv.txnBegin(e.window) catch return .handled;
    siv.remove(txn, last);
    siv.txnCommit(txn) catch return .handled;
    demo.ui_list_len -|= 1;
    return .handled;
}

fn outlinerPage(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    const col = page(txn, parent);
    siv.on(txn, bevel.searchField(txn, col, .{ .label = "Filter" }), .change, onFilter, null, null);

    tree_row_count = 0;
    demo.tree = bevel.listBox(txn, col, .{ .rows = 9, .label = "Outliner", .columns = &.{ .hide, .select, .render } });
    const scene = treeRow(txn, content(demo.tree), "Scene Collection", .scene_data, true, true);
    _ = treeRow(txn, content(scene), "Camera", .camera_data, false, true);
    _ = treeRow(txn, content(scene), "Light", .light, false, true);
    const props = treeRow(txn, content(scene), "Props", .outliner_collection, true, true);
    inline for (.{ .{ "Cube", "Cube Mesh" }, .{ "Suzanne", "Suzanne Mesh" }, .{ "Plane", "Plane Mesh" } }) |names| {
        const object = treeRow(txn, content(props), names[0], .object_data, true, false);
        _ = treeRow(txn, content(object), names[1], .mesh_data, false, true);
        _ = treeRow(txn, content(object), "Material", .material, false, true);
    }
    siv.on(txn, demo.tree, .select, onTreeSelect, null, demo);
    siv.on(txn, demo.tree, .change, onTreeToggle, null, demo);

    const ui = bevel.panel(txn, col, .{ .label = "UI List" });
    demo.ui_list = bevel.listBox(txn, content(ui), .{ .rows = 5, .label = "Objects" });
    const names = [_][]const u8{ "Cube", "Camera", "Light", "Suzanne", "Plane", "Cylinder", "Empty", "Torus" };
    for (names, 0..) |name, i| _ = bevel.listItem(txn, content(demo.ui_list), .{ .label = name, .icon = .object_data, .id = @intCast(i) });
    demo.ui_list_len = names.len;
    const buttons = bevel.row(txn, content(ui), .{});
    const add = bevel.button(txn, buttons, .{ .label = "Add", .icon = .add, .icon_only = true });
    const remove = bevel.button(txn, buttons, .{ .label = "Remove", .icon = .remove, .icon_only = true });
    bevel.setWeight(txn, add, 0);
    bevel.setWeight(txn, remove, 0);
    siv.on(txn, add, .activate, onListAdd, null, demo);
    siv.on(txn, remove, .activate, onListRemove, null, demo);
}

// ---------------------------------------------------------------------------
// Preferences

const addon_names = blk: {
    var out: [24][]const u8 = undefined;
    for (&out, 0..) |*name, i| name.* = std.fmt.comptimePrint("Add-on {d:0>2}", .{i});
    break :blk out;
};

fn buildViewportOptions(_: ?*anyopaque, txn: siv.Txn, popover: siv.Node) void {
    _ = bevel.checkbox(txn, popover, .{ .label = "Show Gizmos", .value = true });
    _ = bevel.checkbox(txn, popover, .{ .label = "Show Overlays", .value = true });
    _ = bevel.slider(txn, popover, .{ .label = "Opacity", .value = 0.8 });
}

pub fn onTheme(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    setTheme(demoOf(user_data), e.index == 1);
    return .handled;
}

fn preferencesPage(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    const col = page(txn, parent);
    const input = bevel.panel(txn, col, .{ .label = "Input", .icon = .preferences });
    const i = content(input);
    _ = bevel.hotkey(txn, prop(txn, i, "Search"), .{ .hotkey = .{ .key = .f3 }, .label = "Search" });
    _ = bevel.hotkey(txn, prop(txn, i, "Render"), .{ .hotkey = .{ .key = .f12 }, .label = "Render" });
    _ = bevel.enumRow(txn, prop(txn, i, "Emulate"), .{ .options = &.{ "Off", "3 Button", "Numpad" }, .axis = .column, .label = "Emulate" });

    const paths = bevel.panel(txn, col, .{ .label = "File Paths" });
    const p = content(paths);
    _ = bevel.pathField(txn, prop(txn, p, "Fonts"), .{ .label = "Fonts", .text = "//fonts/" });
    _ = bevel.pathField(txn, prop(txn, p, "Textures"), .{ .label = "Textures", .text = "//textures/" });
    _ = bevel.textField(txn, prop(txn, p, "Temp"), .{ .label = "Temp", .placeholder = "Temporary directory" });

    const addons = bevel.panel(txn, col, .{ .label = "Add-ons" });
    _ = bevel.searchField(txn, content(addons), .{ .label = "Search Add-ons" });
    // Five rows, then it scrolls (`ScrollView(..., rows=5)`).
    const scroll = siv.scroll(txn, content(addons), .vertical);
    siv.setLayout(txn, scroll, .{ .height = .{ .unit = .px, .value = 5 * (bevel.metrics.unit + 1) } });
    const many = bevel.column(txn, scroll, .{});
    for (addon_names, 0..) |name, k| _ = bevel.checkbox(txn, many, .{ .label = name, .value = k % 3 == 0 });

    const interface = bevel.panel(txn, col, .{ .label = "Interface" });
    const f = content(interface);
    _ = bevel.popover(txn, f, .{ .label = "Viewport Options", .icon = .preferences, .build = buildViewportOptions });
    const tabs_node = bevel.tabRow(txn, f, .{ .labels = &.{ "Resolution", "Text" }, .pages = true, .label = "Interface" });
    _ = bevel.slider(txn, prop(txn, bevel.box(txn, siv.widgetGetPart(tabs_node, .panel, 0)), "Scale"), .{ .value = 1, .min = 0.5, .max = 2 });
    _ = bevel.dropdown(txn, prop(txn, bevel.box(txn, siv.widgetGetPart(tabs_node, .panel, 1)), "Hinting"), .{ .options = &.{ "Auto", "None", "Slight", "Full" }, .label = "Hinting" });
    const save = bevel.row(txn, f, .{});
    siv.on(txn, bevel.button(txn, save, .{ .label = "Save Preferences", .icon = .file }), .activate, onSaved, null, demo);
    _ = bevel.button(txn, save, .{ .label = "Disabled", .disabled = true });
}

fn onSaved(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("Preferences saved", .{});
    return .handled;
}

/// Switches the theme, and keeps the theme switch in step with it.
pub fn setTheme(demo: *Demo, light: bool) void {
    bevel.setTheme(demo.app, if (light) bevel.Theme.light else bevel.Theme.dark) catch return;
    const txn = siv.txnBegin(demo.window) catch return;
    siv.widgetSetValue(txn, demo.theme_switch, @floatFromInt(@intFromBool(light)));
    siv.txnCommit(txn) catch {};
}

// ---------------------------------------------------------------------------
// Nodes

// Blender's node header colours: group, texture, converter, geometry.
const NodeColor = @FieldType(N.Node, "color");
const group_color: NodeColor = .{ .r = 0x3b, .g = 0x59, .b = 0x59 };
const texture_color: NodeColor = .{ .r = 0x79, .g = 0x46, .b = 0x1d };
const converter_color: NodeColor = .{ .r = 0x24, .g = 0x62, .b = 0x83 };
const geometry_color: NodeColor = .{ .r = 0x1d, .g = 0x72, .b = 0x5e };

var noise_in = [_]N.Socket{ .{ .name = "Scale", .value = 5 }, .{ .name = "Detail", .value = 2 }, .{ .name = "Roughness", .value = 0.5 } };
var combine_in = [_]N.Socket{ .{ .name = "X", .value = 0 }, .{ .name = "Y", .value = 0 }, .{ .name = "Z", .value = 0 } };
var setpos_in = [_]N.Socket{ .{ .name = "Geometry", .type = .geometry }, .{ .name = "Offset", .type = .vector } };
var out_in = [_]N.Socket{.{ .name = "Geometry", .type = .geometry }};
// BUI's locations, y up, moved into view with y down.
var graph_nodes = [_]N.Node{
    .{ .label = "Group Input", .x = 0, .y = 200, .color = group_color, .outputs = &.{.{ .name = "Geometry", .type = .geometry }} },
    .{ .label = "Noise Texture", .x = 0, .y = 30, .color = texture_color, .inputs = &noise_in, .outputs = &.{ .{ .name = "Fac" }, .{ .name = "Color", .type = .color } } },
    .{ .label = "Combine XYZ", .x = 150, .y = 10, .color = converter_color, .inputs = &combine_in, .outputs = &.{.{ .name = "Vector", .type = .vector }} },
    .{ .label = "Set Position", .x = 280, .y = 200, .color = geometry_color, .inputs = &setpos_in, .outputs = &.{.{ .name = "Geometry", .type = .geometry }} },
    .{ .label = "Group Output", .x = 430, .y = 200, .color = group_color, .inputs = &out_in },
};
var graph_links: [32]N.Link = blk: {
    var links: [32]N.Link = undefined;
    links[0] = .{ .from = 0, .out = 0, .to = 3, .in = 0 };
    links[1] = .{ .from = 1, .out = 0, .to = 2, .in = 2 };
    links[2] = .{ .from = 2, .out = 0, .to = 3, .in = 1 };
    links[3] = .{ .from = 3, .out = 0, .to = 4, .in = 0 };
    break :blk links;
};
var graph: N.Graph = .{ .nodes = &graph_nodes, .links = &graph_links, .link_count = 4, .active = 3 };

fn onGraph(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const changed = N.changedOf(e);
    if (changed.links) demoOf(user_data).setStatus("{d} links", .{graph.link_count});
    return .handled;
}

fn onEditorMenu(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const names = [_][]const u8{ "Frame All", "All", "Math", "Mix" };
    demoOf(user_data).setStatus("Editor: {s}", .{names[@min(e.index, names.len - 1)]});
    return .handled;
}

const view_items = [_]bevel.MenuItem{.{ .label = "Frame All", .id = 0 }};
const select_items = [_]bevel.MenuItem{.{ .label = "All", .id = 1 }};
const add_items = [_]bevel.MenuItem{ .{ .label = "Math", .id = 2 }, .{ .label = "Mix", .id = 3 } };

/// A Geometry Node Editor area (`nodes_page`).
fn nodesPage(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    const header = bevel.areaHeader(txn, parent);
    _ = bevel.label(txn, header, .{ .label = "Geometry Node Editor", .icon = .geometry_nodes });
    const bar = bevel.menuBar(txn, header);
    inline for (.{ .{ "View", &view_items }, .{ "Select", &select_items }, .{ "Add", &add_items } }) |m| {
        siv.on(txn, bevel.menuButton(txn, bar, .{ .label = m[0], .items = m[1] }), .select, onEditorMenu, null, demo);
    }
    const editor = bevel.nodeEditor(txn, parent, .{ .graph = &graph });
    siv.setLayout(txn, editor, .{ .grow = 1 });
    siv.on(txn, editor, .change, onGraph, null, demo);
}

// ---------------------------------------------------------------------------
// Files and icons, beyond BUI's demo

fn onFileChosen(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    const demo = demoOf(user_data);
    demo.setStatus("Open {s}", .{demo.files.chosen()});
    return .handled;
}

fn onFileCancel(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("Cancelled", .{});
    return .handled;
}

var bookmarks: [3]bevel.Bookmark = undefined;

fn filesPage(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    bookmarks = .{
        .{ .label = "Home", .path = demo.home, .icon = .home },
        .{ .label = "Root", .path = "/", .icon = .disk_drive },
        .{ .label = "Temporary", .path = "/tmp" },
    };
    const col = page(txn, parent);
    const browser = bevel.fileBrowser(txn, col, .{ .browser = &demo.files, .bookmarks = &bookmarks, .rows = 24 });
    siv.on(txn, browser, .select, onFileChosen, null, demo);
    siv.on(txn, browser, .close, onFileCancel, null, demo);
}

const icon_cell: f32 = 28;

fn iconsMeasure(_: ?*anyopaque, _: siv.Node, c: *const siv.Constraints) callconv(.c) siv.Size {
    const width = if (std.math.isInf(c.max_width)) 480 else c.max_width;
    const per_row = @max(1, @floor(width / icon_cell));
    const count: f32 = @floatFromInt(std.enums.values(bevel.Icon).len);
    return .{ .width = width, .height = @ceil(count / per_row) * icon_cell };
}

fn iconsDraw(_: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, _: f32) callconv(.c) void {
    const ctx: bevel.draw.Ctx = .{ .d = d };
    const per_row: usize = @intFromFloat(@max(1, @floor(w / icon_cell)));
    const color = bevel.theme().text;
    for (std.enums.values(bevel.Icon), 0..) |icon, i| {
        const x = @as(f32, @floatFromInt(i % per_row)) * icon_cell;
        const y = @as(f32, @floatFromInt(i / per_row)) * icon_cell;
        ctx.icon(icon, .{ .x = x, .y = y, .w = icon_cell, .h = icon_cell }, color);
    }
}

fn iconsPage(txn: siv.Txn, parent: siv.Node) void {
    const col = page(txn, parent);
    const canvas = siv.canvas(txn, col, .{ .draw = iconsDraw, .measure = iconsMeasure });
    siv.setSemantics(txn, canvas, .{ .role = .image, .label = "Blender's icons" });
}

// ---------------------------------------------------------------------------
// The window's menus and the pie

pub const Command = enum(u32) { open, quit, preferences };

pub const file_menu = [_]bevel.MenuItem{
    .{ .label = "Open...", .icon = .file_folder, .shortcut = "Ctrl O", .id = @backingInt(Command.open) },
    .separator,
    .{ .label = "Quit", .shortcut = "Ctrl Q", .id = @backingInt(Command.quit) },
};
pub const edit_menu = [_]bevel.MenuItem{
    .{ .label = "Preferences...", .icon = .preferences, .id = @backingInt(Command.preferences) },
};

pub fn run(demo: *Demo, command: Command) void {
    switch (command) {
        .open => goTo(demo, .files),
        .preferences => goTo(demo, .preferences),
        .quit => siv.appQuit(demo.app) catch {},
    }
}

pub fn onCommand(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    run(demoOf(user_data), @fromBackingInt(@intCast(e.index)));
    return .handled;
}

/// Shows a page and selects its side tab.
pub fn goTo(demo: *Demo, p: Page) void {
    const txn = siv.txnBegin(demo.window) catch return;
    siv.widgetSetValue(txn, demo.side_tabs, @floatFromInt(@backingInt(p)));
    show(demo, txn, @backingInt(p));
    siv.txnCommit(txn) catch {};
}

pub const pie_items = [_]bevel.PieItem{
    .{ .label = "Object Mode", .icon = .object_datamode },
    .{ .label = "Edit Mode", .icon = .editmode_hlt },
    .{ .label = "Sculpt Mode", .icon = .sculptmode_hlt },
    .{ .label = "Vertex Paint", .icon = .brush_data },
    .{ .label = "Weight Paint", .icon = .brush_data },
    .{ .label = "Texture Paint", .icon = .texture },
};

pub fn onPie(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    demoOf(user_data).setStatus("{s}", .{pie_items[@min(e.index, pie_items.len - 1)].label});
    return .handled;
}

// ---------------------------------------------------------------------------

/// Builds every page under `parent`, all but the first hidden.
pub fn build(demo: *Demo, txn: siv.Txn, parent: siv.Node) void {
    inline for (comptime std.enums.values(Page), 0..) |p, i| {
        // The node editor fills its page; the others scroll when the
        // window is shorter than they are.
        const node = if (p == .nodes)
            siv.flex(txn, parent, .{ .axis = .column, .align_items = .stretch })
        else
            siv.scroll(txn, parent, .vertical);
        siv.setLayout(txn, node, .{ .align_x = .stretch, .align_y = .stretch });
        siv.setHidden(txn, node, i != 0);
        demo.pages[i] = node;
        switch (p) {
            .object => objectPage(demo, txn, node),
            .modifiers => modifiersPage(demo, txn, node),
            .material => materialPage(demo, txn, node),
            .outliner => outlinerPage(demo, txn, node),
            .preferences => preferencesPage(demo, txn, node),
            .nodes => nodesPage(demo, txn, node),
            .files => filesPage(demo, txn, node),
            .icons => iconsPage(txn, node),
        }
    }
}

pub fn show(demo: *Demo, txn: siv.Txn, index: usize) void {
    for (demo.pages, 0..) |p, i| siv.setHidden(txn, p, i != index);
}
