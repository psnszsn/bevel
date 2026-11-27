//! Shared plumbing for widgets: state kept with the node, hover and press
//! tracking, sizing, and joined corners in align groups.  Widgets are built
//! from siv nodes (`face.zig`) or, where they are drawings, on a canvas
//! (`leaf`).
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");

pub const Rect = draw.Rect;

/// State every canvas widget has.  It is the first thing in the widget's
/// node data, so handlers that only track the pointer can take it alone.
pub const Core = struct {
    node: siv.Node = .null,
    /// The node the widget's parent sees: the canvas itself, or the stack
    /// that holds it when the widget also hosts an editor.
    root: siv.Node = .null,
    /// Least width, in logical pixels.
    min_w: f32 = 0,
    /// Height of the widget itself, without the emboss line.
    height: f32 = theme.unit,
    hover: bool = false,
    pressed: bool = false,
    disabled: bool = false,
    /// Draws an emboss line under the widget, which takes one more pixel.
    emboss: bool = true,
    /// Its share of a row's width (`setWeight`); 0 is its own width.
    weight: f32 = 1,
    label: []const u8 = "",
    /// A label set after the widget was built (`setLabel`).  It is kept
    /// here, in the widget's own state, so that a transaction that fails
    /// after setting it cannot leave `label` pointing at freed memory.
    label_buf: [max_label]u8 = undefined,

    pub const max_label = 255;

    pub fn flags(self: *const Core) draw.Flags {
        return .{ .hover = self.hover and !self.disabled, .disabled = self.disabled };
    }

    /// Shows the widget's state again from an event handler.
    pub fn redraw(self: *const Core, window: siv.Window) void {
        const txn = siv.txnBegin(window) catch return;
        self.refresh(txn);
        siv.txnCommit(txn) catch {};
    }

    /// Shows the widget's state again: a widget built from nodes styles
    /// itself again (`face.zig`), a canvas draws again.
    pub fn refresh(self: *const Core, txn: siv.Txn) void {
        if (get(Restyle, self.root)) |r| if (r.apply) |f| return f(txn, self.root);
        siv.invalidate(txn, self.node);
    }

    /// Updates hover and press state from a pointer event.  Returns true if
    /// the widget looks different now.
    pub fn track(self: *Core, e: *const siv.Event) bool {
        const before = .{ self.hover, self.pressed };
        switch (e.phase) {
            .enter => self.hover = true,
            .leave => self.hover = false,
            .down => if (e.button == .primary and !self.disabled) {
                self.pressed = true;
            },
            .up, .cancel => self.pressed = false,
            else => {},
        }
        return before[0] != self.hover or before[1] != self.pressed;
    }
};

fn Key(comptime T: type) type {
    return struct {
        comptime {
            _ = T;
        }
        var byte: u8 = 0;
    };
}

fn keyOf(comptime T: type) *anyopaque {
    return @ptrCast(&Key(T).byte);
}

/// Gives `node` zeroed state of type `T` (which starts with a `core: Core`
/// field) with a copy of `label` after it.  The memory goes with the node.
pub fn create(comptime T: type, txn: siv.Txn, node: siv.Node, label: []const u8) ?*T {
    const raw = siv.setData(txn, node, keyOf(T), @sizeOf(T) + label.len) catch return null;
    const ptr: *T = @ptrCast(@alignCast(raw orelse return null));
    ptr.* = .{};
    const tail: [*]u8 = @as([*]u8, @ptrCast(ptr)) + @sizeOf(T);
    @memcpy(tail[0..label.len], label);
    ptr.core.node = node;
    ptr.core.root = node;
    ptr.core.label = tail[0..label.len];
    return ptr;
}

/// Replaces a widget's label (`siv.widgetSetLabel`).  A label longer than
/// `Core.max_label` bytes fails the transaction; returns false then.
pub fn setLabel(txn: siv.Txn, core: *Core, text: []const u8) bool {
    if (text.len > Core.max_label) {
        siv.txnFail(txn, .error_limit_exceeded);
        return false;
    }
    std.mem.copyForwards(u8, core.label_buf[0..text.len], text);
    core.label = core.label_buf[0..text.len];
    return true;
}

/// The text a `siv.widgetSet*` string callback gets.
pub fn argText(ptr: ?[*]const u8, len: usize) []const u8 {
    return if (ptr) |p| p[0..len] else "";
}

