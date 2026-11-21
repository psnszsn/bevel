//! Rows and columns, labels, buttons, toggles, checkboxes, radio rows,
//! separators and progress bars.
//!
//! Each builder appends a widget under `parent` in the caller's transaction
//! and returns its node (null once the transaction has failed), as siv's own
//! builders do.  Buttons report `activate`; widgets with a value report
//! `change` with the new value, and answer `siv.widgetGetValue` and
//! `siv.widgetSetValue`.
//!
//! Ported from BUI kit/intern/kit_widgets.c, which follows Blender's
//! interface_widgets.cc.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const icons = @import("icons.zig");

const Core = widget.Core;
const Rect = draw.Rect;
const Ctx = draw.Ctx;

/// Vertical gap between widgets in a column that is not joined.
pub const spacing: f32 = 1;

// ---------------------------------------------------------------------------
// Rows and columns

pub const LayoutOptions = struct {
    /// Draw the children joined, sharing outlines (Blender's `align=True`).
    joined: bool = false,
    /// Space between children when not joined.
    gap: ?f32 = null,
};

fn flexLayout(txn: siv.Txn, parent: siv.Node, axis: siv.Axis, opts: LayoutOptions) siv.Node {
    const gap: f32 = if (opts.joined) 0 else opts.gap orelse if (axis == .row) theme.pad / 2 else spacing;
    const node = siv.flex(txn, parent, .{ .axis = axis, .gap = gap, .align_items = if (axis == .column) .stretch else .start });
    if (node == .null) return node;
    const l = widget.create(widget.Layout, txn, node, "") orelse return .null;
    l.axis = axis;
    l.joined = opts.joined;
    const in_row = if (widget.get(widget.Layout, parent)) |pl| pl.axis == .row else false;
    if (in_row) {
        siv.setDefaultLayout(txn, node, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 } });
    } else widget.rigid(txn, node);
    return node;
}

/// A column of widgets, each as wide as the column.
pub fn column(txn: siv.Txn, parent: siv.Node, opts: LayoutOptions) siv.Node {
    return flexLayout(txn, parent, .column, opts);
}

/// A row of widgets sharing its width equally.
pub fn row(txn: siv.Txn, parent: siv.Node, opts: LayoutOptions) siv.Node {
    return flexLayout(txn, parent, .row, opts);
}

// ---------------------------------------------------------------------------
// Label

pub const LabelOptions = struct {
    alignment: draw.Align = .left,
    dim: bool = false,
    icon: icons.Icon = .none,
};

const Label = struct {
    core: Core = .{},
    opts: LabelOptions = .{},

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Label, user_data);
        const ctx: Ctx = .{ .d = d };
        var color = state.theme.text;
        if (self.opts.dim) color = color.opacity(0.6);
        const m = 0.5 * theme.pad;
        var r: Rect = .{ .x = m, .y = 0, .w = w - 2 * m, .h = @min(h, theme.unit) };
        if (self.opts.icon != .none) {
            ctx.icon(self.opts.icon, .{ .x = 0, .y = 0, .w = theme.unit, .h = r.h }, color);
            r.x = theme.unit + 0.25 * theme.pad;
            r.w = w - r.x - m;
        }
        ctx.text(r, self.core.label, color, self.opts.alignment);
    }
};

pub fn label(txn: siv.Txn, parent: siv.Node, text: []const u8, opts: LabelOptions) siv.Node {
    const icon_w: f32 = if (opts.icon != .none) theme.unit else 0;
    const self = widget.leaf(Label, txn, parent, text, icon_w + state.textWidth(text) + theme.pad, Label.drawFn, .{ .interactive = false }) orelse return .null;
    self.opts = opts;
    self.core.emboss = false;
    widget.semantics(txn, &self.core, .label, .{});
    return self.core.node;
}

// ---------------------------------------------------------------------------
// Button

