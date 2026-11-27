//! Preview tiles: a framed grid of square tiles, each a colour or an icon
//! over its name, one of them selected (Blender's preview grids, such as a
//! material's).
//!
//! Ported from BUI kit/intern/kit_views.c (GridView), which follows
//! Blender's BUT_ICON_PREVIEW buttons in interface_widgets.cc.  The tiles
//! wrap as a flex row, so a row that is not full starts at the left.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const icons = @import("icons.zig");
const face = @import("face.zig");

const Core = widget.Core;

pub const Tile = struct {
    label: []const u8,
    /// A preview colour, red, green, blue and alpha from 0 to 1; without
    /// one the tile shows `icon`.
    color: ?[4]f32 = null,
    icon: icons.Icon = .none,
};

pub const GridViewOptions = struct {
    /// The tiles.  Borrowed for the build only.
    tiles: []const Tile,
    selected: u32 = 0,
    /// A tile's side, in units.
    tile: f32 = 4,
    /// Rows of tiles shown before the grid scrolls.
    rows: f32 = 2,
    /// The accessible name.
    label: []const u8 = "Previews",
};

const max_tiles = 64;

const GridView = struct {
    core: Core = .{},
    tiles: [max_tiles]TileState = undefined,
    count: u32 = 0,
    selected: u32 = 0,
    content: siv.Node = .null,

    fn select(self: *GridView, window: siv.Window, index: u32) void {
        if (index >= self.count or index == self.selected) return;
        const txn = siv.txnBegin(window) catch return;
        const old = self.selected;
        self.selected = index;
        self.tiles[old].apply(txn);
        self.tiles[index].apply(txn);
        siv.txnCommit(txn) catch return;
        widget.emitChange(self.core.root, @floatFromInt(index), index);
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(GridView, user_data);
        if (!e.flags.pressed) return .pass;
        switch (e.keysym) {
            .right => self.select(e.window, @min(self.count - 1, self.selected + 1)),
            .left => self.select(e.window, self.selected -| 1),
            .@"return", .kp_enter => _ = siv.nodeEmit(self.core.root, .{ .type = .activate, .index = self.selected, .target = self.core.root }) catch {},
            else => return .pass,
        }
        if (siv.txnBegin(e.window)) |txn| {
            siv.scrollIntoView(txn, self.tiles[self.selected].node, .nearest);
            siv.txnCommit(txn) catch {};
        } else |_| {}
        siv.nodeFocus(self.tiles[self.selected].node) catch {};
        return .handled;
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(GridView, user_data);
        if (!(value >= 0) or value >= @as(f64, @floatFromInt(self.count)) or value != @floor(value)) {
            siv.txnFail(txn, .error_invalid_argument);
            return;
        }
        const old = self.selected;
        self.selected = @intFromFloat(value);
        self.tiles[old].apply(txn);
        self.tiles[self.selected].apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return @floatFromInt(widget.cast(GridView, user_data).selected);
    }

    /// `.item`: the tile at `index`.
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, index: u32) callconv(.c) siv.Node {
        const self = widget.cast(GridView, user_data);
        if (part != .item or index >= self.count) return .null;
        return self.tiles[index].node;
    }

    fn focusNode(user_data: ?*anyopaque, _: siv.Node) callconv(.c) siv.Node {
        const self = widget.cast(GridView, user_data);
        return self.tiles[self.selected].node;
    }

    fn frameLook() siv.VisualDesc.Options {
        return face.baseVisual(state.theme.box, .all, false);
    }
};

const TileState = struct {
    view: *GridView,
    index: u32,
    node: siv.Node,
    preview: siv.Node,
    icon: siv.Node,
    text: siv.Node,
    label: []const u8,
    color: ?[4]f32,
    which: icons.Icon,
    icon_size: f32,
    hover: bool = false,

    fn apply(self: *TileState, txn: siv.Txn) void {
        const lt = state.theme.list_item;
        const sel = self.index == self.view.selected;
        var w = draw.widgetState(lt, .{ .select = sel });
        if (!sel) {
            // Preview tiles keep a faint background, a little more under
            // the pointer (BUT_ICON_PREVIEW).
            w.inner = .{ .r = state.theme.text.r, .g = state.theme.text.g, .b = state.theme.text.b, .a = if (self.hover) 28 else 11 };
        }
        siv.setVisual(txn, self.node, .{ .background = w.inner.toSiv(), .radius = draw.Corners.all.visual(lt.radius()) });
        siv.setSemantics(txn, self.node, .{ .role = .list_item, .label = self.label, .selected = if (sel) .on else .off, .position = self.index + 1, .set_size = self.view.count, .flags = .{ .focusable = sel } });
        if (self.color) |c| {
            siv.setVisual(txn, self.preview, .{
                .background = .{ .r = c[0], .g = c[1], .b = c[2], .a = c[3] },
                .radius = draw.Corners.all.visual(0.2 * theme.unit),
                .flags = .{ .no_hit_test = true },
            });
        }
        face.setIconSized(txn, self.icon, if (self.color == null) self.which else .none, w.text, self.icon_size);
        face.setTextColor(txn, self.text, if (sel) lt.text_sel else lt.text, .center);
    }

    fn onPointer(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self: *TileState = @ptrCast(@alignCast(user_data.?));
        switch (e.phase) {
            .enter, .leave => {
                self.hover = e.phase == .enter;
                if (siv.txnBegin(e.window)) |txn| {
                    self.apply(txn);
                    siv.txnCommit(txn) catch {};
                } else |_| {}
            },
            .down => if (e.button == .primary) {
                self.view.select(e.window, self.index);
                if (e.clicks == 2) _ = siv.nodeEmit(self.view.core.root, .{ .type = .activate, .index = self.index, .target = self.view.core.root }) catch {};
            },
            else => {},
        }
        return .pass;
    }

    fn onSettings(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        if (!e.flags.theme_changed) return .pass;
        const self: *TileState = @ptrCast(@alignCast(user_data.?));
        if (siv.txnBegin(e.window)) |txn| {
            self.apply(txn);
            siv.txnCommit(txn) catch {};
        } else |_| {}
        return .pass;
    }
};

