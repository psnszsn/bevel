//! Collapsible panels, tab rows, boxes, and list and tree views.
//!
//! Containers return the node to add children to along with their root.
//!
//! Ported from BUI kit/intern/kit_panel.c and kit_views.c, which follow
//! Blender's interface_panel.cc and interface_template_list.cc.  Reordering
//! panels by dragging their headers is not ported.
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

/// Space between widgets in a column, as `bevel.column` leaves.
const spacing: f32 = 1;

fn panelRadius() f32 {
    return state.theme.panel_roundness * 0.5 * theme.unit;
}

// ---------------------------------------------------------------------------
// Panel

pub const PanelOptions = struct {
    /// The title in the header.
    label: []const u8 = "",
    icon: icons.Icon = .none,
    open: bool = true,
    /// A panel nested in another panel: no header background or grip.
    sub: bool = false,
    /// The header cannot be clicked open or closed.
    disabled: bool = false,
};

const header_h: f32 = 1.2 * theme.unit;

const PanelState = struct {
    core: Core = .{},
    face: Face = .{},
    opts: PanelOptions = .{},
    open: bool = true,
    root: siv.Node = .null,
    body_stack: siv.Node = .null,
    body: siv.Node = .null,
    chevron: siv.Node = .null,
    /// Widgets the application puts in the header, after the chevron.
    header: siv.Node = .null,
    icon: siv.Node = .null,
    text: siv.Node = .null,
    grip: siv.Node = .null,

    /// The grip at the header's end, and the room it takes.
    const grip_w: f32 = 1.15 * theme.unit;

    fn textColor(self: *const PanelState) draw.Color {
        if (self.core.disabled) return state.theme.text.opacity(0.5);
        return if (self.core.hover) state.theme.text_hi else state.theme.text;
    }

    pub fn apply(self: *PanelState, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .button, .{ .expanded = if (self.open) .on else .off, .flags = .{ .focusable = true } });
        siv.setSemantics(txn, self.body, .{ .role = .group, .label = self.core.label });
        siv.setHidden(txn, self.body_stack, !self.open);
        const t = &state.theme;
        var header_color = t.panel_header;
        if (self.core.hover and !self.core.disabled) header_color = draw.shade(header_color, 6);
        // The outline around header and body is the panel's (`outlineLook`).
        face.style(txn, &self.core, self.face, .{
            .colors = t.regular,
            .fill = !self.opts.sub,
            .fill_color = header_color,
            .outline = false,
            .corners = if (self.open) .top else .all,
            .radius = panelRadius(),
            .padding = .{ .start = 0.25 * theme.unit, .end = if (self.opts.sub) 0 else grip_w - theme.icon_size },
        });
        const color = self.textColor();
        face.setTextColor(txn, self.text, color, .left);
        face.setIcon(txn, self.icon, self.opts.icon, color);
        face.setIcon(txn, self.grip, if (self.opts.sub) .none else .grip, t.text.opacity(0.5));
        siv.invalidate(txn, self.chevron);
    }

    fn drawChevron(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(PanelState, user_data);
        const c: draw.Point = .{ .x = w / 2, .y = h / 2 };
        (Ctx{ .d = d }).chevron(c, 0.45 * theme.unit, if (self.open) .bottom else .right, self.textColor().opacity(0.8));
    }

    fn backLook() siv.VisualDesc.Options {
        return .{ .background = state.theme.panel_back.toSiv(), .radius = draw.Corners.bottom.visual(panelRadius()) };
    }

    fn subBackLook() siv.VisualDesc.Options {
        return .{ .background = state.theme.panel_sub_back.toSiv(), .radius = draw.Corners.bottom.visual(panelRadius()) };
    }

    /// One outline around header and body, over both.
    fn outlineLook() siv.VisualDesc.Options {
        return .{ .border_color = state.theme.panel_outline.toSiv(), .border_width = 1, .radius = draw.Corners.all.visual(panelRadius()) };
    }

    fn onActivate(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(PanelState, user_data);
        if (self.core.disabled) return .pass;
        const txn = siv.txnBegin(e.window) catch return .pass;
        self.open = !self.open;
        self.apply(txn);
        siv.txnCommit(txn) catch return .pass;
        widget.emitChange(self.root, if (self.open) 1 else 0, @intFromBool(self.open));
        return .handled;
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(PanelState, user_data);
        self.open = value != 0;
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return if (widget.cast(PanelState, user_data).open) 1 else 0;
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(PanelState, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        face.setText(txn, self.text, self.core.label);
        self.apply(txn);
    }

    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(PanelState, user_data);
        self.opts.icon = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(PanelState, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    /// `.content`: the column to add the panel's widgets to.  `.start`: a
    /// row in the header, after the chevron, for widgets such as the
    /// checkbox that turns a feature on (Blender's `draw_header`).
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, _: u32) callconv(.c) siv.Node {
        const self = widget.cast(PanelState, user_data);
        return switch (part) {
            .content => self.body,
            .start => self.header,
            else => .null,
        };
    }
};

