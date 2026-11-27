//! Blender's widget base built from siv nodes rather than drawn on a canvas.
//!
//! A widget is a small tree that siv lays out and paints:
//!
//!     root   stack: the widget's node (events, semantics, value), sized as
//!            Blender sizes the widget plus a pixel for the emboss line
//!     └ base flex placed in the root by insets: the widget base, whose
//!            visual is Blender's (inner colour as background, outline as
//!            border, emboss line as a sharp shadow one pixel down; siv
//!            paints outer shadows only outside the box)
//!       └ content: text nodes, icon image views, small canvases for
//!            drawn glyphs (arrows, the checkmark)
//!
//! In a joined group the base reaches one pixel into the next widget, under
//! its outline, so the two share it.
//! Blender's vertical shading is left out: siv fills are flat.
//!
//! The colours are the Blender theme's, not siv tokens, so a widget styles
//! itself again (its `apply`) when siv reports a theme change, on hover and
//! press, and when a widget is added after it in a joined group.
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const std = @import("std");
const siv = @import("siv");
const draw = @import("draw.zig");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const icons = @import("icons.zig");

const Core = widget.Core;
const Color = draw.Color;

/// The nodes of a widget built here.  `core.node` and `core.root` are the
/// root stack.
pub const Face = struct {
    base: siv.Node = .null,
};

pub const Options = struct {
    /// The base's content row.
    flex: siv.FlexDesc.Options = .{ .axis = .row, .align_items = .center },
    /// Make the base a stack instead, for content laid over other content.
    stack: bool = false,
    /// Hover and press restyle the widget; it can be activated.
    interactive: bool = true,
};

/// Builds a `T` widget under `parent` and returns its state, or null once
/// the transaction has failed.  `T` starts with `core: Core` and
/// `face: Face`, and has `fn apply(self: *T, txn: siv.Txn) void`, which
/// styles it (`style`) and its content; the caller calls it once the state
/// is filled in.
pub fn leaf(comptime T: type, txn: siv.Txn, parent: siv.Node, label: []const u8, min_w: f32, opts: Options) ?*T {
    const root = siv.stack(txn, parent, .{});
    if (root == .null) return null;
    const self = widget.create(T, txn, root, label) orelse return null;
    const marker = widget.create(widget.Restyle, txn, root, "") orelse return null;
    marker.apply = Hooks(T).restyle;
    marker.target = &self.core;
    self.core.min_w = min_w;
    self.face.base = if (opts.stack) siv.stack(txn, root, .{ .align_x = .stretch, .align_y = .stretch }) else siv.flex(txn, root, opts.flex);
    if (self.face.base == .null) return null;
    if (opts.interactive) {
        siv.onDefault(txn, root, .pointer, Hooks(T).onPointer, null, self);
        // A node needs an activate handler to be pressed.
        siv.onDefault(txn, root, .activate, noop, null, null);
    }
    siv.onDefault(txn, root, .settings, Hooks(T).onSettings, null, self);
    // The widget before this one is no longer the last of its group.
    if (widget.get(widget.Layout, parent)) |l| {
        const prev = siv.nodeGetRelated(root, .previous);
        if (l.joined and prev != .null) widget.joinedNeighbourAdded(txn, prev);
    }
    return self;
}

fn noop(_: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
    return .pass;
}

fn Hooks(comptime T: type) type {
    return struct {
        fn restyle(txn: siv.Txn, root: siv.Node) void {
            if (widget.get(T, root)) |self| self.apply(txn);
        }

        fn onPointer(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
            const self = widget.cast(T, user_data);
            if (self.core.track(e)) self.core.redraw(e.window);
            return .pass;
        }

        fn onSettings(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
            if (e.flags.theme_changed) widget.cast(T, user_data).core.redraw(e.window);
            return .pass;
        }
    };
}

/// How a widget base looks.
pub const Look = struct {
    colors: theme.WidgetColors,
    /// Fill with the inner colour (or `fill_color`).
    fill: bool = true,
    fill_color: ?Color = null,
    outline: bool = true,
    /// The emboss line, unless another widget is joined below.  Drawn only
    /// with the outline, as Blender does.
    emboss: bool = true,
    /// Rounded corners in place of the group's.
    corners: ?draw.Corners = null,
    /// The corner radius in place of the theme's.
    radius: ?f32 = null,
    /// Space around the base's content.
    padding: siv.Edges = .{},
    /// Clip the content to the rounded base.
    clip: bool = false,
};

