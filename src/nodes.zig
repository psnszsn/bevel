//! The node editor: a zoomable canvas of nodes, sockets and links.
//!
//! - Drag a node header to move the selection (Ctrl snaps to the grid);
//!   click to select, Shift+click to extend, drag empty space to box select.
//! - Drag from a socket to make a link; drag a linked input to pick the
//!   link up again.  An input takes one link.
//! - An unlinked input's field works as a number field does: drag to change
//!   its value (Shift finer, Ctrl snaps), click its arrows to step, click
//!   its middle to type a value.
//! - Middle drag pans; Ctrl+middle drag, the wheel or a touchpad pinch zoom
//!   about the pointer; Ctrl+secondary drag cuts links.
//! - A two-finger scroll on a touchpad pans, and zooms with Ctrl held, as
//!   in a web browser.
//! - A selects all (Alt+A none), H collapses, Home frames everything,
//!   X or Delete asks the application to delete the selection.
//!
//! The graph belongs to the application; the widget edits it in place and
//! reports what changed as a `change` event whose index holds `Changed`.
//! After changing the graph itself, the application calls `invalidate`.
//!
//! Ported from BUI kit/intern/kit_nodes.c, which follows Blender's
//! space_node: node_draw.cc (node_update_basis, node_draw_basis, the dot
//! grid), drawnode.cc (link curves), node_select.cc, node_relationships.cc
//! and view2d_ops.cc.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const number = @import("number.zig");
const rules = @import("input.zig");
const edit = @import("edit.zig");

const Core = widget.Core;
const Rect = draw.Rect;
const Point = draw.Point;
const Ctx = draw.Ctx;
const Color = theme.Color;

pub const Size = struct { w: f32, h: f32 };

// Metrics from Blender's node_draw.cc and
// node_intern.hh, in graph units (one unit is one UI pixel at zoom 1).
const node_dy: f32 = 20;
const node_dys: f32 = 10;
const item_spacing_y: f32 = 2;
const sock_size: f32 = 5;
const basis_rad: f32 = 4;
const link_resol = 24;
const noodle_curving: f32 = 4;
const zoom_min: f32 = 0.09;
const zoom_max: f32 = 2.31;

pub const SocketType = enum {
    float,
    int,
    boolean,
    vector,
    color,
    shader,
    geometry,
    string,
    object,
    image,
    collection,
    texture,
    material,
    rotation,
    menu,
    matrix,

    /// `std_node_socket_colors` (node_socket.cc).
    pub fn tint(self: SocketType) Color {
        const rgb: u24 = switch (self) {
            .float => 0xa1a1a1,
            .int => 0x598c5c,
            .boolean => 0xcca6d6,
            .vector => 0x6363c7,
            .color => 0xc7c729,
            .shader => 0x63c763,
            .geometry => 0x00d6a3,
            .string => 0x70b2ff,
            .object => 0xed9e5c,
            .image => 0x633863,
            .collection => 0xf5f5f5,
            .texture => 0x9e4fa3,
            .material => 0xeb7582,
            .rotation => 0xa663c7,
            .menu => 0x666666,
            .matrix => 0xb83385,
        };
        return .{ .r = @intCast(rgb >> 16), .g = @intCast((rgb >> 8) & 255), .b = @intCast(rgb & 255) };
    }
};

pub const Socket = struct {
    name: []const u8,
    type: SocketType = .float,
    /// For inputs: shown as a draggable field while the input is unlinked.
    value: ?f32 = null,
};

pub const Node = struct {
    label: []const u8,
    /// Top-left corner in graph units, y down.
    x: f32,
    y: f32,
    width: f32 = 140,
    /// Header colour (Blender colours nodes by class).
    color: Color = .{ .r = 0x1d, .g = 0x54, .b = 0x6b },
    inputs: []Socket = &.{},
    outputs: []const Socket = &.{},
    selected: bool = false,
    collapsed: bool = false,

    fn height(self: *const Node) f32 {
        if (self.collapsed) return node_dy;
        const rows: f32 = @floatFromInt(self.outputs.len + self.inputs.len);
        return node_dy + node_dys / 2 + rows * (node_dy + item_spacing_y) + node_dys / 2;
    }

    /// The row centre of a socket: outputs first, then inputs.
    fn socketY(self: *const Node, input: bool, k: usize) f32 {
        if (self.collapsed) return self.y + node_dy * 0.5;
        const row: f32 = @floatFromInt(if (input) self.outputs.len + k else k);
        return self.y + node_dy + node_dys / 2 + row * (node_dy + item_spacing_y) + node_dy * 0.5;
    }

    fn socketX(self: *const Node, input: bool) f32 {
        return if (input) self.x else self.x + self.width;
    }
};

/// Output `out` of node `from` feeds input `in` of node `to`.
pub const Link = struct {
    from: u16,
    out: u16,
    to: u16,
    in: u16,
};

pub const View = struct {
    zoom: f32 = 1,
    /// Offset of the graph origin from the widget's corner, natural pixels.
    pan_x: f32 = 0,
    pan_y: f32 = 0,
};

