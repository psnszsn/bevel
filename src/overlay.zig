//! Menu search and the pie menu.
//!
//! Ported from BUI kit/intern/kit_search.c and kit_pie.c, which follow
//! Blender's interface_template_search_menu.cc and
//! interface_region_menu_pie.cc.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const icons = @import("icons.zig");
const search = @import("search.zig");
const text_mod = @import("text.zig");
const face = @import("face.zig");

const Core = widget.Core;
const Face = face.Face;
const Rect = draw.Rect;
const Point = draw.Point;
const Ctx = draw.Ctx;

// ---------------------------------------------------------------------------
// Menu search

pub const MenuSearchOptions = struct {
    /// What can be found, such as "File ▸ Save".  Borrowed: must outlive the
    /// widget.
    items: []const []const u8,
    max_rows: u32 = 12,
    placeholder: []const u8 = "Search menus",
};

/// What was chosen lately comes first for short queries.
var recent: search.Recent = .{};

const MenuSearch = struct {
    core: Core = .{},
    items: []const []const u8 = &.{},
    max_rows: u32 = 12,
    field: siv.Node = .null,
    rows: siv.Node = .null,
    hot: u32 = 0,
    found: [64]search.Entry = undefined,
    found_len: u32 = 0,

    /// Ranks the items for the field's text and rebuilds the rows.
    fn refresh(self: *MenuSearch, txn: siv.Txn, query: []const u8) void {
        var n = siv.nodeGetRelated(self.rows, .first_child);
        while (n != .null) {
            const next = siv.nodeGetRelated(n, .next);
            siv.remove(txn, n);
            n = next;
        }
        self.found_len = 0;
        self.hot = 0;
        if (query.len == 0 and recent.clock == 0) return;
        const ranked = search.rank(query, self.items, &recent, &self.found);
        self.found_len = @intCast(@min(ranked.len, self.max_rows));
        for (0..self.found_len) |row| {
            const item = self.items[self.found[row].index];
            const r = face.leaf(SearchRow, txn, self.rows, item, state.textWidth(item) + 2 * theme.pad, .{ .interactive = false }) orelse return;
            r.owner = self;
            r.row = @intCast(row);
            r.core.emboss = false;
            // The path before the last arrow, dimmed, then the item.
            const cut = if (std.mem.lastIndexOf(u8, item, search.arrow)) |at| @min(item.len, at + search.arrow.len + 1) else 0;
            r.path = face.text(txn, r.face.base, item[0..cut]);
            r.name = face.textGrow(txn, r.face.base, item[cut..]);
            r.apply(txn);
            widget.semantics(txn, &r.core, .menu_item, .{});
            siv.onDefault(txn, r.core.node, .pointer, SearchRow.onPointer, null, r);
            siv.onDefault(txn, r.core.node, .activate, SearchRow.onActivate, null, r);
        }
    }

    fn setHot(self: *MenuSearch, window: siv.Window, row: u32) void {
        if (row == self.hot or row >= self.found_len) return;
        self.hot = row;
        const txn = siv.txnBegin(window) catch return;
        var n = siv.nodeGetRelated(self.rows, .first_child);
        while (n != .null) : (n = siv.nodeGetRelated(n, .next)) {
            if (widget.get(SearchRow, n)) |r| r.apply(txn);
        }
        siv.txnCommit(txn) catch {};
    }

    fn choose(self: *MenuSearch, row: u32) void {
        if (row >= self.found_len) return;
        const index = self.found[row].index;
        recent.add(self.items[index]);
        _ = siv.nodeEmit(self.core.node, .{ .type = .select, .index = index, .target = self.core.node }) catch {};
    }

    fn onChange(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(MenuSearch, user_data);
        const txn = siv.txnBegin(e.window) catch return .handled;
        self.refresh(txn, widget.eventText(e));
        siv.txnCommit(txn) catch {};
        return .handled;
    }

    fn onEnter(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(MenuSearch, user_data);
        self.choose(self.hot);
        return .handled;
    }

    /// Up and Down bubble here from the field.
    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(MenuSearch, user_data);
        if (!e.flags.pressed) return .pass;
        switch (e.keysym) {
            .down => self.setHot(e.window, self.hot + 1),
            .up => self.setHot(e.window, self.hot -| 1),
            else => return .pass,
        }
        return .handled;
    }
};