/// A titled group of widgets that collapses when its header is clicked.
/// Reports `change` with 1 when opened, 0 when closed.  Add its widgets to
/// `siv.widgetGetPart(panel, .content, 0)`.
pub fn panel(txn: siv.Txn, parent: siv.Node, opts: PanelOptions) siv.Node {
    const title = opts.label;
    const root = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .start });
    if (root == .null) return .null;
    widget.rigid(txn, root);
    const column = siv.flex(txn, root, .{ .axis = .column, .align_items = .stretch });
    // The header: chevron, icon, title and grip, half a pad apart.
    const self = face.leaf(PanelState, txn, column, title, 4 * theme.unit, .{
        .flex = .{ .axis = .row, .align_items = .center, .gap = 0.5 * theme.pad },
    }) orelse return .null;
    self.opts = opts;
    self.open = opts.open;
    self.root = root;
    self.core.disabled = opts.disabled;
    self.core.height = header_h;
    self.core.emboss = false;
    const base = self.face.base;
    // The chevron and the header's widgets in one item, so that no widgets
    // leave no gap.
    const lead = siv.flex(txn, base, .{ .axis = .row, .align_items = .center });
    siv.setDefaultLayout(txn, lead, .{ .flags = .{ .no_shrink = true } });
    siv.setSemantics(txn, lead, .{ .role = .none });
    self.chevron = face.glyph(txn, lead, theme.icon_size, header_h, PanelState.drawChevron, self);
    // Widgets 0.4 units apart (`panel_header_widgets_w`).
    self.header = siv.flex(txn, lead, .{ .axis = .row, .align_items = .center, .gap = 0.4 * theme.unit });
    self.icon = face.icon(txn, base);
    self.text = face.textGrow(txn, base, title);
    if (!opts.sub) self.grip = face.icon(txn, base);

    self.body_stack = siv.stack(txn, column, .{ .align_x = .stretch, .align_y = .stretch });
    widget.rigid(txn, self.body_stack);
    if (opts.sub) {
        const pad = 0.25 * theme.unit;
        _ = face.backdrop(txn, self.body_stack, .{ .inset_start = pad, .inset_end = pad, .inset_bottom = pad }, PanelState.subBackLook);
    } else {
        _ = face.backdrop(txn, self.body_stack, .{}, PanelState.backLook);
    }
    const body = siv.flex(txn, self.body_stack, .{ .axis = .column, .gap = 1, .align_items = .stretch });
    self.body = body;
    const l = widget.create(widget.Layout, txn, body, "") orelse return .null;
    l.axis = .column;
    const side: f32 = if (opts.sub) 0.5 * theme.unit else 0.4 * theme.unit;
    siv.setLayout(txn, body, .{ .padding = .{ .start = side, .end = side, .top = 0.2 * theme.unit, .bottom = 0.35 * theme.unit } });
    if (!opts.sub) _ = face.backdrop(txn, root, .{}, PanelState.outlineLook);

    siv.onDefault(txn, self.core.node, .activate, PanelState.onActivate, null, self);
    siv.setWidget(txn, root, .{
        .user_data = self,
        .set_label = PanelState.setLabel,
        .set_icon = PanelState.setIcon,
        .set_disabled = PanelState.setDisabled,
        .set_value = PanelState.setValue,
        .get_value = PanelState.getValue,
        .get_part = PanelState.getPart,
    });
    self.apply(txn);
    return root;
}

// ---------------------------------------------------------------------------
// Box

/// A box's and a list's frame: a widget base in the box colours, with the
/// emboss line in the last pixel.
fn boxLook() siv.VisualDesc.Options {
    return face.baseVisual(state.theme.box, .all, true);
}

