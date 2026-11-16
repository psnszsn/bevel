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

const Core = widget.Core;
const Rect = draw.Rect;
const Ctx = draw.Ctx;

fn panelRadius() f32 {
    return state.theme.panel_roundness * 0.5 * theme.unit;
}

// ---------------------------------------------------------------------------
// Panel

pub const PanelOptions = struct {
    icon: icons.Icon = .none,
    open: bool = true,
    /// A panel nested in another panel: no header background or grip.
    sub: bool = false,
};

pub const Panel = struct {
    /// The whole panel.  Reports `change` with 1 when opened, 0 when closed.
    root: siv.Node = .null,
    /// A column to add the panel's widgets to.
    body: siv.Node = .null,
};

const header_h: f32 = 1.2 * theme.unit;

const PanelState = struct {
    core: Core = .{},
    opts: PanelOptions = .{},
    open: bool = true,
    root: siv.Node = .null,
    body_stack: siv.Node = .null,
    back: siv.Node = .null,

    fn apply(self: *PanelState, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .button, .{ .expanded = if (self.open) .on else .off, .flags = .{ .focusable = true } });
        siv.setHidden(txn, self.body_stack, !self.open);
        siv.invalidate(txn, self.core.node);
    }

    fn drawHeader(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(PanelState, user_data);
        const ctx: Ctx = .{ .d = d };
        const t = &state.theme;
        const rad = panelRadius();
        const r: Rect = .{ .x = 0, .y = 0, .w = w, .h = h };
        if (!self.opts.sub) {
            var header_color = t.panel_header;
            if (self.core.hover) header_color = draw.shade(header_color, 6);
            ctx.fillRound(r, rad, if (self.open) .top else .all, header_color);
            // The outline runs around header and body together; here an
            // open panel's lower edge is clipped away.
            const or_: Rect = .{ .x = 0.5, .y = 0.5, .w = w - 1, .h = if (self.open) h + rad + 2 else h - 1 };
            ctx.strokeRound(or_, rad, .all, t.panel_outline, 1);
        }
        const text_color = if (self.core.hover) t.text_hi else t.text;
        var x: f32 = 0.25 * theme.unit;
        ctx.chevron(.{ .x = x + 0.4 * theme.unit, .y = h / 2 }, 0.45 * theme.unit, if (self.open) .bottom else .right, text_color.opacity(0.8));
        x += theme.unit;
        if (self.opts.icon != .none) {
            ctx.icon(self.opts.icon, .{ .x = x, .y = 0, .w = theme.icon_size, .h = h }, text_color);
            x += theme.icon_size + 0.5 * theme.pad;
        }
        const grip_w: f32 = if (self.opts.sub) 0 else 1.15 * theme.unit;
        ctx.text(.{ .x = x, .y = 0, .w = @max(0, w - x - grip_w), .h = h }, self.core.label, text_color, .left);
        if (!self.opts.sub) {
            ctx.icon(.grip, .{ .x = w - grip_w, .y = 0, .w = theme.icon_size, .h = h }, t.text.opacity(0.5));
        }
    }

    fn drawBack(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(PanelState, user_data);
        const ctx: Ctx = .{ .d = d };
        const t = &state.theme;
        const rad = panelRadius();
        if (self.opts.sub) {
            const pad = 0.25 * theme.unit;
            ctx.fillRound(.{ .x = pad, .y = 0, .w = w - 2 * pad, .h = h - pad }, rad, .bottom, t.panel_sub_back);
            return;
        }
        ctx.fillRound(.{ .x = 0, .y = 0, .w = w, .h = h }, rad, .bottom, t.panel_back);
        // The rest of the outline the header began.
        ctx.strokeRound(.{ .x = 0.5, .y = -rad - 2, .w = w - 1, .h = h + rad + 1.5 }, rad, .all, t.panel_outline, 1);
    }

    fn onActivate(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(PanelState, user_data);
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
};

