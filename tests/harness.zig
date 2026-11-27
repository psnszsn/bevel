//! A headless siv application to drive widgets as a user would.
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const build_options = @import("build_options");

pub const Harness = struct {
    app: siv.App,
    window: siv.Window,
    /// A column to build widgets in.
    page: siv.Node = .null,

    pub fn init() !Harness {
        const app = try siv.appCreate(.{
            .backend = .headless,
            .flags = .{ .no_system_fonts = true, .no_system_icons = true, .reduced_motion = true },
        });
        errdefer siv.appDestroy(app);
        try bevel.init(app, .{ .icon_dir = build_options.icon_dir });
        try siv.appSetDefaultFont(app, bevel.metrics.font_family);
        const window = try siv.windowCreate(app, .{ .title = "test", .width = 400, .height = 400 });
        var h: Harness = .{ .app = app, .window = window };
        const txn = try siv.txnBegin(window);
        errdefer siv.txnAbort(txn);
        h.page = bevel.column(txn, siv.windowGetRoot(window), .{});
        siv.setLayout(txn, h.page, .{ .width = .{ .unit = .px, .value = 300 }, .align_x = .start, .align_y = .start });
        try siv.txnCommit(txn);
        return h;
    }

    pub fn deinit(self: *Harness) void {
        siv.appDestroy(self.app);
    }

    pub fn settle(self: *Harness) !void {
        if (!try siv.testSettle(self.app, 5000)) return error.NotSettled;
    }

    pub fn find(self: *Harness, role: siv.Role, name: []const u8) !siv.TestNode {
        return findIn(self.window, role, name);
    }

    pub fn center(self: *Harness, role: siv.Role, name: []const u8) ![2]f32 {
        const b = (try self.find(role, name)).bounds;
        return .{ b.x + b.width / 2, b.y + b.height / 2 };
    }

    pub fn click(self: *Harness, role: siv.Role, name: []const u8) !void {
        const c = try self.center(role, name);
        try siv.testClick(self.window, c[0], c[1], .primary);
        try self.settle();
    }

    pub fn key(self: *Harness, keysym: siv.Key) !void {
        try siv.testKey(self.window, keysym, .{}, "");
        try self.settle();
    }

    /// Prints what a screen reader would read, for a failing test.
    pub fn dump(self: *Harness) void {
        var buf: [8192]u8 = undefined;
        const n = siv.testDump(self.window, &buf) catch return;
        std.debug.print("{s}\n", .{buf[0..@min(n, buf.len)]});
    }
};

pub fn findIn(window: siv.Window, role: siv.Role, name: []const u8) !siv.TestNode {
    var found = false;
    var node: siv.TestNode = .{};
    try siv.testFind(window, .{ .role = role, .name = name }, &found, &node);
    if (!found) return error.NodeNotFound;
    return node;
}

/// Counts events and remembers the last value, as a `siv.on` handler.
pub const Recorder = struct {
    count: u32 = 0,
    value: f64 = 0,
    index: u32 = 0,
    clicks: u32 = 0,

    pub fn handler(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self: *Recorder = @ptrCast(@alignCast(user_data));
        self.count += 1;
        self.value = e.value;
        self.index = e.index;
        self.clicks = e.clicks;
        return .handled;
    }
};
