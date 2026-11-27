//! The file browser: bookmarks, a path bar, a filter, the folder's entries
//! and a file name field with Cancel and Open.
//!
//! The application owns a `FileBrowser`, which holds the folder being shown
//! and allocates as folders are read.  The widget reports `select` when the
//! user confirms (`FileBrowser.chosen` is the path) and `close` on Cancel.
//!
//! Ported from BUI kit/intern/kit_files.c, which follows Blender's
//! space_file (file_draw.cc, file_ops.cc).  Thumbnails are not ported.
//!
//! SPDX-License-Identifier: GPL-2.0-or-later

const std = @import("std");
const siv = @import("siv");
const theme = @import("theme.zig");
const state = @import("state.zig");
const widget = @import("widget.zig");
const icons = @import("icons.zig");
const basic = @import("basic.zig");
const text_mod = @import("text.zig");
const panel = @import("panel.zig");

pub const Entry = struct {
    name_start: u32,
    name_len: u32,
    is_dir: bool,
    size: u64,
};

pub const FileBrowser = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    path: std.ArrayList(u8) = .empty,
    entries: std.ArrayList(Entry) = .empty,
    names: std.ArrayList(u8) = .empty,
    show_hidden: bool = false,
    /// The folder could not be read.
    failed: bool = false,
    result: [1280]u8 = undefined,
    result_len: usize = 0,

    pub fn init(gpa: std.mem.Allocator, io: std.Io, start: []const u8) std.mem.Allocator.Error!FileBrowser {
        var self: FileBrowser = .{ .gpa = gpa, .io = io };
        try self.path.appendSlice(gpa, if (start.len > 0) start else "/");
        return self;
    }

    pub fn deinit(self: *FileBrowser) void {
        self.path.deinit(self.gpa);
        self.entries.deinit(self.gpa);
        self.names.deinit(self.gpa);
        self.* = undefined;
    }

    pub fn name(self: *const FileBrowser, e: Entry) []const u8 {
        return self.names.items[e.name_start..][0..e.name_len];
    }

    /// The path the user confirmed.
    pub fn chosen(self: *const FileBrowser) []const u8 {
        return self.result[0..self.result_len];
    }

    /// Shows another folder.  Returns false if `path` is unusable.
    pub fn navigate(self: *FileBrowser, path: []const u8) bool {
        var trimmed = path;
        while (trimmed.len > 1 and trimmed[trimmed.len - 1] == '/') trimmed = trimmed[0 .. trimmed.len - 1];
        var buf: [1024]u8 = undefined;
        if (trimmed.len == 0 or trimmed.len > buf.len) return false;
        // `path` may point into the list being replaced.
        @memcpy(buf[0..trimmed.len], trimmed);
        self.path.clearRetainingCapacity();
        self.path.appendSlice(self.gpa, buf[0..trimmed.len]) catch return false;
        self.load();
        return true;
    }

    fn parentPath(self: *const FileBrowser) ?[]const u8 {
        const p = self.path.items;
        if (p.len <= 1) return null;
        const slash = std.mem.lastIndexOfScalar(u8, p, '/') orelse return null;
        return if (slash == 0) "/" else p[0..slash];
    }

    fn join(self: *const FileBrowser, buf: []u8, child: []const u8) ?[]const u8 {
        const p = self.path.items;
        const sep = if (p.len > 0 and p[p.len - 1] != '/') "/" else "";
        return std.fmt.bufPrint(buf, "{s}{s}{s}", .{ p, sep, child }) catch null;
    }

    /// Reads the folder: folders first, then files, each by name.
    pub fn load(self: *FileBrowser) void {
        self.failed = false;
        self.entries.clearRetainingCapacity();
        self.names.clearRetainingCapacity();
        const io = self.io;
        var dir = std.Io.Dir.cwd().openDir(io, self.path.items, .{ .iterate = true }) catch {
            self.failed = true;
            return;
        };
        defer dir.close(io);
        var it = dir.iterate();
        while (it.next(io) catch null) |e| {
            var is_dir = e.kind == .directory;
            var size: u64 = 0;
            if (dir.statFile(io, e.name, .{})) |st| {
                size = st.size;
                is_dir = st.kind == .directory;
            } else |_| {}
            const start: u32 = @intCast(self.names.items.len);
            self.names.appendSlice(self.gpa, e.name) catch break;
            self.entries.append(self.gpa, .{ .name_start = start, .name_len = @intCast(e.name.len), .is_dir = is_dir, .size = size }) catch break;
        }
        const Order = struct {
            fb: *const FileBrowser,
            fn lessThan(ctx: @This(), a: Entry, b: Entry) bool {
                if (a.is_dir != b.is_dir) return a.is_dir;
                return std.ascii.lessThanIgnoreCase(ctx.fb.name(a), ctx.fb.name(b));
            }
        };
        std.sort.pdq(Entry, self.entries.items, Order{ .fb = self }, Order.lessThan);
    }
};

