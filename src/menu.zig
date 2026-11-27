//! Pulldown menus, dropdowns, context menus and popovers.
//!
//! Every menu is a siv popup: a surface of its own that the compositor
//! places, so it can leave the window and redraws apart from it.
//!
//! - `menuButton`: a title in a menu bar.  Reports `select` with the chosen
//!   item's `id` as the event's index.
//! - `dropdown`: shows one of a list of options.  Reports `change` with the
//!   option's index.
//! - `popover`: a button that opens a panel the application builds.
//! - `openMenu`: a context menu at a point.
//!
//! Item slices are borrowed: they must stay valid while the widget lives.
//!
//! Ported from BUI kit/intern/kit_widgets.c and kit_popup.c, which follow
//! Blender's interface_widgets.cc (widget_pulldownbut, widget_menubut,
//! widget_menu_itembut) and interface_region_menu_popup.cc.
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

pub const Item = struct {
    label: []const u8 = "",
    icon: icons.Icon = .none,
    /// Shown dimmed at the right, such as "Ctrl S".
    shortcut: []const u8 = "",
    /// Shows a checkbox in the icon column.
    checked: ?bool = null,
    /// Shows a radio button in the icon column: one of a group of choices.
    radio: ?bool = null,
    disabled: bool = false,
    kind: Kind = .item,
    /// A nested menu, opened beside this row.
    submenu: []const Item = &.{},
    /// Reported as the `select` event's index.
    id: u32 = 0,

    pub const Kind = enum { item, separator, title };
    pub const separator: Item = .{ .kind = .separator };

    pub fn title(text: []const u8) Item {
        return .{ .label = text, .kind = .title };
    }
};

const item_icon_w = theme.unit + 2;
const popup_pad: f32 = 4;
const separator_h: f32 = 0.3 * theme.unit;

/// What a popup shows: menu items, or plain labels (a dropdown's options).
const Source = union(enum) {
    items: []const Item,
    labels: struct { options: []const []const u8, selected: u32, icons: []const icons.Icon = &.{} },

    fn len(self: Source) u32 {
        return @intCast(switch (self) {
            .items => |s| s.len,
            .labels => |l| l.options.len,
        });
    }

    fn at(self: Source, i: u32) Item {
        return switch (self) {
            .items => |s| s[i],
            .labels => |l| .{ .label = l.options[i], .id = i, .icon = if (i < l.icons.len) l.icons[i] else .none },
        };
    }
};

fn rowWidth(item: Item) f32 {
    const shortcut_w = if (item.shortcut.len > 0) state.textWidth(item.shortcut) + 2 * theme.pad else 0;
    const arrow_w: f32 = if (item.submenu.len > 0) theme.unit else 0;
    return item_icon_w + state.textWidth(item.label) + theme.pad + shortcut_w + arrow_w;
}

/// Called when the outermost popup of a menu goes away.
pub const CloseFn = *const fn (ctx: ?*anyopaque, window: siv.Window) void;