pub const Graph = struct {
    nodes: []Node,
    /// Storage for links; the first `link_count` are in use.
    links: []Link,
    link_count: usize = 0,
    /// The node clicked last, drawn on top with the active outline.
    active: ?usize = null,
    view: View = .{},

    pub fn activeLinks(self: *const Graph) []Link {
        return self.links[0..self.link_count];
    }

    fn inputLink(self: *const Graph, node: usize, in: usize) ?Link {
        for (self.activeLinks()) |l| {
            if (l.to == node and l.in == in) return l;
        }
        return null;
    }

    fn removeInputLink(self: *Graph, node: usize, in: usize) bool {
        var w: usize = 0;
        for (self.activeLinks()) |l| {
            if (l.to == node and l.in == in) continue;
            self.links[w] = l;
            w += 1;
        }
        const removed = w != self.link_count;
        self.link_count = w;
        return removed;
    }

    /// Adds a link; an input takes one link, replacing the old one.
    pub fn addLink(self: *Graph, link: Link) bool {
        if (link.from == link.to) return false;
        _ = self.removeInputLink(link.to, link.in);
        if (self.link_count == self.links.len) return false;
        self.links[self.link_count] = link;
        self.link_count += 1;
        return true;
    }

    /// Removes every link to or from `node` and renumbers links past it.
    /// Call before removing the node from `nodes`.
    pub fn unlinkNode(self: *Graph, node: usize) void {
        var w: usize = 0;
        for (self.activeLinks()) |l| {
            if (l.from == node or l.to == node) continue;
            var k = l;
            if (k.from > node) k.from -= 1;
            if (k.to > node) k.to -= 1;
            self.links[w] = k;
            w += 1;
        }
        self.link_count = w;
        if (self.active) |a| {
            self.active = if (a == node) null else if (a > node) a - 1 else a;
        }
    }
};

/// What the user changed, as the bits of a `change` event's index.
pub const Changed = bitpack struct(u32) {
    links: bool = false,
    moved: bool = false,
    selection: bool = false,
    value: bool = false,
    /// X or Delete was pressed: the application removes the selected nodes
    /// (see `Graph.unlinkNode`) and invalidates the editor.
    delete_requested: bool = false,
    _: u27 = 0,

    pub fn any(self: Changed) bool {
        return @as(u32, @bitCast(self)) != 0;
    }
};

/// `idle` is a press that does nothing but is still held.
const Mode = enum { none, idle, pan, zoom, move, box, link, value, cut };

const max_cut = 128;

const Persist = struct {
    mode: Mode = .none,
    button: siv.PointerButton = .primary,
    press: Point = .{},
    cur: Point = .{},
    start_view: View = .{},
    /// Zoom when the current touchpad pinch began.
    pinch_zoom: ?f32 = null,
    hit: ?usize = null,
    shift: bool = false,
    dragged: bool = false,
    /// Graph units the selection has been moved by so far.
    moved_x: f32 = 0,
    moved_y: f32 = 0,
    link_node: usize = 0,
    link_sock: usize = 0,
    link_from_output: bool = true,
    value_node: usize = 0,
    value_sock: usize = 0,
    value_start: f32 = 0,
    cut: [max_cut]Point = undefined,
    cut_len: usize = 0,
    framed: bool = false,
    last_w: f32 = 0,
    last_h: f32 = 0,
};

/// Converts between graph units and physical pixels for one frame.
const Xform = struct {
    origin: Point,
    /// Physical pixels per graph unit.
    s: f32,

    fn init(r: Rect, natural_scale: f32, view: View) Xform {
        return .{
            .origin = .{ .x = r.x + view.pan_x * natural_scale, .y = r.y + view.pan_y * natural_scale },
            .s = natural_scale * view.zoom,
        };
    }
    fn x(self: Xform, graph_x: f32) f32 {
        return self.origin.x + graph_x * self.s;
    }
    fn y(self: Xform, graph_y: f32) f32 {
        return self.origin.y + graph_y * self.s;
    }
    fn gx(self: Xform, px: f32) f32 {
        return (px - self.origin.x) / self.s;
    }
    fn gy(self: Xform, py: f32) f32 {
        return (py - self.origin.y) / self.s;
    }
};

const SocketRef = struct { node: usize, input: bool, k: usize };

fn nodeAt(graph: *const Graph, xf: Xform, p: Point) ?usize {
    const gx = xf.gx(p.x);
    const gy = xf.gy(p.y);
    const hit = struct {
        fn f(n: *const Node, x: f32, y: f32) bool {
            return x >= n.x and x <= n.x + n.width and y >= n.y and y <= n.y + n.height();
        }
    }.f;
    // The active node is drawn last, so it is picked first.
    if (graph.active) |a| {
        if (a < graph.nodes.len and hit(&graph.nodes[a], gx, gy)) return a;
    }
    var i = graph.nodes.len;
    while (i > 0) {
        i -= 1;
        if (hit(&graph.nodes[i], gx, gy)) return i;
    }
    return null;
}

/// `node_find_indicated_socket`: the socket nearest a point, within reach.
fn socketAt(graph: *const Graph, xf: Xform, p: Point) ?SocketRef {
    const reach = @max(6.0, (sock_size + 4) * xf.s);
    var best = reach * reach;
    var found: ?SocketRef = null;
    for (graph.nodes, 0..) |*n, i| {
        inline for (.{ false, true }) |input| {
            const count = if (input) n.inputs.len else n.outputs.len;
            for (0..count) |k| {
                const dx = xf.x(n.socketX(input)) - p.x;
                const dy = xf.y(n.socketY(input, k)) - p.y;
                const d2 = dx * dx + dy * dy;
                if (d2 < best) {
                    best = d2;
                    found = .{ .node = i, .input = input, .k = k };
                }
            }
        }
    }
    return found;
}

/// An unlinked input's value field under a point.
fn fieldAt(graph: *const Graph, xf: Xform, p: Point) ?SocketRef {
    const i = nodeAt(graph, xf, p) orelse return null;
    const n = &graph.nodes[i];
    if (n.collapsed) return null;
    for (n.inputs, 0..) |in, k| {
        if (in.value == null or graph.inputLink(i, k) != null) continue;
        const cy = xf.y(n.socketY(true, k));
        if (@abs(p.y - cy) <= node_dy * 0.5 * xf.s) return .{ .node = i, .input = true, .k = k };
    }
    return null;
}