pub const ButtonOptions = struct {
    /// Drawn pressed, as the active tool is.
    selected: bool = false,
    disabled: bool = false,
    /// Without it the button has no outline or fill until hovered.
    emboss: bool = true,
    alignment: draw.Align = .center,
    /// The dialog's default action, drawn highlighted.
    active_default: bool = false,
    icon: icons.Icon = .none,
};

/// Width a widget with `text` and maybe an icon needs.
pub fn labelWidth(text: []const u8, icon: icons.Icon) f32 {
    const icon_w: f32 = if (icon != .none) theme.unit else 0;
    if (text.len == 0) return @max(icon_w, theme.unit);
    return icon_w + state.textWidth(text) + 2 * theme.pad;
}

/// Draws the base of a button-like widget and returns the rect for its
/// content.
pub fn drawBut(ctx: Ctx, core: *const Core, w: f32, h: f32, colors: theme.WidgetColors, flags: draw.Flags) Rect {
    const p = widget.placement(core);
    const r = widget.baseRect(core, p, w, h);
    var b: draw.Base = .init(r, colors.radius(), p.corners);
    b.emboss = core.emboss and !p.joined_down;
    if (flags.no_emboss) {
        b.outline = false;
        b.emboss = false;
        if (!flags.hover and !flags.select) b.inner = false;
    }
    b.draw(ctx, colors);
    return .{ .x = 0, .y = 0, .w = w, .h = core.height };
}

/// Icon then text, centred or aligned in `r`.
pub fn drawContent(ctx: Ctx, r: Rect, text: []const u8, icon: icons.Icon, color: draw.Color, alignment: draw.Align) void {
    if (icon == .none) {
        ctx.text(r.insetX(theme.pad), text, color, alignment);
        return;
    }
    if (text.len == 0) {
        ctx.icon(icon, r, color);
        return;
    }
    const tw = state.textWidth(text);
    const gap = 0.25 * theme.pad;
    const total = theme.icon_size + gap + tw;
    const x = switch (alignment) {
        .left => r.x + 0.25 * theme.pad,
        .center => @max(r.x + 0.25 * theme.pad, r.x + @floor((r.w - total) / 2)),
        .right => @max(r.x, r.x + r.w - total - theme.pad),
    };
    ctx.icon(icon, .{ .x = x, .y = r.y, .w = theme.icon_size, .h = r.h }, color);
    const tx = x + theme.icon_size + gap;
    ctx.text(.{ .x = tx, .y = r.y, .w = @max(0, r.x + r.w - tx - 0.5 * theme.pad), .h = r.h }, text, color, .left);
}

const Button = struct {
    core: Core = .{},
    opts: ButtonOptions = .{},

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Button, user_data);
        const ctx: Ctx = .{ .d = d };
        var flags = self.core.flags();
        flags.select = self.opts.selected or self.core.pressed;
        flags.active_default = self.opts.active_default;
        flags.no_emboss = !self.opts.emboss;
        const colors = draw.widgetState(state.theme.tool, flags);
        const r = drawBut(ctx, &self.core, w, h, colors, flags);
        drawContent(ctx, r, self.core.label, self.opts.icon, colors.text, self.opts.alignment);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, node: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Button, user_data);
        self.core.disabled = value;
        widget.semantics(txn, &self.core, .button, .{ .flags = .{ .focusable = true } });
        siv.invalidate(txn, node);
    }
};

/// A push button.  Reports `activate`.
pub fn button(txn: siv.Txn, parent: siv.Node, text: []const u8, opts: ButtonOptions) siv.Node {
    const self = widget.leaf(Button, txn, parent, text, labelWidth(text, opts.icon), Button.drawFn, .{}) orelse return .null;
    self.opts = opts;
    self.core.disabled = opts.disabled;
    widget.semantics(txn, &self.core, .button, .{ .flags = .{ .focusable = true } });
    siv.setWidget(txn, self.core.node, .{ .user_data = self, .set_disabled = Button.setDisabled });
    return self.core.node;
}

// ---------------------------------------------------------------------------
// Toggle and checkbox

