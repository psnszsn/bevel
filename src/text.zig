//! Text and search fields: Blender's text field look around a siv editor,
//! which brings the caret, selection, clipboard, undo and input methods.
//!
//! The returned node reports `change` when the text changes (the event's
//! `text` is the new text) and `activate` when Enter is pressed in a
//! single-line field.  Read and set the text with `fieldText` and
//! `setFieldText`.
//!
//! Ported from BUI kit/intern/kit_widgets.c, which follows Blender's
//! interface_widgets.cc (widget_textbut).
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
const Face = face.Face;
const Rect = draw.Rect;
const Ctx = draw.Ctx;

pub const TextFieldOptions = struct {
    text: []const u8 = "",
    /// Shown dimmed while the field is empty.
    placeholder: []const u8 = "",
    /// The accessible name.
    label: []const u8 = "",
    icon: icons.Icon = .none,
    /// Show an X that empties the field.
    clear_button: bool = false,
    /// Show dots instead of the text.
    masked: bool = false,
    /// More than one makes a multi-line field this many lines tall.
    lines: u8 = 1,
    disabled: bool = false,
};

const TextField = struct {
    core: Core = .{},
    face: Face = .{},
    editor: siv.Node = .null,
    placeholder: []const u8 = "",
    icon: icons.Icon = .none,
    clear_button: bool = false,
    multiline: bool = false,
    focused: bool = false,
    empty: bool = true,
    hover_clear: bool = false,
    /// Under the editor: the icon, the placeholder and the clear button.
    icon_node: siv.Node = .null,
    placeholder_node: siv.Node = .null,
    clear_node: siv.Node = .null,

    fn clearRect(self: *const TextField, w: f32) Rect {
        return .{ .x = w - theme.unit, .y = 0, .w = theme.unit, .h = self.core.height };
    }

    pub fn apply(self: *TextField, txn: siv.Txn) void {
        const colors = draw.widgetState(state.theme.textfield, .{
            .hover = self.core.hover and !self.focused and !self.core.disabled,
            .select = self.focused,
            .disabled = self.core.disabled,
        });
        face.style(txn, &self.core, self.face, .{ .colors = colors, .padding = .{ .start = if (self.icon != .none) 0 else self.textStart() } });
        face.setIcon(txn, self.icon_node, self.icon, colors.text.opacity(0.8));
        face.setTextColor(txn, self.placeholder_node, colors.text.opacity(0.5), .left);
        // Emptied rather than hidden: it keeps the clear button at the end.
        siv.setHidden(txn, self.placeholder_node, false);
        siv.setText(txn, self.placeholder_node, if (self.empty) self.placeholder else "");
        face.setIcon(txn, self.clear_node, if (self.clear_button and !self.empty) .panel_close else .none, colors.text.opacity(if (self.hover_clear) 1.0 else 0.6));
        if (self.editor != .null) {
            const top = if (self.multiline) 0.2 * theme.unit else @floor((self.core.height - state.lineHeight()) / 2);
            siv.setLayout(txn, self.editor, .{
                .padding = .{
                    .start = self.textStart(),
                    .end = if (self.clear_button) theme.unit else 0.75 * theme.pad,
                    .top = top,
                },
                .min_height = self.core.height,
                .align_x = .stretch,
                .align_y = .start,
            });
            siv.setSemantics(txn, self.editor, .{ .role = .text_input, .label = self.core.label, .flags = .{ .focusable = !self.core.disabled, .disabled = self.core.disabled } });
        }
    }

    /// The accessible name.
    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(TextField, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(TextField, user_data);
        self.icon = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }

    fn textStart(self: *const TextField) f32 {
        return if (self.icon != .none) theme.unit else 0.75 * theme.pad;
    }

    fn redraw(self: *TextField, window: siv.Window) void {
        self.core.redraw(window);
    }

    /// The icon, the placeholder and the clear button, each on the first
    /// line as Blender draws them.
    fn buildContent(self: *TextField, txn: siv.Txn) void {
        const base = self.face.base;
        const line_h = theme.unit;
        const icon_pad = 0.5 * (line_h - theme.icon_size);
        self.icon_node = face.icon(txn, base);
        siv.setDefaultLayout(txn, self.icon_node, .{ .padding = .{ .start = icon_pad, .end = icon_pad, .top = icon_pad } });
        self.placeholder_node = face.textGrow(txn, base, self.placeholder);
        const text_top = @floor((line_h - state.lineHeight()) / 2);
        siv.setDefaultLayout(txn, self.placeholder_node, .{ .grow = 1, .shrink = 1, .padding = .{ .end = theme.pad, .top = text_top } });
        if (self.clear_button) {
            self.clear_node = face.icon(txn, base);
            const top = @round(0.5 * (self.core.height - theme.icon_size));
            siv.setDefaultLayout(txn, self.clear_node, .{ .padding = .{ .start = icon_pad, .end = icon_pad, .top = top } });
        }
    }

    fn report(self: *TextField, text: []const u8) void {
        _ = siv.nodeEmit(self.core.root, .{ .type = .change, .text = text, .target = self.core.root }) catch {};
    }

    fn onEditChange(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(TextField, user_data);
        const text = widget.eventText(e);
        const empty = text.len == 0;
        if (empty != self.empty) {
            self.empty = empty;
            self.redraw(e.window);
        }
        self.report(text);
        return .pass;
    }

    fn onEditFocus(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(TextField, user_data);
        self.focused = e.flags.gained;
        self.redraw(e.window);
        return .pass;
    }

    fn onEditKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(TextField, user_data);
        if (!e.flags.pressed) return .stop;
        switch (e.keysym) {
            .@"return", .kp_enter => {
                if (self.multiline) return .stop;
                _ = siv.nodeEmit(self.core.root, .{ .type = .activate, .target = self.core.root }) catch {};
                return .handled;
            },
            // Escape and Tab leave the field; everything else is typing.
            .escape, .tab, .iso_left_tab => return .pass,
            // A single line has no use for these: a list under the field
            // (menu search) moves its highlight with them.
            .up, .down => return if (self.multiline) .stop else .pass,
            else => return .stop,
        }
    }

    /// On the root: hover, and presses on the clear button.
    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(TextField, user_data);
        if (self.core.disabled) return .pass;
        const rect = siv.nodeGetRect(node) catch return .pass;
        var changed = false;
        switch (e.phase) {
            .enter => {
                self.core.hover = true;
                changed = true;
            },
            .leave => {
                self.core.hover = false;
                self.hover_clear = false;
                changed = true;
            },
            else => {},
        }
        if (self.clear_button and !self.empty and e.phase != .leave) {
            const over = self.clearRect(rect.width).contains(.{ .x = e.x, .y = e.y });
            if (over != self.hover_clear) {
                self.hover_clear = over;
                changed = true;
            }
            if (over and e.phase == .down and e.button == .primary) {
                if (siv.txnBegin(e.window)) |txn| {
                    siv.setText(txn, self.editor, "");
                    self.empty = true;
                    self.hover_clear = false;
                    self.apply(txn);
                    siv.txnCommit(txn) catch {};
                    self.report("");
                    siv.nodeFocus(self.editor) catch {};
                } else |_| {}
                return .handled;
            }
        }
        if (changed) self.redraw(e.window);
        return .pass;
    }

    fn focusNode(user_data: ?*anyopaque, _: siv.Node) callconv(.c) siv.Node {
        return widget.cast(TextField, user_data).editor;
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(TextField, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }
};