/// One open popup.  Lives with the popup window's root node.
const Popup = struct {
    core: Core = .{},
    window: siv.Window = .null,
    parent_window: siv.Window = .null,
    /// Gets the `select` report.
    owner: siv.Node = .null,
    parent: ?*Popup = null,
    child: ?*Popup = null,
    /// The row `child` opened from.
    child_index: u32 = 0,
    source: Source = .{ .items = &.{} },
    /// The highlighted row.
    active: ?u32 = null,
    column: siv.Node = .null,
    close_ctx: ?*anyopaque = null,
    close_fn: ?CloseFn = null,

    fn top(self: *Popup) *Popup {
        var p = self;
        while (p.parent) |up| p = up;
        return p;
    }

    fn rowNode(self: *const Popup, index: u32) siv.Node {
        var n = siv.nodeGetRelated(self.column, .first_child);
        var i: u32 = 0;
        while (n != .null and i < index) : (i += 1) n = siv.nodeGetRelated(n, .next);
        return n;
    }

    fn selectable(self: *const Popup, index: u32) bool {
        const item = self.source.at(index);
        return item.kind == .item and !item.disabled;
    }

    fn setActive(self: *Popup, index: ?u32) void {
        if (self.active == index) return;
        const txn = siv.txnBegin(self.window) catch return;
        const old = self.active;
        self.active = index;
        if (old) |i| if (widget.get(Row, self.rowNode(i))) |row| row.apply(txn);
        if (index) |i| if (widget.get(Row, self.rowNode(i))) |row| row.apply(txn);
        siv.txnCommit(txn) catch {};
    }

    /// Moves the highlight to the next selectable row in direction `step`.
    fn moveActive(self: *Popup, step: i64) void {
        const n: i64 = self.source.len();
        if (n == 0) return;
        var i: i64 = if (self.active) |a| a else if (step > 0) -1 else n;
        var tries: i64 = 0;
        while (tries < n) : (tries += 1) {
            i = @mod(i + step, n);
            if (self.selectable(@intCast(i))) {
                self.setActive(@intCast(i));
                return;
            }
        }
    }

    /// The row at a point in the popup's coordinates.
    fn rowAt(self: *const Popup, p: draw.Point) ?u32 {
        var n = siv.nodeGetRelated(self.column, .first_child);
        var i: u32 = 0;
        while (n != .null) : ({
            n = siv.nodeGetRelated(n, .next);
            i += 1;
        }) {
            const r = siv.nodeGetRect(n) catch continue;
            if (p.x >= r.x and p.x < r.x + r.width and p.y >= r.y and p.y < r.y + r.height) return i;
        }
        return null;
    }

    /// Highlights the row under a pointer the popup does not get events
    /// from: one still held down on the button that opened it.
    fn hoverAt(self: *Popup, p: draw.Point) ?u32 {
        const row = self.rowAt(p);
        const index = if (row) |r| (if (self.selectable(r)) r else null) else null;
        self.setActive(index);
        if (index) |i| {
            if (self.source.at(i).submenu.len > 0) self.openChild(i, false) else self.closeChild();
        }
        return index;
    }

    fn closeChild(self: *Popup) void {
        const child = self.child orelse return;
        self.child = null;
        child.closeChild();
        siv.windowDestroy(child.window);
        // Its row no longer shows the submenu open.
        const txn = siv.txnBegin(self.window) catch return;
        if (widget.get(Row, self.rowNode(self.child_index))) |row| row.apply(txn);
        siv.txnCommit(txn) catch {};
    }

    fn openChild(self: *Popup, index: u32, activate_first: bool) void {
        if (self.child != null and self.child_index == index) return;
        self.closeChild();
        const item = self.source.at(index);
        if (item.submenu.len == 0 or item.disabled) return;
        const child = open(self.window, self.rowNode(index), .{
            .source = .{ .items = item.submenu },
            .owner = self.owner,
            .placement = .beside,
            .parent = self,
        }) orelse return;
        self.child = child;
        self.child_index = index;
        if (activate_first) child.moveActive(1);
    }

    /// Closes the whole menu, innermost popup first.
    fn closeAll(self: *Popup) void {
        const t = self.top();
        t.closeChild();
        if (t.close_fn) |f| f(t.close_ctx, t.parent_window);
        siv.windowDestroy(t.window);
    }

    fn choose(self: *Popup, index: u32) void {
        if (!self.selectable(index)) return;
        const item = self.source.at(index);
        if (item.submenu.len > 0) {
            self.openChild(index, true);
            return;
        }
        const owner = self.owner;
        self.closeAll();
        _ = siv.nodeEmit(owner, .{ .type = .select, .index = item.id, .target = owner }) catch {};
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Popup, user_data);
        if (!e.flags.pressed) return .pass;
        switch (e.keysym) {
            .down => self.moveActive(1),
            .up => self.moveActive(-1),
            .@"return", .kp_enter, .space => if (self.active) |a| self.choose(a),
            .right => if (self.active) |a| self.openChild(a, true),
            .left => if (self.parent) |p| p.closeChild(),
            .escape => if (self.parent) |p| p.closeChild() else self.closeAll(),
            else => return .pass,
        }
        return .handled;
    }

    /// The compositor dismissed the popup (a click outside it).
    fn onWindowEvent(_: ?*anyopaque, window: siv.Window, e: *const siv.WindowEvent) callconv(.c) bool {
        if (e.type != .close_requested) return false;
        const self = widget.get(Popup, siv.windowGetRoot(window)) orelse return false;
        if (self.parent) |p| {
            if (p.child == self) p.child = null;
        } else if (self.close_fn) |f| {
            f(self.close_ctx, self.parent_window);
        }
        return false;
    }

    fn backLook() siv.VisualDesc.Options {
        return face.baseVisual(state.theme.menu_back, .all, false);
    }
};