/// The state `create` gave `node`, or null if it is not a `T` widget.
pub fn get(comptime T: type, node: siv.Node) ?*T {
    const raw = siv.nodeGetData(node, keyOf(T)) catch return null;
    return @ptrCast(@alignCast(raw orelse return null));
}

pub fn cast(comptime T: type, user_data: ?*anyopaque) *T {
    return @ptrCast(@alignCast(user_data.?));
}

/// A row or column made by `layout.row` or `layout.column`.
pub const Layout = struct {
    core: Core = .{},
    axis: siv.Axis = .column,
    /// Children are drawn joined, sharing outlines (Blender's `align=True`).
    joined: bool = false,
    /// A property split: the first child takes this share of the width,
    /// the second the rest (Blender's `layout.split`).  0 is a plain row.
    split: f32 = 0,
};

/// How a widget whose root is `root` sits in its parent: in a row it takes
/// `weight` of the width shared out (0: its own width), in a split its
/// side's share; elsewhere it keeps its size (`rigid`).
pub fn share(root: siv.Node, weight: f32) siv.LayoutDesc.Options {
    const keep: siv.LayoutDesc.Options = .{ .flags = .{ .no_shrink = true } };
    const l = get(Layout, siv.nodeGetRelated(root, .parent)) orelse return keep;
    if (l.axis != .row) return keep;
    var w = weight;
    if (l.split > 0) w = if (siv.nodeGetRelated(root, .previous) == .null) l.split else 1 - l.split;
    if (w <= 0) return keep;
    return .{ .grow = w, .basis = .{ .unit = .px, .value = 0 } };
}

/// Sets the share of a row's width a widget takes (BUI's `weight`): 1 by
/// default, 2 twice as much, 0 only its own width (icon buttons beside a
/// field).  A widget that is not one of bevel's fails the transaction.
pub fn setWeight(txn: siv.Txn, node: siv.Node, weight: f32) void {
    if (!(weight >= 0) or !std.math.isFinite(weight)) return siv.txnFail(txn, .error_invalid_argument);
    if (get(Restyle, node)) |r| if (r.target) |core| {
        core.weight = weight;
        if (r.apply) |f| f(txn, node);
        return;
    };
    if (get(Layout, node)) |l| {
        l.core.weight = weight;
        siv.setDefaultLayout(txn, node, share(node, weight));
        return;
    }
    siv.txnFail(txn, .error_unsupported);
}

/// Where a widget sits in a joined row or column.
pub const Placement = struct {
    corners: draw.Corners = .all,
    joined_right: bool = false,
    joined_down: bool = false,
};

pub fn placement(core: *const Core) Placement {
    const node = core.root;
    const parent = siv.nodeGetRelated(node, .parent);
    const l = get(Layout, parent) orelse return .{};
    if (!l.joined) return .{};
    const first = siv.nodeGetRelated(node, .previous) == .null;
    const last = siv.nodeGetRelated(node, .next) == .null;
    var p: Placement = .{};
    if (l.axis == .row) {
        if (!first) p.corners = p.corners.intersect(.right);
        if (!last) p.corners = p.corners.intersect(.left);
        p.joined_right = !last;
    } else {
        if (!first) p.corners = p.corners.intersect(.bottom);
        if (!last) p.corners = p.corners.intersect(.top);
        p.joined_down = !last;
    }
    return p;
}

/// The canvas `measure` callback for every leaf widget: at least `min_w`
/// wide, filling the width it is offered.
pub fn measure(user_data: ?*anyopaque, _: siv.Node, c: *const siv.Constraints) callconv(.c) siv.Size {
    const core = cast(Core, user_data);
    const p = placement(core);
    const emboss: f32 = if (core.emboss and !p.joined_down) 1 else 0;
    const width = if (std.math.isInf(c.max_width)) core.min_w else @max(core.min_w, c.max_width);
    return .{ .width = @max(width, c.min_width), .height = core.height + emboss };
}

/// The pointer handler for widgets that only show hover and press.
pub fn onPointer(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
    const core = cast(Core, user_data);
    if (core.track(e)) core.redraw(e.window);
    return .pass;
}

fn noop(_: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    return .pass;
}

pub const LeafOptions = struct {
    role: siv.Role = .button,
    focusable: bool = true,
    interactive: bool = true,
};

/// Marks a widget built from siv nodes rather than drawn on a canvas, with
/// what restyles it when its place in a joined group changes.
pub const Restyle = struct {
    core: Core = .{},
    apply: ?*const fn (siv.Txn, siv.Node) void = null,
    /// The widget's own state.
    target: ?*Core = null,
};