const SearchRow = struct {
    core: Core = .{},
    face: Face = .{},
    owner: *MenuSearch = undefined,
    row: u32 = 0,
    path: siv.Node = .null,
    name: siv.Node = .null,

    pub fn apply(self: *SearchRow, txn: siv.Txn) void {
        const colors = draw.menuItemState(state.theme.menu_item, .{ .select = self.row == self.owner.hot });
        face.style(txn, &self.core, self.face, .{ .colors = colors, .corners = .all, .padding = .{ .start = theme.pad, .end = theme.pad } });
        face.setTextColor(txn, self.path, colors.text.opacity(0.55), .left);
        face.setTextColor(txn, self.name, colors.text, .left);
    }

    fn onPointer(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(SearchRow, user_data);
        if (e.phase == .move or e.phase == .enter) self.owner.setHot(e.window, self.row);
        return .pass;
    }

    fn onActivate(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(SearchRow, user_data);
        self.owner.choose(self.row);
        return .handled;
    }
};

/// A search field over a list of commands, with fuzzy matching.  Reports
/// `select` with the chosen item's index in `items`.
pub fn menuSearch(txn: siv.Txn, parent: siv.Node, opts: MenuSearchOptions) siv.Node {
    const root = siv.flex(txn, parent, .{ .axis = .column, .align_items = .stretch });
    if (root == .null) return root;
    widget.rigid(txn, root);
    const self = widget.create(MenuSearch, txn, root, "") orelse return .null;
    const l = widget.create(widget.Layout, txn, root, "") orelse return .null;
    l.axis = .column;
    self.items = opts.items;
    self.max_rows = @min(opts.max_rows, 64);
    self.field = text_mod.searchField(txn, root, .{ .placeholder = opts.placeholder, .label = opts.placeholder });
    self.rows = siv.flex(txn, root, .{ .axis = .column, .align_items = .stretch });
    widget.rigid(txn, self.rows);
    siv.setSemantics(txn, self.rows, .{ .role = .menu, .label = "Results" });
    siv.on(txn, self.field, .change, MenuSearch.onChange, null, self);
    siv.on(txn, self.field, .activate, MenuSearch.onEnter, null, self);
    siv.onDefault(txn, root, .key, MenuSearch.onKey, null, self);
    self.refresh(txn, "");
    return root;
}

// ---------------------------------------------------------------------------
// Pie menu

pub const PieItem = struct {
    label: []const u8,
    icon: icons.Icon = .none,
    disabled: bool = false,
};

// Blender places up to eight items in this order: left, right, down, up,
// then the diagonals.
const pie_rdir = [8]u8{ 6, 2, 4, 0, 7, 1, 5, 3 };
const pie_angle = [8]f32{ 90, 45, 0, 315, 270, 225, 180, 135 };
const pie_radius: f32 = 100;
const pie_threshold: f32 = 12;

fn pieDirVec(rdir: usize) [2]f32 {
    const a = pie_angle[rdir] * std.math.pi / 180.0;
    return .{ @cos(a), @sin(a) };
}

/// Whether the pointer direction `dir` belongs to item `i`, given which
/// directions have items (`ui_but_isect_pie_seg`).
fn pieOwns(i: usize, dir: [2]f32, mask: u8) bool {
    const angle_4th_cos: f32 = std.math.sqrt1_2;
    const angle_8th_cos: f32 = 0.9238795;
    const eps: f32 = 1e-4;
    const rd: usize = pie_rdir[i];
    const bd = pieDirVec(rd);
    const c = bd[0] * dir[0] + bd[1] * dir[1];
    if (c < angle_4th_cos - eps) return false;
    if (c > angle_8th_cos + eps) return true;
    const perp = bd[1] * dir[0] - bd[0] * dir[1];
    const prev = std.math.atan2(perp, c) < 0;
    const adj8 = if (prev) (rd + 7) % 8 else (rd + 1) % 8;
    const adj4 = if (prev) (adj8 + 7) % 8 else (adj8 + 1) % 8;
    const adj = if (mask & (@as(u8, 1) << @intCast(adj8)) != 0) adj8 else adj4;
    const ad = pieDirVec(adj);
    const ca = ad[0] * dir[0] + ad[1] * dir[1];
    if (c == ca) return rd > adj;
    return c > ca;
}