const Row = struct {
    core: Core = .{},
    face: Face = .{},
    popup: *Popup = undefined,
    index: u32 = 0,
    /// Item rows: the icon column (an icon, or the dropdown's tick), the
    /// label, the shortcut and the submenu arrow.  Separators: the line.
    icon: siv.Node = .null,
    tick: siv.Node = .null,
    text: siv.Node = .null,
    shortcut: siv.Node = .null,
    arrow: siv.Node = .null,
    line: siv.Node = .null,

    fn item(self: *const Row) Item {
        return self.popup.source.at(self.index);
    }

    fn colors(self: *const Row) theme.WidgetColors {
        const is_open = self.popup.child != null and self.popup.child_index == self.index;
        return draw.menuItemState(state.theme.menu_item, .{
            .hover = self.popup.active == self.index or is_open,
            .disabled = self.item().disabled,
        });
    }

    fn textColor(self: *const Row) draw.Color {
        var color = self.colors().text;
        if (self.item().disabled) color = color.opacity(0.5);
        return color;
    }

    /// The dropdown ticks its current option.
    fn ticked(self: *const Row) bool {
        return switch (self.popup.source) {
            .labels => |l| l.selected == self.index,
            .items => false,
        };
    }

    pub fn apply(self: *Row, txn: siv.Txn) void {
        const t = &state.theme;
        const it = self.item();
        switch (it.kind) {
            .separator => {
                face.style(txn, &self.core, self.face, .{ .colors = t.menu_back, .fill = false, .outline = false });
                siv.setVisual(txn, self.line, .{ .background = t.menu_back.text.opacity(0.25).toSiv(), .flags = .{ .no_hit_test = true } });
                return;
            },
            .title => {
                face.style(txn, &self.core, self.face, .{ .colors = t.menu_back, .fill = false, .outline = false, .padding = .{ .start = theme.pad, .end = theme.pad } });
                face.setTextColor(txn, self.text, t.menu_back.text, .left);
                return;
            },
            .item => {},
        }
        face.style(txn, &self.core, self.face, .{ .colors = self.colors(), .outline = false, .corners = .all });
        const color = self.textColor();
        const shown: icons.Icon = if (it.checked) |on| (if (on) .checkbox_hlt else .checkbox_dehlt) else if (it.radio) |on| (if (on) .radiobut_on else .radiobut_off) else it.icon;
        face.setIcon(txn, self.icon, if (self.ticked()) .none else shown, color);
        if (self.tick != .null) siv.invalidate(txn, self.tick);
        face.setTextColor(txn, self.text, color, .left);
        face.setTextColor(txn, self.shortcut, color.opacity(0.6), .right);
        if (self.arrow != .null) siv.invalidate(txn, self.arrow);
    }

    fn drawTick(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, _: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Row, user_data);
        if (!self.ticked()) return;
        (Ctx{ .d = d }).checkmark(.{ .x = 3, .y = 3, .w = h - 6, .h = h - 6 }, self.textColor());
    }

    fn drawArrow(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Row, user_data);
        (Ctx{ .d = d }).chevron(.{ .x = w / 2, .y = h / 2 }, 0.4 * h, .right, self.textColor());
    }

    fn build(txn: siv.Txn, column: siv.Node, popup: *Popup, index: u32) ?*Row {
        const it = popup.source.at(index);
        const self = face.leaf(Row, txn, column, it.label, 0, .{ .interactive = false }) orelse return null;
        self.popup = popup;
        self.index = index;
        self.core.emboss = false;
        const base = self.face.base;
        switch (it.kind) {
            .separator => {
                self.core.height = separator_h;
                const before = @floor(separator_h / 2);
                self.line = face.plate(txn, self.core.root, .{ .inset_top = before, .inset_bottom = separator_h - before - 1 });
            },
            .title => self.text = face.textGrow(txn, base, it.label),
            .item => {
                // The icon column, the icon centred in it.
                const slot = siv.stack(txn, base, .{ .align_x = .center, .align_y = .center });
                siv.setDefaultLayout(txn, slot, .{ .width = .{ .unit = .px, .value = item_icon_w }, .align_y = .stretch, .flags = .{ .no_shrink = true } });
                siv.setSemantics(txn, slot, .{ .role = .none });
                self.icon = face.icon(txn, slot);
                if (popup.source == .labels) self.tick = face.glyph(txn, slot, item_icon_w, self.core.height, drawTick, self);
                self.text = face.textGrow(txn, base, it.label);
                if (it.shortcut.len > 0) {
                    self.shortcut = face.text(txn, base, it.shortcut);
                    siv.setDefaultLayout(txn, self.shortcut, .{ .padding = .{ .start = theme.pad, .end = 0.75 * theme.pad }, .flags = .{ .no_shrink = true } });
                }
                if (it.submenu.len > 0) self.arrow = face.glyph(txn, base, theme.unit, self.core.height, drawArrow, self);
            },
        }
        return self;
    }

    fn onPointer(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Row, user_data);
        const p = self.popup;
        switch (e.phase) {
            .enter, .move => if (p.selectable(self.index)) {
                p.setActive(self.index);
                if (p.source.at(self.index).submenu.len > 0) p.openChild(self.index, false) else p.closeChild();
            },
            .leave => if (p.active == self.index and !(p.child != null and p.child_index == self.index)) p.setActive(null),
            else => {},
        }
        return .pass;
    }

    fn onActivate(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Row, user_data);
        self.popup.choose(self.index);
        return .handled;
    }
};

