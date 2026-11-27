//! Side tabs, area headers, the hotkey field, the normal ball and the
//! histogram.
//!
//! Ported from BUI kit/intern/kit_panel.c, kit_widgets.c and kit_color.c,
//! which follow Blender's interface_panel.cc (category tabs),
//! interface_handlers.cc (ui_do_but_HOTKEYEVT) and interface_draw.cc
//! (ui_draw_but_UNITVEC, ui_draw_but_HISTOGRAM).
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const icons = @import("icons.zig");
const color = @import("color.zig");
const face = @import("face.zig");

const Core = widget.Core;
const Face = face.Face;
const Rect = draw.Rect;
const Point = draw.Point;
const Ctx = draw.Ctx;

// ---------------------------------------------------------------------------
// Side tabs

pub const SideTab = struct {
    icon: icons.Icon,
    /// The accessible name, also shown as the tooltip.
    label: []const u8,
};

pub const SideTabsOptions = struct {
    /// The tabs.  Borrowed for the build only.
    items: []const SideTab,
    selected: u32 = 0,
    /// The accessible name of the strip.
    label: []const u8 = "Tabs",
    disabled: bool = false,
};

const SideTabs = struct {
    core: Core = .{},
    selected: u32 = 0,
    count: u32 = 0,

    // The strip takes the colour of an unselected tab, over the tab
    // region's, so the selected one, in the region's colour, stands out in
    // every theme.
    fn backLook() siv.VisualDesc.Options {
        return .{ .background = state.theme.tabs_bg.toSiv() };
    }

    fn tabLook() siv.VisualDesc.Options {
        return .{ .background = state.theme.tab.inner.toSiv() };
    }

    fn itemAt(self: *const SideTabs, index: u32) siv.Node {
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        var i: u32 = 0;
        while (n != .null and i < index) : (i += 1) n = siv.nodeGetRelated(n, .next);
        return n;
    }

    fn apply(self: *SideTabs, txn: siv.Txn) void {
        siv.setSemantics(txn, self.core.node, .{ .role = .tab_list, .label = self.core.label, .flags = .{ .disabled = self.core.disabled } });
        var n = siv.nodeGetRelated(self.core.node, .first_child);
        while (n != .null) : (n = siv.nodeGetRelated(n, .next)) {
            if (widget.get(SideTabItem, n)) |tab| tab.apply(txn);
        }
    }

    fn choose(self: *SideTabs, window: siv.Window, index: u32, focus: bool) void {
        if (self.core.disabled or index >= self.count or index == self.selected) return;
        const txn = siv.txnBegin(window) catch return;
        self.selected = index;
        self.apply(txn);
        siv.txnCommit(txn) catch return;
        if (focus) siv.nodeFocus(self.itemAt(index)) catch {};
        widget.emitChange(self.core.root, @floatFromInt(index), index);
    }

    fn onKey(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(SideTabs, user_data);
        if (!e.flags.pressed) return .pass;
        const step: i64 = switch (e.keysym) {
            .down => 1,
            .up => -1,
            else => return .pass,
        };
        const next = @as(i64, self.selected) + step;
        if (next >= 0 and next < self.count) self.choose(e.window, @intCast(next), true);
        return .handled;
    }

    fn setValue(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: f64) callconv(.c) void {
        const self = widget.cast(SideTabs, user_data);
        if (value < 0 or value >= @as(f64, @floatFromInt(self.count)) or value != @floor(value)) {
            siv.txnFail(txn, .error_invalid_argument);
            return;
        }
        self.selected = @intFromFloat(value);
        self.apply(txn);
    }

    fn getValue(user_data: ?*anyopaque, _: siv.Node) callconv(.c) f64 {
        return @floatFromInt(widget.cast(SideTabs, user_data).selected);
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(SideTabs, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(SideTabs, user_data);
        self.core.disabled = value;
        self.apply(txn);
    }

    /// `.tab`: the tab at `index`, to rename it or change its icon.
    fn getPart(user_data: ?*anyopaque, _: siv.Node, part: siv.WidgetPart, index: u32) callconv(.c) siv.Node {
        const self = widget.cast(SideTabs, user_data);
        if (part != .tab or index >= self.count) return .null;
        return self.itemAt(index);
    }
};

const SideTabItem = struct {
    core: Core = .{},
    face: Face = .{},
    index: u32 = 0,
    icon: icons.Icon = .none,
    icon_node: siv.Node = .null,

    const side: f32 = 1.35 * theme.unit;
    const icon_at: f32 = @round((side - theme.icon_size) / 2);

    fn group(node: siv.Node) ?*SideTabs {
        return widget.get(SideTabs, siv.nodeGetRelated(node, .parent));
    }

    pub fn apply(self: *SideTabItem, txn: siv.Txn) void {
        const g = group(self.core.node) orelse return;
        const t = &state.theme;
        const selected = g.selected == self.index;
        self.core.disabled = g.core.disabled;
        widget.semantics(txn, &self.core, .tab, .{ .selected = if (selected) .on else .off, .position = self.index + 1, .set_size = g.count, .flags = .{ .focusable = selected } });
        siv.setTooltip(txn, self.core.node, self.core.label);
        // The selected tab joins the region beside it.
        face.style(txn, &self.core, self.face, .{
            .colors = t.tab,
            .fill = selected or self.core.hover,
            .fill_color = if (selected) t.tab.inner_sel else t.tab.inner_sel.opacity(0.4),
            .outline = false,
            .corners = .left,
            // The icon on whole pixels: Blender rounds where it goes.
            .padding = .{ .start = icon_at, .top = icon_at },
        });
        face.setIcon(txn, self.icon_node, self.icon, if (selected) t.tab.text_sel else t.tab.text);
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(SideTabItem, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setIcon(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(SideTabItem, user_data);
        self.icon = icons.fromName(widget.argText(ptr, len)) orelse return siv.txnFail(txn, .error_invalid_argument);
        self.apply(txn);
    }

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(SideTabItem, user_data);
        if (self.core.track(e)) self.core.redraw(e.window);
        const g = group(node) orelse return .pass;
        if (e.phase == .down and e.button == .primary) {
            g.choose(e.window, self.index, false);
        } else if (e.phase == .move and self.core.pressed) {
            // As in Blender, dragging along the strip switches tabs.  The
            // pressed tab keeps getting the moves, so find the tab the
            // pointer is over from its offset.
            const pitch = side + 1;
            const over = @as(i64, self.index) + @as(i64, @intFromFloat(@floor(e.y / pitch)));
            if (over >= 0 and over < g.count) g.choose(e.window, @intCast(over), false);
        }
        return .pass;
    }
};

/// A vertical strip of icon tabs, as in Blender's properties editor.
/// Reports `change` with the tab's index.
/// `siv.widgetGetPart` with `.tab` gives a tab's node.
pub fn sideTabs(txn: siv.Txn, parent: siv.Node, opts: SideTabsOptions) siv.Node {
    const items = opts.items;
    const selected = opts.selected;
    if (items.len == 0 or selected >= items.len) {
        siv.txnFail(txn, .error_invalid_argument);
        return .null;
    }
    const outer = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    widget.rigid(txn, outer);
    _ = face.backdrop(txn, outer, .{}, SideTabs.backLook);
    _ = face.backdrop(txn, outer, .{}, SideTabs.tabLook);
    const col = siv.flex(txn, outer, .{ .axis = .column, .gap = 1, .align_items = .start });
    siv.setLayout(txn, col, .{ .padding = .{ .start = 3, .top = 4, .bottom = 4 } });
    const self = widget.create(SideTabs, txn, col, opts.label) orelse return .null;
    self.core.root = outer;
    self.selected = selected;
    self.count = @intCast(items.len);
    self.core.disabled = opts.disabled;
    siv.onDefault(txn, col, .key, SideTabs.onKey, null, self);
    siv.setWidget(txn, outer, .{
        .user_data = self,
        .set_label = SideTabs.setLabel,
        .set_disabled = SideTabs.setDisabled,
        .set_value = SideTabs.setValue,
        .get_value = SideTabs.getValue,
        .get_part = SideTabs.getPart,
    });
    for (items, 0..) |item, i| {
        const tab = face.leaf(SideTabItem, txn, col, item.label, SideTabItem.side, .{
            .flex = .{ .axis = .row, .align_items = .start },
            .interactive = false,
        }) orelse return .null;
        const node = tab.core.node;
        tab.index = @intCast(i);
        tab.icon = item.icon;
        tab.core.height = SideTabItem.side;
        tab.core.emboss = false;
        tab.icon_node = face.icon(txn, tab.face.base);
        siv.onDefault(txn, node, .pointer, SideTabItem.onPointer, null, tab);
        siv.setWidget(txn, node, .{ .user_data = tab, .set_label = SideTabItem.setLabel, .set_icon = SideTabItem.setIcon });
    }
    self.apply(txn);
    return outer;
}

// ---------------------------------------------------------------------------
// Area header

fn headerLook() siv.VisualDesc.Options {
    return .{ .background = state.theme.area_header.toSiv() };
}

/// The bar across the top of an editor (Blender's area header).  Returns
/// the row to add widgets to.
pub fn areaHeader(txn: siv.Txn, parent: siv.Node) siv.Node {
    const outer = siv.stack(txn, parent, .{ .align_x = .stretch, .align_y = .stretch });
    widget.rigid(txn, outer);
    _ = face.backdrop(txn, outer, .{}, headerLook);
    const row = siv.flex(txn, outer, .{ .axis = .row, .gap = 4, .align_items = .center });
    siv.setLayout(txn, row, .{ .padding = .{ .start = 6, .end = 6, .top = 3, .bottom = 3 } });
    siv.setSemantics(txn, row, .{ .role = .toolbar });
    return row;
}

// ---------------------------------------------------------------------------
// Hotkey field

pub const Hotkey = struct {
    /// The key as shortcuts see it; `.none` when unset.
    key: siv.Key = .none,
    ctrl: bool = false,
    shift: bool = false,
    alt: bool = false,

    /// "Ctrl Shift S"
    pub fn format(self: Hotkey, buf: []u8) []const u8 {
        if (self.key == .none) return "";
        var w: std.Io.Writer = .fixed(buf);
        if (self.ctrl) w.writeAll("Ctrl ") catch {};
        if (self.shift) w.writeAll("Shift ") catch {};
        if (self.alt) w.writeAll("Alt ") catch {};
        const code = @backingInt(self.key);
        if (code > 32 and code < 127) {
            w.writeByte(std.ascii.toUpper(@intCast(code))) catch {};
            return w.buffered();
        }
        const name = std.enums.tagName(siv.Key, self.key) orelse "Key";
        var upper = true;
        for (name) |ch| {
            if (ch == '_') {
                w.writeByte(' ') catch {};
                upper = true;
            } else {
                w.writeByte(if (upper) std.ascii.toUpper(ch) else ch) catch {};
                upper = false;
            }
        }
        return w.buffered();
    }
};

pub const HotkeyOptions = struct {
    hotkey: Hotkey = .{},
    /// The accessible name.
    label: []const u8 = "Shortcut",
    disabled: bool = false,
};

fn isModifierKey(key: siv.Key) bool {
    return switch (key) {
        .shift_l, .shift_r, .control_l, .control_r, .alt_l, .alt_r, .super_l, .super_r, .caps_lock => true,
        else => false,
    };
}

const HotkeyField = struct {
    core: Core = .{},
    face: Face = .{},
    hotkey: Hotkey = .{},
    listening: bool = false,
    text: siv.Node = .null,

    pub fn apply(self: *HotkeyField, txn: siv.Txn) void {
        widget.semantics(txn, &self.core, .button, .{ .flags = .{ .focusable = true } });
        const colors = draw.widgetState(state.theme.textfield, .{ .hover = self.core.hover and !self.listening and !self.core.disabled, .select = self.listening, .disabled = self.core.disabled });
        face.style(txn, &self.core, self.face, .{ .colors = colors, .padding = .{ .start = theme.pad, .end = theme.pad } });
        var buf: [48]u8 = undefined;
        const shown = self.hotkey.format(&buf);
        if (self.listening) {
            face.setText(txn, self.text, "Press a key");
            face.setTextColor(txn, self.text, colors.text, .center);
        } else if (shown.len == 0) {
            face.setText(txn, self.text, "None");
            face.setTextColor(txn, self.text, colors.text.opacity(0.5), .center);
        } else {
            face.setText(txn, self.text, shown);
            face.setTextColor(txn, self.text, colors.text, .center);
        }
    }

    fn setListening(self: *HotkeyField, window: siv.Window, on: bool) void {
        if (self.listening == on) return;
        self.listening = on;
        self.core.redraw(window);
    }

    fn onActivate(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(HotkeyField, user_data);
        if (self.core.disabled) return .pass;
        self.setListening(e.window, !self.listening);
        return .handled;
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(HotkeyField, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        self.apply(txn);
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(HotkeyField, user_data);
        self.core.disabled = value;
        if (value) self.listening = false;
        self.apply(txn);
    }

    fn onFocus(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(HotkeyField, user_data);
        if (!e.flags.gained) self.setListening(e.window, false);
        return .pass;
    }

    /// While listening, the next key that is not a modifier becomes the
    /// hotkey.  Escape keeps the old one and Backspace clears it.
    fn onKey(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(HotkeyField, user_data);
        if (!self.listening or !e.flags.pressed or isModifierKey(e.keysym)) return .pass;
        const old = self.hotkey;
        if (e.keysym == .backspace) {
            self.hotkey = .{};
        } else if (e.keysym != .escape) {
            const key = if (e.shortcut_key != .none) e.shortcut_key else e.keysym;
            self.hotkey = .{ .key = key, .ctrl = e.modifiers.ctrl, .shift = e.modifiers.shift, .alt = e.modifiers.alt };
        }
        self.listening = false;
        self.core.redraw(e.window);
        if (!std.meta.eql(old, self.hotkey)) widget.emitChange(node, 0, 0);
        return .handled;
    }
};

/// A button that records the next key press.  Click it, then press a key.
/// Reports `change`; read the result with `hotkeyOf`.
pub fn hotkey(txn: siv.Txn, parent: siv.Node, opts: HotkeyOptions) siv.Node {
    const self = face.leaf(HotkeyField, txn, parent, opts.label, 5 * theme.unit, .{}) orelse return .null;
    self.hotkey = opts.hotkey;
    self.core.disabled = opts.disabled;
    self.text = face.textGrow(txn, self.face.base, "None");
    self.apply(txn);
    const node = self.core.node;
    siv.setWidget(txn, node, .{ .user_data = self, .set_label = HotkeyField.setLabel, .set_disabled = HotkeyField.setDisabled });
    siv.onDefault(txn, node, .activate, HotkeyField.onActivate, null, self);
    siv.onDefault(txn, node, .focus, HotkeyField.onFocus, null, self);
    // Before the window's shortcuts and the default Enter and Space.
    siv.on(txn, node, .key, HotkeyField.onKey, null, self);
    return node;
}

pub fn hotkeyOf(node: siv.Node) Hotkey {
    const self = widget.get(HotkeyField, node) orelse return .{};
    return self.hotkey;
}

// ---------------------------------------------------------------------------
// Normal ball

pub const NormalOptions = struct {
    direction: [3]f32 = .{ 0, 0, 1 },
    /// Side, in units.
    size: f32 = 4,
    /// The accessible name.
    label: []const u8 = "Direction",
    disabled: bool = false,
};

const NormalBall = struct {
    core: Core = .{},
    direction: [3]f32 = .{ 0, 0, 1 },
    side: f32 = 0,

    fn measure(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Constraints) callconv(.c) siv.Size {
        const self = widget.cast(NormalBall, user_data);
        return .{ .width = self.side, .height = self.side };
    }

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(NormalBall, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        widget.semantics(txn, &self.core, .slider, .{});
    }

    fn setDisabled(user_data: ?*anyopaque, txn: siv.Txn, node: siv.Node, value: bool) callconv(.c) void {
        const self = widget.cast(NormalBall, user_data);
        self.core.disabled = value;
        widget.semantics(txn, &self.core, .slider, .{});
        siv.invalidate(txn, node);
    }

    fn onPointer(user_data: ?*anyopaque, node: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(NormalBall, user_data);
        if (self.core.disabled) return .pass;
        const changed = self.core.track(e);
        if (self.core.pressed and (e.phase == .down or e.phase == .move)) {
            const radius = self.side * 0.5 - 2;
            var nx = (e.x - self.side / 2) / radius;
            var ny = -(e.y - self.side / 2) / radius;
            const dist = std.math.hypot(nx, ny);
            if (dist > 1) {
                nx /= dist;
                ny /= dist;
            }
            self.direction = .{ nx, ny, @sqrt(@max(0, 1 - nx * nx - ny * ny)) };
            self.core.redraw(e.window);
            widget.emitChange(node, 0, 0);
            return .handled;
        }
        if (changed) self.core.redraw(e.window);
        return .pass;
    }

    /// A sphere lit from `direction`.  The shading is a few hundred small
    /// quads, each one colour, which is smooth at this size.
    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(NormalBall, user_data);
        const ctx: Ctx = .{ .d = d };
        const c: Point = .{ .x = w / 2, .y = h / 2 };
        const radius = @min(w, h) * 0.5 - 2;
        ctx.circle(c, radius + 1.5, .gray(26));
        const base: f32 = if (self.core.disabled) 0.4 else 0.75;
        const dir = self.direction;

        siv.drawEllipse(d, .{ .x = c.x - radius, .y = c.y - radius, .width = 2 * radius, .height = 2 * radius });
        siv.drawPushClip(d, .{});
        const cells: usize = 28;
        const step = 2 * radius / @as(f32, @floatFromInt(cells));
        for (0..cells) |iy| {
            for (0..cells) |ix| {
                const nx = (@as(f32, @floatFromInt(ix)) + 0.5) / @as(f32, @floatFromInt(cells)) * 2 - 1;
                const ny = -((@as(f32, @floatFromInt(iy)) + 0.5) / @as(f32, @floatFromInt(cells)) * 2 - 1);
                if (nx * nx + ny * ny > 1.15) continue;
                const nz = @sqrt(@max(0, 1 - nx * nx - ny * ny));
                const lit = @max(0, nx * dir[0] + ny * dir[1] + nz * dir[2]);
                const v = base * (0.25 + 0.75 * lit) + 0.25 * std.math.pow(f32, lit, 24);
                ctx.fillRect(.{
                    .x = c.x - radius + @as(f32, @floatFromInt(ix)) * step,
                    .y = c.y - radius + @as(f32, @floatFromInt(iy)) * step,
                    .w = step + 0.5,
                    .h = step + 0.5,
                }, color.toColor(.{ v, v, v }, 1));
            }
        }
        siv.drawPop(d);
        if (self.core.hover and !self.core.disabled) ctx.ring(c, radius + 1.5, state.theme.text.opacity(0.4), 1);
    }
};

/// A lit sphere that shows a direction; drag on it to aim.  Reports
/// `change`; read the direction with `directionOf`.
pub fn normalBall(txn: siv.Txn, parent: siv.Node, opts: NormalOptions) siv.Node {
    const node = siv.canvas(txn, parent, .{});
    const self = widget.create(NormalBall, txn, node, opts.label) orelse return .null;
    self.direction = opts.direction;
    self.side = opts.size * theme.unit;
    self.core.disabled = opts.disabled;
    siv.setCanvas(txn, node, .{ .user_data = self, .draw = NormalBall.drawFn, .measure = NormalBall.measure });
    widget.rigid(txn, node);
    widget.semantics(txn, &self.core, .slider, .{});
    siv.setCursor(txn, node, .crosshair);
    siv.onDefault(txn, node, .pointer, NormalBall.onPointer, null, self);
    siv.setWidget(txn, node, .{ .user_data = self, .set_label = NormalBall.setLabel, .set_disabled = NormalBall.setDisabled });
    return node;
}

pub fn directionOf(node: siv.Node) [3]f32 {
    const self = widget.get(NormalBall, node) orelse return .{ 0, 0, 1 };
    return self.direction;
}

// ---------------------------------------------------------------------------
// Histogram

pub const HistogramOptions = struct {
    /// Bin heights from 0 to 1.  With `channels` 3, red, green and blue
    /// interleaved.  Borrowed: must outlive the widget.
    bins: []const f32,
    channels: u2 = 1,
    /// Height, in units.
    height: f32 = 5,
    label: []const u8 = "Histogram",
};

const Histogram = struct {
    core: Core = .{},
    bins: []const f32 = &.{},
    channels: u2 = 1,

    fn setLabel(user_data: ?*anyopaque, txn: siv.Txn, _: siv.Node, ptr: ?[*]const u8, len: usize) callconv(.c) void {
        const self = widget.cast(Histogram, user_data);
        if (!widget.setLabel(txn, &self.core, widget.argText(ptr, len))) return;
        widget.semantics(txn, &self.core, .image, .{});
    }

    fn drawFn(user_data: ?*anyopaque, _: siv.Node, d: siv.Draw, w: f32, h: f32) callconv(.c) void {
        const self = widget.cast(Histogram, user_data);
        const ctx: Ctx = .{ .d = d };
        const t = &state.theme;
        const r: Rect = .{ .x = 0, .y = 0, .w = w, .h = h };
        const rad = t.regular.radius();
        ctx.fillRound(r, rad, .all, .gray(31));
        siv.drawRoundedRect(d, r.toSiv(), .{ .top_left = rad, .top_right = rad, .bottom_right = rad, .bottom_left = rad });
        siv.drawPushClip(d, .{});
        const grid = draw.Color.white.opacity(0.06);
        for (1..4) |k| {
            const f = @as(f32, @floatFromInt(k)) / 4;
            ctx.fillRect(.{ .x = @floor(w * f + 0.5), .y = 0, .w = 1, .h = h }, grid);
            ctx.fillRect(.{ .x = 0, .y = @floor(h * f + 0.5), .w = w, .h = 1 }, grid);
        }
        const channels: usize = @max(1, self.channels);
        const n = self.bins.len / channels;
        if (n >= 2) {
            const channel_colors = [4]draw.Color{ .gray(230), .{ .r = 242, .g = 89, .b = 89 }, .{ .r = 102, .g = 217, .b = 102 }, .{ .r = 115, .g = 140, .b = 255 } };
            for (0..channels) |ch| {
                const col = if (channels == 3) channel_colors[ch + 1] else channel_colors[0];
                for ([_]bool{ true, false }) |filled| {
                    if (filled) siv.drawMoveTo(d, 0, h);
                    for (0..n) |i| {
                        const v = std.math.clamp(self.bins[i * channels + ch], 0, 1);
                        const x = w * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n - 1));
                        const y = h * (1 - v);
                        if (!filled and i == 0) siv.drawMoveTo(d, x, y) else siv.drawLineTo(d, x, y);
                    }
                    if (filled) {
                        siv.drawLineTo(d, w, h);
                        siv.drawClose(d);
                        siv.drawFill(d, .{ .color = col.opacity(0.35).toSiv() }, .{});
                    } else {
                        siv.drawStroke(d, .{ .width = 1, .join = .round }, .{ .color = col.opacity(0.9).toSiv() });
                    }
                }
            }
        }
        siv.drawPop(d);
        ctx.strokeRound(r.inset(0.5), rad, .all, t.regular.outline, 1);
    }
};

/// A histogram of one channel, or of red, green and blue overlaid.
/// Invalidate it (`siv.invalidate`) after changing the bins.
pub fn histogram(txn: siv.Txn, parent: siv.Node, opts: HistogramOptions) siv.Node {
    const self = widget.leaf(Histogram, txn, parent, opts.label, 6 * theme.unit, Histogram.drawFn, .{ .interactive = false }) orelse return .null;
    self.bins = opts.bins;
    self.channels = opts.channels;
    self.core.height = opts.height * theme.unit;
    self.core.emboss = false;
    widget.semantics(txn, &self.core, .image, .{});
    siv.setWidget(txn, self.core.node, .{ .user_data = self, .set_label = Histogram.setLabel });
    return self.core.node;
}