/// The link curve (`calculate_inner_link_bezier_points`): the handles
/// shrink as the link nears horizontal.
fn bezierPoints(a: Point, b: Point, pts: *[link_resol + 1]Point) void {
    const dist_x = @abs(a.x - b.x);
    const dist_y = @abs(a.y - b.y);
    const slope = if (dist_x != 0) dist_y / dist_x else 0;
    const clamp_factor = @min(1.0, slope * (4.5 - 0.25 * noodle_curving));
    const dist = noodle_curving * 0.10 * dist_x * clamp_factor;
    const x1 = a.x + dist;
    const x2 = b.x - dist;
    for (0..link_resol + 1) |i| {
        const t = @as(f32, @floatFromInt(i)) / link_resol;
        const it = 1 - t;
        const c0 = it * it * it;
        const c1 = 3 * it * it * t;
        const c2 = 3 * it * t * t;
        const c3 = t * t * t;
        pts[i] = .{ .x = c0 * a.x + c1 * x1 + c2 * x2 + c3 * b.x, .y = c0 * a.y + c1 * a.y + c2 * b.y + c3 * b.y };
    }
}

fn drawNoodle(ctx: Ctx, a: Point, b: Point, color: Color, highlight: bool, zoom: f32, wire: Color) void {
    var pts: [link_resol + 1]Point = undefined;
    bezierPoints(a, b, &pts);
    // node_draw_link: the outline twice the link width, the colour on top.
    const link_w = 2.5 * @max(zoom, 1.0);
    var inner = color;
    if (highlight) inner = draw.blend3(inner, .{ .r = 255, .g = 255, .b = 255 }, 0.5);
    ctx.polyline(&pts, wire, 2.0 * link_w);
    ctx.polyline(&pts, inner, 2.0 * link_w * 0.65);
}

fn linkEnds(graph: *const Graph, xf: Xform, l: Link) ?[2]Point {
    if (l.from >= graph.nodes.len or l.to >= graph.nodes.len) return null;
    const a = &graph.nodes[l.from];
    const b = &graph.nodes[l.to];
    return .{
        .{ .x = xf.x(a.socketX(false)), .y = xf.y(a.socketY(false, l.out)) },
        .{ .x = xf.x(b.socketX(true)), .y = xf.y(b.socketY(true, l.in)) },
    };
}

fn segmentsCross(a: Point, b: Point, c: Point, d: Point) bool {
    const d1 = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
    const d2 = (b.x - a.x) * (d.y - a.y) - (b.y - a.y) * (d.x - a.x);
    const d3 = (d.x - c.x) * (a.y - c.y) - (d.y - c.y) * (a.x - c.x);
    const d4 = (d.x - c.x) * (b.y - c.y) - (d.y - c.y) * (b.x - c.x);
    return (d1 > 0) != (d2 > 0) and (d3 > 0) != (d4 > 0);
}

/// Zooms keeping the graph point under `p` in place.
fn zoomAt(view: *View, r: Rect, natural_scale: f32, factor: f32, p: Point) void {
    const xf: Xform = .init(r, natural_scale, view.*);
    const gx = xf.gx(p.x);
    const gy = xf.gy(p.y);
    view.zoom = std.math.clamp(view.zoom * factor, zoom_min, zoom_max);
    view.pan_x = (p.x - r.x) / natural_scale - gx * view.zoom;
    view.pan_y = (p.y - r.y) / natural_scale - gy * view.zoom;
}

/// Frames every node (Home).
pub fn viewAll(graph: *Graph, size: Size) void {
    if (graph.nodes.len == 0) {
        graph.view = .{ .pan_x = size.w / 2, .pan_y = size.h / 2 };
        return;
    }
    var x0: f32 = std.math.floatMax(f32);
    var y0 = x0;
    var x1 = -x0;
    var y1 = -x0;
    for (graph.nodes) |*n| {
        x0 = @min(x0, n.x);
        y0 = @min(y0, n.y);
        x1 = @max(x1, n.x + n.width);
        y1 = @max(y1, n.y + n.height());
    }
    const margin = 2 * theme.unit;
    const z = @min((size.w - 2 * margin) / @max(1, x1 - x0), (size.h - 2 * margin) / @max(1, y1 - y0));
    graph.view.zoom = std.math.clamp(z, zoom_min, 1.0);
    graph.view.pan_x = size.w / 2 - (x0 + x1) / 2 * graph.view.zoom;
    graph.view.pan_y = size.h / 2 - (y0 + y1) / 2 * graph.view.zoom;
}

fn select(graph: *Graph, i: usize, on: bool, result: *Changed) void {
    if (graph.nodes[i].selected != on) {
        graph.nodes[i].selected = on;
        result.selection = true;
    }
}

fn selectOnly(graph: *Graph, only: ?usize, result: *Changed) void {
    for (0..graph.nodes.len) |j| select(graph, j, only == j, result);
}

