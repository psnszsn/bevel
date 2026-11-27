//! A siv editor laid over a widget while its value is typed.
//!
//! The editor goes in the widget's root, which is a stack (`face.zig`), or
//! at a place given over a canvas (`beginAt`, the node editor).  Enter or
//! losing focus accepts the text, Escape drops it.
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");

/// Called when editing ends, with the text if it was accepted.
pub const EndFn = *const fn (ctx: ?*anyopaque, window: siv.Window, text: ?[]const u8) void;

pub const max_text = 256;

/// Where the editor goes when it does not cover the whole widget: a
/// rectangle of the widget, with the text scaled (a zoomed canvas).
pub const Place = struct {
    rect: draw.Rect,
    scale: f32 = 1,
};

pub const Overlay = struct {
    node: siv.Node = .null,
    core: ?*const widget.Core = null,
    ctx: ?*anyopaque = null,
    end_fn: ?EndFn = null,
    ending: bool = false,

    pub fn active(self: *const Overlay) bool {
        return self.node != .null;
    }

    /// Shows the editor with `text` selected and focuses it.
    pub fn begin(self: *Overlay, window: siv.Window, core: *const widget.Core, text: []const u8, color: draw.Color, ctx: ?*anyopaque, end_fn: EndFn) void {
        self.beginAt(window, core, text, color, ctx, end_fn, null);
    }

    pub fn beginAt(self: *Overlay, window: siv.Window, core: *const widget.Core, text: []const u8, color: draw.Color, ctx: ?*anyopaque, end_fn: EndFn, place: ?Place) void {
        if (self.active()) return;
        const txn = siv.txnBegin(window) catch return;
        const ed = siv.editor(txn, core.root, .{});
        siv.setText(txn, ed, text);
        siv.setTextStyle(txn, ed, .{
            .family = theme.font_family,
            .font_size = theme.font_size * (if (place) |p| p.scale else 1),
            .color = color.toSiv(),
            .flags = .{ .no_wrap = true },
        });
        if (place) |p| {
            const pad = 0.4 * theme.unit * p.scale;
            siv.setLayout(txn, ed, .{
                .width = .{ .unit = .px, .value = p.rect.w },
                .padding = .{ .start = pad, .end = pad, .top = (p.rect.h - state.lineHeight() * p.scale) / 2 },
                .inset_start = p.rect.x,
                .inset_top = p.rect.y,
                .align_x = .start,
                .align_y = .start,
                .flags = .{ .inset_start = true, .inset_top = true },
            });
        } else {
            const top = @floor((core.height - state.lineHeight()) / 2);
            siv.setLayout(txn, ed, .{
                .padding = .{ .start = theme.pad, .end = theme.pad, .top = top },
                .align_x = .stretch,
                .align_y = .start,
            });
        }
        siv.setVisual(txn, ed, .{ .flags = .{ .no_focus_ring = true } });
        siv.setSemantics(txn, ed, .{ .role = .text_input, .label = core.label, .flags = .{ .focusable = true } });
        siv.setSelection(txn, ed, @intCast(text.len), 0);
        siv.on(txn, ed, .key, onKey, null, self);
        siv.on(txn, ed, .focus, onFocus, null, self);
        // The widget shows that it is being typed in.
        self.* = .{ .node = ed, .core = core, .ctx = ctx, .end_fn = end_fn };
        core.refresh(txn);
        siv.txnCommit(txn) catch {
            self.* = .{};
            return;
        };
        siv.nodeFocus(ed) catch {};
    }

    /// Removes the editor and reports the text, or null if dropped.
    pub fn finish(self: *Overlay, window: siv.Window, accept: bool, refocus: bool) void {
        if (!self.active() or self.ending) return;
        self.ending = true;
        var buf: [max_text]u8 = undefined;
        const n = @min(siv.nodeGetText(self.node, &buf) catch 0, buf.len);
        const core = self.core.?;
        const end_fn = self.end_fn.?;
        const ctx = self.ctx;
        const node = self.node;
        self.* = .{};
        if (siv.txnBegin(window)) |txn| {
            siv.remove(txn, node);
            core.refresh(txn);
            siv.txnCommit(txn) catch {};
        } else |_| {}
        if (refocus) siv.nodeFocus(core.node) catch {};
        end_fn(ctx, window, if (accept) buf[0..n] else null);
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self: *Overlay = @ptrCast(@alignCast(user_data));
        if (!e.flags.pressed) return .stop;
        switch (e.keysym) {
            .@"return", .kp_enter => self.finish(e.window, true, true),
            .escape => self.finish(e.window, false, true),
            // Keep typing away from the window's shortcuts; the editor
            // still gets the key.
            else => return .stop,
        }
        return .handled;
    }

    fn onFocus(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self: *Overlay = @ptrCast(@alignCast(user_data));
        if (!e.flags.gained) self.finish(e.window, true, false);
        return .pass;
    }
};