const OpenOptions = struct {
    source: Source,
    owner: siv.Node,
    placement: siv.PopupPlacement = .below,
    parent: ?*Popup = null,
    min_width: f32 = 0,
    close_ctx: ?*anyopaque = null,
    close_fn: ?CloseFn = null,
    /// Open at this point of the anchor instead of against its box.
    at: ?draw.Point = null,
    /// Builds the content in place of menu rows (a popover).
    build_ctx: ?*anyopaque = null,
    build_fn: ?BuildFn = null,
};

/// Fills a popover: append widgets under `content`.
pub const BuildFn = *const fn (ctx: ?*anyopaque, txn: siv.Txn, content: siv.Node) void;

fn open(parent_window: siv.Window, anchor: siv.Node, o: OpenOptions) ?*Popup {
    var width: f32 = o.min_width;
    if (o.build_fn == null) {
        for (0..o.source.len()) |i| width = @max(width, rowWidth(o.source.at(@intCast(i))) + 2 * popup_pad);
    }
    const window = siv.popupCreate(parent_window, .{
        .anchor = anchor,
        .placement = o.placement,
        .width = @intFromFloat(@ceil(width)),
        .on_event = Popup.onWindowEvent,
        .flags = .{ .at_rect = o.at != null },
        .anchor_rect = if (o.at) |p| .{ .x = p.x, .y = p.y } else .{},
    }) catch return null;
    const txn = siv.txnBegin(window) catch {
        siv.windowDestroy(window);
        return null;
    };
    const root = siv.windowGetRoot(window);
    const self = widget.create(Popup, txn, root, "") orelse {
        siv.txnAbort(txn);
        siv.windowDestroy(window);
        return null;
    };
    self.window = window;
    self.parent_window = parent_window;
    self.owner = o.owner;
    self.parent = o.parent;
    self.source = o.source;
    self.close_ctx = o.close_ctx;
    self.close_fn = o.close_fn;

    _ = face.backdrop(txn, root, .{}, Popup.backLook);
    const column = siv.flex(txn, root, .{ .axis = .column, .align_items = .stretch });
    self.column = column;
    siv.setLayout(txn, column, .{ .padding = .{ .start = popup_pad, .end = popup_pad, .top = popup_pad, .bottom = popup_pad } });
    siv.setVisual(txn, column, .{ .flags = .{ .no_focus_ring = true } });
    siv.onDefault(txn, column, .key, Popup.onKey, null, self);

    if (o.build_fn) |build| {
        siv.setSemantics(txn, column, .{ .role = .dialog, .flags = .{ .focusable = true } });
        // The application's widgets lay out as in a column of its own.
        const l = widget.create(widget.Layout, txn, column, "") orelse return null;
        l.axis = .column;
        build(o.build_ctx, txn, column);
    } else {
        siv.setSemantics(txn, column, .{ .role = .menu, .flags = .{ .focusable = true } });
        for (0..o.source.len()) |i| {
            const item = o.source.at(@intCast(i));
            const row = Row.build(txn, column, self, @intCast(i)) orelse break;
            const node = row.core.node;
            switch (item.kind) {
                .separator => siv.setSemantics(txn, node, .{ .role = .separator }),
                .title => widget.semantics(txn, &row.core, .label, .{}),
                .item => {
                    row.core.disabled = item.disabled;
                    widget.semantics(txn, &row.core, .menu_item, .{
                        .checked = if (item.checked orelse item.radio) |c| (if (c) .on else .off) else .unset,
                    });
                    siv.onDefault(txn, node, .pointer, Row.onPointer, null, row);
                    siv.onDefault(txn, node, .activate, Row.onActivate, null, row);
                },
            }
            row.apply(txn);
        }
    }
    siv.txnCommit(txn) catch {
        siv.windowDestroy(window);
        return null;
    };
    siv.popupShow(window) catch {
        siv.windowDestroy(window);
        return null;
    };
    siv.nodeFocus(column) catch {};
    return self;
}