pub const ToggleOptions = struct {
    value: bool = false,
    disabled: bool = false,
    alignment: draw.Align = .center,
    icon: icons.Icon = .none,
    /// Checkbox only: neither on nor off.
    indeterminate: bool = false,
};

const Toggle = struct {
    core: Core = .{},
    opts: ToggleOptions = .{},
    value: bool = false,
    checkbox: bool = false,

    fn apply(self: *Toggle, txn: siv.Txn) void {
        const checked: siv.Toggle = if (self.opts.indeterminate) .mixed else if (self.value) .on else .off;
        if (self.checkbox) {
            widget.semantics(txn, &self.core, .checkbox, .{ .checked = checked, .flags = .{ .focusable = true } });
        } else {
            widget.semantics(txn, &self.core, .toggle_button, .{ .pressed = checked, .flags = .{ .focusable = true } });
        }
        siv.invalidate(txn, self.core.node);
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Toggle, user_data);
        const ctx: Ctx = .{ .d = d };
        const t = &state.theme;
        var flags = self.core.flags();
        if (!self.checkbox) {
            flags.select = self.value;
            const colors = draw.widgetState(t.toggle, flags);
            const r = drawBut(ctx, &self.core, w, h, colors, flags);
            drawContent(ctx, r, self.core.label, self.opts.icon, colors.text, self.opts.alignment);
            return;
        }
        // The checkbox square (`widget_optionbut`).
        flags.select = self.value and !self.opts.indeterminate;
        flags.indeterminate = self.opts.indeterminate;
        var colors = draw.widgetState(t.option, flags);
        const height = self.core.height;
        const delta = @floor((height - 2) / 6);
        const sq: Rect = .{ .x = 0, .y = delta, .w = height - 2 * delta, .h = height - 2 * delta };
        if (flags.indeterminate) colors.inner = draw.blend4(colors.inner, colors.inner_sel, 0.75);
        const b: draw.Base = .init(sq, colors.roundness * sq.h, .all);
        b.draw(ctx, colors);
        if (flags.indeterminate) {
            ctx.dash(sq, colors.item);
        } else if (flags.select) {
            ctx.checkmark(sq, colors.item);
        }
        const tx = sq.x + sq.w + @floor(delta * 0.9) + 0.25 * theme.pad;
        var text_color = t.text;
        if (self.core.disabled) text_color = text_color.opacity(0.5);
        ctx.text(.{ .x = tx, .y = 0, .w = w - tx, .h = height }, self.core.label, text_color, .left);
    }

    fn onActivate(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Toggle, user_data);
        if (self.core.disabled) return .pass;
        const txn = siv.txnBegin(e.window) catch return .pass;
        self.value = !self.value;
        self.opts.indeterminate = false;
        self.apply(txn);
        siv.txnCommit(txn) catch return .pass;
        widget.emitChange(node, if (self.value) 1 else 0, @intFromBool(self.value));
        return .handled;
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(Toggle, user_data);
        self.value = value != 0;
        self.opts.indeterminate = false;
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return if (widget.cast(Toggle, user_data).value) 1 else 0;
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Toggle, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    fn build(txn: siv.Txn, parent: siv.Node, text: []const u8, opts: ToggleOptions, checkbox_look: bool) siv.Node {
        const min_w = if (checkbox_look) theme.unit + state.textWidth(text) + theme.pad else labelWidth(text, opts.icon);
        const self = widget.leaf(Toggle, txn, parent, text, min_w, drawFn, .{}) orelse return .null;
        self.opts = opts;
        self.value = opts.value;
        self.checkbox = checkbox_look;
        self.core.disabled = opts.disabled;
        self.core.emboss = !checkbox_look;
        siv.onDefault(txn, self.core.node, .activate, onActivate, null, self);
        siv.setWidget(txn, self.core.node, .{ .user_data = self, .set_value = setValue, .get_value = getValue, .set_disabled = setDisabled });
        self.apply(txn);
        return self.core.node;
    }
};

/// A button that stays pressed.  Reports `change` with value 1 or 0.
pub fn toggle(txn: siv.Txn, parent: siv.Node, text: []const u8, opts: ToggleOptions) siv.Node {
    return Toggle.build(txn, parent, text, opts, false);
}

