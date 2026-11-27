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
const face = @import("face.zig");

const Core = widget.Core;
const Face = face.Face;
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
    siv.setDefaultLayout(txn, node, widget.share(node, 1));
    return node;
}

/// A column of widgets, each as wide as the column.
pub fn column(txn: siv.Txn, parent: siv.Node, opts: LayoutOptions) siv.Node {
    return flexLayout(txn, parent, .column, opts);
}

/// A row of widgets sharing its width equally, or by their weights
/// (`setWeight`).
pub fn row(txn: siv.Txn, parent: siv.Node, opts: LayoutOptions) siv.Node {
    return flexLayout(txn, parent, .row, opts);
}

pub const GridOptions = struct {
    /// Equal-width columns; widgets fill them row by row.
    columns: u8 = 2,
};

/// Widgets in equal-width columns (BUI's grid flow), as Blender lays out
/// checkboxes two to a row.
pub fn grid(txn: siv.Txn, parent: siv.Node, opts: GridOptions) siv.Node {
    if (opts.columns == 0 or opts.columns > 16) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    var tracks: [16]siv.Track = undefined;
    for (tracks[0..opts.columns]) |*tr| tr.* = .{ .unit = .fr, .value = 1 };
    const node = siv.grid(txn, parent, .{
        .columns = tracks[0..opts.columns],
        // A row's gap between columns, a column's between rows.
        .column_gap = theme.pad / 2,
        .row_gap = spacing,
    });
    if (node == .null) return node;
    siv.setDefaultLayout(txn, node, widget.share(node, 1));
    return node;
}

pub const SplitOptions = struct {
    /// The first child's share of the width; the second takes the rest.
    factor: f32 = 0.4,
};

/// A property split (Blender's `layout.split`): a row of two, the first
/// `factor` of the width, the columns 0.4 units apart.  Put a right-aligned
/// label in the first and the value in the second for a property row.
pub fn split(txn: siv.Txn, parent: siv.Node, opts: SplitOptions) siv.Node {
    if (!(opts.factor > 0 and opts.factor < 1)) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    const node = flexLayout(txn, parent, .row, .{ .gap = 0.4 * theme.unit });
    if (node == .null) return node;
    widget.get(widget.Layout, node).?.split = opts.factor;
    return node;
}

// ---------------------------------------------------------------------------
// Label

pub const LabelOptions = struct {
    label: []const u8 = "",
    alignment: draw.Align = .left,
    dim: bool = false,
    icon: icons.Icon = .none,
};

const Label = struct {
    core: Core = .{},
    face: Face = .{},
    opts: LabelOptions = .{},
    icon: siv.Node = .null,
    text: siv.Node = .null,

    fn minWidth(self: *const Label) f32 {
        const icon_w: f32 = if (self.opts.icon != .none) theme.unit else 0;
        return icon_w + state.textWidth(self.core.label) + theme.pad;
    }

    pub fn apply(self: *Label, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .label, .{});
        self.core.min_w = self.minWidth();
        var color = state.theme.text;
        if (self.opts.dim) color = color.opacity(0.6);
        // An icon sits centred in a unit at the start, the text a quarter
        // pad after that unit.
        const icon_pad = 0.5 * (theme.unit - theme.icon_size);
        face.style(txn, &self.core, self.face, .{
            .colors = state.theme.regular,
            .fill = false,
            .outline = false,
            .padding = .{ .start = if (self.opts.icon != .none) icon_pad else 0.5 * theme.pad, .end = 0.5 * theme.pad },
        });
        face.setTextColor(txn, self.text, color, self.opts.alignment);
        face.setIcon(txn, self.icon, self.opts.icon, color);
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Label, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        face.setText(txn, self.text, self.core.label);
        self.apply(txn);
    }

    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Label, user_data);
        self.opts.icon = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }
};