/// A framed group (Blender's `layout.box()`).  Returns the column inside.
pub fn box(txn: siv.Txn, parent: siv.Node) siv.Node {
    const outer = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    widget.rigid(txn, outer);
    _ = face.backdrop(txn, outer, .{ .inset_bottom = 1 }, boxLook);
    const body = siv.flex(txn, outer, .{ .axis = .column, .gap = 1, .align_items = .stretch });
    const l = widget.create(widget.Layout, txn, body, "") orelse return .null;
    l.axis = .column;
    const pad = 0.25 * theme.unit;
    siv.setLayout(txn, body, .{ .padding = .{ .start = pad, .end = pad, .top = pad, .bottom = pad + 1 } });
    return body;
}

// ---------------------------------------------------------------------------
// Tabs

pub const TabsOptions = struct {
    /// The tabs' labels.  Borrowed for the build only.
    labels: []const []const u8,
    selected: u32 = 0,
    /// The accessible name of the row.
    label: []const u8 = "",
    disabled: bool = false,
    /// A page under the strip for each tab, shown while its tab is
    /// (`siv.widgetGetPart(tabs, .panel, index)`).
    pages: bool = false,
};

const Tabs = struct {
    core: Core = .{},
    selected: u32 = 0,
    count: u32 = 0,
    /// The pages' columns, if the row has pages.
    pages: siv.Node = .null,

    fn pageAt(self: *const Tabs, index: u32) siv.Node {
        var n = siv.nodeGetRelated(self.pages, .first_child);
        var i: u32 = 0;
        while (n != .null and i < index) : (i += 1) n = siv.nodeGetRelated(n, .next);
        return n;
    }

    fn backLook() siv.VisualDesc.Options {
        return .{ .background = state.theme.tabs_bg.toSiv() };
    }

    fn itemAt(self: *const Tabs, index: u32) siv.Node {
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        var i: u32 = 0;
        while (n != .null and i < index) : (i += 1) n = siv.nodeGetRelated(n, .next);
        return n;
    }

    fn apply(self: *Tabs, txn: siv.Txn) void {
        siv.setSemantics(txn, self.core.node, .{ .role = .tab_list, .label = self.core.label, .flags = .{ .disabled = self.core.disabled } });
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        while (n != .null) : (n = siv.nodeGetRelated(n, .next)) {
            if (widget.get(Tab, n)) |tab| tab.apply(txn);
        }
        var page = siv.nodeGetRelated(self.pages, .first_child);
        var i: u32 = 0;
        while (page != .null) : ({
            page = siv.nodeGetRelated(page, .next);
            i += 1;
        }) siv.setHidden(txn, page, i != self.selected);
    }

    fn choose(self: *Tabs, window: siv.Window, index: u32, focus: bool) void {
        if (self.core.disabled or index >= self.count or index == self.selected) return;
        const txn = siv.txnBegin(window) catch return;
        self.selected = index;
        self.apply(txn);
        siv.txnCommit(txn) catch return;
        if (focus) siv.nodeFocus(self.itemAt(index)) catch {};
        widget.emitChange(self.core.root, @floatFromInt(index), index);
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Tabs, user_data);
        if (!e.flags.pressed) return .pass;
        const step: i64 = switch (e.keysym) {
            .right => 1,
            .left => -1,
            else => return .pass,
        };
        const next = @as(i64, self.selected) + step;
        if (next >= 0 and next < self.count) self.choose(e.window, @intCast(next), true);
        return .handled;
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(Tabs, user_data);
        if (value < 0 or value >= @as(f64, @floatFromInt(self.count)) or value != @floor(value)) {
            siv.txnFail(txn, .error_invalid_argument);
            return;
        }
        self.selected = @intFromFloat(value);
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return @floatFromInt(widget.cast(Tabs, user_data).selected);
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Tabs, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Tabs, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    /// `.tab`: the tab at `index`, to relabel it (`siv.widgetSetLabel`).
    /// `.panel`: its page, with `pages`.
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, index: u32) callconv(.c) siv.Node {
        const self = widget.cast(Tabs, user_data);
        if (index >= self.count) return .null;
        return switch (part) {
            .tab => self.itemAt(index),
            .panel => self.pageAt(index),
            else => .null,
        };
    }
};