/// Sizes the root and places and paints the base.
pub fn style(txn: siv.Txn, core: *const Core, face: Face, look: Look) void {
    const p = place(txn, core, face, look.padding);
    siv.setVisual(txn, face.base, visual(core, p, look));
}

/// Sizes the root and places the base, with `padding` around its content,
/// for a widget that paints its base itself.  Returns where it is in its
/// group.
pub fn place(txn: siv.Txn, core: *const Core, face: Face, padding: siv.Edges) widget.Placement {
    const p = widget.placement(core);
    siv.setDefaultLayout(txn, core.root, widget.nodeLayout(core, p));
    var l: siv.LayoutDesc.Options = .{ .padding = padding };
    // The pixel under the next widget is not the content's.
    if (p.joined_right) l.padding.end += 1;
    if (p.joined_down) l.padding.bottom += 1;
    // Blender rounds centred content down; siv rounds to the nearest
    // pixel.  In an odd height that is half a pixel lower.
    if (@mod(core.height, 2) == 1) l.padding.bottom += 1;
    widget.baseInsets(core, p, &l);
    siv.setDefaultLayout(txn, face.base, l);
    return p;
}

/// The corner radius of a widget base at `p`: `rad` as far as the base's
/// height allows.
pub fn baseRadius(core: *const Core, p: widget.Placement, rad: f32, corners: draw.Corners) f32 {
    // The width is not known here; widgets are never narrower than they
    // are tall, so only the height limits the radius.
    const height = core.height + @as(f32, if (p.joined_down) 1 else 0);
    return draw.Base.init(.{ .w = height, .h = height }, rad, corners).rad;
}

/// The visual of a widget base at `p` in its group.
pub fn visual(core: *const Core, p: widget.Placement, look: Look) siv.VisualDesc.Options {
    const c = look.colors;
    const corners = look.corners orelse p.corners;
    const r = baseRadius(core, p, look.radius orelse c.radius(), corners);
    const outline = look.outline and c.outline.a != 0;
    const emboss = outline and look.emboss and core.emboss and !p.joined_down;
    const fill = look.fill_color orelse c.inner;
    return .{
        .background = if (look.fill) fill.toSiv() else .{},
        .border_color = if (outline) c.outline.toSiv() else .{},
        .border_width = if (outline) 1 else 0,
        .radius = corners.visual(r),
        .flags = .{ .clip = look.clip },
        .shadows = embossLine(emboss),
    };
}

/// The shadow that draws the emboss line in the theme's colour, or none.
/// The slice stays valid until the next call; `siv.setVisual` copies it.
pub fn embossLine(on: bool) []const siv.Shadow {
    if (!on or state.theme.emboss.a == 0) return &.{};
    emboss_shadow[0].color = state.theme.emboss.toSiv();
    return &emboss_shadow;
}

var emboss_shadow: [1]siv.Shadow = .{.{ .offset_y = 1 }};

// ---------------------------------------------------------------------------
// Content

/// A line of text in a widget: siv shapes, measures and ellipsizes it.
pub fn text(txn: siv.Txn, parent: siv.Node, str: []const u8) siv.Node {
    const node = siv.text(txn, parent, str);
    // The widget carries the name; its text is not read again.
    siv.setSemantics(txn, node, .{ .role = .none });
    siv.setVisual(txn, node, .{ .flags = .{ .no_hit_test = true } });
    siv.setHidden(txn, node, str.len == 0);
    return node;
}

/// A line of text that takes the room left in its row.
pub fn textGrow(txn: siv.Txn, parent: siv.Node, str: []const u8) siv.Node {
    const node = text(txn, parent, str);
    siv.setDefaultLayout(txn, node, .{ .grow = 1, .shrink = 1 });
    return node;
}

/// Changes the text of a `text` node; an empty one takes no room.
pub fn setText(txn: siv.Txn, node: siv.Node, str: []const u8) void {
    if (node == .null) return;
    siv.setText(txn, node, str);
    siv.setHidden(txn, node, str.len == 0);
}

pub fn setTextColor(txn: siv.Txn, node: siv.Node, color: Color, alignment: draw.Align) void {
    if (node == .null) return;
    siv.setTextStyle(txn, node, draw.textStyle(color, alignment));
}