/// Tells the widget `root` that a widget was added after it in a joined
/// group, so it is no longer the last one.
pub fn joinedNeighbourAdded(txn: siv.Txn, root: siv.Node) void {
    if (get(Restyle, root)) |r| if (r.apply) |f| return f(txn, root);
    siv.invalidateSize(txn, root);
}

/// The layout of a node-built widget's root, a stack: sized as a canvas
/// widget is (`measure`), one pixel taller for the emboss line.
pub fn nodeLayout(core: *const Core, p: Placement) siv.LayoutDesc.Options {
    const emboss: f32 = if (core.emboss and !p.joined_down) 1 else 0;
    var l = share(core.root, core.weight);
    l.height = .{ .unit = .px, .value = core.height + emboss };
    l.min_width = core.min_w;
    return l;
}

/// Where the base of a node-built widget sits in its root stack: clear of
/// the emboss line, and in a joined group one pixel into the next widget,
/// under its outline, so the two share it.
pub fn baseInsets(core: *const Core, p: Placement, l: *siv.LayoutDesc.Options) void {
    l.inset_start = 0;
    l.inset_top = 0;
    l.inset_end = if (p.joined_right) -1 else 0;
    l.inset_bottom = if (p.joined_down) -1 else if (core.emboss) 1 else 0;
    l.flags.inset_start = true;
    l.flags.inset_end = true;
    l.flags.inset_top = true;
    l.flags.inset_bottom = true;
}

/// Makes the canvas for a `T` widget under `parent` and returns its state,
/// or null once the transaction has failed.  For widgets that are drawings
/// (a curve, a histogram); the others are built from nodes (`face.zig`).
pub fn leaf(
    comptime T: type,
    txn: siv.Txn,
    parent: siv.Node,
    label: []const u8,
    min_w: f32,
    drawFn: siv.DrawFn,
    opts: LeafOptions,
) ?*T {
    const node = siv.canvas(txn, parent, .{});
    if (node == .null) return null;
    const root = node;
    const self = create(T, txn, node, label) orelse return null;
    self.core.min_w = min_w;
    siv.setCanvas(txn, node, .{ .user_data = self, .draw = drawFn, .measure = measure });
    const marker = create(Restyle, txn, node, "") orelse return null;
    marker.target = &self.core;
    marker.apply = relayoutCanvas;
    relayoutCanvas(txn, node);
    if (get(Layout, parent)) |l| {
        // The widget before this one is no longer the last of its group.
        const prev = siv.nodeGetRelated(root, .previous);
        if (l.joined and prev != .null) joinedNeighbourAdded(txn, prev);
    }
    if (opts.interactive) {
        siv.onDefault(txn, node, .pointer, onPointer, null, &self.core);
        // A node needs an activate handler to be pressed.
        siv.onDefault(txn, node, .activate, noop, null, null);
    }
    return self;
}

/// A canvas widget's place in its parent, and its drawing again.
fn relayoutCanvas(txn: siv.Txn, node: siv.Node) void {
    const core = (get(Restyle, node) orelse return).target orelse return;
    var l = share(node, core.weight);
    l.min_width = core.min_w;
    siv.setDefaultLayout(txn, node, l);
    siv.invalidate(txn, node);
}

/// Keeps a node at its own size when its parent runs out of room: a widget
/// squeezed below its height would be drawn cut off.  The parent scrolls or
/// clips instead.
pub fn rigid(txn: siv.Txn, node: siv.Node) void {
    siv.setDefaultLayout(txn, node, .{ .flags = .{ .no_shrink = true } });
}

/// Sets role, name and state for assistive technology and focus.
pub fn semantics(txn: siv.Txn, core: *const Core, role: siv.Role, extra: siv.SemanticsDesc.Options) void {
    var desc = extra;
    desc.role = role;
    desc.label = core.label;
    desc.flags.disabled = core.disabled;
    if (core.disabled) desc.flags.focusable = false;
    siv.setSemantics(txn, core.node, desc);
}

/// Reports a value change to the application's `change` handler.
pub fn emitChange(node: siv.Node, value: f64, index: u32) void {
    if (node == .null) return;
    _ = siv.nodeEmit(node, .{ .type = .change, .value = value, .index = index, .target = node }) catch {};
}

/// The text an event carries (typed text, an editor's new text).
pub fn eventText(e: *const siv.Event) []const u8 {
    const ptr = e.text orelse return "";
    return ptr[0..e.text_len];
}