/// A grid of preview tiles.  Reports `change` with the chosen tile's index,
/// and `activate` with it when a tile is double clicked or Enter is pressed.
pub fn gridView(txn: siv.Txn, parent: siv.Node, opts: GridViewOptions) siv.Node {
    if (opts.tiles.len == 0 or opts.tiles.len > max_tiles or opts.selected >= opts.tiles.len or !(opts.tile > 0) or !(opts.rows > 0)) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    const u = theme.unit;
    const p = theme.pad;
    const t = @round(opts.tile * u);
    const root = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    if (root == .null) return root;
    const self = widget.create(GridView, txn, root, opts.label) orelse return .null;
    self.selected = opts.selected;
    self.count = @intCast(opts.tiles.len);
    siv.setDefaultLayout(txn, root, widget.share(root, 1));
    _ = face.backdrop(txn, root, .{}, GridView.frameLook);
    const scroller = siv.scroll(txn, root, .vertical);
    siv.setLayout(txn, scroller, .{ .height = .{ .unit = .px, .value = opts.rows * (t + p) + p } });
    self.content = siv.flex(txn, scroller, .{ .axis = .row, .gap = p, .align_items = .start, .flags = .{ .wrap = true } });
    siv.setLayout(txn, self.content, .{ .padding = .{ .start = p, .end = p, .top = p, .bottom = p } });
    siv.setSemantics(txn, self.content, .{ .role = .list, .label = opts.label });
    siv.onDefault(txn, self.content, .key, GridView.onKey, null, self);

    // A tile: the preview inset 0.35 units, the name in the unit above the
    // bottom edge (`gridview_draw`).
    const pad = 0.35 * u;
    for (opts.tiles, 0..) |tile, i| {
        const node = siv.stack(txn, self.content, .{});
        siv.setDefaultLayout(txn, node, .{ .width = .{ .unit = .px, .value = t }, .height = .{ .unit = .px, .value = t }, .flags = .{ .no_shrink = true } });
        const preview = face.plate(txn, node, .{ .inset_start = pad, .inset_end = pad, .inset_top = pad, .inset_bottom = pad + u });
        const icon_box = siv.flex(txn, node, .{ .axis = .row, .justify = .center, .align_items = .center });
        siv.setDefaultLayout(txn, icon_box, .{ .inset_start = pad, .inset_end = pad, .inset_top = pad, .inset_bottom = pad + u, .flags = .{ .inset_start = true, .inset_end = true, .inset_top = true, .inset_bottom = true } });
        siv.setSemantics(txn, icon_box, .{ .role = .none });
        const icon = face.icon(txn, icon_box);
        const name = face.text(txn, node, tile.label);
        siv.setDefaultLayout(txn, name, .{ .inset_start = 0, .inset_end = 0, .inset_bottom = @round(1.15 * u) - u, .height = .{ .unit = .px, .value = u }, .flags = .{ .inset_start = true, .inset_end = true, .inset_bottom = true } });
        // The icon fills most of the preview (`BK_MIN(pw, ph) * 0.6`).
        const icon_size = @round(@min(t - 2 * pad, t - 2 * pad - u) * 0.6);
        self.tiles[i] = .{ .view = self, .index = @intCast(i), .node = node, .preview = preview, .icon = icon, .text = name, .label = tile.label, .color = tile.color, .which = tile.icon, .icon_size = icon_size };
        siv.onDefault(txn, node, .pointer, TileState.onPointer, null, &self.tiles[i]);
        siv.onDefault(txn, node, .settings, TileState.onSettings, null, &self.tiles[i]);
        self.tiles[i].apply(txn);
    }
    siv.setWidget(txn, root, .{
        .user_data = self,
        .set_value = GridView.setValue,
        .get_value = GridView.getValue,
        .get_part = GridView.getPart,
        .focus = GridView.focusNode,
    });
    return root;
}