const Editor = struct {
    core: Core = .{},
    graph: *Graph = undefined,
    p: Persist = .{},
    /// Where the pointer was last seen: scroll events do not say.
    pointer: Point = .{},
    /// The input field under the pointer, and which part of it.
    hot: ?SocketRef = null,
    hot_zone: number.Zone = .middle,
    /// The field whose value is being typed.
    typing: ?SocketRef = null,
    overlay: edit.Overlay = .{},
    w: f32 = 0,
    h: f32 = 0,

    fn rect(self: *const Editor) Rect {
        return .{ .x = 0, .y = 0, .w = self.w, .h = self.h };
    }

    /// An input field's rectangle on the canvas.
    fn fieldRect(n: *const Node, k: usize, xf: Xform) Rect {
        const s = xf.s;
        const m = node_dys * s;
        const hh = node_dy * s;
        return .{ .x = xf.x(n.x) + m, .y = xf.y(n.socketY(true, k)) - hh * 0.5, .w = @max(0, n.width * s - 2 * m), .h = hh };
    }

    fn handleWidth(r: Rect) f32 {
        return @min(@floor(r.w / 3), @floor(r.h * 0.7));
    }

    fn zoneAt(r: Rect, x: f32) number.Zone {
        const hw = handleWidth(r);
        return if (x < r.x + hw) .left else if (x >= r.x + r.w - hw) .right else .middle;
    }

    fn sameRef(a: ?SocketRef, b: ?SocketRef) bool {
        const x = a orelse return b == null;
        const y = b orelse return false;
        return x.node == y.node and x.k == y.k and x.input == y.input;
    }

    /// Arrow clicks step by this much, as a number field's do.
    fn stepOf(in: *const Socket) f32 {
        return if (in.type == .int) 1 else 0.1;
    }

    /// Opens an editor over a field, as a click on a number field does.
    fn beginTyping(self: *Editor, window: siv.Window, ref: SocketRef, xf: Xform) void {
        const n = &self.graph.nodes[ref.node];
        const in = &n.inputs[ref.k];
        var buf: [32]u8 = undefined;
        const text = rules.formatValue(&buf, in.value orelse 0, in.type == .int, 3, "");
        self.typing = ref;
        self.overlay.beginAt(window, &self.core, text, state.theme.textfield.text_sel, self, endTyping, .{ .rect = fieldRect(n, ref.k, xf), .scale = xf.s });
        if (!self.overlay.active()) self.typing = null;
    }

    fn endTyping(ctx: ?*anyopaque, window: siv.Window, text: ?[]const u8) void {
        const self = widget.cast(Editor, ctx);
        const ref = self.typing orelse return;
        self.typing = null;
        var result: Changed = .{};
        if (text) |typed| if (ref.node < self.graph.nodes.len and ref.k < self.graph.nodes[ref.node].inputs.len) {
            const in = &self.graph.nodes[ref.node].inputs[ref.k];
            if (rules.parseValue(typed, "")) |v| {
                const nv: f32 = if (in.type == .int) @trunc(@as(f32, @floatCast(v))) else @floatCast(v);
                if (in.value != nv) {
                    in.value = nv;
                    result.value = true;
                }
            }
        };
        self.done(window, result);
    }

    fn measure(_: ?*anyopaque, _: siv.Node, c: *const siv.Constraints) callconv(.c) siv.Size {
        return .{
            .width = if (std.math.isInf(c.max_width)) 10 * theme.unit else @max(c.max_width, c.min_width),
            .height = if (std.math.isInf(c.max_height)) 8 * theme.unit else @max(c.max_height, c.min_height),
        };
    }

    /// Redraws and reports what the user changed.
    fn done(self: *Editor, window: siv.Window, changed: Changed) void {
        self.core.redraw(window);
        if (changed.any()) {
            _ = siv.nodeEmit(self.core.root, .{ .type = .change, .index = @bitCast(changed), .target = self.core.root }) catch {};
        }
    }

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Editor, user_data);
        const graph = self.graph;
        const view = &graph.view;
        const p = &self.p;
        const size = siv.nodeGetRect(node) catch return .pass;
        self.w = size.width;
        self.h = size.height;
        const r = self.rect();
        const xf: Xform = .init(r, 1, view.*);
        const at: Point = .{ .x = e.x, .y = e.y };
        if (e.phase != .leave) self.pointer = at;
        var result: Changed = .{};
        switch (e.phase) {
            .down => {
                if (p.mode != .none) return .handled;
                p.button = e.button;
                p.press = at;
                p.cur = at;
                p.start_view = view.*;
                p.shift = e.modifiers.shift;
                p.hit = null;
                p.dragged = false;
                p.moved_x = 0;
                p.moved_y = 0;
                p.mode = .idle;
                if (e.button == .middle) {
                    p.mode = if (e.modifiers.ctrl) .zoom else .pan;
                } else if (e.button == .secondary) {
                    if (e.modifiers.ctrl) {
                        p.mode = .cut;
                        p.cut_len = 0;
                    }
                } else if (e.button != .primary) {
                    p.mode = .none;
                    return .pass;
                } else if (socketAt(graph, xf, at)) |so| {
                    if (so.input) if (graph.inputLink(so.node, so.k)) |old| {
                        // Pick the link up from the input and drag it
                        // from its output.
                        _ = graph.removeInputLink(so.node, so.k);
                        result.links = true;
                        p.link_node = old.from;
                        p.link_sock = old.out;
                        p.link_from_output = true;
                        p.mode = .link;
                    };
                    if (p.mode != .link) {
                        p.link_node = so.node;
                        p.link_sock = so.k;
                        p.link_from_output = !so.input;
                        p.mode = .link;
                    }
                } else if (fieldAt(graph, xf, at)) |f| {
                    p.mode = .value;
                    p.value_node = f.node;
                    p.value_sock = f.k;
                    p.value_start = graph.nodes[f.node].inputs[f.k].value.?;
                } else if (nodeAt(graph, xf, at)) |i| {
                    const n = &graph.nodes[i];
                    if (at.x < xf.x(n.x) + theme.unit * xf.s and at.y < xf.y(n.y) + node_dy * xf.s) {
                        n.collapsed = !n.collapsed;
                    } else {
                        if (e.modifiers.shift) {
                            select(graph, i, !n.selected or graph.active != i, &result);
                        } else if (!n.selected) {
                            selectOnly(graph, i, &result);
                        }
                        if (n.selected) graph.active = i;
                        p.hit = i;
                        p.mode = .move;
                    }
                } else {
                    p.mode = .box;
                }
                siv.nodeFocus(node) catch {};
            },
            .leave => {
                if (self.hot == null) return .pass;
                self.hot = null;
            },
            .move => {
                if (p.mode == .none) {
                    // Hover: the field under the pointer shows its arrows.
                    const hot = fieldAt(graph, xf, at);
                    var zone: number.Zone = .middle;
                    if (hot) |f| zone = zoneAt(fieldRect(&graph.nodes[f.node], f.k, xf), at.x);
                    if (sameRef(hot, self.hot) and zone == self.hot_zone) return .pass;
                    self.hot = hot;
                    self.hot_zone = zone;
                    self.core.redraw(e.window);
                    return .pass;
                }
                p.cur = at;
                const dx = at.x - p.press.x;
                const dy = at.y - p.press.y;
                if (@abs(dx) + @abs(dy) > 3) p.dragged = true;
                switch (p.mode) {
                    .pan => {
                        view.pan_x = p.start_view.pan_x + dx;
                        view.pan_y = p.start_view.pan_y + dy;
                    },
                    .zoom => {
                        view.* = p.start_view;
                        zoomAt(view, r, 1, std.math.pow(f32, 1.005, dx - dy), p.press);
                    },
                    .move => {
                        var tx = dx / xf.s;
                        var ty = dy / xf.s;
                        if (e.modifiers.ctrl) {
                            if (p.hit) |hit| {
                                const n = &graph.nodes[hit];
                                const ox = n.x - p.moved_x;
                                const oy = n.y - p.moved_y;
                                tx = @round((ox + tx) / node_dy) * node_dy - ox;
                                ty = @round((oy + ty) / node_dy) * node_dy - oy;
                            }
                        }
                        const ix = tx - p.moved_x;
                        const iy = ty - p.moved_y;
                        if (ix != 0 or iy != 0) {
                            for (graph.nodes) |*n| {
                                if (!n.selected) continue;
                                n.x += ix;
                                n.y += iy;
                            }
                            p.moved_x = tx;
                            p.moved_y = ty;
                            result.moved = true;
                        }
                    },
                    .value => {
                        const in = &graph.nodes[p.value_node].inputs[p.value_sock];
                        const is_int = in.type == .int;
                        const fac: f32 = if (is_int) 1.0 / 16.0 else if (e.modifiers.shift) 0.001 else 0.01;
                        var v = p.value_start + dx * fac;
                        if (e.modifiers.ctrl) v = if (is_int) 10 * @trunc(v / 10) else @round(v * 10) * 0.1;
                        if (is_int) v = @trunc(v);
                        if (in.value != v) {
                            in.value = v;
                            result.value = true;
                        }
                    },
                    .cut => if (p.cut_len < max_cut) {
                        p.cut[p.cut_len] = at;
                        p.cut_len += 1;
                    },
                    else => {},
                }
            },
            .up, .cancel => {
                if (p.mode == .none or e.button != p.button) return .pass;
                const mode = p.mode;
                p.mode = .none;
                if (e.phase == .cancel) {
                    self.done(e.window, result);
                    return .handled;
                }
                switch (mode) {
                    .link => if (socketAt(graph, xf, at)) |so| {
                        if (so.input == p.link_from_output) {
                            const link: Link = if (p.link_from_output)
                                .{ .from = @intCast(p.link_node), .out = @intCast(p.link_sock), .to = @intCast(so.node), .in = @intCast(so.k) }
                            else
                                .{ .from = @intCast(so.node), .out = @intCast(so.k), .to = @intCast(p.link_node), .in = @intCast(p.link_sock) };
                            if (graph.addLink(link)) result.links = true;
                        }
                    },
                    .move => if (!p.dragged and !p.shift) {
                        selectOnly(graph, p.hit, &result);
                    },
                    // A click on a field without a drag: its arrows step,
                    // its middle opens it for typing.
                    .value => if (!p.dragged) {
                        const ref: SocketRef = .{ .node = p.value_node, .input = true, .k = p.value_sock };
                        const n = &graph.nodes[ref.node];
                        const in = &n.inputs[ref.k];
                        in.value = p.value_start;
                        switch (zoneAt(fieldRect(n, ref.k, xf), at.x)) {
                            .left => in.value = p.value_start - stepOf(in),
                            .right => in.value = p.value_start + stepOf(in),
                            .middle => {
                                self.done(e.window, result);
                                self.beginTyping(e.window, ref, xf);
                                return .handled;
                            },
                        }
                        result.value = true;
                    },
                    .box => if (!p.dragged) {
                        selectOnly(graph, null, &result);
                    } else {
                        const x0 = xf.gx(@min(p.press.x, at.x));
                        const x1 = xf.gx(@max(p.press.x, at.x));
                        const y0 = xf.gy(@min(p.press.y, at.y));
                        const y1 = xf.gy(@max(p.press.y, at.y));
                        for (graph.nodes, 0..) |*n, j| {
                            const inside = n.x < x1 and n.x + n.width > x0 and n.y < y1 and n.y + n.height() > y0;
                            if (inside) select(graph, j, true, &result) else if (!p.shift) select(graph, j, false, &result);
                        }
                    },
                    .cut => {
                        var kept: usize = 0;
                        for (graph.activeLinks()) |l| {
                            var cut = false;
                            if (linkEnds(graph, xf, l)) |ends| {
                                var pts: [link_resol + 1]Point = undefined;
                                bezierPoints(ends[0], ends[1], &pts);
                                outer: for (0..link_resol) |a| {
                                    for (0..p.cut_len -| 1) |b| {
                                        if (segmentsCross(pts[a], pts[a + 1], p.cut[b], p.cut[b + 1])) {
                                            cut = true;
                                            break :outer;
                                        }
                                    }
                                }
                            }
                            if (!cut) {
                                graph.links[kept] = l;
                                kept += 1;
                            }
                        }
                        if (kept != graph.link_count) {
                            graph.link_count = kept;
                            result.links = true;
                        }
                    },
                    else => {},
                }
            },
            else => return .pass,
        }
        self.done(e.window, result);
        return .handled;
    }

    /// A wheel zooms; a touchpad's two-finger scroll pans, and zooms with
    /// Ctrl held, as in a web browser.
    fn onScroll(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Editor, user_data);
        // The editor over a field would be left behind by the view.
        self.overlay.finish(e.window, true, true);
        const view = &self.graph.view;
        const size = siv.nodeGetRect(node) catch return .pass;
        const r: Rect = .{ .x = 0, .y = 0, .w = size.width, .h = size.height };
        const at = self.pointer;
        const touchpad = e.scroll_source == .finger or e.scroll_source == .continuous;
        if (touchpad) {
            if (e.modifiers.ctrl) {
                zoomAt(view, r, 1, std.math.pow(f32, 1.25, -e.dy / 80.0), at);
            } else {
                view.pan_x -= e.dx;
                view.pan_y -= e.dy;
            }
        } else {
            const step = 2 * theme.unit;
            const up = e.dy < 0;
            if (e.dy == 0) {
                if (e.dx == 0) return .pass;
                view.pan_x += if (e.dx < 0) step else -step;
            } else if (e.modifiers.ctrl) {
                view.pan_x += if (up) step else -step;
            } else if (e.modifiers.shift) {
                view.pan_y += if (up) step else -step;
            } else {
                zoomAt(view, r, 1, if (up) 1.25 else 0.8, at);
            }
        }
        self.core.redraw(e.window);
        return .handled;
    }

    /// A touchpad pinch zooms about the pointer.  Its scale is relative to
    /// where the pinch began.
    fn onGesture(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Editor, user_data);
        if (e.gesture != .pinch) return .pass;
        const view = &self.graph.view;
        const p = &self.p;
        switch (e.phase) {
            .begin => p.pinch_zoom = view.zoom,
            .move => {
                const size = siv.nodeGetRect(node) catch return .pass;
                const start = p.pinch_zoom orelse view.zoom;
                p.pinch_zoom = start;
                if (e.scale > 0) {
                    zoomAt(view, .{ .x = 0, .y = 0, .w = size.width, .h = size.height }, 1, start * e.scale / view.zoom, self.pointer);
                    // The fingers' motion pans, as it does on a map.
                    view.pan_x += e.dx;
                    view.pan_y += e.dy;
                }
                self.core.redraw(e.window);
            },
            else => p.pinch_zoom = null,
        }
        return .handled;
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Editor, user_data);
        if (!e.flags.pressed) return .pass;
        const graph = self.graph;
        const p = &self.p;
        var result: Changed = .{};
        const letter: u8 = switch (@backingInt(e.shortcut_key)) {
            'a'...'z' => |c| @intCast(c),
            'A'...'Z' => |c| @intCast(c + 32),
            else => 0,
        };
        if (e.keysym == .delete or (letter == 'x' and !e.modifiers.ctrl)) {
            result.delete_requested = true;
        } else if (letter == 'a' and !e.modifiers.ctrl) {
            for (0..graph.nodes.len) |j| select(graph, j, !e.modifiers.alt, &result);
        } else if (e.keysym == .home) {
            viewAll(graph, .{ .w = self.w, .h = self.h });
        } else if (letter == 'h' and !e.modifiers.ctrl) {
            for (graph.nodes) |*n| {
                if (n.selected) n.collapsed = !n.collapsed;
            }
        } else if (e.keysym == .escape and p.mode != .none) {
            switch (p.mode) {
                .move => for (graph.nodes) |*n| {
                    if (!n.selected) continue;
                    n.x -= p.moved_x;
                    n.y -= p.moved_y;
                },
                .pan, .zoom => graph.view = p.start_view,
                .value => graph.nodes[p.value_node].inputs[p.value_sock].value = p.value_start,
                else => {},
            }
            p.mode = .none;
        } else return .pass;
        self.done(e.window, result);
        return .handled;
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Editor, user_data);
        const ctx: Ctx = .{ .d = d };
        const t = &state.theme;
        const graph = self.graph;
        const p = &self.p;
        self.w = w;
        self.h = h;
        const r = self.rect();
        // Frame the graph the first time the editor has a size, unless the
        // application set a view.
        if (!p.framed and w > 2 * theme.unit) {
            p.framed = true;
            const v = graph.view;
            if (v.pan_x == 0 and v.pan_y == 0 and v.zoom == 1) viewAll(graph, .{ .w = w, .h = h });
        }
        const view = graph.view;
        const xf: Xform = .init(r, 1, view);
        ctx.fillRect(r, t.node_back);
        drawGrid(ctx, r, xf, view.zoom, t.node_grid);

        // Links go under the nodes.
        var wire = t.node_wire;
        wire.a = 255;
        for (graph.activeLinks()) |l| {
            const ends = linkEnds(graph, xf, l) orelse continue;
            const from = &graph.nodes[l.from];
            if (l.out >= from.outputs.len) continue;
            const hi = from.selected or graph.nodes[l.to].selected;
            drawNoodle(ctx, ends[0], ends[1], from.outputs[l.out].type.tint(), hi, view.zoom, wire);
        }
        // The active node is drawn last, on top.
        const fields: FieldState = .{
            .hot = if (p.mode == .none) self.hot else null,
            .zone = self.hot_zone,
            .dragging = if (p.mode == .value and p.dragged) .{ .node = p.value_node, .input = true, .k = p.value_sock } else null,
            .typing = self.typing,
        };
        for (graph.nodes, 0..) |*n, i| {
            if (graph.active != i) drawNode(ctx, graph, n, i, xf, r, fields);
        }
        if (graph.active) |a| {
            if (a < graph.nodes.len) drawNode(ctx, graph, &graph.nodes[a], a, xf, r, fields);
        }

        switch (p.mode) {
            .link => if (p.link_node < graph.nodes.len) {
                const fixed = &graph.nodes[p.link_node];
                const socks_len = if (p.link_from_output) fixed.outputs.len else fixed.inputs.len;
                if (p.link_sock < socks_len) {
                    const ty = if (p.link_from_output) fixed.outputs[p.link_sock].type else fixed.inputs[p.link_sock].type;
                    const f: Point = .{ .x = xf.x(fixed.socketX(!p.link_from_output)), .y = xf.y(fixed.socketY(!p.link_from_output, p.link_sock)) };
                    if (p.link_from_output) drawNoodle(ctx, f, p.cur, ty.tint(), true, view.zoom, wire) else drawNoodle(ctx, p.cur, f, ty.tint(), true, view.zoom, wire);
                }
            },
            .box => if (p.dragged) {
                const br: Rect = .{ .x = @min(p.press.x, p.cur.x), .y = @min(p.press.y, p.cur.y), .w = @abs(p.cur.x - p.press.x), .h = @abs(p.cur.y - p.press.y) };
                ctx.fillRect(br, Color.white.opacity(0.05));
                ctx.strokeRound(br, 0, .none, Color.white.opacity(0.6), 1);
            },
            .cut => if (p.cut_len > 1) {
                ctx.polyline(p.cut[0..p.cut_len], Color.white.opacity(0.7), 1);
            },
            else => {},
        }
    }
};