pub const Bookmark = struct {
    label: []const u8,
    path: []const u8,
    icon: icons.Icon = .file_folder,
};

pub const FileBrowserOptions = struct {
    /// The folder it shows and the choice.  Borrowed: must outlive the widget.
    browser: *FileBrowser,
    confirm_label: []const u8 = "Open",
    /// Borrowed: must outlive the widget.
    bookmarks: []const Bookmark = &.{.{ .label = "Root", .path = "/", .icon = .disk_drive }},
    /// Rows of entries shown before the list scrolls.
    rows: f32 = 12,
};

pub fn formatSize(buf: []u8, size: u64) []const u8 {
    const units = [_][]const u8{ "B", "KiB", "MiB", "GiB", "TiB" };
    var v: f64 = @floatFromInt(size);
    var u: usize = 0;
    while (v >= 1024 and u + 1 < units.len) : (u += 1) v /= 1024;
    if (u == 0) return std.fmt.bufPrint(buf, "{d} B", .{size}) catch "";
    return std.fmt.bufPrint(buf, "{d:.1} {s}", .{ v, units[u] }) catch "";
}

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    for (0..haystack.len - needle.len + 1) |i| {
        if (std.ascii.eqlIgnoreCase(haystack[i..][0..needle.len], needle)) return true;
    }
    return false;
}

fn iconFor(name: []const u8, is_dir: bool) icons.Icon {
    if (is_dir) return .file_folder;
    const ext = std.fs.path.extension(name);
    const eq = std.ascii.eqlIgnoreCase;
    if (eq(ext, ".blend")) return .file_blend;
    if (eq(ext, ".png") or eq(ext, ".jpg") or eq(ext, ".jpeg") or eq(ext, ".exr") or eq(ext, ".webp")) return .file_image;
    if (eq(ext, ".mp4") or eq(ext, ".mkv") or eq(ext, ".mov")) return .file_movie;
    if (eq(ext, ".wav") or eq(ext, ".mp3") or eq(ext, ".flac") or eq(ext, ".ogg")) return .file_sound;
    if (eq(ext, ".py") or eq(ext, ".zig") or eq(ext, ".c") or eq(ext, ".h")) return .file_script;
    if (eq(ext, ".txt") or eq(ext, ".md")) return .file_text;
    if (eq(ext, ".ttf") or eq(ext, ".otf")) return .file_font;
    return .file;
}