pub fn label(txn: siv.Txn, parent: siv.Node, opts: LabelOptions) siv.Node {
    const gap = 0.5 * (theme.unit - theme.icon_size) + 0.25 * theme.pad;
    const self = face.leaf(Label, txn, parent, opts.label, 0, .{
        .flex = .{ .axis = .row, .align_items = .center, .gap = gap },
        .interactive = false,
    }) orelse return .null;
    self.opts = opts;
    self.core.emboss = false;
    self.icon = face.icon(txn, self.face.base);
    self.text = face.textGrow(txn, self.face.base, opts.label);
    siv.setWidget(txn, self.core.node, .{ .user_data = self, .set_label = Label.setLabel, .set_icon = Label.setIcon });
    self.apply(txn);
    return self.core.node;
}

// ---------------------------------------------------------------------------
// Button

pub const ButtonOptions = struct {
    label: []const u8 = "",
    /// Drawn pressed, as the active tool is.
    selected: bool = false,
    disabled: bool = false,
    /// Without it the button has no outline or fill until hovered.
    emboss: bool = true,
    alignment: draw.Align = .center,
    /// The dialog's default action, drawn highlighted.
    active_default: bool = false,
    icon: icons.Icon = .none,
    /// Show the icon alone: the label is the accessible name and the
    /// tooltip, as for siv's icon-only buttons.
    icon_only: bool = false,
};

/// Width a widget with `text` and maybe an icon needs.
pub fn labelWidth(text: []const u8, icon: icons.Icon) f32 {
    const icon_w: f32 = if (icon != .none) theme.unit else 0;
    if (text.len == 0) return @max(icon_w, theme.unit);
    return icon_w + state.textWidth(text) + 2 * theme.pad;
}

/// A button's icon and text, placed as Blender places them
/// (`widget_draw_text_icon`).  Either can change (`siv.widgetSetLabel`,
/// `siv.widgetSetIcon`).
const Content = struct {
    icon: siv.Node = .null,
    text: siv.Node = .null,
    which: icons.Icon = .none,
    alignment: draw.Align = .center,

    fn build(txn: siv.Txn, base: siv.Node, text: []const u8, icon: icons.Icon, alignment: draw.Align) Content {
        return .{
            .which = icon,
            .alignment = alignment,
            .icon = face.icon(txn, base),
            .text = face.text(txn, base, text),
        };
    }

    /// The room around the content in the base.
    fn padding(self: *const Content, text_len: usize) siv.Edges {
        if (self.which == .none) return .{ .start = theme.pad, .end = theme.pad };
        if (text_len == 0) return .{};
        return switch (self.alignment) {
            .left => .{ .start = 0.25 * theme.pad, .end = 0.5 * theme.pad },
            .center => .{ .start = 0.25 * theme.pad, .end = 0.25 * theme.pad },
            .right => .{ .end = theme.pad },
        };
    }

    /// Lays the content out in `base` for `text` and colours it.
    fn apply(self: *const Content, txn: siv.Txn, base: siv.Node, text: []const u8, c: draw.Color) void {
        const justify: siv.Justify = if (self.which != .none and text.len == 0) .center else switch (self.alignment) {
            .left => .start,
            .center => .center,
            .right => .end,
        };
        siv.setFlex(txn, base, .{ .axis = .row, .justify = justify, .align_items = .center, .gap = 0.25 * theme.pad });
        // Text alone takes the row, so it aligns within the padding.
        const alone: f32 = if (self.which == .none) 1 else 0;
        siv.setDefaultLayout(txn, self.text, .{ .grow = alone, .shrink = 1 });
        face.setTextColor(txn, self.text, c, self.alignment);
        face.setIcon(txn, self.icon, self.which, c);
    }
};

/// The look of a button-like widget (`drawBut`): without emboss it has no
/// outline, emboss line or fill until it is hovered or selected.
fn buttonLook(colors: theme.WidgetColors, emboss: bool, flags: draw.Flags, padding: siv.Edges) face.Look {
    return .{
        .colors = colors,
        .fill = emboss or flags.hover or flags.select,
        .outline = emboss,
        .padding = padding,
    };
}