/// A checkbox with its label.  Reports `change` with value 1 or 0.
pub fn checkbox(txn: siv.Txn, parent: siv.Node, text: []const u8, opts: ToggleOptions) siv.Node {
    return Toggle.build(txn, parent, text, opts, true);
}

// ---------------------------------------------------------------------------
// Radio row (Blender's expanded enum)

pub const EnumOptions = struct {
    selected: u32 = 0,
    disabled: bool = false,
    axis: siv.Axis = .row,
    label: []const u8 = "",
};

const EnumRow = struct {
    core: Core = .{},
    layout_axis: siv.Axis = .row,
    selected: u32 = 0,
    count: u32 = 0,
    disabled: bool = false,

    fn itemAt(self: *const EnumRow, index: u32) siv.Node {
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        var i: u32 = 0;
        while (n != .null and i < index) : (i += 1) n = siv.nodeGetRelated(n, .next);
        return n;
    }

    /// Restyles every item for the selection.  Only the selected item is
    /// focusable, so the row is one Tab stop.
    fn apply(self: *EnumRow, txn: siv.Txn) void {
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        var i: u32 = 0;
        while (n != .null) : (i += 1) {
            if (widget.get(RadioItem, n)) |item| {
                item.core.disabled = self.disabled or item.off;
                const on = i == self.selected;
                widget.semantics(txn, &item.core, .radio, .{
                    .checked = if (on) .on else .off,
                    .position = i + 1,
                    .set_size = self.count,
                    .flags = .{ .focusable = on },
                });
                siv.invalidate(txn, n);
            }
            n = siv.nodeGetRelated(n, .next);
        }
    }

    fn choose(self: *EnumRow, window: siv.Window, index: u32, focus: bool) void {
        if (self.disabled or index >= self.count or index == self.selected) return;
        if (self.off(index)) return;
        const txn = siv.txnBegin(window) catch return;
        self.selected = index;
        self.apply(txn);
        siv.txnCommit(txn) catch return;
        if (focus) siv.nodeFocus(self.itemAt(index)) catch {};
        widget.emitChange(self.core.node, @floatFromInt(index), index);
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(EnumRow, user_data);
        if (!e.flags.pressed) return .pass;
        const step: i64 = switch (e.keysym) {
            .right, .down => 1,
            .left, .up => -1,
            else => return .pass,
        };
        // Disabled options are stepped over.
        var next = @as(i64, self.selected) + step;
        while (next >= 0 and next < self.count and self.off(@intCast(next))) next += step;
        if (next < 0 or next >= self.count) return .handled;
        self.choose(e.window, @intCast(next), true);
        return .handled;
    }

    fn off(self: *const EnumRow, index: u32) bool {
        const item = widget.get(RadioItem, self.itemAt(index)) orelse return false;
        return item.off;
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(EnumRow, user_data);
        if (value < 0 or value >= @as(f64, @floatFromInt(self.count)) or value != @floor(value)) {
            siv.txnFail(txn, .error_invalid_argument);
            return;
        }
        self.selected = @intFromFloat(value);
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return @floatFromInt(widget.cast(EnumRow, user_data).selected);
    }

    fn focusNode(user_data: ?*anyopaque, _: siv.Node) callconv(.c) siv.Node {
        const self = widget.cast(EnumRow, user_data);
        return self.itemAt(self.selected);
    }
};

