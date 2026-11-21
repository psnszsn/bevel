//! bw-siv: Blender's widgets for siv.
//!
//! Call `init` once after creating the application, then build widgets in
//! transactions like siv's own:
//!
//!     try bws.init(app, .{ .icon_dir = "assets/icons" });
//!     const col = bws.column(txn, root, .{});
//!     const save = bws.button(txn, col, "Save", .{});
//!     siv.on(txn, save, .activate, onSave, null, ctx);
//!
//! SPDX-License-Identifier: GPL-3.0-or-later

const basic = @import("basic.zig");
const state = @import("state.zig");
const number_mod = @import("number.zig");
const text_mod = @import("text.zig");
const menu_mod = @import("menu.zig");
const panel_mod = @import("panel.zig");
const color_mod = @import("color.zig");

pub const draw = @import("draw.zig");
pub const widget = @import("widget.zig");
pub const icons = @import("icons.zig");
pub const metrics = @import("theme.zig");
pub const Theme = metrics.Theme;
pub const Color = metrics.Color;
pub const Icon = icons.Icon;

pub const init = state.init;
pub const InitOptions = state.InitOptions;
pub const setTheme = state.setTheme;
pub const textWidth = state.textWidth;

/// The theme in use.
pub fn theme() *const Theme {
    return &state.theme;
}

pub const column = basic.column;
pub const row = basic.row;
pub const LayoutOptions = basic.LayoutOptions;
pub const label = basic.label;
pub const button = basic.button;
pub const toggle = basic.toggle;
pub const checkbox = basic.checkbox;
pub const enumRow = basic.enumRow;
pub const enumItem = basic.enumItem;
pub const enumNames = basic.enumNames;
pub const displayName = basic.displayName;
pub const separator = basic.separator;
pub const progress = basic.progress;

pub const number = number_mod.number;
pub const slider = number_mod.slider;
pub const NumberOptions = number_mod.NumberOptions;
pub const input = @import("input.zig");

pub const textField = text_mod.textField;
pub const searchField = text_mod.searchField;
pub const TextFieldOptions = text_mod.TextFieldOptions;
pub const fieldText = text_mod.fieldText;
pub const setFieldText = text_mod.setFieldText;

pub const MenuItem = menu_mod.Item;
pub const menuBar = menu_mod.menuBar;
pub const menuButton = menu_mod.menuButton;
pub const dropdown = menu_mod.dropdown;
pub const DropdownOptions = menu_mod.DropdownOptions;
pub const popover = menu_mod.popover;
pub const PopoverOptions = menu_mod.PopoverOptions;
pub const openMenu = menu_mod.openMenu;
pub const closePopup = menu_mod.closePopup;

/// A tooltip shown after the pointer rests on `node`.  siv draws it, in the
/// theme's tooltip colours.
pub const tooltip = @import("siv").setTooltip;

pub const panel = panel_mod.panel;
pub const Panel = panel_mod.Panel;
pub const PanelOptions = panel_mod.PanelOptions;
pub const box = panel_mod.box;
pub const tabRow = panel_mod.tabRow;
pub const listBox = panel_mod.listBox;
pub const List = panel_mod.List;
pub const listItem = panel_mod.listItem;
pub const treeItem = panel_mod.treeItem;
pub const TreeItem = panel_mod.TreeItem;

pub const Rgba = color_mod.Rgba;
pub const Hsv = color_mod.Hsv;
pub const colorSwatch = color_mod.colorSwatch;
pub const colorPicker = color_mod.colorPicker;
pub const colorOf = color_mod.colorOf;
pub const setColor = color_mod.setColor;
pub const parseHex = color_mod.parseHex;

const curves = @import("curves.zig");
pub const ColorRamp = curves.ColorRamp;
pub const colorRamp = curves.colorRamp;
pub const Curve = curves.Curve;
pub const curveMapping = curves.curveMapping;

const extra = @import("extra.zig");
pub const SideTab = extra.SideTab;
pub const sideTabs = extra.sideTabs;
pub const areaHeader = extra.areaHeader;
pub const Hotkey = extra.Hotkey;
pub const hotkey = extra.hotkey;
pub const hotkeyOf = extra.hotkeyOf;
pub const normalBall = extra.normalBall;
pub const directionOf = extra.directionOf;
pub const histogram = extra.histogram;

const overlay = @import("overlay.zig");
pub const menuSearch = overlay.menuSearch;
pub const PieItem = overlay.PieItem;
pub const openPie = overlay.openPie;
pub const search = @import("search.zig");

const files = @import("files.zig");
pub const FileBrowser = files.FileBrowser;
pub const fileBrowser = files.fileBrowser;
pub const Bookmark = files.Bookmark;
pub const formatSize = files.formatSize;
pub const listClear = panel_mod.listClear;

pub const nodes = @import("nodes.zig");
pub const nodeEditor = nodes.nodeEditor;