const Button = struct {
    core: Core = .{},
    face: Face = .{},
    opts: ButtonOptions = .{},
    content: Content = .{},

    /// The text shown: none for an icon-only button.
    fn shown(self: *const Button) []const u8 {
        return if (self.opts.icon_only and self.content.which != .none) "" else self.core.label;
    }

    pub fn apply(self: *Button, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .button, .{ .flags = .{ .focusable = true } });
        const text = self.shown();
        face.setText(txn, self.content.text, text);
        if (text.len == 0 and self.core.label.len > 0) siv.setTooltip(txn, self.core.node, self.core.label);
        self.core.min_w = labelWidth(text, self.content.which);
        var flags = self.core.flags();
        flags.select = self.opts.selected or self.core.pressed;
        flags.active_default = self.opts.active_default;
        const colors = draw.widgetState(state.theme.tool, flags);
        face.style(txn, &self.core, self.face, buttonLook(colors, self.opts.emboss, flags, self.content.padding(text.len)));
        self.content.apply(txn, self.face.base, text, colors.text);
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Button, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Button, user_data);
        self.content.which = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Button, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }
};

/// A push button.  Reports `activate`.
pub fn button(txn: siv.Txn, parent: siv.Node, opts: ButtonOptions) siv.Node {
    const self = face.leaf(Button, txn, parent, opts.label, 0, .{}) orelse return .null;
    self.opts = opts;
    self.core.disabled = opts.disabled;
    self.content = .build(txn, self.face.base, opts.label, opts.icon, opts.alignment);
    siv.setWidget(txn, self.core.node, .{ .user_data = self, .set_label = Button.setLabel, .set_icon = Button.setIcon, .set_disabled = Button.setDisabled });
    self.apply(txn);
    return self.core.node;
}

// ---------------------------------------------------------------------------
// Toggle and checkbox

pub const ToggleOptions = struct {
    label: []const u8 = "",
    value: bool = false,
    disabled: bool = false,
    alignment: draw.Align = .center,
    /// Toggle only.
    icon: icons.Icon = .none,
    /// Toggle only: the icon while on (an eye open and shut).
    icon_on: icons.Icon = .none,
    /// Toggle only: without it the toggle is flat, as in headers and the
    /// outliner, and shows on by its icon.
    emboss: bool = true,
    /// Show the icon (a checkbox: the box) alone; the label is the
    /// accessible name and the tooltip.
    icon_only: bool = false,
    /// Checkbox only: neither on nor off.
    indeterminate: bool = false,
};