const Tab = struct {
    core: Core = .{},
    face: Face = .{},
    index: u32 = 0,
    text: siv.Node = .null,

    fn tabs(node: siv.Node) ?*Tabs {
        return widget.get(Tabs, siv.nodeGetRelated(node, .parent));
    }

    pub fn apply(self: *Tab, txn: siv.Txn) void {
        const group = tabs(self.core.node) orelse return;
        const selected = group.selected == self.index;
        self.core.disabled = group.core.disabled;
        self.core.min_w = state.textWidth(self.core.label) + 2 * theme.unit;
        widget.semantics(txn, &self.core, .tab, .{ .selected = if (selected) .on else .off, .position = self.index + 1, .set_size = group.count, .flags = .{ .focusable = selected } });
        const colors = draw.widgetState(state.theme.tab, .{ .select = selected, .hover = self.core.hover and !selected, .disabled = self.core.disabled });
        face.style(txn, &self.core, self.face, .{ .colors = colors, .corners = .top, .padding = .{ .start = theme.pad, .end = theme.pad } });
        face.setTextColor(txn, self.text, colors.text, .center);
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Tab, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        face.setText(txn, self.text, self.core.label);
        self.apply(txn);
    }

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Tab, user_data);
        if (self.core.track(e)) self.core.redraw(e.window);
        if (e.phase == .down and e.button == .primary) {
            if (tabs(node)) |g| g.choose(e.window, self.index, false);
        }
        return .pass;
    }
};

/// A row of tabs along the top of a region.  Reports `change` with the
/// tab's index.  `siv.widgetGetPart` with `.tab` gives a tab's node.
pub fn tabRow(txn: siv.Txn, parent: siv.Node, opts: TabsOptions) siv.Node {
    const labels = opts.labels;
    if (labels.len == 0 or opts.selected >= labels.len) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    // With pages, the strip and the pages in a column.
    const root = if (opts.pages) siv.flex(txn, parent, .{ .axis = .column, .gap = spacing, .align_items = .stretch }) else .null;
    const outer = siv.stack(txn, if (opts.pages) root else parent, .{ .align_x = .stretch, .align_y = .stretch });
    widget.rigid(txn, outer);
    if (opts.pages) widget.rigid(txn, root);
    _ = face.backdrop(txn, outer, .{}, Tabs.backLook);
    const row = siv.flex(txn, outer, .{ .axis = .row, .gap = 1, .align_items = .end });
    siv.setLayout(txn, row, .{ .padding = .{ .start = 4, .end = 4, .top = 3 } });
    const self = widget.create(Tabs, txn, row, opts.label) orelse return .null;
    self.core.root = if (opts.pages) root else outer;
    self.selected = opts.selected;
    self.count = @intCast(labels.len);
    self.core.disabled = opts.disabled;
    siv.onDefault(txn, row, .key, Tabs.onKey, null, self);
    siv.setWidget(txn, self.core.root, .{
        .user_data = self,
        .set_label = Tabs.setLabel,
        .set_disabled = Tabs.setDisabled,
        .set_value = Tabs.setValue,
        .get_value = Tabs.getValue,
        .get_part = Tabs.getPart,
    });
    for (labels, 0..) |text, i| {
        const tab = face.leaf(Tab, txn, row, text, 0, .{}) orelse return .null;
        tab.index = @intCast(i);
        tab.core.height = 1.25 * theme.unit;
        tab.core.emboss = false;
        tab.text = face.textGrow(txn, tab.face.base, text);
        siv.onDefault(txn, tab.core.node, .pointer, Tab.onPointer, null, tab);
        siv.setWidget(txn, tab.core.node, .{ .user_data = tab, .set_label = Tab.setLabel });
    }
    if (opts.pages) {
        self.pages = siv.box(txn, root);
        widget.rigid(txn, self.pages);
        siv.setSemantics(txn, self.pages, .{ .role = .none });
        for (labels) |text| {
            const page = siv.flex(txn, self.pages, .{ .axis = .column, .gap = spacing, .align_items = .stretch });
            const l = widget.create(widget.Layout, txn, page, "") orelse return .null;
            l.axis = .column;
            siv.setSemantics(txn, page, .{ .role = .tab_panel, .label = text });
        }
    }
    self.apply(txn);
    return self.core.root;
}

// ---------------------------------------------------------------------------
// List and tree views