const View = struct {
    core: widget.Core = .{},
    fb: *FileBrowser = undefined,
    /// Set when the view is built.
    opts: FileBrowserOptions = undefined,
    root: siv.Node = .null,
    path_field: siv.Node = .null,
    filter_field: siv.Node = .null,
    name_field: siv.Node = .null,
    list: siv.Node = .null,
    status: siv.Node = .null,
    filter: [64]u8 = undefined,
    filter_len: usize = 0,

    /// Fills the list from the folder and the filter.
    fn fill(self: *View, txn: siv.Txn) void {
        const fb = self.fb;
        panel.listClear(txn, self.list);
        const filter = self.filter[0..self.filter_len];
        var shown: usize = 0;
        for (fb.entries.items, 0..) |e, i| {
            const name = fb.name(e);
            if (!fb.show_hidden and name.len > 0 and name[0] == '.') continue;
            if (!containsIgnoreCase(name, filter)) continue;
            var buf: [32]u8 = undefined;
            _ = panel.listItem(txn, siv.widgetGetPart(self.list, .content, 0), .{
                .label = name,
                .id = @intCast(i),
                .icon = iconFor(name, e.is_dir),
                .detail = if (e.is_dir) "" else formatSize(&buf, e.size),
            });
            shown += 1;
        }
        var msg: [64]u8 = undefined;
        const text = if (fb.failed)
            "Cannot read this folder"
        else
            std.fmt.bufPrint(&msg, "{d} item{s}", .{ shown, if (shown == 1) "" else "s" }) catch "";
        siv.setText(txn, self.status, text);
        text_mod.setFieldText(txn, self.path_field, fb.path.items);
    }

    fn refill(self: *View, window: siv.Window) void {
        const txn = siv.txnBegin(window) catch return;
        self.fill(txn);
        siv.txnCommit(txn) catch {};
    }

    fn go(self: *View, window: siv.Window, path: []const u8) void {
        if (!self.fb.navigate(path)) return;
        self.filter_len = 0;
        const txn = siv.txnBegin(window) catch return;
        text_mod.setFieldText(txn, self.filter_field, "");
        self.fill(txn);
        siv.txnCommit(txn) catch {};
    }

    /// Reports the folder's path joined with the file name field.
    fn confirm(self: *View) void {
        const fb = self.fb;
        var name_buf: [256]u8 = undefined;
        const name = text_mod.fieldText(self.name_field, &name_buf);
        const joined = if (name.len == 0) fb.path.items else fb.join(&fb.result, name) orelse return;
        if (name.len == 0) @memcpy(fb.result[0..joined.len], joined);
        fb.result_len = joined.len;
        _ = siv.nodeEmit(self.root, .{ .type = .select, .target = self.root }) catch {};
    }

    fn onUp(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(View, user_data);
        if (self.fb.parentPath()) |p| self.go(e.window, p);
        return .handled;
    }

    fn onRefresh(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(View, user_data);
        self.fb.load();
        self.refill(e.window);
        return .handled;
    }

    fn onHidden(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(View, user_data);
        self.fb.show_hidden = e.value != 0;
        self.refill(e.window);
        return .handled;
    }

    fn onPath(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(View, user_data);
        var buf: [1024]u8 = undefined;
        self.go(e.window, text_mod.fieldText(self.path_field, &buf));
        return .handled;
    }

    fn onFilter(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(View, user_data);
        const text = widget.eventText(e);
        self.filter_len = @min(text.len, self.filter.len);
        @memcpy(self.filter[0..self.filter_len], text[0..self.filter_len]);
        self.refill(e.window);
        return .handled;
    }

    /// A click puts a file's name in the field; a double click enters a
    /// folder or confirms a file.
    fn onEntry(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(View, user_data);
        const fb = self.fb;
        if (e.index >= fb.entries.items.len) return .handled;
        const entry = fb.entries.items[e.index];
        const name = fb.name(entry);
        const open = e.clicks >= 2;
        if (entry.is_dir) {
            if (open) {
                var buf: [1024]u8 = undefined;
                if (fb.join(&buf, name)) |p| self.go(e.window, p);
            }
            return .handled;
        }
        if (siv.txnBegin(e.window)) |txn| {
            text_mod.setFieldText(txn, self.name_field, name);
            siv.txnCommit(txn) catch {};
        } else |_| {}
        if (open) self.confirm();
        return .handled;
    }

    fn onBookmark(user_data: ?*anyopaque, _: siv.Node, e: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(View, user_data);
        if (e.index < self.opts.bookmarks.len) self.go(e.window, self.opts.bookmarks[e.index].path);
        return .handled;
    }

    fn onConfirm(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
        widget.cast(View, user_data).confirm();
        return .handled;
    }

    fn onCancel(user_data: ?*anyopaque, _: siv.Node, _: *const siv.Event) callconv(.c) siv.EventResult {
        const self = widget.cast(View, user_data);
        _ = siv.nodeEmit(self.root, .{ .type = .close, .target = self.root }) catch {};
        return .handled;
    }
};