const Toggle = struct {
    core: Core = .{},
    face: Face = .{},
    opts: ToggleOptions = .{},
    value: bool = false,
    checkbox: bool = false,
    content: Content = .{},
    /// Checkbox: the square and the mark drawn in it.
    square: siv.Node = .null,
    mark: siv.Node = .null,

    /// The checkbox square's side (`widget_optionbut`).
    fn squareSide(self: *const Toggle) f32 {
        return self.core.height - 2 * squareInset(self.core.height);
    }

    fn squareInset(height: f32) f32 {
        return @floor((height - 2) / 6);
    }

    fn checkColors(self: *const Toggle) theme.WidgetColors {
        var flags = self.core.flags();
        flags.select = self.value and !self.opts.indeterminate;
        flags.indeterminate = self.opts.indeterminate;
        var colors = draw.widgetState(state.theme.option, flags);
        if (flags.indeterminate) colors.inner = draw.blend4(colors.inner, colors.inner_sel, 0.75);
        return colors;
    }

    pub fn apply(self: *Toggle, txn: siv.Txn) void {
        const checked: siv.Toggle = if (self.opts.indeterminate) .mixed else if (self.value) .on else .off;
        if (self.checkbox) {
            widget.semantics(txn, &self.core, .checkbox, .{ .checked = checked, .flags = .{ .focusable = true } });
        } else {
            widget.semantics(txn, &self.core, .toggle_button, .{ .pressed = checked, .flags = .{ .focusable = true } });
        }
        const t = &state.theme;
        if (!self.checkbox) {
            // `toggle_draw`: on shows pressed when embossed; flat, by its icon.
            const o = &self.opts;
            self.content.which = if (self.value and o.icon_on != .none) o.icon_on else o.icon;
            const text = if (o.icon_only and self.content.which != .none) "" else self.core.label;
            face.setText(txn, self.content.text, text);
            if (text.len == 0 and self.core.label.len > 0) siv.setTooltip(txn, self.core.node, self.core.label);
            self.core.min_w = labelWidth(text, self.content.which);
            var flags = self.core.flags();
            flags.select = self.value and o.emboss;
            const colors = draw.widgetState(t.toggle, flags);
            face.style(txn, &self.core, self.face, buttonLook(colors, o.emboss, flags, self.content.padding(text.len)));
            var text_color = if (o.emboss) colors.text else t.text;
            // Off, not hovered and without an icon of its own for off, the
            // icon is drawn at three quarters (`widget_draw_icon`).
            if (!self.value and !flags.hover and o.icon_on == .none) text_color = text_color.opacity(0.75);
            if (self.core.disabled and !o.emboss) text_color = text_color.opacity(0.5);
            self.content.apply(txn, self.face.base, text, text_color);
            return;
        }
        const text = if (self.opts.icon_only) "" else self.core.label;
        face.setText(txn, self.content.text, text);
        if (text.len == 0 and self.core.label.len > 0) siv.setTooltip(txn, self.core.node, self.core.label);
        self.core.min_w = theme.unit + (if (text.len > 0) state.textWidth(text) + theme.pad else 0);
        face.style(txn, &self.core, self.face, .{ .colors = t.regular, .fill = false, .outline = false });
        const colors = self.checkColors();
        const side = self.squareSide();
        const rad = @min(colors.roundness * side, 0.5 * side);
        siv.setVisual(txn, self.square, .{
            .background = colors.inner.toSiv(),
            .border_color = colors.outline.toSiv(),
            .border_width = if (colors.outline.a != 0) 1 else 0,
            .radius = draw.Corners.all.visual(rad),
            .shadows = face.embossLine(colors.outline.a != 0),
        });
        siv.invalidate(txn, self.mark);
        var text_color = t.text;
        if (self.core.disabled) text_color = text_color.opacity(0.5);
        face.setTextColor(txn, self.content.text, text_color, .left);
    }

    /// The checkmark, or the dash of an indeterminate checkbox.
    fn drawMark(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Toggle, user_data);
        const ctx: Ctx = .{ .d = d };
        const colors = self.checkColors();
        const sq: Rect = .{ .w = w, .h = h };
        if (self.opts.indeterminate) {
            ctx.dash(sq, colors.item);
        } else if (self.value) {
            ctx.checkmark(sq, colors.item);
        }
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

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Toggle, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    /// A toggle's icon; a checkbox has none.
    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Toggle, user_data);
        if (self.checkbox) return siv.txnFail(txn, .error_unsupported);
        self.opts.icon = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Toggle, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    fn build(txn: siv.Txn, parent: siv.Node, opts: ToggleOptions, checkbox_look: bool) siv.Node {
        const inset = squareInset(theme.unit);
        // The text starts a little after the square (`widget_optionbut`).
        const check_flex: siv.FlexDesc.Options = .{ .axis = .row, .align_items = .center, .gap = @floor(inset * 0.9) + 0.25 * theme.pad };
        const self = face.leaf(Toggle, txn, parent, opts.label, 0, .{ .flex = check_flex }) orelse return .null;
        self.opts = opts;
        self.value = opts.value;
        self.checkbox = checkbox_look;
        self.core.disabled = opts.disabled;
        self.core.emboss = !checkbox_look;
        if (checkbox_look) {
            const side = self.squareSide();
            self.square = siv.box(txn, self.face.base);
            siv.setDefaultLayout(txn, self.square, .{
                .width = .{ .unit = .px, .value = side },
                .height = .{ .unit = .px, .value = side },
                .flags = .{ .no_shrink = true },
            });
            siv.setSemantics(txn, self.square, .{ .role = .none });
            self.mark = face.glyph(txn, self.square, side, side, drawMark, self);
            self.content = .{ .text = face.textGrow(txn, self.face.base, opts.label), .alignment = .left };
        } else {
            self.content = .build(txn, self.face.base, opts.label, opts.icon, opts.alignment);
        }
        siv.onDefault(txn, self.core.node, .activate, onActivate, null, self);
        siv.setWidget(txn, self.core.node, .{
            .user_data = self,
            .set_label = setLabel,
            .set_icon = setIcon,
            .set_value = setValue,
            .get_value = getValue,
            .set_disabled = setDisabled,
        });
        self.apply(txn);
        return self.core.node;
    }
};