const RadioItem = struct {
    core: Core = .{},
    index: u32 = 0,
    /// Disabled on its own, through `siv.widgetSetDisabled` on the item.
    off: bool = false,

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, node: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(RadioItem, user_data);
        self.off = value;
        if (group(node)) |g| g.apply(txn);
    }

    fn group(node: siv.Node) ?*EnumRow {
        return widget.get(EnumRow, siv.nodeGetRelated(node, .parent));
    }

    fn drawFn(user_data: ?*anyopaque, node: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(RadioItem, user_data);
        const g = group(node) orelse return;
        const ctx: Ctx = .{ .d = d };
        var flags = self.core.flags();
        flags.select = g.selected == self.index;
        const colors = draw.widgetState(state.theme.radio, flags);
        const r = drawBut(ctx, &self.core, w, h, colors, flags);
        ctx.text(r.insetX(theme.pad), self.core.label, colors.text, .center);
    }

    // Blender chooses on press, not on release.
    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(RadioItem, user_data);
        if (self.core.track(e)) self.core.redraw(e.window);
        if (e.phase == .down and e.button == .primary) {
            if (group(node)) |g| g.choose(e.window, self.index, false);
        }
        return .pass;
    }

    fn onActivate(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(RadioItem, user_data);
        if (group(node)) |g| g.choose(e.window, self.index, false);
        return .handled;
    }
};

/// One of a few options, drawn joined.  Reports `change` on the returned
/// node with the option's index.  `enumItem` gives an option's node, to disable it alone.
pub fn enumRow(txn: siv.Txn, parent: siv.Node, options: []const []const u8, opts: EnumOptions) siv.Node {
    if (options.len == 0 or opts.selected >= options.len) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    const root = flexLayout(txn, parent, opts.axis, .{ .joined = true });
    if (root == .null) return .null;
    const self = widget.create(EnumRow, txn, root, opts.label) orelse return .null;
    self.selected = opts.selected;
    self.count = @intCast(options.len);
    self.disabled = opts.disabled;
    siv.setSemantics(txn, root, .{ .role = .group, .label = opts.label });
    siv.onDefault(txn, root, .key, EnumRow.onKey, null, self);
    siv.setWidget(txn, root, .{ .user_data = self, .set_value = EnumRow.setValue, .get_value = EnumRow.getValue, .focus = EnumRow.focusNode });
    for (options, 0..) |text, i| {
        const item = widget.leaf(RadioItem, txn, root, text, labelWidth(text, .none), RadioItem.drawFn, .{}) orelse return .null;
        item.index = @intCast(i);
        siv.onDefault(txn, item.core.node, .pointer, RadioItem.onPointer, null, item);
        siv.onDefault(txn, item.core.node, .activate, RadioItem.onActivate, null, item);
        siv.setWidget(txn, item.core.node, .{ .user_data = item, .set_disabled = RadioItem.setDisabled });
    }
    self.apply(txn);
    return root;
}

/// The node of an `enumRow`'s option at `index`, or null. `siv.widgetSetDisabled` on it greys
/// out that option alone: it cannot be chosen, and the arrow keys step over it.
pub fn enumItem(enum_row: siv.Node, index: u32) siv.Node {
    const self = widget.get(EnumRow, enum_row) orelse return .null;
    if (index >= self.count) return .null;
    return self.itemAt(index);
}

/// "some_name" as "Some Name", for showing an enum's tags.
pub fn displayName(comptime name: []const u8) []const u8 {
    comptime {
        var out: [name.len]u8 = undefined;
        var upper = true;
        for (name, 0..) |c, i| {
            if (c == '_') {
                out[i] = ' ';
                upper = true;
            } else {
                out[i] = if (upper) std.ascii.toUpper(c) else c;
                upper = false;
            }
        }
        const final = out;
        return &final;
    }
}

/// The display names of an enum's tags, for `enumRow` and `dropdown`.
pub fn enumNames(comptime T: type) []const []const u8 {
    const S = struct {
        const names = blk: {
            const values = std.enums.values(T);
            var out: [values.len][]const u8 = undefined;
            for (values, 0..) |v, i| out[i] = displayName(@tagName(v));
            break :blk out;
        };
    };
    return &S.names;
}

// ---------------------------------------------------------------------------
// Separator

pub const SeparatorOptions = struct {
    /// Draw a line through the gap.
    line: bool = false,
    axis: siv.Axis = .row,
};