const Pie = struct {
    core: Core = .{},
    items: []const PieItem = &.{},
    title: []const u8 = "",
    owner: siv.Node = .null,
    center: Point = .{},
    pointer: Point = .{},
    /// The ring at the centre, which points at the pointer.
    ring: siv.Node = .null,
    title_box: siv.Node = .null,
    title_text: siv.Node = .null,
    boxes: [8]siv.Node = @splat(.null),
    texts: [8]siv.Node = @splat(.null),
    icon_nodes: [8]siv.Node = @splat(.null),

    const disk_r: f32 = pie_threshold + 9;

    fn count(self: *const Pie) usize {
        return @min(8, self.items.len);
    }

    fn mask(self: *const Pie) u8 {
        var m: u8 = 0;
        for (0..self.count()) |i| m |= @as(u8, 1) << @intCast(pie_rdir[i]);
        return m;
    }

    fn dir(self: *const Pie) ?[2]f32 {
        const dx = self.pointer.x - self.center.x;
        const dy = self.center.y - self.pointer.y;
        const len = @sqrt(dx * dx + dy * dy);
        if (len < pie_threshold) return null;
        return .{ dx / len, dy / len };
    }

    fn hot(self: *const Pie) ?usize {
        const d = self.dir() orelse return null;
        for (0..self.count()) |i| {
            if (pieOwns(i, d, self.mask())) return i;
        }
        return null;
    }

    /// Removes the pie and reports the choice, if there is one.
    fn close(self: *Pie, window: siv.Window, chosen: ?usize) void {
        const owner = self.owner;
        var picked = chosen;
        if (picked) |c| {
            if (c >= self.count() or self.items[c].disabled) picked = null;
        }
        if (siv.txnBegin(window)) |txn| {
            siv.remove(txn, self.core.node);
            siv.txnCommit(txn) catch {};
        } else |_| return;
        if (picked) |c| _ = siv.nodeEmit(owner, .{ .type = .select, .index = @intCast(c), .target = owner }) catch {};
    }

    fn update(self: *Pie, window: siv.Window) void {
        const txn = siv.txnBegin(window) catch return;
        self.apply(txn);
        siv.txnCommit(txn) catch {};
    }

    fn onPointer(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Pie, user_data);
        switch (e.phase) {
            .move, .enter => {
                self.pointer = .{ .x = e.x, .y = e.y };
                self.update(e.window);
            },
            .down => {
                self.pointer = .{ .x = e.x, .y = e.y };
                self.close(e.window, if (e.button == .primary) self.hot() else null);
            },
            else => {},
        }
        return .handled;
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(Pie, user_data);
        if (!e.flags.pressed) return .handled;
        const code = @backingInt(e.keysym);
        if (e.keysym == .escape) {
            self.close(e.window, null);
        } else if (e.keysym == .@"return" or e.keysym == .kp_enter) {
            self.close(e.window, self.hot());
        } else if (code >= '1' and code <= '8') {
            self.close(e.window, @intCast(code - '1'));
        }
        return .handled;
    }

    fn onSettings(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        if (e.flags.theme_changed) widget.cast(Pie, user_data).update(e.window);
        return .pass;
    }

    fn disk(d: siv.Draw, c: Point, start: f32, angle: f32, r_in: f32, r_out: f32, color: draw.Color) void {
        // Angles here grow counter-clockwise; siv's grow clockwise.
        const mid = (r_in + r_out) / 2;
        siv.drawArc(d, c.x, c.y, mid, -start, -(start + angle));
        siv.drawStroke(d, .{ .width = r_out - r_in }, .{ .color = color.toSiv() });
    }

    /// The ring around the centre, lit towards the pointer.
    fn drawDisk(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Pie, user_data);
        const ctx: Ctx = .{ .d = d };
        const t = &state.theme;
        const c: Point = .{ .x = w / 2, .y = h / 2 };
        const r_in = pie_threshold;
        const r_out = pie_threshold + 7;
        disk(d, c, 0, 2 * std.math.pi, r_in, r_out, t.pie_menu.inner);
        if (self.dir()) |dv| {
            const m = self.mask();
            const range: f32 = if (m & 0x55 != 0 and m & 0xAA != 0) std.math.pi / 4.0 else std.math.pi / 2.0;
            const angle = std.math.atan2(dv[1], dv[0]);
            disk(d, c, angle - range / 2, range, r_in, r_out, t.pie_menu.inner_sel);
        }
        ctx.ring(c, r_in, t.pie_menu.outline, 1);
        ctx.ring(c, r_out, t.pie_menu.outline, 1);
    }

    fn itemRect(self: *const Pie, i: usize) Rect {
        const item = self.items[i];
        var w = state.textWidth(item.label) + 2 * theme.pad + @as(f32, if (item.icon != .none) theme.icon_size + 0.3 * theme.unit else 0);
        w = @max(w, 3 * theme.unit) + 1.5 * theme.unit;
        const h = 1.5 * theme.unit;
        const vec = pieDirVec(pie_rdir[i]);
        const fx: f32 = if (vec[0] > 0.01) 0 else if (vec[0] < -0.01) -1 else -0.5;
        const fy: f32 = if (vec[1] > 0.99) 0 else if (vec[1] < -0.99) -1 else -0.5;
        const x = self.center.x + vec[0] * pie_radius + fx * w;
        const y_up = vec[1] * pie_radius + fy * h;
        return .{ .x = @round(x), .y = @round(self.center.y - y_up - h), .w = @round(w), .h = h };
    }

    fn titleRect(self: *const Pie) Rect {
        const tw = state.textWidth(self.title) + 2 * theme.pad;
        const c = self.center;
        return .{ .x = @round(c.x - tw / 2), .y = @round(c.y - (pie_threshold + 9) - theme.unit), .w = tw, .h = theme.unit };
    }

    /// The shadow under the pie's boxes: Blender's menu shadow.
    fn shadow() [1]siv.Shadow {
        const t = &state.theme;
        return .{.{ .offset_y = 2, .blur = t.menu_shadow_width, .color = draw.Color.black.opacity(t.menu_shadow_fac).toSiv() }};
    }

    fn apply(self: *Pie, txn: siv.Txn) void {
        const t = &state.theme;
        const shadows = shadow();
        siv.invalidate(txn, self.ring);
        if (self.title_box != .null) {
            var v = face.baseVisual(t.menu_back, .all, false);
            v.shadows = &shadows;
            v.flags.no_hit_test = true;
            siv.setVisual(txn, self.title_box, v);
            face.setTextColor(txn, self.title_text, t.menu_back.text, .center);
        }
        const hot_item = self.hot();
        for (self.items[0..self.count()], 0..) |item, i| {
            var wc = t.pie_menu;
            if (item.disabled) {
                wc = draw.widgetState(wc, .{ .disabled = true });
            } else if (hot_item == i) {
                wc.text = .{ .r = wc.text_sel.r, .g = wc.text_sel.g, .b = wc.text_sel.b, .a = wc.text.a };
                wc.inner = wc.item;
            }
            var v = face.baseVisual(wc, .all, false);
            v.shadows = &shadows;
            v.flags.no_hit_test = true;
            siv.setVisual(txn, self.boxes[i], v);
            face.setTextColor(txn, self.texts[i], wc.text, .center);
            face.setIcon(txn, self.icon_nodes[i], item.icon, wc.text);
        }
    }

    /// A box of the pie at `r`, in the pie's coordinates.
    fn box(txn: siv.Txn, root: siv.Node, r: Rect, flex: siv.FlexDesc.Options) siv.Node {
        const node = siv.flex(txn, root, flex);
        siv.setDefaultLayout(txn, node, .{
            .width = .{ .unit = .px, .value = r.w },
            .height = .{ .unit = .px, .value = r.h },
            .inset_start = r.x,
            .inset_top = r.y,
            .flags = .{ .inset_start = true, .inset_top = true },
        });
        siv.setSemantics(txn, node, .{ .role = .none });
        return node;
    }

    /// The disk, the title and the items, around `center`.
    fn build(self: *Pie, txn: siv.Txn) void {
        const root = self.core.node;
        const c = self.center;
        self.ring = face.glyph(txn, root, 2 * disk_r, 2 * disk_r, drawDisk, self);
        siv.setDefaultLayout(txn, self.ring, .{
            .width = .{ .unit = .px, .value = 2 * disk_r },
            .height = .{ .unit = .px, .value = 2 * disk_r },
            .inset_start = c.x - disk_r,
            .inset_top = c.y - disk_r,
            .flags = .{ .inset_start = true, .inset_top = true },
        });
        if (self.title.len > 0) {
            self.title_box = box(txn, root, self.titleRect(), .{ .axis = .row, .align_items = .center });
            self.title_text = face.textGrow(txn, self.title_box, self.title);
        }
        for (self.items[0..self.count()], 0..) |item, i| {
            const r = self.itemRect(i);
            self.boxes[i] = box(txn, root, r, .{ .axis = .row, .align_items = .center });
            if (item.icon != .none) {
                // The icon a little in, the text centred in the rest, which
                // starts two pixels before the icon ends.
                self.icon_nodes[i] = face.icon(txn, self.boxes[i]);
                siv.setDefaultLayout(txn, self.icon_nodes[i], .{ .padding = .{ .start = 0.3 * theme.unit + 4 } });
            }
            self.texts[i] = face.textGrow(txn, self.boxes[i], item.label);
            if (item.icon != .none) {
                siv.setDefaultLayout(txn, self.texts[i], .{ .grow = 1, .shrink = 1, .padding = .{ .end = 2 } });
            }
        }
        self.apply(txn);
    }
};

