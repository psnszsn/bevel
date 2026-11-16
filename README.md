# bw-siv: Blender's widgets for siv

Blender's interface widgets (its look, metrics, themes and input rules) as
a library for [siv](https://github.com/rockorager/siv), the retained-mode
Wayland toolkit. It is the sibling of `bw`, the same widgets for DVUI, and
shares its theme data, icons, drag rules and node graph model.

Because siv keeps a tree and tracks damage, a change redraws only the
widget that changed: every widget here is a siv canvas node, which siv
gives a compositor layer of its own. Menus, dropdowns and popovers are
`xdg_popup` surfaces.

## Build and run

Needs Zig 0.17 and the development files for Wayland, xkbcommon,
Fontconfig and Vulkan; the flake provides them.

```sh
nix develop -c zig build run     # the demo, on Wayland
nix develop -c zig build test    # unit tests and headless widget tests
nix develop -c ./zig-out/bin/bw-siv-demo --screenshot shots   # PNGs, no display needed
```

The first build compiles siv and its dependencies and takes a few minutes.

## Using it

```zig
const siv = @import("siv");
const bws = @import("bws");

const app = try siv.appCreate(null);
try bws.init(app, .{ .icon_dir = "assets/icons" });
const window = try siv.windowCreate(app, .{ .title = "Hello", .width = 320, .height = 200 });

const txn = try siv.txnBegin(window);
const root = siv.windowGetRoot(window);
siv.setVisual(txn, root, .{ .background_token = .window_bg });
const col = bws.column(txn, root, .{});
const save = bws.button(txn, col, "Save", .{ .icon = .file_tick });
siv.on(txn, save, .activate, onSave, null, ctx);
const rough = bws.slider(txn, col, .{ .label = "Roughness", .value = 0.5 });
siv.on(txn, rough, .change, onRoughness, null, ctx);
try siv.txnCommit(txn);
try siv.appRun(app);
```

Widgets follow siv's conventions:

- A builder appends the widget under a parent in your transaction and
  returns its node.
- Buttons report `activate`. Widgets with a value report `change` (the
  event's `value` or `index`) and answer `siv.widgetGetValue` and
  `siv.widgetSetValue`; setting a value from code reports nothing.
- `bws.setTheme(app, bws.Theme.light)` switches every widget, and maps the
  Blender theme onto siv's colour tokens so stock siv nodes match.

## Widgets

| Area | Widgets |
| --- | --- |
| Layout | `column`, `row` (optionally joined, Blender's `align=True`), `box`, `separator`, `areaHeader` |
| Basics | `label`, `button`, `toggle`, `checkbox`, `enumRow`, `progress`, `tooltip` |
| Numbers | `number`, `slider`: drag with pointer lock, arrow clicks, typed values, Shift and Ctrl modifiers |
| Text | `textField`, `searchField` around a siv editor, `hotkey` |
| Menus | `menuBar`, `menuButton` with submenus, `dropdown`, `popover`, `openMenu`, `openPie`, `menuSearch` |
| Panels | `panel` (collapsible, nested), `tabRow`, `sideTabs`, `listBox` with `listItem` and `treeItem` |
| Colour | `colorSwatch`, `colorPicker` (wheel or square; RGB, HSV, hex; alpha), `colorRamp`, `curveMapping`, `normalBall`, `histogram` |
| Nodes | `nodeEditor`: move, select, box select, link, pick up and cut links, input fields, pan, zoom (wheel or touchpad pinch), grid snap, collapse |
| Files | `fileBrowser`: bookmarks, path bar, filter, sizes, file name field |

The demo has one page for each row, and a page showing every icon.

Not ported from `bw`: dragging panels to reorder them, Blender's
multi-value drag across number fields, the eyedropper, and thumbnails in
the file browser.

## Layout of the source

```
src/theme.zig, theme_presets.zig   Blender's Dark and Light themes and metrics
src/draw.zig                       the widget base, state colours and shapes, on a siv canvas
src/widget.zig                     state kept with nodes, hover and press, joined corners
src/input.zig                      number drag, snap, format and parse rules
src/basic.zig, number.zig, text.zig, menu.zig, overlay.zig, panel.zig, extra.zig,
    color.zig, curves.zig, nodes.zig, files.zig, search.zig
assets/icons                       Blender's icons as SVG, named for siv's icon lookup
demo/                              the demo and its screenshot mode
tests/                             headless tests that drive widgets as a user would
```

## Licence

GPL-3.0-or-later; see LICENSE. The widget drawing and input rules are
ported from BUI and Blender (GPL-2.0-or-later), and the icons come from
Blender. The interface font is Inter (SIL Open Font License). siv itself
is MIT.