/// The dot grid of Blender's node editor: levels five times apart, each a
/// fifth of the previous, fading in and out with the zoom.
fn drawGrid(ctx: Ctx, r: Rect, xf: Xform, zoom_in: f32, color: Color) void {
    const grid_subdivisions = 3;
    const zoom = @max(1e-4, zoom_in);
    const min_point: f32 = 2;
    const max_point = 1.5 * min_point;
    const view_level = @log(node_dy / zoom) / @log(5.0);
    const largest: i32 = @intFromFloat(@floor(@max(0, view_level)));
    var level_offset: i32 = 0;
    while (level_offset <= grid_subdivisions) : (level_offset += 1) {
        const level = largest - level_offset;
        if (level < 0) break;
        const level_scale = std.math.pow(f32, 5, @floatFromInt(level));
        const precise = min_point * level_scale * zoom;
        const drawn = @ceil(std.math.clamp(precise, min_point, max_point));
        const alpha = (precise / drawn) * (precise / drawn);
        const cutoff = 0.01;
        if (alpha < cutoff) break;
        const alpha_clamped = std.math.clamp((1 + cutoff) * alpha - cutoff, 0, 1);
        const fade: f32 = if (level_offset == grid_subdivisions) 1 - (view_level - @floor(view_level)) else 1;
        const step = node_dy * level_scale * xf.s;
        if (step < 4) continue;
        const dot = color.opacity(alpha_clamped * fade);
        if (dot.a == 0) continue;
        const ox = @mod(xf.origin.x - r.x, step);
        const oy = @mod(xf.origin.y - r.y, step);
        // All of a level's dots are one path, filled once.
        var y = r.y + oy - step;
        while (y < r.y + r.h + step) : (y += step) {
            var x = r.x + ox - step;
            while (x < r.x + r.w + step) : (x += step) {
                siv.drawRect(ctx.d, .{ .x = @round(x - drawn / 2), .y = @round(y - drawn / 2), .width = drawn, .height = drawn });
            }
        }
        siv.drawFill(ctx.d, .{ .color = dot.toSiv() }, .{});
    }
}