/// A titled group of widgets that collapses when its header is clicked.
pub fn panel(txn: siv.Txn, parent: siv.Node, title: []const u8, opts: PanelOptions) Panel {
    const root = siv.flex(txn, parent, .{ .axis = .column, .align_items = .stretch });
    if (root == .null) return .{};
    widget.rigid(txn, root);
    const self = widget.leaf(PanelState, txn, root, title, 4 * theme.unit, PanelState.drawHeader, .{}) orelse return .{};
    self.opts = opts;
    self.open = opts.open;
    self.root = root;
    self.core.height = header_h;
    self.core.emboss = false;

    self.body_stack = siv.stack(txn, root, .{ .align_x = .stretch, .align_y = .stretch });
    widget.rigid(txn, self.body_stack);
    self.back = siv.canvas(txn, self.body_stack, .{ .user_data = self, .draw = PanelState.drawBack });
    siv.setSemantics(txn, self.back, .{ .role = .none });
    const body = siv.flex(txn, self.body_stack, .{ .axis = .column, .gap = 1, .align_items = .stretch });
    const l = widget.create(widget.Layout, txn, body, "") orelse return .{};
    l.axis = .column;
    const side: f32 = if (opts.sub) 0.5 * theme.unit else 0.4 * theme.unit;
    siv.setLayout(txn, body, .{ .padding = .{ .start = side, .end = side, .top = 0.2 * theme.unit, .bottom = 0.35 * theme.unit } });
    siv.setSemantics(txn, body, .{ .role = .group, .label = title });

    siv.onDefault(txn, self.core.node, .activate, PanelState.onActivate, null, self);
    siv.setWidget(txn, root, .{ .user_data = self, .set_value = PanelState.setValue, .get_value = PanelState.getValue });
    self.apply(txn);
    return .{ .root = root, .body = body };
}

// ---------------------------------------------------------------------------
// Box

const BoxState = struct {
    core: Core = .{},

    fn drawBack(_: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const colors = state.theme.box;
        var base: draw.Base = .init(.{ .x = 0, .y = 0, .w = w, .h = h - 1 }, colors.radius(), .all);
        base.draw(.{ .d = d }, colors);
    }
};

/// A framed group (Blender's `layout.box()`).  Returns the column inside.
pub fn box(txn: siv.Txn, parent: siv.Node) siv.Node {
    const outer = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    widget.rigid(txn, outer);
    const back = siv.canvas(txn, outer, .{ .draw = BoxState.drawBack });
    siv.setSemantics(txn, back, .{ .role = .none });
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
    selected: u32 = 0,
    label: []const u8 = "",
};

