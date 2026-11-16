//! Shared plumbing for widgets drawn on a canvas: state kept with the node,
//! hover and press tracking, sizing, and joined corners in align groups.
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
    label: []const u8 = "",

    pub fn flags(self: *const Core) draw.Flags {
        return .{ .hover = self.hover and !self.disabled, .disabled = self.disabled };
    }

    /// Redraws the widget from an event handler.
    pub fn redraw(self: *const Core, window: siv.Window) void {
        const txn = siv.txnBegin(window) catch return;
        siv.invalidate(txn, self.node);
        siv.txnCommit(txn) catch {};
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
};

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

/// The rectangle a widget draws its base in, given its canvas size.  A
/// widget joined to the next one reaches one pixel past its canvas, where it
/// is clipped, so the two share the next one's outline.
pub fn baseRect(core: *const Core, p: Placement, w: f32, h: f32) Rect {
    _ = h;
    return .{
        .x = 0,
        .y = 0,
        .w = w + @as(f32, if (p.joined_right) 1 else 0),
        .h = core.height + @as(f32, if (p.joined_down) 1 else 0),
    };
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
    /// Put the canvas in a stack, so an editor can be laid over it.
    stacked: bool = false,
};

/// Marks the stack of a stacked widget, so siblings can find its canvas.
const StackRoot = struct {
    core: Core = .{},
    canvas: siv.Node = .null,
};

/// The canvas of the widget whose root is `root`.
fn canvasOf(root: siv.Node) siv.Node {
    if (get(StackRoot, root)) |sr| return sr.canvas;
    return root;
}

/// Makes the canvas for a `T` widget under `parent` and returns its state,
/// or null once the transaction has failed.
pub fn leaf(
    comptime T: type,
    txn: siv.Txn,
    parent: siv.Node,
    label: []const u8,
    min_w: f32,
    drawFn: siv.DrawFn,
    opts: LeafOptions,
) ?*T {
    var root: siv.Node = .null;
    if (opts.stacked) {
        root = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .start });
        if (root == .null) return null;
    }
    const node = siv.canvas(txn, if (opts.stacked) root else parent, .{});
    if (node == .null) return null;
    const self = create(T, txn, node, label) orelse return null;
    self.core.min_w = min_w;
    if (opts.stacked) {
        self.core.root = root;
        const sr = create(StackRoot, txn, root, "") orelse return null;
        sr.canvas = node;
    } else {
        root = node;
    }
    siv.setCanvas(txn, node, .{ .user_data = self, .draw = drawFn, .measure = measure });
    // In a row every widget takes an equal share of the width.
    if (get(Layout, parent)) |l| {
        if (l.axis == .row) {
            siv.setDefaultLayout(txn, root, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 }, .min_width = min_w });
        } else rigid(txn, root);
        // The widget before this one is no longer the last of its group.
        const prev = siv.nodeGetRelated(root, .previous);
        if (l.joined and prev != .null) siv.invalidateSize(txn, canvasOf(prev));
    }
    if (get(Layout, parent) == null) rigid(txn, root);
    if (opts.interactive) {
        siv.onDefault(txn, node, .pointer, onPointer, null, &self.core);
        // A node needs an activate handler to be pressed.
        siv.onDefault(txn, node, .activate, noop, null, null);
    }
    return self;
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