/// An icon slot: Blender's 16 pixel icons.
pub fn icon(txn: siv.Txn, parent: siv.Node) siv.Node {
    const node = siv.imageView(txn, parent, .{});
    siv.setSemantics(txn, node, .{ .role = .none });
    siv.setVisual(txn, node, .{ .flags = .{ .no_hit_test = true } });
    return node;
}

/// Shows `which` in `color` (tinted by its kind, as Blender does), or
/// nothing for `.none`.
pub fn setIcon(txn: siv.Txn, node: siv.Node, which: icons.Icon, color: Color) void {
    setIconSized(txn, node, which, color, theme.icon_size);
}

/// As `setIcon`, `size` logical pixels square.
pub fn setIconSized(txn: siv.Txn, node: siv.Node, which: icons.Icon, color: Color, size: f32) void {
    if (node == .null) return;
    var buf: [96]u8 = undefined;
    siv.setImageView(txn, node, .{
        .icon = if (which == .none) "" else icons.themeName(which, &buf),
        .icon_size = size,
        .color = icons.tint(which, color).toSiv(),
    });
    siv.setHidden(txn, node, which == .none);
}

/// A small canvas for a shape Blender draws (an arrow, the checkmark):
/// `w` by `h`, drawn by `draw_fn` with `user_data`.  Invalidate it when
/// what it shows changes.
pub fn glyph(txn: siv.Txn, parent: siv.Node, w: f32, h: f32, draw_fn: siv.DrawFn, user_data: ?*anyopaque) siv.Node {
    const node = siv.canvas(txn, parent, .{ .user_data = user_data, .draw = draw_fn });
    siv.setDefaultLayout(txn, node, .{
        .width = .{ .unit = .px, .value = w },
        .height = .{ .unit = .px, .value = h },
        .flags = .{ .no_shrink = true },
    });
    siv.setSemantics(txn, node, .{ .role = .none });
    siv.setVisual(txn, node, .{ .flags = .{ .no_hit_test = true } });
    return node;
}

/// A plain box filled and outlined as a widget base, laid over or under
/// other children of a stack by insets (`at`), for backgrounds and for
/// outlines drawn over content.
pub fn plate(txn: siv.Txn, stack: siv.Node, at: siv.LayoutDesc.Options) siv.Node {
    const node = siv.box(txn, stack);
    var l = at;
    l.flags.inset_start = true;
    l.flags.inset_end = true;
    l.flags.inset_top = true;
    l.flags.inset_bottom = true;
    siv.setDefaultLayout(txn, node, l);
    siv.setSemantics(txn, node, .{ .role = .none });
    siv.setVisual(txn, node, .{ .flags = .{ .no_hit_test = true } });
    return node;
}

/// A plate that styles itself from the theme in use: `look_fn` gives its
/// visual, again whenever siv reports a theme change.  For the backgrounds
/// and outlines of containers (panels, boxes, popups, headers).
pub fn backdrop(txn: siv.Txn, stack: siv.Node, at: siv.LayoutDesc.Options, look_fn: *const fn () siv.VisualDesc.Options) siv.Node {
    const node = plate(txn, stack, at);
    if (node == .null) return node;
    const self = widget.create(Backdrop, txn, node, "") orelse return .null;
    self.look_fn = look_fn;
    self.apply(txn);
    siv.onDefault(txn, node, .settings, Backdrop.onSettings, null, self);
    return node;
}

const Backdrop = struct {
    core: Core = .{},
    look_fn: ?*const fn () siv.VisualDesc.Options = null,

    fn apply(self: *Backdrop, txn: siv.Txn) void {
        var v = self.look_fn.?();
        v.flags.no_hit_test = true;
        siv.setVisual(txn, self.core.node, v);
    }

    fn onSettings(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        if (!e.flags.theme_changed) return .pass;
        const self = widget.cast(Backdrop, user_data);
        const txn = siv.txnBegin(e.window) catch return .pass;
        self.apply(txn);
        siv.txnCommit(txn) catch {};
        return .pass;
    }
};

/// A widget base's visual for a backdrop: `colors` filled and outlined,
/// with `corners` rounded, and the emboss line if asked.
pub fn baseVisual(colors: theme.WidgetColors, corners: draw.Corners, emboss: bool) siv.VisualDesc.Options {
    const outline = colors.outline.a != 0;
    return .{
        .background = colors.inner.toSiv(),
        .border_color = if (outline) colors.outline.toSiv() else .{},
        .border_width = if (outline) 1 else 0,
        .radius = corners.visual(colors.radius()),
        .shadows = embossLine(emboss and outline),
    };
}
