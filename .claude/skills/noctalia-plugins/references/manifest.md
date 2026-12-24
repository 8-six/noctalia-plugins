# Manifest

[Official page](https://docs.noctalia.dev/noctalia/plugins/development/manifest/). `just nox lint /plugins/<name>`
reads a manifest with the shell's own parser and is the final word. It also finds a script that reads a setting nobody
declared.

## Identity

- `id` is `8-six/<directory>`. An entry is addressed `<id>:<entry-id>`, in the bar's configuration and over IPC.
  Changing either breaks the user's configuration.
- `version` is exactly `MAJOR.MINOR.PATCH`, with no suffix.
- `plugin_api` is the oldest API level the code needs. Levels are cumulative, and raising it takes the plugin from
  everyone on an older Noctalia. `noctalia.d.luau` marks each member with its level. Level 63 is Noctalia 5.8.
- `dependencies` names the programs a user must install. It informs and does not block, so check with
  `noctalia.commandExists` too.

## Entries

| Table | What it is |
| --- | --- |
| `[[widget]]` | On a bar; one instance per place it is put |
| `[[panel]]` | A window opened by id; draws with `panel.render` |
| `[[desktop_widget]]` | A tile the user places, sizes and rotates |
| `[[launcher_provider]]` | Results behind a `prefix`, written without the `/` |
| `[[shortcut]]` | A tile in the control center |
| `[[service]]` | No screen; one instance for the whole shell |
| `[[layer]]` | A surface of its own, shown and hidden by id, one instance per output |

- **`[widget.actions]`** sets what a gesture does by default, and the user can change it. A bound gesture never
  reaches the script. Middle click is bound to the widget's settings by default: write `middle = "none"` to receive
  `onMiddleClick`.
- `hover_highlight = false` on a widget that draws its own hover. It goes before any `[widget.*]` table, or TOML reads
  it as part of that table.

## Panel

- **The size comes only from here.** A script cannot change it. `height = "content"` follows the tree up to
  `max_height`, which is then required. To let a setting limit the height, declare a large `max_height` and let the
  script draw less.
- The surface keeps room for `max_height` while it is open, clamped to the output. The panel has 14 px of padding on
  each side, so a tree 820 wide needs `width = 848`, or the script draws 792.
- `width` or `height = "fill"` needs `placement = "floating"`.
- `persistent = true` keeps it open beside other panels. It needs `dismiss_on_outside_click = false`, and rejects
  `height = "content"`, `keyboard_focus = "exclusive"` and an attached placement. `ui.select` does not open there.
- `keyboard_focus = "none"` never takes the keyboard, and also needs `dismiss_on_outside_click = false`.
- `capture_keys = ["ctrl+r"]` sends those chords to `onKey`. A focused `ui.input` gets printable keys first, and
  Escape always closes the panel.
- The host adds placement, position, layer and "open near click" to the settings by itself. Declare only their
  defaults.

## Settings

- `[[setting]]` at the root is one value for the whole plugin, seen by every entry. `[[widget.setting]]` belongs to
  one placed widget and wins over the root one with the same key. `[[panel.setting]]` belongs to the panel. A layer
  has none of its own.
- Types: `string`, `string_list`, `string_map`, `bool`, `int`, `double`, `select`, `file`, `folder`, `glyph`, `color`.
  An unknown type loads as a string.
- `default` matches the type and lies inside `min` and `max`. `select` takes `options` of `{ value, label_key }`.
- `label_key`, `description_key` and option labels are translation keys; literal text is rejected.
- `visible_when = { key = "other", values = ["true"] }` hides a control that has no effect. `advanced = true` puts it
  behind the toggle.
- `secret = true` keeps a value out of an exported configuration. The value is still plain text in the user's file, so
  prefer the keyring (see [`runtime.md`](runtime.md)).
- **A plugin reads settings and cannot write them.** What the user changes inside the plugin goes to a file in
  `noctalia.pluginDataDir()`. `noctalia.openSettings()` opens the plugin's page.

## Catalog and store

- CI writes `catalog.toml` on every push to `main`, from the manifests and the history of each `plugin.toml`. Its
  `[[plugin.release]]` rows give an older Noctalia the last version it can run, so a change of `plugin_api` needs no
  more work.
- The store shows the plugin's `README.md`. An image must be inside the plugin's directory and be PNG, JPEG, WebP or
  GIF; it shows at its own size, at most 480 px tall. An address on the web shows only its alt text.
- When two sources have the same id, the user's data directory wins, then the source added last. Look there when an
  edit seems to have no effect.