/// Opens a context menu at (`x`, `y`) of `anchor`, in its coordinates.
/// `owner` gets `select` with the chosen item's id.  Call it while handling
/// a press or a key.
pub fn openMenu(window: siv.Window, anchor: siv.Node, x: f32, y: f32, items: []const Item, owner: siv.Node) void {
    _ = open(window, anchor, .{ .source = .{ .items = items }, .owner = owner, .at = .{ .x = x, .y = y } });
}

// ---------------------------------------------------------------------------
// Buttons that open a popup

const Opener = struct {
    core: Core = .{},
    face: Face = .{},
    kind: Kind = .pulldown,
    items: []const Item = &.{},
    options: []const []const u8 = &.{},
    selected: u32 = 0,
    icon: icons.Icon = .none,
    popup: ?*Popup = null,
    /// Where the press that opened the popup began, while it is held.
    press: ?draw.Point = null,
    dragged: bool = false,
    build_ctx: ?*anyopaque = null,
    build_fn: ?BuildFn = null,
    icon_node: siv.Node = .null,
    text_node: siv.Node = .null,
    chevron: siv.Node = .null,
    option_icons: []const icons.Icon = &.{},
    icon_only: bool = false,

    const Kind = enum { pulldown, dropdown, popover };

    fn text(self: *const Opener) []const u8 {
        if (self.icon_only and self.shownIcon() != .none) return "";
        if (self.kind == .dropdown and self.selected < self.options.len) return self.options[self.selected];
        return self.core.label;
    }

    /// A dropdown shows its option's icon, if its options have them.
    fn shownIcon(self: *const Opener) icons.Icon {
        if (self.kind == .dropdown and self.selected < self.option_icons.len) return self.option_icons[self.selected];
        return self.icon;
    }

    pub fn apply(self: *Opener, txn: siv.Txn) void {
        const expanded: siv.Toggle = if (self.popup != null) .on else .off;
        switch (self.kind) {
            .dropdown => {
                // The name stays the label; the shown option is the value.
                var desc: siv.SemanticsDesc.Options = .{ .expanded = expanded, .value_text = self.text(), .flags = .{ .focusable = true } };
                desc.role = .combo_box;
                desc.label = self.core.label;
                desc.flags.disabled = self.core.disabled;
                siv.setSemantics(txn, self.core.node, desc);
            },
            else => widget.semantics(txn, &self.core, .button, .{ .expanded = expanded, .flags = .{ .focusable = true } }),
        }
        self.style(txn);
    }

    fn refresh(self: *Opener, window: siv.Window) void {
        const txn = siv.txnBegin(window) catch return;
        self.apply(txn);
        siv.txnCommit(txn) catch {};
    }

    fn onClosed(ctx: ?*anyopaque, window: siv.Window) void {
        const self = widget.cast(Opener, ctx);
        self.popup = null;
        self.refresh(window);
    }

    fn openPopup(self: *Opener, window: siv.Window) void {
        if (self.popup != null or self.core.disabled) return;
        const rect = siv.nodeGetRect(self.core.node) catch return;
        self.popup = open(window, self.core.node, .{
            .source = switch (self.kind) {
                .dropdown => .{ .labels = .{ .options = self.options, .selected = self.selected, .icons = self.option_icons } },
                else => .{ .items = self.items },
            },
            .owner = self.core.node,
            .min_width = if (self.kind == .pulldown) 0 else rect.width,
            .close_ctx = self,
            .close_fn = onClosed,
            .build_ctx = self.build_ctx,
            .build_fn = self.build_fn,
        });
        if (self.popup) |p| {
            if (self.kind == .dropdown) p.setActive(self.selected);
        }
        self.refresh(window);
    }

    fn close(self: *Opener) void {
        if (self.popup) |p| p.closeAll();
    }

    /// Blender opens menus on press.  With one menu of a bar open, moving
    /// onto another title switches to it.
    fn onPointer(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Opener, user_data);
        if (self.core.track(e)) self.core.redraw(e.window);
        switch (e.phase) {
            .down => if (e.button == .primary) {
                if (self.popup != null) {
                    self.close();
                } else {
                    self.openPopup(e.window);
                    self.press = .{ .x = e.x, .y = e.y };
                    self.dragged = false;
                }
                return .handled;
            },
            // Press, drag onto an item and release chooses it.  While the
            // button is held the compositor sends the motion here, not to
            // the popup, so the item is found from where the popup opens:
            // under this button, at its start edge.
            .move => if (self.press) |press| {
                if (self.kind == .popover) return .pass;
                if (@abs(e.x - press.x) + @abs(e.y - press.y) > 4) self.dragged = true;
                if (self.dragged) if (self.popup) |p| {
                    _ = p.hoverAt(.{ .x = e.x, .y = e.y - self.core.height });
                };
                return .handled;
            },
            .up, .cancel => if (self.press != null) {
                self.press = null;
                if (e.phase == .up and self.dragged and self.kind != .popover) if (self.popup) |p| {
                    if (p.hoverAt(.{ .x = e.x, .y = e.y - self.core.height })) |row| {
                        if (p.source.at(row).submenu.len == 0) p.choose(row);
                    }
                };
                return .handled;
            },
            .enter => if (self.kind == .pulldown and self.popup == null) {
                if (self.openSibling()) |other| {
                    other.close();
                    self.openPopup(e.window);
                }
            },
            else => {},
        }
        return .pass;
    }

    /// Another title of the same bar whose menu is open.
    fn openSibling(self: *const Opener) ?*Opener {
        const bar = siv.nodeGetRelated(self.core.node, .parent);
        var n = siv.nodeGetRelated(bar, .first_child);
        while (n != .null) : (n = siv.nodeGetRelated(n, .next)) {
            const other = widget.get(Opener, n) orelse continue;
            if (other != self and other.kind == .pulldown and other.popup != null) return other;
        }
        return null;
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Opener, user_data);
        if (!e.flags.pressed) return .pass;
        switch (e.keysym) {
            .@"return", .kp_enter, .space, .down => {
                self.openPopup(e.window);
                if (self.popup) |p| {
                    if (p.active == null) p.moveActive(1);
                }
                return .handled;
            },
            else => return .pass,
        }
    }

    /// A dropdown takes the chosen option and reports `change`.
    fn onSelect(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Opener, user_data);
        if (self.kind != .dropdown) return .pass;
        if (e.index >= self.options.len or e.index == self.selected) return .handled;
        const txn = siv.txnBegin(e.window) catch return .handled;
        self.selected = e.index;
        self.apply(txn);
        siv.txnCommit(txn) catch return .handled;
        widget.emitChange(node, @floatFromInt(e.index), e.index);
        return .handled;
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(Opener, user_data);
        if (self.kind != .dropdown or value < 0 or value >= @as(f64, @floatFromInt(self.options.len)) or value != @floor(value)) {
            siv.txnFail(txn, .error_invalid_argument);
            return;
        }
        self.selected = @intFromFloat(value);
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return @floatFromInt(widget.cast(Opener, user_data).selected);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(Opener, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    /// A title's or popover's text; a dropdown's accessible name.
    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Opener, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    /// A dropdown's or popover's icon; a menu bar title has none.
    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Opener, user_data);
        if (self.kind == .pulldown) return siv.txnFail(txn, .error_unsupported);
        self.icon = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }

    fn minWidth(self: *const Opener) f32 {
        const icon_w: f32 = if (self.shownIcon() != .none) theme.unit else 0;
        if (self.icon_only and icon_w > 0) return icon_w + chevron_w;
        return switch (self.kind) {
            .pulldown => state.textWidth(self.core.label) + theme.pad,
            .popover => state.textWidth(self.core.label) + 2 * theme.pad + theme.unit + icon_w,
            .dropdown => blk: {
                var w: f32 = 0;
                for (self.options) |o| w = @max(w, state.textWidth(o));
                break :blk w + 2 * theme.pad + theme.unit + icon_w;
            },
        };
    }

    fn style(self: *Opener, txn: siv.Txn) void {
        self.core.min_w = self.minWidth();
        const t = &state.theme;
        const is_open = self.popup != null;
        var flags = self.core.flags();
        face.setText(txn, self.text_node, self.text());
        if (self.kind == .pulldown) {
            // `widget_pulldownbut`: only a highlight while hovered or open.
            var colors = draw.widgetState(t.pulldown, .{ .disabled = flags.disabled });
            const lit = flags.hover or is_open;
            if (lit) {
                colors.inner = colors.inner_sel;
                colors.text = colors.text_sel;
            }
            face.style(txn, &self.core, self.face, .{ .colors = colors, .fill = lit, .outline = false, .corners = .all, .padding = .{ .start = 0.5 * theme.pad, .end = 0.5 * theme.pad } });
            face.setTextColor(txn, self.text_node, colors.text, .center);
            return;
        }
        // `widget_menubut`: a button with a chevron at its end.
        flags.select = is_open;
        const colors = draw.widgetState(t.menu, flags);
        const icon = self.shownIcon();
        face.style(txn, &self.core, self.face, .{ .colors = colors, .padding = .{ .start = if (icon != .none) 0 else theme.pad } });
        face.setIcon(txn, self.icon_node, icon, colors.text);
        face.setTextColor(txn, self.text_node, colors.text, .left);
        siv.invalidate(txn, self.chevron);
    }

    /// The chevron at a menu button's end (`shape_preset_trias_from_rect_menu`),
    /// in a glyph as wide as twice its centre's distance from the end.
    const chevron_w: f32 = 2 * 0.32 * theme.unit;

    fn drawChevron(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Opener, user_data);
        const colors = draw.widgetState(state.theme.menu, .{ .hover = self.core.hover and !self.core.disabled, .disabled = self.core.disabled, .select = self.popup != null });
        (Ctx{ .d = d }).chevron(.{ .x = w / 2, .y = h / 2 }, 0.4 * h, .bottom, colors.item);
    }

    /// Builds the button; `icon` is shown before the text of a dropdown or
    /// popover.
    fn build(txn: siv.Txn, parent: siv.Node, label: []const u8, kind: Kind, icon: icons.Icon) ?*Opener {
        const self = face.leaf(Opener, txn, parent, label, 0, .{
            .flex = .{ .axis = .row, .align_items = .center, .gap = 0.25 * theme.pad },
            .interactive = false,
        }) orelse return null;
        self.kind = kind;
        self.icon = icon;
        if (kind == .pulldown) self.core.emboss = false;
        const base = self.face.base;
        if (kind != .pulldown) {
            self.icon_node = face.icon(txn, base);
            const side = 0.5 * (theme.unit - theme.icon_size);
            siv.setDefaultLayout(txn, self.icon_node, .{ .padding = .{ .start = side, .end = side } });
        }
        self.text_node = face.textGrow(txn, base, label);
        if (kind != .pulldown) self.chevron = face.glyph(txn, base, chevron_w, self.core.height, drawChevron, self);
        const node = self.core.node;
        siv.onDefault(txn, node, .pointer, onPointer, null, self);
        siv.onDefault(txn, node, .key, onKey, null, self);
        siv.onDefault(txn, node, .select, onSelect, null, self);
        siv.setWidget(txn, node, .{
            .user_data = self,
            .set_label = setLabel,
            .set_icon = setIcon,
            .set_disabled = setDisabled,
            .set_value = setValue,
            .get_value = getValue,
        });
        return self;
    }
};