pub const ListOptions = struct {
    /// Rows visible before the list scrolls.
    rows: f32 = 5,
    /// The accessible name.
    label: []const u8 = "",
    /// The id of the item selected at first.
    selected: ?u32 = null,
    /// Toggles at the end of every row, as the outliner's hide, select and
    /// render columns.  Borrowed: must outlive the list.
    columns: []const ToggleColumn = &.{},
};

/// A column of toggles at the end of a list's rows: each row's toggle shows
/// `off` or `on`.  A click flips it and the list reports `change` with the
/// column as the index, 1 or 0 as the value, and the row as the target.
pub const ToggleColumn = struct {
    label: []const u8,
    off: icons.Icon,
    on: icons.Icon,

    /// The outliner's columns.
    pub const hide: ToggleColumn = .{ .label = "Hide", .off = .hide_off, .on = .hide_on };
    pub const select: ToggleColumn = .{ .label = "Disable Selection", .off = .restrict_select_off, .on = .restrict_select_on };
    pub const render: ToggleColumn = .{ .label = "Disable in Renders", .off = .restrict_render_off, .on = .restrict_render_on };
};

const ListState = struct {
    core: Core = .{},
    root: siv.Node = .null,
    selected: ?u32 = null,
    selected_node: siv.Node = .null,
    columns: []const ToggleColumn = &.{},

    /// The list a row belongs to: the nearest ancestor that is one.
    fn of(node: siv.Node) ?*ListState {
        var n = siv.nodeGetRelated(node, .parent);
        while (n != .null) : (n = siv.nodeGetRelated(n, .parent)) {
            if (widget.get(ListState, n)) |l| return l;
        }
        return null;
    }

    fn select(self: *ListState, window: siv.Window, item: *ListItem) void {
        if (self.selected_node == item.core.node) return;
        const txn = siv.txnBegin(window) catch return;
        if (self.selected_node != .null) {
            if (widget.get(ListItem, self.selected_node)) |old| old.applySelected(txn, false);
        }
        self.selected = item.id;
        self.selected_node = item.core.node;
        item.applySelected(txn, true);
        siv.txnCommit(txn) catch return;
        _ = siv.nodeEmit(self.root, .{ .type = .select, .index = item.id, .target = self.root }) catch {};
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(ListState, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        siv.setSemantics(txn, self.core.node, .{ .role = .list, .label = self.core.label });
    }

    /// `.content`: the column to add rows to.
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, _: u32) callconv(.c) siv.Node {
        const self = widget.cast(ListState, user_data);
        return if (part == .content) self.core.node else .null;
    }

    fn activate(self: *ListState, item: *const ListItem) void {
        _ = siv.nodeEmit(self.root, .{ .type = .select, .index = item.id, .clicks = 2, .target = self.root }) catch {};
    }

    /// The row after (or before) `node` among the rows that are shown.
    fn neighbour(self: *const ListState, node: siv.Node, forward: bool) siv.Node {
        var n = node;
        while (true) {
            n = if (forward) nextInTree(n, self.core.node) else prevInTree(n, self.core.node);
            if (n == .null) return .null;
            if (widget.get(ListItem, n) == null) continue;
            if (siv.nodeIsShown(n) catch false) return n;
        }
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(ListState, user_data);
        if (!e.flags.pressed) return .pass;
        const item = widget.get(ListItem, e.target) orelse return .pass;
        switch (e.keysym) {
            .down, .up => {
                const next = self.neighbour(e.target, e.keysym == .down);
                if (next == .null) return .handled;
                const ni = widget.get(ListItem, next).?;
                self.select(e.window, ni);
                siv.nodeFocus(next) catch {};
                if (siv.txnBegin(e.window)) |txn| {
                    siv.scrollIntoView(txn, next, .nearest);
                    siv.txnCommit(txn) catch {};
                } else |_| {}
            },
            .right => if (item.expandable and !item.expanded) item.setExpanded(e.window, true),
            .left => if (item.expandable and item.expanded) item.setExpanded(e.window, false),
            .@"return", .kp_enter => self.activate(item),
            else => return .pass,
        }
        return .handled;
    }
};

/// Document order over a subtree: the node after `n`, staying under `top`.
fn nextInTree(n: siv.Node, top: siv.Node) siv.Node {
    const child = siv.nodeGetRelated(n, .first_child);
    if (child != .null) return child;
    var cur = n;
    while (cur != .null and cur != top) {
        const next = siv.nodeGetRelated(cur, .next);
        if (next != .null) return next;
        cur = siv.nodeGetRelated(cur, .parent);
    }
    return .null;
}