/// A button that stays pressed.  Reports `change` with value 1 or 0.
pub fn toggle(txn: siv.Txn, parent: siv.Node, opts: ToggleOptions) siv.Node {
    return Toggle.build(txn, parent, opts, false);
}

/// A checkbox with its label.  Reports `change` with value 1 or 0.
pub fn checkbox(txn: siv.Txn, parent: siv.Node, opts: ToggleOptions) siv.Node {
    return Toggle.build(txn, parent, opts, true);
}

// ---------------------------------------------------------------------------
// Decorator

pub const DecoratorOptions = struct {
    /// The accessible name, such as the property's.
    label: []const u8 = "Animate Property",
    /// Keyed: drawn as a keyframe diamond instead of a dot.
    value: bool = false,
    disabled: bool = false,
};

/// Blender's property decorator: a dot after a value that becomes a
/// keyframe diamond when clicked (BUI's `decorator_draw`).
const Decorator = struct {
    core: Core = .{},
    face: Face = .{},
    value: bool = false,
    icon: siv.Node = .null,

    pub fn apply(self: *Decorator, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .toggle_button, .{ .pressed = if (self.value) .on else .off, .flags = .{ .focusable = true } });
        face.style(txn, &self.core, self.face, .{ .colors = state.theme.regular, .fill = false, .outline = false });
        // The dot in the text colour, a little stronger under the pointer;
        // the keyframe in full.
        var color = state.theme.text;
        if (!self.value) color = color.opacity(if (self.core.hover) 0.6 else 0.4);
        if (self.core.disabled) color = color.opacity(0.5);
        // Blender's icons are 100 units a pixel: the dot's 600 are six
        // pixels, the diamond's 1300 thirteen; drawn filling 16 the dot
        // would be a disc.
        if (self.value) {
            face.setIconSized(txn, self.icon, .decorate_keyframe, color, 13);
        } else {
            face.setIconSized(txn, self.icon, .decorate, color, 6);
        }
    }

    fn onActivate(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Decorator, user_data);
        if (self.core.disabled) return .pass;
        const txn = siv.txnBegin(e.window) catch return .pass;
        self.value = !self.value;
        self.apply(txn);
        siv.txnCommit(txn) catch return .pass;
        widget.emitChange(node, if (self.value) 1 else 0, @intFromBool(self.value));
        return .handled;
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(Decorator, user_data);
        self.value = value != 0;
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return if (widget.cast(Decorator, user_data).value) 1 else 0;
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Decorator, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Decorator, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }
};

/// A property decorator, a unit square that takes its own width in a row.
/// Reports `change` with 1 when keyed, 0 when not.
pub fn decorator(txn: siv.Txn, parent: siv.Node, opts: DecoratorOptions) siv.Node {
    const self = face.leaf(Decorator, txn, parent, opts.label, theme.unit, .{
        .flex = .{ .axis = .row, .justify = .center, .align_items = .center },
    }) orelse return .null;
    self.value = opts.value;
    self.core.disabled = opts.disabled;
    self.core.emboss = false;
    self.core.weight = 0;
    self.icon = face.icon(txn, self.face.base);
    siv.onDefault(txn, self.core.node, .activate, Decorator.onActivate, null, self);
    siv.setWidget(txn, self.core.node, .{
        .user_data = self,
        .set_label = Decorator.setLabel,
        .set_disabled = Decorator.setDisabled,
        .set_value = Decorator.setValue,
        .get_value = Decorator.getValue,
    });
    self.apply(txn);
    return self.core.node;
}

// ---------------------------------------------------------------------------
// Radio row (Blender's expanded enum)

pub const EnumOptions = struct {
    /// The options shown.  Borrowed for the build only.
    options: []const []const u8,
    /// An icon for each option.  Borrowed for the build only.
    icons: []const icons.Icon = &.{},
    /// Show only the icons; the options' names are their accessible names.
    icon_only: bool = false,
    selected: u32 = 0,
    disabled: bool = false,
    axis: siv.Axis = .row,
    /// The accessible name of the group.
    label: []const u8 = "",
};

