//! Blender's composite property layouts, built from bevel's widgets as BUI
//! builds them (bindings/python/bui/components: `VectorField`, `PathField`,
//! `IDSelector`):
//!
//! - `vectorField`: a label over X, Y and Z number fields, joined.
//! - `pathField`: a path and a folder button, joined.
//! - `idSelector`: Blender's `template_ID`: a browse menu, the name, fake
//!   user, duplicate and unlink, joined.
//!
//! Each reports its parts' events on its own node, so the application
//! handles one widget.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const theme = @import("theme.zig");
const widget = @import("widget.zig");
const icons = @import("icons.zig");
const basic = @import("basic.zig");
const number = @import("number.zig");
const text_mod = @import("text.zig");
const menu = @import("menu.zig");

const Core = widget.Core;

/// Re-reports a part's `change` on the composite, with `index` for which
/// part.
fn forward(root: siv.Node, e: *const siv.Event, index: u32) void {
    _ = siv.nodeEmit(root, .{ .type = .change, .value = e.value, .index = index, .text = widget.eventText(e), .target = root }) catch {};
}

// ---------------------------------------------------------------------------
// Vector field

pub const VectorOptions = struct {
    /// Shown above the fields; also the accessible name.
    label: []const u8 = "",
    /// One field for each, up to four.  Borrowed for the build only.
    value: []const f64 = &.{ 0, 0, 0 },
    /// The fields' labels, one letter each.
    axes: []const u8 = "XYZW",
    suffix: []const u8 = "",
    step: ?f64 = null,
    min: ?f64 = null,
    max: ?f64 = null,
    precision: u8 = 3,
    disabled: bool = false,
};

const Vector = struct {
    core: Core = .{},
    fields: [4]siv.Node = @splat(.null),
    count: u32 = 0,
    slots: [4]Slot = undefined,

    const Slot = struct { vector: *Vector, index: u32 };

    fn onField(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const slot: *Slot = @ptrCast(@alignCast(user_data.?));
        forward(slot.vector.core.node, e, slot.index);
        return .handled;
    }

    /// `.item`: the field at `index`, to read or set one component.
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, index: u32) callconv(.c) siv.Node {
        const self = widget.cast(Vector, user_data);
        if (part != .item or index >= self.count) return .null;
        return self.fields[index];
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Vector, user_data);
        for (self.fields[0..self.count]) |f| siv.widgetSetDisabled(txn, f, value);
    }
};

/// A vector property: the label, then a field for each component, joined.
/// Reports `change` with the component's index and value.
pub fn vectorField(txn: siv.Txn, parent: siv.Node, opts: VectorOptions) siv.Node {
    if (opts.value.len == 0 or opts.value.len > 4 or opts.axes.len < opts.value.len) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    // A label and the block 0.1 units apart (BUI's `VectorField`).
    const root = basic.column(txn, parent, .{ .gap = @max(1, @round(0.1 * theme.unit)) });
    if (root == .null) return root;
    const self = widget.create(Vector, txn, root, opts.label) orelse return .null;
    siv.setSemantics(txn, root, .{ .role = .group, .label = opts.label });
    if (opts.label.len > 0) _ = basic.label(txn, root, .{ .label = opts.label });
    const block = basic.column(txn, root, .{ .joined = true });
    self.count = @intCast(opts.value.len);
    for (opts.value, 0..) |v, i| {
        const f = number.number(txn, block, .{
            .label = opts.axes[i .. i + 1],
            .value = v,
            .suffix = opts.suffix,
            .step = opts.step,
            .min = opts.min,
            .max = opts.max,
            .precision = opts.precision,
            .disabled = opts.disabled,
        });
        self.fields[i] = f;
        self.slots[i] = .{ .vector = self, .index = @intCast(i) };
        siv.on(txn, f, .change, Vector.onField, null, &self.slots[i]);
    }
    siv.setWidget(txn, root, .{ .user_data = self, .get_part = Vector.getPart, .set_disabled = Vector.setDisabled });
    return root;
}

// ---------------------------------------------------------------------------
// Path field

pub const PathOptions = struct {
    /// The accessible name.
    label: []const u8 = "Path",
    text: []const u8 = "",
    placeholder: []const u8 = "",
    disabled: bool = false,
};

const Path = struct {
    core: Core = .{},
    field: siv.Node = .null,
    browse: siv.Node = .null,

    fn onText(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        forward(widget.cast(Path, user_data).core.node, e, 0);
        return .handled;
    }

    fn onBrowse(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Path, user_data);
        _ = siv.nodeEmit(self.core.node, .{ .type = .activate, .target = self.core.node }) catch {};
        return .handled;
    }

    /// `.item`: 0 the text field (`fieldText`, `setFieldText`), 1 the
    /// folder button.
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, index: u32) callconv(.c) siv.Node {
        const self = widget.cast(Path, user_data);
        if (part != .item) return .null;
        return switch (index) {
            0 => self.field,
            1 => self.browse,
            else => .null,
        };
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Path, user_data);
        siv.widgetSetDisabled(txn, self.field, value);
        siv.widgetSetDisabled(txn, self.browse, value);
    }
};