fn prevInTree(n: siv.Node, top: siv.Node) siv.Node {
    if (n == top) return .null;
    var prev = siv.nodeGetRelated(n, .previous);
    if (prev == .null) {
        const parent = siv.nodeGetRelated(n, .parent);
        return if (parent == top) .null else parent;
    }
    while (true) {
        const last = siv.nodeGetRelated(prev, .last_child);
        if (last == .null) return prev;
        prev = last;
    }
}

/// A framed, scrolling list (Blender's UIList).  Reports `select` with the
/// chosen item's id; the event's `clicks` is 2 when the item was double
/// clicked or Enter was pressed on it, to open it.  Add `listItem`s and
/// `treeItem`s to `siv.widgetGetPart(list, .content, 0)`.
pub fn listBox(txn: siv.Txn, parent: siv.Node, opts: ListOptions) siv.Node {
    const outer = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    if (outer == .null) return .null;
    widget.rigid(txn, outer);
    _ = face.backdrop(txn, outer, .{ .inset_bottom = 1 }, boxLook);
    const scroller = siv.scroll(txn, outer, .vertical);
    siv.setLayout(txn, scroller, .{
        .height = .{ .unit = .px, .value = opts.rows * theme.unit + 6 },
        .padding = .{ .start = 3, .end = 3, .top = 3, .bottom = 4 },
    });
    const content = siv.flex(txn, scroller, .{ .axis = .column, .align_items = .stretch });
    const self = widget.create(ListState, txn, content, opts.label) orelse return .null;
    self.root = outer;
    self.selected = opts.selected;
    self.columns = opts.columns[0..@min(opts.columns.len, ListItem.max_columns)];
    siv.setSemantics(txn, content, .{ .role = .list, .label = opts.label });
    siv.onDefault(txn, content, .key, ListState.onKey, null, self);
    siv.setWidget(txn, outer, .{ .user_data = self, .set_label = ListState.setLabel, .get_part = ListState.getPart });
    return outer;
}

pub const ItemOptions = struct {
    label: []const u8 = "",
    /// Reported as the list's `select` index.
    id: u32 = 0,
    icon: icons.Icon = .none,
    disabled: bool = false,
    /// Tree rows: starts expanded.
    expanded: bool = true,
    /// Shown dimmed at the right, such as a file's size.
    detail: []const u8 = "",
    /// The list's toggle columns that start on, a bit each.
    toggles: u8 = 0,
};