/// Opens a pie menu over `window`, centred at (`x`, `y`) in window
/// coordinates.  The item the pointer moves towards is chosen with a click,
/// Enter, or its number; Escape or another button closes it.  `owner` gets
/// `select` with the item's index.  Up to eight items; `items` must stay
/// valid while the pie is open.
pub fn openPie(window: siv.Window, items: []const PieItem, title: []const u8, x: f32, y: f32, owner: siv.Node) void {
    const txn = siv.txnBegin(window) catch return;
    const node = siv.stack(txn, siv.windowGetRoot(window), .{});
    const self = widget.create(Pie, txn, node, title) orelse {
        siv.txnAbort(txn);
        return;
    };
    self.items = items;
    self.title = self.core.label;
    self.owner = owner;
    // Keep the whole pie inside the window.
    const size = siv.windowGetSize(window) catch siv.Size{ .width = 2 * x, .height = 2 * y };
    const mx = pie_radius + 6 * theme.unit;
    const my = pie_radius + 2.5 * theme.unit;
    self.center = .{ .x = @round(@max(mx, @min(size.width - mx, x))), .y = @round(@max(my, @min(size.height - my, y))) };
    self.pointer = self.center;
    siv.setLayout(txn, node, .{ .align_x = .stretch, .align_y = .stretch });
    self.build(txn);
    siv.onDefault(txn, node, .settings, Pie.onSettings, null, self);
    siv.setSemantics(txn, node, .{ .role = .menu, .label = if (title.len > 0) title else "Pie Menu", .flags = .{ .focusable = true, .modal = true } });
    siv.setVisual(txn, node, .{ .flags = .{ .no_focus_ring = true } });
    siv.on(txn, node, .pointer, Pie.onPointer, null, self);
    siv.on(txn, node, .key, Pie.onKey, null, self);
    siv.txnCommit(txn) catch return;
    siv.nodeFocus(node) catch {};
}