fn drawSocket(ctx: Ctx, c: Point, ty: SocketType, s: f32, wire: Color) void {
    const radius = sock_size * s;
    ctx.circle(c, radius + 1, wire);
    ctx.circle(c, radius, ty.tint());
}

/// Which input field the pointer is on, is dragging, or is typing in.
const FieldState = struct {
    hot: ?SocketRef = null,
    zone: number.Zone = .middle,
    dragging: ?SocketRef = null,
    typing: ?SocketRef = null,
};

fn drawNode(ctx: Ctx, graph: *const Graph, n: *const Node, index: usize, xf: Xform, clip: Rect, hover: FieldState) void {
    const t = &state.theme;
    const s = xf.s;
    const r: Rect = .{ .x = xf.x(n.x), .y = xf.y(n.y), .w = n.width * s, .h = n.height() * s };
    if (r.x > clip.x + clip.w or r.y > clip.y + clip.h or r.x + r.w < clip.x or r.y + r.h < clip.y) return;
    const hh = node_dy * s;
    const rad = basis_rad * s;

    ctx.fillRound(.{ .x = r.x - s, .y = r.y + s, .w = r.w + 2 * s, .h = r.h + 2 * s }, rad + s, .all, Color.black.opacity(0.25));
    ctx.fillRound(r, rad, .all, t.node_body);
    var head = n.color;
    head.a = 255;
    ctx.fillRound(.{ .x = r.x, .y = r.y, .w = r.w, .h = hh }, rad, if (n.collapsed) .all else .top, head);
    const active = graph.active == index and n.selected;
    const line = if (active) t.node_active else if (n.selected) t.node_selected else t.node_outline;
    const lw: f32 = if (n.selected) 1.5 else 1;
    ctx.strokeRound(r.inset(lw * 0.5), rad, .all, line, lw);

    const text_color: Color = .gray(230);
    ctx.chevron(.{ .x = r.x + 0.5 * theme.unit * s, .y = r.y + hh * 0.5 }, 0.4 * theme.unit * s, if (n.collapsed) .right else .bottom, text_color.opacity(0.8));
    // Text is unreadable and costly when zoomed far out.
    const labels = s > 0.3;
    if (labels) {
        ctx.textScaled(.{ .x = r.x + theme.unit * s, .y = r.y, .w = @max(0, r.w - 1.2 * theme.unit * s), .h = hh }, n.label, text_color, .left, s);
    }

    var wire = t.node_wire;
    wire.a = 255;
    inline for (.{ false, true }) |input| {
        const count = if (input) n.inputs.len else n.outputs.len;
        for (0..count) |k| {
            const name = if (input) n.inputs[k].name else n.outputs[k].name;
            const ty = if (input) n.inputs[k].type else n.outputs[k].type;
            const cy = xf.y(n.socketY(input, k));
            if (!n.collapsed and labels) {
                const m = node_dys * s;
                const row: Rect = .{ .x = r.x + m, .y = cy - hh * 0.5, .w = @max(0, r.w - 2 * m), .h = hh };
                const value: ?f32 = if (input) n.inputs[k].value else null;
                if (value != null and graph.inputLink(index, k) == null) {
                    // An unlinked input shows its value in a number field.
                    const here: SocketRef = .{ .node = index, .input = true, .k = k };
                    if (Editor.sameRef(hover.typing, here)) {
                        // Being typed in: a text field, under the editor.
                        var tf = draw.widgetState(t.textfield, .{ .select = true });
                        tf.swapShade();
                        var tb: draw.Base = .init(row, tf.radius() * s, .all);
                        tb.emboss = false;
                        tb.draw(ctx, tf);
                        drawSocket(ctx, .{ .x = r.x, .y = cy }, ty, s, wire);
                        continue;
                    }
                    const is_hot = Editor.sameRef(hover.hot, here);
                    const flags: draw.Flags = .{ .hover = is_hot or Editor.sameRef(hover.dragging, here), .select = Editor.sameRef(hover.dragging, here) };
                    const colors = draw.widgetState(t.num, flags);
                    number.drawNumberBase(ctx, row, colors.radius() * s, .all, false, colors, flags, if (is_hot) hover.zone else .middle, Editor.handleWidth(row));
                    var buf: [32]u8 = undefined;
                    const shown = if (ty == .int)
                        std.fmt.bufPrint(&buf, "{d}", .{@as(i64, @intFromFloat(value.?))}) catch ""
                    else
                        std.fmt.bufPrint(&buf, "{d:.3}", .{value.?}) catch "";
                    // Inset as a number field's text is, clear of the arrows.
                    const pad = (@floor(0.425 * node_dy) + 0.4 * theme.unit) * s;
                    const tr: Rect = .{ .x = row.x + pad, .y = row.y, .w = @max(0, row.w - 2 * pad), .h = row.h };
                    const vw = state.textWidth(shown) * s;
                    ctx.textScaled(.{ .x = tr.x, .y = tr.y, .w = @max(0, tr.w - vw - 0.4 * theme.unit * s), .h = tr.h }, name, colors.text, .left, s);
                    ctx.textScaled(tr, shown, colors.text, .right, s);
                } else {
                    ctx.textScaled(row, name, t.text, if (input) .left else .right, s);
                }
            }
            drawSocket(ctx, .{ .x = if (input) r.x else r.x + r.w, .y = cy }, ty, s, wire);
        }
    }
}