pub fn textField(txn: siv.Txn, parent: siv.Node, opts: TextFieldOptions) siv.Node {
    var tail: [256]u8 = undefined;
    const both = std.fmt.bufPrint(&tail, "{s}{s}", .{ opts.label, opts.placeholder }) catch {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    };
    const self = face.leaf(TextField, txn, parent, both, 5 * theme.unit, .{
        .flex = .{ .axis = .row, .align_items = .start },
        .interactive = false,
    }) orelse return .null;
    self.placeholder = self.core.label[opts.label.len..];
    self.core.label = self.core.label[0..opts.label.len];
    self.icon = opts.icon;
    self.clear_button = opts.clear_button;
    self.multiline = opts.lines > 1;
    self.empty = opts.text.len == 0;
    self.core.disabled = opts.disabled;
    const line_h = state.lineHeight();
    if (self.multiline) self.core.height = @as(f32, @floatFromInt(opts.lines)) * line_h + 0.4 * theme.unit;
    self.buildContent(txn);

    const root = self.core.root;
    const ed = siv.editor(txn, root, .{ .multiline = self.multiline, .masked = opts.masked });
    self.editor = ed;
    siv.setText(txn, ed, opts.text);
    // The colour is a token, so the text follows a theme change.
    siv.setTextStyle(txn, ed, .{
        .family = theme.font_family,
        .font_size = theme.font_size,
        .color_token = .view_fg,
        .flags = .{ .no_wrap = !self.multiline },
    });
    siv.setVisual(txn, ed, .{ .flags = .{ .no_focus_ring = true } });
    siv.on(txn, ed, .change, TextField.onEditChange, null, self);
    siv.on(txn, ed, .focus, TextField.onEditFocus, null, self);
    siv.on(txn, ed, .key, TextField.onEditKey, null, self);
    siv.onDefault(txn, root, .pointer, TextField.onPointer, null, self);
    siv.setCursor(txn, root, .text);
    siv.setWidget(txn, root, .{
        .user_data = self,
        .set_label = TextField.setLabel,
        .set_icon = TextField.setIcon,
        .set_disabled = TextField.setDisabled,
        .focus = TextField.focusNode,
    });
    self.apply(txn);
    return root;
}

/// A text field with a magnifier, a "Search" placeholder and a clear button.
pub fn searchField(txn: siv.Txn, parent: siv.Node, opts: TextFieldOptions) siv.Node {
    var o = opts;
    if (o.icon == .none) o.icon = .viewzoom;
    if (o.placeholder.len == 0) o.placeholder = "Search";
    if (o.label.len == 0) o.label = "Search";
    o.clear_button = true;
    return textField(txn, parent, o);
}

fn fieldOf(root: siv.Node) ?*TextField {
    return widget.get(TextField, root);
}

/// Copies the field's text into `buf` and returns it.
pub fn fieldText(field: siv.Node, buf: []u8) []const u8 {
    const self = fieldOf(field) orelse return "";
    const n = siv.nodeGetText(self.editor, buf) catch return "";
    return buf[0..@min(n, buf.len)];
}

/// Replaces the field's text, without a `change` report.
pub fn setFieldText(txn: siv.Txn, field: siv.Node, text: []const u8) void {
    const self = fieldOf(field) orelse {
        siv.txnFail(txn, .error_invalid_argument);
        return;
    };
    siv.setText(txn, self.editor, text);
    self.empty = text.len == 0;
    self.apply(txn);
}