const Separator = struct {
    core: Core = .{},
    opts: SeparatorOptions = .{},

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Separator, user_data);
        if (!self.opts.line) return;
        const ctx: Ctx = .{ .d = d };
        const color = state.theme.text.opacity(0.15);
        switch (self.opts.axis) {
            .row => ctx.fillRect(.{ .x = 0, .y = @round(h / 2), .w = w, .h = 1 }, color),
            else => ctx.fillRect(.{ .x = @round(w / 2), .y = 0, .w = 1, .h = h }, color),
        }
    }
};

/// A gap between groups of widgets, with a line through it if asked.
/// `axis` is the direction of the line.
pub fn separator(txn: siv.Txn, parent: siv.Node, opts: SeparatorOptions) siv.Node {
    const gap = 0.3 * theme.unit;
    const node = siv.canvas(txn, parent, .{});
    if (node == .null) return node;
    const self = widget.create(Separator, txn, node, "") orelse return .null;
    self.opts = opts;
    siv.setCanvas(txn, node, .{ .user_data = self, .draw = Separator.drawFn });
    switch (opts.axis) {
        .row => siv.setDefaultLayout(txn, node, .{ .height = .{ .unit = .px, .value = gap }, .min_width = 1, .flags = .{ .no_shrink = true } }),
        else => siv.setDefaultLayout(txn, node, .{ .width = .{ .unit = .px, .value = gap }, .min_height = 1, .align_y = .stretch }),
    }
    siv.setSemantics(txn, node, .{ .role = .separator });
    return node;
}

// ---------------------------------------------------------------------------
// Progress bar

pub const ProgressOptions = struct {
    /// From 0 to 1.
    fraction: f32 = 0,
    /// Shown over the bar, such as "50%".
    text: []const u8 = "",
    /// What it measures, for assistive technology.
    label: []const u8 = "",
};

const Progress = struct {
    core: Core = .{},
    fraction: f32 = 0,
    text: []const u8 = "",

    fn apply(self: *Progress, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .progress_bar, .{ .value_max = 1, .value_now = self.fraction, .flags = .{ .has_value = true } });
        siv.invalidate(txn, self.core.node);
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Progress, user_data);
        const ctx: Ctx = .{ .d = d };
        const colors = state.theme.progress;
        const p = widget.placement(&self.core);
        const r = widget.baseRect(&self.core, p, w, h);
        const rad = colors.radius();
        var back: draw.Base = .init(r, rad, p.corners);
        back.emboss = !p.joined_down;
        back.draw(ctx, colors);
        var bar_r = r;
        bar_r.w = @max(std.math.clamp(self.fraction, 0, 1) * r.w, rad);
        var bar_colors = colors;
        bar_colors.inner = .{ .r = colors.item.r, .g = colors.item.g, .b = colors.item.b, .a = colors.inner.a };
        var bar: draw.Base = .init(bar_r, rad, p.corners);
        bar.emboss = false;
        bar.draw(ctx, bar_colors);
        ctx.text(r.insetX(theme.pad), self.text, colors.text, .center);
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(Progress, user_data);
        self.fraction = @floatCast(std.math.clamp(value, 0, 1));
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return widget.cast(Progress, user_data).fraction;
    }
};

/// A progress bar.  Update it with `siv.widgetSetValue`.
pub fn progress(txn: siv.Txn, parent: siv.Node, opts: ProgressOptions) siv.Node {
    // The accessible name and the shown text live after the state.
    var buf: [256]u8 = undefined;
    const both = std.fmt.bufPrint(&buf, "{s}{s}", .{ opts.label, opts.text }) catch return .null;
    const self = widget.leaf(Progress, txn, parent, both, 4 * theme.unit, Progress.drawFn, .{ .interactive = false }) orelse return .null;
    self.text = self.core.label[opts.label.len..];
    self.core.label = self.core.label[0..opts.label.len];
    self.fraction = std.math.clamp(opts.fraction, 0, 1);
    siv.setWidget(txn, self.core.node, .{ .user_data = self, .set_value = Progress.setValue, .get_value = Progress.getValue });
    self.apply(txn);
    return self.core.node;
}