/// A row for `menuButton` titles, as in an editor's header.
pub fn menuBar(txn: siv.Txn, parent: siv.Node) siv.Node {
    const node = siv.flex(txn, parent, .{ .axis = .row, .align_items = .center });
    // At the top of a header taller than its titles, on whole pixels.
    siv.setDefaultLayout(txn, node, .{ .align_y = .start, .flags = .{ .no_shrink = true } });
    siv.setSemantics(txn, node, .{ .role = .menu_bar });
    return node;
}

pub const MenuButtonOptions = struct {
    label: []const u8 = "",
    items: []const Item,
};

/// A menu title.  Reports `select` with the chosen item's id.
pub fn menuButton(txn: siv.Txn, parent: siv.Node, opts: MenuButtonOptions) siv.Node {
    const self = Opener.build(txn, parent, opts.label, .pulldown, .none) orelse return .null;
    self.items = opts.items;
    self.apply(txn);
    return self.core.node;
}

pub const DropdownOptions = struct {
    options: []const []const u8,
    /// An icon for each option, shown with it in the list and on the
    /// button while it is chosen.  Borrowed: must outlive the widget.
    icons: []const icons.Icon = &.{},
    /// Show only the chosen option's icon (Blender's ID browse button).
    icon_only: bool = false,
    selected: u32 = 0,
    /// The accessible name.
    label: []const u8 = "",
    icon: icons.Icon = .none,
    disabled: bool = false,
};