const Tabs = struct {
    core: Core = .{},
    selected: u32 = 0,
    count: u32 = 0,

    fn drawBack(_: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const ctx: Ctx = .{ .d = d };
        ctx.fillRect(.{ .x = 0, .y = 0, .w = w, .h = h }, state.theme.tabs_bg);
    }

    fn itemAt(self: *const Tabs, index: u32) siv.Node {
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        var i: u32 = 0;
        while (n != .null and i < index) : (i += 1) n = siv.nodeGetRelated(n, .next);
        return n;
    }

    fn apply(self: *Tabs, txn: siv.Txn) void {
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        var i: u32 = 0;
        while (n != .null) : (i += 1) {
            if (widget.get(Tab, n)) |tab| {
                const on = i == self.selected;
                widget.semantics(txn, &tab.core, .tab, .{ .selected = if (on) .on else .off, .position = i + 1, .set_size = self.count, .flags = .{ .focusable = on } });
                siv.invalidate(txn, n);
            }
            n = siv.nodeGetRelated(n, .next);
        }
    }

    fn choose(self: *Tabs, window: siv.Window, index: u32, focus: bool) void {
        if (index >= self.count or index == self.selected) return;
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
};

const Tab = struct {
    core: Core = .{},
    index: u32 = 0,

    fn tabs(node: siv.Node) ?*Tabs {
        return widget.get(Tabs, siv.nodeGetRelated(node, .parent));
    }

    fn drawFn(user_data: ?*anyopaque, node: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Tab, user_data);
        const group = tabs(node) orelse return;
        const selected = group.selected == self.index;
        const colors = draw.widgetState(state.theme.tab, .{ .select = selected, .hover = self.core.hover and !selected });
        var base: draw.Base = .init(.{ .x = 0, .y = 0, .w = w, .h = h }, colors.radius(), .top);
        base.emboss = false;
        base.draw(.{ .d = d }, colors);
        (Ctx{ .d = d }).text(.{ .x = theme.pad, .y = 0, .w = w - 2 * theme.pad, .h = h }, self.core.label, colors.text, .center);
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
/// tab's index.
pub fn tabRow(txn: siv.Txn, parent: siv.Node, labels: []const []const u8, opts: TabsOptions) siv.Node {
    if (labels.len == 0 or opts.selected >= labels.len) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    const outer = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    widget.rigid(txn, outer);
    const back = siv.canvas(txn, outer, .{ .draw = Tabs.drawBack });
    siv.setSemantics(txn, back, .{ .role = .none });
    const row = siv.flex(txn, outer, .{ .axis = .row, .gap = 1, .align_items = .end });
    siv.setLayout(txn, row, .{ .padding = .{ .start = 4, .end = 4, .top = 3 } });
    const self = widget.create(Tabs, txn, row, opts.label) orelse return .null;
    self.core.root = outer;
    self.selected = opts.selected;
    self.count = @intCast(labels.len);
    siv.setSemantics(txn, row, .{ .role = .tab_list, .label = opts.label });
    siv.onDefault(txn, row, .key, Tabs.onKey, null, self);
    siv.setWidget(txn, outer, .{ .user_data = self, .set_value = Tabs.setValue, .get_value = Tabs.getValue });
    for (labels, 0..) |text, i| {
        const tab = widget.leaf(Tab, txn, row, text, state.textWidth(text) + 2 * theme.unit, Tab.drawFn, .{}) orelse return .null;
        tab.index = @intCast(i);
        tab.core.height = 1.25 * theme.unit;
        tab.core.emboss = false;
        siv.setDefaultLayout(txn, tab.core.node, .{ .width = .{ .unit = .px, .value = tab.core.min_w } });
        siv.onDefault(txn, tab.core.node, .pointer, Tab.onPointer, null, tab);
    }
    self.apply(txn);
    return outer;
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
};

pub const List = struct {
    /// The framed list.  Reports `select` with the chosen item's id; the
    /// event's `clicks` is 2 when the item was double clicked or Enter was
    /// pressed on it, to open it.
    root: siv.Node = .null,
    /// Add `listItem`s and `treeItem`s here.
    content: siv.Node = .null,
};

const ListState = struct {
    core: Core = .{},
    root: siv.Node = .null,
    selected: ?u32 = null,
    selected_node: siv.Node = .null,

    fn drawBack(_: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const colors = state.theme.box;
        var base: draw.Base = .init(.{ .x = 0, .y = 0, .w = w, .h = h - 1 }, colors.radius(), .all);
        base.draw(.{ .d = d }, colors);
    }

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

/// A framed, scrolling list (Blender's UIList).
pub fn listBox(txn: siv.Txn, parent: siv.Node, opts: ListOptions) List {
    const outer = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    if (outer == .null) return .{};
    widget.rigid(txn, outer);
    const back = siv.canvas(txn, outer, .{ .draw = ListState.drawBack });
    siv.setSemantics(txn, back, .{ .role = .none });
    const scroller = siv.scroll(txn, outer, .vertical);
    siv.setLayout(txn, scroller, .{
        .height = .{ .unit = .px, .value = opts.rows * theme.unit + 6 },
        .padding = .{ .start = 3, .end = 3, .top = 3, .bottom = 4 },
    });
    const content = siv.flex(txn, scroller, .{ .axis = .column, .align_items = .stretch });
    const self = widget.create(ListState, txn, content, opts.label) orelse return .{};
    self.root = outer;
    self.selected = opts.selected;
    siv.setSemantics(txn, content, .{ .role = .list, .label = opts.label });
    siv.onDefault(txn, content, .key, ListState.onKey, null, self);
    return .{ .root = outer, .content = content };
}

pub const ItemOptions = struct {
    /// Reported as the list's `select` index.
    id: u32 = 0,
    icon: icons.Icon = .none,
    disabled: bool = false,
    /// Tree rows: starts expanded.
    expanded: bool = true,
    /// Shown dimmed at the right, such as a file's size.
    detail: []const u8 = "",
};

pub const TreeItem = struct {
    /// The row.  Reports `change` with 1 when expanded, 0 when collapsed.
    row: siv.Node = .null,
    /// Add this item's child rows here.
    children: siv.Node = .null,
};

const ListItem = struct {
    core: Core = .{},
    id: u32 = 0,
    icon: icons.Icon = .none,
    depth: u32 = 0,
    expandable: bool = false,
    expanded: bool = true,
    children: siv.Node = .null,
    selected: bool = false,
    detail: []const u8 = "",

    const arrow_w: f32 = theme.unit * 0.8;

    fn indent(self: *const ListItem) f32 {
        return @as(f32, @floatFromInt(self.depth)) * theme.unit;
    }

    fn applySelected(self: *ListItem, txn: siv.Txn, on: bool) void {
        self.selected = on;
        self.apply(txn);
    }

    fn apply(self: *ListItem, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, if (self.expandable or self.depth > 0) .tree_item else .list_item, .{
            .selected = if (self.selected) .on else .off,
            .expanded = if (!self.expandable) .unset else if (self.expanded) .on else .off,
            .level = self.depth + 1,
            .flags = .{ .focusable = true },
        });
        siv.invalidate(txn, self.core.node);
    }

    fn setExpanded(self: *ListItem, window: siv.Window, on: bool) void {
        const txn = siv.txnBegin(window) catch return;
        self.expanded = on;
        siv.setHidden(txn, self.children, !on);
        self.apply(txn);
        siv.txnCommit(txn) catch return;
        widget.emitChange(self.core.node, if (on) 1 else 0, @intFromBool(on));
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(ListItem, user_data);
        const ctx: Ctx = .{ .d = d };
        var colors = draw.widgetState(state.theme.list_item, .{ .select = self.selected, .disabled = self.core.disabled });
        if (self.core.hover and !self.selected and !self.core.disabled) {
            colors.inner = draw.blend3(colors.inner, colors.text, 0.2);
            colors.inner.a = 0x40;
        }
        var base: draw.Base = .init(.{ .x = 0, .y = 0, .w = w, .h = h }, colors.radius(), .all);
        base.outline = false;
        base.emboss = false;
        base.draw(ctx, colors);
        var x = self.indent();
        if (self.expandable) {
            ctx.chevron(.{ .x = x + 0.5 * arrow_w, .y = h / 2 }, 0.4 * theme.unit, if (self.expanded) .bottom else .right, colors.text.opacity(0.8));
        }
        if (self.expandable or self.depth > 0) x += arrow_w;
        if (self.icon != .none) {
            ctx.icon(self.icon, .{ .x = x, .y = 0, .w = theme.unit, .h = h }, colors.text);
            x += theme.unit;
        } else {
            x += 0.5 * theme.pad;
        }
        var text_w = @max(0, w - x - 0.5 * theme.pad);
        if (self.detail.len > 0) {
            const dw = state.textWidth(self.detail) + theme.pad;
            ctx.text(.{ .x = x, .y = 0, .w = text_w, .h = h }, self.detail, colors.text.opacity(0.6), .right);
            text_w = @max(0, text_w - dw);
        }
        ctx.text(.{ .x = x, .y = 0, .w = text_w, .h = h }, self.core.label, colors.text, .left);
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
        list.select(e.window, self);
        if (e.clicks == 2) list.activate(self);
        return .pass;
    }

    fn build(txn: siv.Txn, parent: siv.Node, label: []const u8, opts: ItemOptions, depth: u32, expandable: bool) ?*ListItem {
        const icon_w: f32 = if (opts.icon != .none) theme.unit else 0;
        const min_w = @as(f32, @floatFromInt(depth)) * theme.unit + arrow_w + icon_w + state.textWidth(label) + 2 * theme.pad;
        var tail: [512]u8 = undefined;
        const both = std.fmt.bufPrint(&tail, "{s}{s}", .{ label, opts.detail }) catch label;
        const self = widget.leaf(ListItem, txn, parent, both, min_w, drawFn, .{ .interactive = false }) orelse return null;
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
        siv.onDefault(txn, self.core.node, .pointer, onPointer, null, self);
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

/// One row of a list, added to `List.content` or `TreeItem.children`.
pub fn listItem(txn: siv.Txn, parent: siv.Node, label: []const u8, opts: ItemOptions) siv.Node {
    const self = ListItem.build(txn, parent, label, opts, depthUnder(parent), false) orelse return .null;
    return self.core.node;
}

/// A row with an arrow that shows and hides its children.
pub fn treeItem(txn: siv.Txn, parent: siv.Node, label: []const u8, opts: ItemOptions) TreeItem {
    const depth = depthUnder(parent);
    const self = ListItem.build(txn, parent, label, opts, depth, true) orelse return .{};
    const children = siv.flex(txn, parent, .{ .axis = .column, .align_items = .stretch });
    widget.rigid(txn, children);
    const c = widget.create(ChildColumn, txn, children, "") orelse return .{};
    c.depth = depth + 1;
    self.children = children;
    siv.setHidden(txn, children, !opts.expanded);
    return .{ .row = self.core.node, .children = children };
}

/// Removes every row of a list, to fill it again.
pub fn listClear(txn: siv.Txn, list: List) void {
    var n = siv.nodeGetRelated(list.content, .first_child);
    while (n != .null) {
        const next = siv.nodeGetRelated(n, .next);
        siv.remove(txn, n);
        n = next;
    }
    if (widget.get(ListState, list.content)) |st| {
        st.selected = null;
        st.selected_node = .null;
    }
}