const EnumRow = struct {
    core: Core = .{},
    layout_axis: siv.Axis = .row,
    icon_only: bool = false,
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
        siv.setSemantics(txn, self.core.node, .{ .role = .group, .label = self.core.label, .flags = .{ .disabled = self.disabled } });
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        while (n != .null) : (n = siv.nodeGetRelated(n, .next)) {
            if (widget.get(RadioItem, n)) |item| item.apply(txn);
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

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(EnumRow, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(EnumRow, user_data);
        self.disabled = value;
        self.apply(txn);
    }

    /// `.item`: the option at `index`, which `siv.widgetSetDisabled` greys
    /// out alone (it cannot be chosen, and the arrow keys step over it).
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, index: u32) callconv(.c) siv.Node {
        const self = widget.cast(EnumRow, user_data);
        if (part != .item or index >= self.count) return .null;
        return self.itemAt(index);
    }

    fn focusNode(user_data: ?*anyopaque, _: siv.Node) callconv(.c) siv.Node {
        const self = widget.cast(EnumRow, user_data);
        return self.itemAt(self.selected);
    }
};

const RadioItem = struct {
    core: Core = .{},
    face: Face = .{},
    index: u32 = 0,
    /// Disabled on its own, through `siv.widgetSetDisabled` on the item.
    off: bool = false,
    content: Content = .{},

    fn group(node: siv.Node) ?*EnumRow {
        return widget.get(EnumRow, siv.nodeGetRelated(node, .parent));
    }

    pub fn apply(self: *RadioItem, txn: siv.Txn) void {
        const g = group(self.core.node) orelse return;
        self.core.disabled = g.disabled or self.off;
        const text = if (g.icon_only and self.content.which != .none) "" else self.core.label;
        self.core.min_w = labelWidth(text, self.content.which);
        const on = g.selected == self.index;
        widget.semantics(txn, &self.core, .radio, .{
            .checked = if (on) .on else .off,
            .position = self.index + 1,
            .set_size = g.count,
            .flags = .{ .focusable = on },
        });
        var flags = self.core.flags();
        flags.select = on;
        const colors = draw.widgetState(state.theme.radio, flags);
        face.style(txn, &self.core, self.face, .{ .colors = colors, .padding = self.content.padding(text.len) });
        face.setText(txn, self.content.text, text);
        self.content.apply(txn, self.face.base, text, colors.text);
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(RadioItem, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(RadioItem, user_data);
        self.content.which = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(RadioItem, user_data);
        self.off = value;
        self.apply(txn);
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
/// node with the option's index.  `siv.widgetGetPart` with `.item` gives an
/// option's node, to disable it alone.
pub fn enumRow(txn: siv.Txn, parent: siv.Node, opts: EnumOptions) siv.Node {
    if (opts.options.len == 0 or opts.selected >= opts.options.len) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    const root = flexLayout(txn, parent, opts.axis, .{ .joined = true });
    if (root == .null) return .null;
    const self = widget.create(EnumRow, txn, root, opts.label) orelse return .null;
    self.selected = opts.selected;
    self.count = @intCast(opts.options.len);
    self.disabled = opts.disabled;
    self.icon_only = opts.icon_only;
    siv.onDefault(txn, root, .key, EnumRow.onKey, null, self);
    siv.setWidget(txn, root, .{
        .user_data = self,
        .set_label = EnumRow.setLabel,
        .set_disabled = EnumRow.setDisabled,
        .set_value = EnumRow.setValue,
        .get_value = EnumRow.getValue,
        .get_part = EnumRow.getPart,
        .focus = EnumRow.focusNode,
    });
    for (opts.options, 0..) |text, i| {
        const item = face.leaf(RadioItem, txn, root, text, 0, .{ .interactive = false }) orelse return .null;
        item.index = @intCast(i);
        // Blender's vertical enums align left (`enum_draw`).
        const icon: icons.Icon = if (i < opts.icons.len) opts.icons[i] else .none;
        item.content = .build(txn, item.face.base, text, icon, if (opts.axis == .column) .left else .center);
        siv.onDefault(txn, item.core.node, .pointer, RadioItem.onPointer, null, item);
        siv.onDefault(txn, item.core.node, .activate, RadioItem.onActivate, null, item);
        siv.setWidget(txn, item.core.node, .{ .user_data = item, .set_label = RadioItem.setLabel, .set_icon = RadioItem.setIcon, .set_disabled = RadioItem.setDisabled });
    }
    self.apply(txn);
    return root;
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

/// A gap between groups of widgets, with a line through it if asked.
/// `axis` is the direction of the line.
pub fn separator(txn: siv.Txn, parent: siv.Node, opts: SeparatorOptions) siv.Node {
    const gap = 0.3 * theme.unit;
    const node = siv.stack(txn, parent, .{});
    if (node == .null) return node;
    switch (opts.axis) {
        .row => siv.setDefaultLayout(txn, node, .{ .height = .{ .unit = .px, .value = gap }, .min_width = 1, .flags = .{ .no_shrink = true } }),
        else => siv.setDefaultLayout(txn, node, .{ .width = .{ .unit = .px, .value = gap }, .min_height = 1, .align_y = .stretch }),
    }
    if (opts.line) {
        // One pixel through the middle, in siv's separator colour, which
        // `setTheme` sets to Blender's.
        const before = @round(gap / 2);
        const after = gap - before - 1;
        const line = face.plate(txn, node, switch (opts.axis) {
            .row => .{ .inset_top = before, .inset_bottom = after },
            else => .{ .inset_start = before, .inset_end = after },
        });
        siv.setVisual(txn, line, .{ .background_token = .separator, .flags = .{ .no_hit_test = true } });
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
    face: Face = .{},
    fraction: f32 = 0,
    bar: siv.Node = .null,
    text: siv.Node = .null,

    pub fn apply(self: *Progress, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .progress_bar, .{ .value_max = 1, .value_now = self.fraction, .flags = .{ .has_value = true } });
        const colors = state.theme.progress;
        face.style(txn, &self.core, self.face, .{ .colors = colors });
        // The bar is a widget base of its own over the back, as wide as
        // the fraction and never narrower than its corners.
        const p = widget.placement(&self.core);
        var bar_colors = colors;
        bar_colors.inner = .{ .r = colors.item.r, .g = colors.item.g, .b = colors.item.b, .a = colors.inner.a };
        siv.setVisual(txn, self.bar, face.visual(&self.core, p, .{ .colors = bar_colors, .emboss = false }));
        siv.setDefaultLayout(txn, self.bar, .{
            .width = .{ .unit = .fraction, .value = std.math.clamp(self.fraction, 0, 1) },
            .min_width = colors.radius(),
            .inset_start = 0,
            .inset_top = 0,
            .inset_bottom = 0,
            .flags = .{ .inset_start = true, .inset_top = true, .inset_bottom = true },
        });
        face.setTextColor(txn, self.text, colors.text, .center);
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(Progress, user_data);
        self.fraction = @floatCast(std.math.clamp(value, 0, 1));
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return widget.cast(Progress, user_data).fraction;
    }

    /// What it measures, for assistive technology.
    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Progress, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }
};

/// A progress bar.  Update it with `siv.widgetSetValue`.
pub fn progress(txn: siv.Txn, parent: siv.Node, opts: ProgressOptions) siv.Node {
    const self = face.leaf(Progress, txn, parent, opts.label, 4 * theme.unit, .{ .interactive = false, .stack = true }) orelse return .null;
    self.fraction = std.math.clamp(opts.fraction, 0, 1);
    self.bar = siv.box(txn, self.face.base);
    siv.setSemantics(txn, self.bar, .{ .role = .none });
    self.text = face.text(txn, self.face.base, opts.text);
    siv.setDefaultLayout(txn, self.text, .{ .padding = .{ .start = theme.pad, .end = theme.pad }, .align_y = .center });
    siv.setWidget(txn, self.core.node, .{ .user_data = self, .set_label = Progress.setLabel, .set_value = Progress.setValue, .get_value = Progress.getValue });
    self.apply(txn);
    return self.core.node;
}