const ListItem = struct {
    core: Core = .{},
    face: Face = .{},
    id: u32 = 0,
    icon: icons.Icon = .none,
    depth: u32 = 0,
    expandable: bool = false,
    expanded: bool = true,
    children: siv.Node = .null,
    selected: bool = false,
    detail: []const u8 = "",
    arrow: siv.Node = .null,
    icon_node: siv.Node = .null,
    text: siv.Node = .null,
    detail_node: siv.Node = .null,
    toggles: u8 = 0,
    toggle_nodes: [max_columns]siv.Node = @splat(.null),
    columns: []const ToggleColumn = &.{},

    const arrow_w: f32 = theme.unit * 0.8;
    const max_columns = 4;

    /// The toggle column under `x` in the row, if any: the last columns of
    /// the row, a unit each, before half a pad.
    fn columnAt(self: *const ListItem, x: f32, w: f32) ?u32 {
        const n: f32 = @floatFromInt(self.columns.len);
        const x0 = w - 0.5 * theme.pad - n * theme.unit;
        if (x < x0 or x >= w - 0.5 * theme.pad) return null;
        return @intFromFloat(@floor((x - x0) / theme.unit));
    }

    fn indent(self: *const ListItem) f32 {
        return @as(f32, @floatFromInt(self.depth)) * theme.unit;
    }

    fn applySelected(self: *ListItem, txn: siv.Txn, on: bool) void {
        self.selected = on;
        self.apply(txn);
    }

    fn colors(self: *const ListItem) theme.WidgetColors {
        var c = draw.widgetState(state.theme.list_item, .{ .select = self.selected, .disabled = self.core.disabled });
        if (self.core.hover and !self.selected and !self.core.disabled) {
            c.inner = draw.blend3(c.inner, c.text, 0.2);
            c.inner.a = 0x40;
        }
        return c;
    }

    pub fn apply(self: *ListItem, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, if (self.expandable or self.depth > 0) .tree_item else .list_item, .{
            .selected = if (self.selected) .on else .off,
            .expanded = if (!self.expandable) .unset else if (self.expanded) .on else .off,
            .level = self.depth + 1,
            .flags = .{ .focusable = true },
        });
        const icon_w: f32 = if (self.icon != .none) theme.unit else 0;
        self.core.min_w = @as(f32, @floatFromInt(self.depth)) * theme.unit + arrow_w + icon_w + state.textWidth(self.core.label) + 2 * theme.pad;
        const c = self.colors();
        face.style(txn, &self.core, self.face, .{
            .colors = c,
            .outline = false,
            .corners = .all,
            .padding = .{ .start = self.indent(), .end = 0.5 * theme.pad },
        });
        face.setIcon(txn, self.icon_node, self.icon, c.text);
        // Without an icon the label starts half a pad in.
        siv.setDefaultLayout(txn, self.text, .{ .grow = 1, .shrink = 1, .padding = .{ .start = if (self.icon == .none) 0.5 * theme.pad else 0 } });
        face.setTextColor(txn, self.text, c.text, .left);
        face.setTextColor(txn, self.detail_node, c.text.opacity(0.6), .right);
        for (self.columns, 0..) |col, k| {
            // On (hidden, restricted) dimmer than off (`tree_draw_row`).
            const on = (self.toggles >> @intCast(k)) & 1 != 0;
            const color = state.theme.text.opacity(if (on) 115.0 / 255.0 else 217.0 / 255.0);
            face.setIcon(txn, self.toggle_nodes[k], if (on) col.on else col.off, color);
            siv.setHidden(txn, self.toggle_nodes[k], false);
            siv.setSemantics(txn, self.toggle_nodes[k], .{ .role = .toggle_button, .label = col.label, .pressed = if (on) .on else .off });
        }
        if (self.arrow != .null) siv.invalidate(txn, self.arrow);
    }

    fn drawArrow(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(ListItem, user_data);
        if (!self.expandable) return;
        const c: draw.Point = .{ .x = w / 2, .y = h / 2 };
        (Ctx{ .d = d }).chevron(c, 0.4 * theme.unit, if (self.expanded) .bottom else .right, self.colors().text.opacity(0.8));
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(ListItem, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        face.setText(txn, self.text, self.core.label);
        self.apply(txn);
    }

    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(ListItem, user_data);
        self.icon = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(ListItem, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    /// Tree rows, `.content`: the column to add the row's children to.
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, _: u32) callconv(.c) siv.Node {
        const self = widget.cast(ListItem, user_data);
        return if (part == .content) self.children else .null;
    }

    fn setExpanded(self: *ListItem, window: siv.Window, on: bool) void {
        const txn = siv.txnBegin(window) catch return;
        self.expanded = on;
        siv.setHidden(txn, self.children, !on);
        self.apply(txn);
        siv.txnCommit(txn) catch return;
        widget.emitChange(self.core.node, if (on) 1 else 0, @intFromBool(on));
    }

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(ListItem, user_data);
        if (self.core.track(e)) self.core.redraw(e.window);
        if (e.phase != .down or e.button != .primary or self.core.disabled) return .pass;
        const x0 = self.indent();
        if (self.expandable and e.x >= x0 and e.x < x0 + arrow_w) {
            self.setExpanded(e.window, !self.expanded);
            return .handled;
        }
        const list = ListState.of(node) orelse return .pass;
        const rect = siv.nodeGetRect(node) catch return .pass;
        if (self.columnAt(e.x, rect.width)) |k| {
            const bit = @as(u8, 1) << @intCast(k);
            self.toggles ^= bit;
            self.core.redraw(e.window);
            const on = self.toggles & bit != 0;
            _ = siv.nodeEmit(list.root, .{ .type = .change, .index = k, .value = if (on) 1 else 0, .target = node }) catch {};
            return .handled;
        }
        list.select(e.window, self);
        if (e.clicks == 2) list.activate(self);
        return .pass;
    }

    fn build(txn: siv.Txn, parent: siv.Node, opts: ItemOptions, depth: u32, expandable: bool) ?*ListItem {
        const label = opts.label;
        var tail: [512]u8 = undefined;
        const both = std.fmt.bufPrint(&tail, "{s}{s}", .{ label, opts.detail }) catch {
            siv.txnFail(txn, .error_invalid_argument);
            return null;
        };
        const self = face.leaf(ListItem, txn, parent, both, 0, .{ .interactive = false }) orelse return null;
        if (both.len > label.len) {
            self.detail = self.core.label[label.len..];
            self.core.label = self.core.label[0..label.len];
        }
        self.id = opts.id;
        self.icon = opts.icon;
        self.depth = depth;
        self.expandable = expandable;
        self.expanded = opts.expanded;
        self.core.disabled = opts.disabled;
        self.core.emboss = false;

        // Arrow column (tree rows), icon centred in a unit or half a pad,
        // the label, and the detail at the end.
        const base = self.face.base;
        if (expandable or depth > 0) self.arrow = face.glyph(txn, base, arrow_w, self.core.height, drawArrow, self);
        self.icon_node = face.icon(txn, base);
        const side = 0.5 * (theme.unit - theme.icon_size);
        siv.setDefaultLayout(txn, self.icon_node, .{ .padding = .{ .start = side, .end = side } });
        self.text = face.text(txn, base, self.core.label);
        if (self.detail.len > 0) {
            self.detail_node = face.text(txn, base, self.detail);
            siv.setDefaultLayout(txn, self.detail_node, .{ .padding = .{ .start = theme.pad }, .flags = .{ .no_shrink = true } });
        }
        if (ListState.of(self.core.node)) |list| {
            self.columns = list.columns;
            self.toggles = opts.toggles;
            for (self.toggle_nodes[0..list.columns.len]) |*t| {
                t.* = face.icon(txn, base);
                siv.setDefaultLayout(txn, t.*, .{ .padding = .{ .start = side, .end = side } });
            }
        }
        siv.onDefault(txn, self.core.node, .pointer, onPointer, null, self);
        siv.setWidget(txn, self.core.node, .{
            .user_data = self,
            .set_label = setLabel,
            .set_icon = setIcon,
            .set_disabled = setDisabled,
            .get_part = getPart,
        });
        if (ListState.of(self.core.node)) |list| {
            if (list.selected == opts.id and list.selected_node == .null) {
                list.selected_node = self.core.node;
                self.selected = true;
            }
        }
        self.apply(txn);
        return self;
    }
};

