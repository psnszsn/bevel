//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const h = @import("harness.zig");

const N = bevel.nodes;

var b_in = [_]N.Socket{ .{ .name = "In" }, .{ .name = "Fac", .value = 0.5 } };
var nodes = [_]N.Node{
    .{ .label = "A", .x = 0, .y = 0, .outputs = &.{.{ .name = "Out" }} },
    .{ .label = "B", .x = 220, .y = 0, .inputs = &b_in },
};
var links: [8]N.Link = undefined;
var graph: N.Graph = .{ .nodes = &nodes, .links = &links };

const Seen = struct {
    changed: N.Changed = .{},

    fn handler(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self: *Seen = @ptrCast(@alignCast(user_data));
        const c = N.changedOf(e);
        inline for (.{ "links", "moved", "selection", "value", "delete_requested" }) |f| {
            if (@field(c, f)) @field(self.changed, f) = true;
        }
        return .handled;
    }
};

const Fixture = struct {
    t: h.Harness,
    seen: Seen = .{},
    bounds: siv.Rect = .{},

    fn init(self: *Fixture) !void {
        self.t = try h.Harness.init();
        self.seen = .{};
        graph.link_count = 0;
        graph.active = null;
        graph.view = .{ .pan_x = 20, .pan_y = 20 };
        nodes[0].x = 0;
        nodes[0].y = 0;
        nodes[0].selected = false;
        nodes[1].selected = false;
        b_in[1].value = 0.5;
        const txn = try siv.txnBegin(self.t.window);
        const editor = bevel.nodeEditor(txn, self.t.page, .{ .graph = &graph });
        siv.setLayout(txn, editor, .{ .height = .{ .unit = .px, .value = 300 } });
        siv.on(txn, editor, .change, Seen.handler, null, &self.seen);
        try siv.txnCommit(txn);
        try self.t.settle();
        self.bounds = (try self.t.find(.canvas, "Node Editor")).bounds;
    }

    /// A graph point in window coordinates.
    fn at(self: *const Fixture, x: f32, y: f32) [2]f32 {
        return .{
            self.bounds.x + graph.view.pan_x + x * graph.view.zoom,
            self.bounds.y + graph.view.pan_y + y * graph.view.zoom,
        };
    }

    fn drag(self: *Fixture, from: [2]f32, to: [2]f32, button: siv.PointerButton) !void {
        const win = self.t.window;
        try siv.testPointerMove(win, from[0], from[1]);
        try siv.testPointerButton(win, button, true);
        for (1..6) |i| {
            const f = @as(f32, @floatFromInt(i)) / 5;
            try siv.testPointerMove(win, from[0] + (to[0] - from[0]) * f, from[1] + (to[1] - from[1]) * f);
        }
        try siv.testPointerButton(win, button, false);
        try self.t.settle();
    }
};

test "node editor: link, move, pick up a link" {
    var f: Fixture = undefined;
    try f.init();
    defer f.t.deinit();

    // Socket rows start 25 units down and are 22 apart: A's output is row
    // 0, B's first input is row 0 of its own.
    try f.drag(f.at(140, 35), f.at(220, 35), .primary);
    try std.testing.expectEqual(1, graph.link_count);
    try std.testing.expectEqual(N.Link{ .from = 0, .out = 0, .to = 1, .in = 0 }, graph.activeLinks()[0]);
    try std.testing.expect(f.seen.changed.links);

    // Dragging the header moves the node and selects it.
    const head = f.at(70, 10);
    try f.drag(head, .{ head[0] + 40, head[1] + 30 }, .primary);
    try std.testing.expectApproxEqAbs(40, nodes[0].x, 0.5);
    try std.testing.expectApproxEqAbs(30, nodes[0].y, 0.5);
    try std.testing.expect(nodes[0].selected);
    try std.testing.expect(f.seen.changed.moved and f.seen.changed.selection);

    // Dragging the linked input away drops the link.
    const in = f.at(220, 35);
    try f.drag(in, .{ in[0] + 5, in[1] + 120 }, .primary);
    try std.testing.expectEqual(0, graph.link_count);
}

test "node editor: dragging an input's field changes its value" {
    var f: Fixture = undefined;
    try f.init();
    defer f.t.deinit();
    // The editor is 300 wide, so only the start of B's field is inside it.
    const field = f.at(220 + 40, 25 + 22 + 10);
    try f.drag(field, .{ field[0] + 50, field[1] }, .primary);
    try std.testing.expectApproxEqAbs(1.0, b_in[1].value.?, 0.001);
    try std.testing.expect(f.seen.changed.value);
}

test "node editor: middle drag pans, the wheel zooms about the pointer" {
    var f: Fixture = undefined;
    try f.init();
    defer f.t.deinit();
    const empty = f.at(100, 200);
    try f.drag(empty, .{ empty[0] + 30, empty[1] - 10 }, .middle);
    try std.testing.expectApproxEqAbs(50, graph.view.pan_x, 0.01);
    try std.testing.expectApproxEqAbs(10, graph.view.pan_y, 0.01);

    const p = f.at(100, 50);
    try siv.testPointerMove(f.t.window, p[0], p[1]);
    try siv.testScroll(f.t.window, 0, -1);
    try f.t.settle();
    try std.testing.expect(graph.view.zoom > 1);
    // The graph point under the pointer has not moved.
    const after = f.at(100, 50);
    try std.testing.expectApproxEqAbs(p[0], after[0], 0.5);
    try std.testing.expectApproxEqAbs(p[1], after[1], 0.5);
}

test "node editor: keys select all and ask to delete" {
    var f: Fixture = undefined;
    try f.init();
    defer f.t.deinit();
    const empty = f.at(100, 200);
    try siv.testClick(f.t.window, empty[0], empty[1], .primary);
    try siv.testKey(f.t.window, @fromBackingInt('a'), .{}, "a");
    try f.t.settle();
    try std.testing.expect(nodes[0].selected and nodes[1].selected);
    try siv.testKey(f.t.window, @fromBackingInt('x'), .{}, "x");
    try f.t.settle();
    try std.testing.expect(f.seen.changed.delete_requested);
}

test "node editor: a field's arrows step and its middle takes a typed value" {
    var f: Fixture = undefined;
    try f.init();
    defer f.t.deinit();
    const win = f.t.window;
    // B's Fac field starts 10 units into the node and is 20 tall.
    const right = f.at(220 + 10 + 3, 25 + 22 + 10);
    try siv.testClick(win, right[0], right[1], .primary);
    try f.t.settle();
    // That was the left arrow: one step of 0.1 down.
    try std.testing.expectApproxEqAbs(0.4, b_in[1].value.?, 1e-5);
    try std.testing.expect(f.seen.changed.value);

    const middle = f.at(220 + 50, 25 + 22 + 10);
    try siv.testClick(win, middle[0], middle[1], .primary);
    try f.t.settle();
    _ = try f.t.find(.text_input, "Node Editor");
    try siv.testType(win, "2.5");
    try siv.testKey(win, .@"return", .{}, "\r");
    try f.t.settle();
    try std.testing.expectEqual(2.5, b_in[1].value.?);
    try std.testing.expectError(error.NodeNotFound, f.t.find(.text_input, "Node Editor"));

    // Escape keeps the value.
    try siv.testClick(win, middle[0], middle[1], .primary);
    try f.t.settle();
    try siv.testType(win, "9");
    try siv.testKey(win, .escape, .{}, "");
    try f.t.settle();
    try std.testing.expectEqual(2.5, b_in[1].value.?);
}