/// A file path with a folder button.  Reports `change` with the text as it
/// is typed, and `activate` when the folder button is pressed, for the
/// application to open a file browser.
pub fn pathField(txn: siv.Txn, parent: siv.Node, opts: PathOptions) siv.Node {
    const root = basic.row(txn, parent, .{ .joined = true });
    if (root == .null) return root;
    const self = widget.create(Path, txn, root, opts.label) orelse return .null;
    self.field = text_mod.textField(txn, root, .{ .label = opts.label, .text = opts.text, .placeholder = opts.placeholder, .disabled = opts.disabled });
    self.browse = basic.button(txn, root, .{ .label = "Browse", .icon = .file_folder, .icon_only = true, .disabled = opts.disabled });
    widget.setWeight(txn, self.browse, 0);
    siv.on(txn, self.field, .change, Path.onText, null, self);
    siv.on(txn, self.browse, .activate, Path.onBrowse, null, self);
    siv.setWidget(txn, root, .{ .user_data = self, .get_part = Path.getPart, .set_disabled = Path.setDisabled });
    return root;
}

// ---------------------------------------------------------------------------
// ID selector

pub const IdOptions = struct {
    /// The data-blocks to choose from.  Borrowed: must outlive the widget.
    items: []const []const u8,
    selected: u32 = 0,
    /// The data-blocks' icon, such as `.material`.
    icon: icons.Icon = .mesh_data,
    /// Kept even without users.
    fake_user: bool = false,
    /// The accessible name.
    label: []const u8 = "Data-Block",
};

/// What the duplicate and unlink buttons report (`select`'s index).
pub const IdAction = enum(u32) { duplicate, unlink };

const Id = struct {
    core: Core = .{},
    browse: siv.Node = .null,
    name: siv.Node = .null,
    fake: siv.Node = .null,
    duplicate: siv.Node = .null,
    unlink: siv.Node = .null,
    items: []const []const u8 = &.{},
    icons_buf: [max_items]icons.Icon = undefined,

    const max_items = 64;

    fn onBrowse(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Id, user_data);
        if (e.index < self.items.len) {
            if (siv.txnBegin(e.window)) |txn| {
                text_mod.setFieldText(txn, self.name, self.items[e.index]);
                siv.txnCommit(txn) catch {};
            } else |_| {}
        }
        forward(self.core.node, e, e.index);
        return .handled;
    }

    fn onName(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Id, user_data);
        // A rename keeps the chosen item's index.
        const index: u32 = @intFromFloat(siv.widgetGetValue(self.browse) catch 0);
        forward(self.core.node, e, index);
        return .handled;
    }

    fn report(self: *Id, action: IdAction) void {
        _ = siv.nodeEmit(self.core.node, .{ .type = .select, .index = @backingInt(action), .target = self.core.node }) catch {};
    }

    fn onDuplicate(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
        widget.cast(Id, user_data).report(.duplicate);
        return .handled;
    }

    /// Unlinking empties the name, as Blender does, and reports it.
    fn onUnlink(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Id, user_data);
        if (siv.txnBegin(e.window)) |txn| {
            text_mod.setFieldText(txn, self.name, "");
            siv.txnCommit(txn) catch {};
        } else |_| {}
        self.report(.unlink);
        return .handled;
    }

    /// `.item`: 0 the browse menu, 1 the name field, 2 fake user,
    /// 3 duplicate, 4 unlink.
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, index: u32) callconv(.c) siv.Node {
        const self = widget.cast(Id, user_data);
        if (part != .item) return .null;
        return switch (index) {
            0 => self.browse,
            1 => self.name,
            2 => self.fake,
            3 => self.duplicate,
            4 => self.unlink,
            else => .null,
        };
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return siv.widgetGetValue(widget.cast(Id, user_data).browse) catch 0;
    }
};

/// A data-block selector (Blender's `template_ID`).  Reports `change` with
/// the chosen item's index (and the name's text, when it is edited), and
/// `select` with an `IdAction` from the duplicate and unlink buttons.
pub fn idSelector(txn: siv.Txn, parent: siv.Node, opts: IdOptions) siv.Node {
    if (opts.items.len == 0 or opts.items.len > Id.max_items or opts.selected >= opts.items.len) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    const root = basic.row(txn, parent, .{ .joined = true });
    if (root == .null) return root;
    const self = widget.create(Id, txn, root, opts.label) orelse return .null;
    self.items = opts.items;
    for (self.icons_buf[0..opts.items.len]) |*i| i.* = opts.icon;
    siv.setSemantics(txn, root, .{ .role = .group, .label = opts.label });

    self.browse = menu.dropdown(txn, root, .{ .options = opts.items, .icons = self.icons_buf[0..opts.items.len], .icon_only = true, .selected = opts.selected, .label = "Browse" });
    self.name = text_mod.textField(txn, root, .{ .label = "Name", .text = opts.items[opts.selected] });
    self.fake = basic.toggle(txn, root, .{ .label = "Fake User", .icon = .fake_user_off, .icon_on = .fake_user_on, .value = opts.fake_user, .icon_only = true });
    self.duplicate = basic.button(txn, root, .{ .label = "Duplicate", .icon = .duplicate, .icon_only = true });
    self.unlink = basic.button(txn, root, .{ .label = "Unlink", .icon = .x, .icon_only = true });
    // The name takes the row; the buttons their own width.
    for ([_]siv.Node{ self.browse, self.fake, self.duplicate, self.unlink }) |n| widget.setWeight(txn, n, 0);

    siv.on(txn, self.browse, .change, Id.onBrowse, null, self);
    siv.on(txn, self.name, .change, Id.onName, null, self);
    siv.on(txn, self.duplicate, .activate, Id.onDuplicate, null, self);
    siv.on(txn, self.unlink, .activate, Id.onUnlink, null, self);
    siv.setWidget(txn, root, .{ .user_data = self, .get_part = Id.getPart, .get_value = Id.getValue });
    return root;
}