/// The node editor for `graph`, which must outlive it.  Give it a size
/// with `siv.setLayout`; it fills what it is offered.
pub const NodeEditorOptions = struct {
    /// The graph it shows and edits.  Borrowed: must outlive the widget.
    graph: *Graph,
};

pub fn nodeEditor(txn: siv.Txn, parent: siv.Node, opts: NodeEditorOptions) siv.Node {
    const graph = opts.graph;
    // A stack, so an editor can sit over a field while its value is typed.
    const root = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    if (root == .null) return root;
    const node = siv.canvas(txn, root, .{});
    const self = widget.create(Editor, txn, node, "Node Editor") orelse return .null;
    self.core.root = root;
    self.graph = graph;
    siv.setCanvas(txn, node, .{ .user_data = self, .draw = Editor.drawFn, .measure = Editor.measure });
    siv.setSemantics(txn, node, .{ .role = .canvas, .label = "Node Editor", .flags = .{ .focusable = true } });
    siv.setVisual(txn, node, .{ .flags = .{ .no_focus_ring = true } });
    siv.onDefault(txn, node, .pointer, Editor.onPointer, null, self);
    siv.onDefault(txn, node, .scroll, Editor.onScroll, null, self);
    siv.onDefault(txn, node, .gesture, Editor.onGesture, null, self);
    siv.onDefault(txn, node, .key, Editor.onKey, null, self);
    return root;
}