/// The file browser for `fb`, which must outlive it.
pub fn fileBrowser(txn: siv.Txn, parent: siv.Node, opts: FileBrowserOptions) siv.Node {
    const fb = opts.browser;
    const root = siv.flex(txn, parent, .{ .axis = .row, .gap = 8, .align_items = .start });
    if (root == .null) return root;
    widget.rigid(txn, root);
    const self = widget.create(View, txn, root, "File Browser") orelse return .null;
    self.fb = fb;
    self.opts = opts;
    self.root = root;
    siv.setSemantics(txn, root, .{ .role = .group, .label = "File Browser" });

    // Bookmarks at the side.
    const side = siv.flex(txn, root, .{ .axis = .column, .gap = 1, .align_items = .stretch });
    siv.setLayout(txn, side, .{ .width = .{ .unit = .px, .value = 8 * theme.unit } });
    const side_layout = widget.create(widget.Layout, txn, side, "") orelse return .null;
    side_layout.axis = .column;
    _ = basic.label(txn, side, .{ .label = "Bookmarks", .dim = true });
    const marks = panel.listBox(txn, side, .{ .rows = @max(3, @as(f32, @floatFromInt(opts.bookmarks.len))), .label = "Bookmarks" });
    for (opts.bookmarks, 0..) |b, i| _ = panel.listItem(txn, siv.widgetGetPart(marks, .content, 0), .{ .label = b.label, .id = @intCast(i), .icon = b.icon });
    siv.on(txn, marks, .select, View.onBookmark, null, self);
    siv.on(txn, basic.checkbox(txn, side, .{ .label = "Show Hidden", .value = fb.show_hidden }), .change, View.onHidden, null, self);

    // The folder.
    const main = siv.flex(txn, root, .{ .axis = .column, .gap = 2, .align_items = .stretch });
    siv.setLayout(txn, main, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 }, .min_width = 12 * theme.unit });
    const main_layout = widget.create(widget.Layout, txn, main, "") orelse return .null;
    main_layout.axis = .column;

    const bar = siv.flex(txn, main, .{ .axis = .row, .gap = 4, .align_items = .start });
    widget.rigid(txn, bar);
    const up = basic.button(txn, bar, .{ .label = "Parent Folder", .icon = .file_parent, .icon_only = true });
    siv.on(txn, up, .activate, View.onUp, null, self);
    const refresh = basic.button(txn, bar, .{ .label = "Refresh", .icon = .file_refresh, .icon_only = true });
    siv.on(txn, refresh, .activate, View.onRefresh, null, self);
    self.path_field = text_mod.textField(txn, bar, .{ .label = "Path", .text = fb.path.items });
    siv.setLayout(txn, self.path_field, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 } });
    siv.on(txn, self.path_field, .activate, View.onPath, null, self);

    self.filter_field = text_mod.searchField(txn, main, .{ .placeholder = "Filter", .label = "Filter" });
    siv.on(txn, self.filter_field, .change, View.onFilter, null, self);

    self.list = panel.listBox(txn, main, .{ .rows = opts.rows, .label = "Files" });
    siv.on(txn, self.list, .select, View.onEntry, null, self);
    self.status = siv.text(txn, main, "");
    siv.setTextStyle(txn, self.status, .{ .family = theme.font_family, .font_size = theme.font_size, .color_token = .muted_fg });

    const bottom = siv.flex(txn, main, .{ .axis = .row, .gap = 4, .align_items = .start });
    widget.rigid(txn, bottom);
    self.name_field = text_mod.textField(txn, bottom, .{ .label = "File Name", .placeholder = "File name" });
    siv.setLayout(txn, self.name_field, .{ .grow = 1, .basis = .{ .unit = .px, .value = 0 } });
    siv.on(txn, self.name_field, .activate, View.onConfirm, null, self);
    siv.on(txn, basic.button(txn, bottom, .{ .label = "Cancel" }), .activate, View.onCancel, null, self);
    siv.on(txn, basic.button(txn, bottom, .{ .label = opts.confirm_label, .active_default = true }), .activate, View.onConfirm, null, self);

    fb.load();
    self.fill(txn);
    return root;
}