/// The nesting level of rows added under `parent`.
fn depthUnder(parent: siv.Node) u32 {
    // A tree item's children column carries its depth.
    if (widget.get(ChildColumn, parent)) |c| return c.depth;
    return 0;
}

const ChildColumn = struct {
    core: Core = .{},
    depth: u32 = 0,
};

/// One row of a list, added to a list's or a tree row's `.content` part.
pub fn listItem(txn: siv.Txn, parent: siv.Node, opts: ItemOptions) siv.Node {
    const self = ListItem.build(txn, parent, opts, depthUnder(parent), false) orelse return .null;
    return self.core.node;
}

/// A row with an arrow that shows and hides its children.  Reports `change`
/// with 1 when expanded, 0 when collapsed.  Add its child rows to
/// `siv.widgetGetPart(row, .content, 0)`.
pub fn treeItem(txn: siv.Txn, parent: siv.Node, opts: ItemOptions) siv.Node {
    const depth = depthUnder(parent);
    const self = ListItem.build(txn, parent, opts, depth, true) orelse return .null;
    const children = siv.flex(txn, parent, .{ .axis = .column, .align_items = .stretch });
    widget.rigid(txn, children);
    const c = widget.create(ChildColumn, txn, children, "") orelse return .null;
    c.depth = depth + 1;
    self.children = children;
    siv.setHidden(txn, children, !opts.expanded);
    return self.core.node;
}

/// Removes every row of a list (`listBox`), to fill it again.
pub fn listClear(txn: siv.Txn, list: siv.Node) void {
    const content = siv.widgetGetPart(list, .content, 0);
    var n = siv.nodeGetRelated(content, .first_child);
    while (n != .null) {
        const next = siv.nodeGetRelated(n, .next);
        siv.remove(txn, n);
        n = next;
    }
    if (widget.get(ListState, content)) |st| {
        st.selected = null;
        st.selected_node = .null;
    }
}
