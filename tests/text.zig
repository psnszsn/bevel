//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const bevel = @import("bevel");
const h = @import("harness.zig");

const Seen = struct {
    changes: u32 = 0,
    enters: u32 = 0,
    buf: [64]u8 = undefined,
    len: usize = 0,

    fn onChange(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self: *Seen = @ptrCast(@alignCast(user_data));
        const text = bevel.widget.eventText(e);
        self.changes += 1;
        self.len = @min(text.len, self.buf.len);
        @memcpy(self.buf[0..self.len], text[0..self.len]);
        return .handled;
    }

    fn onEnter(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
        const self: *Seen = @ptrCast(@alignCast(user_data));
        self.enters += 1;
        return .handled;
    }
};

test "text field: typing reports the text, Enter activates" {
    var t = try h.Harness.init();
    defer t.deinit();
    var seen: Seen = .{};
    const txn = try siv.txnBegin(t.window);
    const field = bevel.textField(txn, t.page, .{ .label = "Name", .text = "Cube" });
    siv.on(txn, field, .change, Seen.onChange, null, &seen);
    siv.on(txn, field, .activate, Seen.onEnter, null, &seen);
    try siv.txnCommit(txn);
    try t.settle();

    // Focusing the field focuses its editor.
    try siv.nodeFocus(field);
    try siv.testKey(t.window, .end, .{}, "");
    try siv.testType(t.window, ".001");
    try t.settle();
    try std.testing.expectEqualStrings("Cube.001", seen.buf[0..seen.len]);
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("Cube.001", bevel.fieldText(field, &buf));

    try siv.testKey(t.window, .@"return", .{}, "\r");
    try t.settle();
    try std.testing.expectEqual(1, seen.enters);
    try std.testing.expectEqualStrings("Cube.001", bevel.fieldText(field, &buf));
}

test "search field: the clear button empties it" {
    var t = try h.Harness.init();
    defer t.deinit();
    var seen: Seen = .{};
    const txn = try siv.txnBegin(t.window);
    const field = bevel.searchField(txn, t.page, .{ .text = "mat" });
    siv.on(txn, field, .change, Seen.onChange, null, &seen);
    try siv.txnCommit(txn);
    try t.settle();

    const b = (try t.find(.text_input, "Search")).bounds;
    try siv.testClick(t.window, 300 - 8, b.y + 10, .primary);
    try t.settle();
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("", bevel.fieldText(field, &buf));
    try std.testing.expectEqual(1, seen.changes);
    try std.testing.expectEqual(0, seen.len);
}