/// Redraws the editor after the application changed the graph.
pub fn invalidate(txn: siv.Txn, editor: siv.Node) void {
    siv.invalidate(txn, siv.nodeGetRelated(editor, .first_child));
}

/// What a `change` event from the editor reports.
pub fn changedOf(e: *const siv.Event) Changed {
    return @bitCast(e.index);
}

test "links: an input takes one link" {
    var nodes = [_]Node{ .{ .label = "a", .x = 0, .y = 0 }, .{ .label = "b", .x = 200, .y = 0 }, .{ .label = "c", .x = 0, .y = 100 } };
    var links: [8]Link = undefined;
    var g: Graph = .{ .nodes = &nodes, .links = &links };
    try std.testing.expect(g.addLink(.{ .from = 0, .out = 0, .to = 1, .in = 0 }));
    try std.testing.expect(g.addLink(.{ .from = 2, .out = 0, .to = 1, .in = 0 }));
    try std.testing.expectEqual(1, g.link_count);
    try std.testing.expectEqual(2, g.activeLinks()[0].from);
    try std.testing.expect(!g.addLink(.{ .from = 1, .out = 0, .to = 1, .in = 1 }));
    g.unlinkNode(0);
    try std.testing.expectEqual(1, g.activeLinks()[0].from);
}