/// Shows one of `options` and opens the list to choose another.  Reports
/// `change` with the option's index.
pub fn dropdown(txn: siv.Txn, parent: siv.Node, opts: DropdownOptions) siv.Node {
    const options = opts.options;
    if (options.len == 0 or opts.selected >= options.len) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    const self = Opener.build(txn, parent, opts.label, .dropdown, opts.icon) orelse return .null;
    self.options = options;
    self.option_icons = opts.icons;
    self.icon_only = opts.icon_only;
    self.selected = opts.selected;
    self.core.disabled = opts.disabled;
    self.apply(txn);
    return self.core.node;
}

pub const PopoverOptions = struct {
    label: []const u8 = "",
    icon: icons.Icon = .none,
    disabled: bool = false,
    /// Passed to `build`.
    ctx: ?*anyopaque = null,
    /// Builds the panel each time it opens.
    build: BuildFn,
};

/// A button that opens a panel of widgets.
pub fn popover(txn: siv.Txn, parent: siv.Node, opts: PopoverOptions) siv.Node {
    const self = Opener.build(txn, parent, opts.label, .popover, opts.icon) orelse return .null;
    self.core.disabled = opts.disabled;
    self.build_ctx = opts.ctx;
    self.build_fn = opts.build;
    self.apply(txn);
    return self.core.node;
}

/// Closes the popup `opener` (a menu button, dropdown or popover) has open.
pub fn closePopup(opener: siv.Node) void {
    if (widget.get(Opener, opener)) |self| self.close();
}

/// Opens a panel under `anchor` that `build` fills, as a popover does, for
/// widgets that bring their own (a colour swatch's picker).  `on_close` runs
/// when it goes away.  Returns false if it could not open.
pub fn openPanel(window: siv.Window, anchor: siv.Node, ctx: ?*anyopaque, build: BuildFn, on_close: ?CloseFn) bool {
    return open(window, anchor, .{
        .source = .{ .items = &.{} },
        .owner = anchor,
        .build_ctx = ctx,
        .build_fn = build,
        .close_ctx = ctx,
        .close_fn = on_close,
    }) != null;
}
