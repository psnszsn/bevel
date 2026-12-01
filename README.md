# bevel: Blender-style widgets for siv

Blender's interface widgets (its look, metrics, themes and input rules) as
a library for [siv](https://github.com/rockorager/siv), a retained-mode
Wayland toolkit. Ported from [BUI](https://github.com/ppmpreetham/BUI),
itself a port of Blender's `editors/interface`; each file names the
sources it follows.

<img src="docs/object.png" width="520" alt="The demo's Object page in Blender's Dark theme: a data-block selector, Transform, Visibility and Viewport Display panels with vector fields, property rows with keyframe dots, icon toggles and checkboxes">

## Build and run

Needs Zig 0.18.0-dev.1186+9dd2c8c88 and the development files for Wayland, xkbcommon,
Fontconfig and Vulkan; the flake provides them.

```sh
nix develop -c zig build run     # the demo, on Wayland
nix develop -c zig build test    # unit tests and headless widget tests
nix develop -c ./zig-out/bin/bevel-demo --screenshot shots   # PNGs, no display needed
```

The first build compiles siv and its dependencies and takes a few minutes.

## Using it

`zig fetch --save` both siv and `git+https://github.com/psnszsn/bevel`,
then in `build.zig` give bevel your siv, import it and find Blender's
icons:

```zig
const siv = b.dependency("siv", .{ .target = target, .optimize = optimize });
const bevel = b.dependency("bevel", .{ .target = target, .optimize = optimize });
bevel.module("bevel").addImport("siv", siv.module("siv"));
exe.root_module.addImport("siv", siv.module("siv"));
exe.root_module.addImport("bevel", bevel.module("bevel"));
// Where the icons are while you build and run with zig build:
const options = b.addOptions();
options.addOptionPathDirectory("icon_dir", bevel.namedLazyPath("icons"));
exe.root_module.addImport("build_options", options.createModule());
// Or install them beside the program, in share/bevel/icons:
b.installDirectory(.{ .source_dir = bevel.namedLazyPath("icons"), .install_dir = .prefix, .install_subdir = "share/bevel/icons" });
```

```zig
const siv = @import("siv");
const bevel = @import("bevel");

const app = try siv.appCreate(null);
try bevel.init(app, .{ .icon_dir = @import("build_options").icon_dir });
const window = try siv.windowCreate(app, .{ .title = "Hello", .width = 320, .height = 200 });

const txn = try siv.txnBegin(window);
const root = siv.windowGetRoot(window);
siv.setVisual(txn, root, .{ .background_token = .window_bg });
const col = bevel.column(txn, root, .{});
const save = bevel.button(txn, col, .{ .label = "Save", .icon = .file_tick });
siv.on(txn, save, .activate, onSave, null, ctx);
const rough = bevel.slider(txn, col, .{ .label = "Roughness", .value = 0.5 });
siv.on(txn, rough, .change, onRoughness, null, ctx);
try siv.txnCommit(txn);
try siv.appRun(app);
```

Widgets follow siv's conventions:

- A builder takes the transaction, the parent and one options struct
  (`.label`, `.icon`, `.disabled` and the widget's own), appends the
  widget and returns its node.
- Buttons report `activate`. Widgets with a value report `change` (the
  event's `value` or `index`) and answer `siv.widgetGetValue` and
  `siv.widgetSetValue`; setting a value from code reports nothing.
- `siv.widgetSetLabel`, `siv.widgetSetIcon` (Blender's icon names, such
  as `"add"`) and `siv.widgetSetDisabled` change a widget after it is
  built. `siv.widgetGetPart` reaches inside one: a panel's, list's or tree
  row's `.content` to add to, an enum row's `.item` and a tab row's
  `.tab` at an index, and with pages its `.panel`; a panel's `.start` is
  its header, for a checkbox there.
- `bevel.setWeight` sets a widget's share of a row (0: its own width, for
  icon buttons beside a field), and `bevel.split` makes Blender's
  property row: a right-aligned label, then the value.
- `bevel.setTheme(app, bevel.Theme.light)` switches every widget, and maps the
  Blender theme onto siv's colour tokens so stock siv nodes match.

## Widgets

| Area | Widgets |
| --- | --- |
| Layout | `column`, `row` (optionally joined, Blender's `align=True`), `split`, `grid`, `box`, `separator`, `areaHeader` |
| Basics | `label`, `button`, `toggle` (icon on and off, flat), `checkbox`, `enumRow` (icons), `decorator`, `progress`, `tooltip` |
| Numbers | `number`, `slider`, `vectorField`: drag with pointer lock, arrow clicks, typed values, Shift and Ctrl modifiers |
| Text | `textField`, `searchField` around a siv editor, `pathField`, `hotkey` |
| Menus | `menuBar`, `menuButton` with submenus, `dropdown` (icons), `popover`, `openMenu`, `openPie`, `menuSearch` |
| Panels | `panel` (collapsible, nested, header widgets), `tabRow` (with pages), `sideTabs`, `listBox` with `listItem` and `treeItem` (toggle columns), `gridView`, `idSelector` |
| Colour | `colorSwatch`, `colorPicker` (wheel or square; RGB, HSV, hex; alpha), `colorRamp`, `curveMapping`, `normalBall`, `histogram` |
| Nodes | `nodeEditor`: move, select, box select, link, pick up and cut links, input fields, pan, zoom (wheel or touchpad pinch), grid snap, collapse |
| Files | `fileBrowser`: bookmarks, path bar, filter, sizes, file name field |

The demo is [BUI](https://github.com/ppmpreetham/BUI)'s component demo (`examples/components_demo.py`): every
component on pages laid out like Blender's properties editor (Object,
Modifiers, Material, Outliner, Preferences, a node editor), then a file
browser and every icon. Q opens a pie menu.

Not supported yet: dragging panels to reorder them, Blender's multi-value
drag across number fields, the eyedropper, and thumbnails in the file
browser.

## Layout of the source

```
src/theme.zig, theme_presets.zig   Blender's Dark and Light themes and metrics
src/templates.zig                  vector fields, path fields and the ID selector, from widgets
src/gridview.zig                   preview tiles
src/face.zig                       a widget built from siv nodes: its base, text, icons, glyphs
src/draw.zig                       state colours, and the shapes drawn on canvases and glyphs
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
