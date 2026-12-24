# Entry scripts

[Official page](https://docs.noctalia.dev/noctalia/plugins/development/entries/), with the table of which callback
each kind of entry gets.

## Budget

The host measures CPU time inside the VM, not waiting:

| What | Limit |
| --- | --- |
| Loading the script, with its top level | 100 ms |
| Any callback | 25 ms |
| Memory of one entry | 128 MB |
| Events waiting | 64; updates and other repeatable events are dropped first |

Three timeouts in a row, five in a minute or five errors in a minute **stop the entry until it reloads**. So parse a
large answer once, in the service, and split long work over several ticks.

## Callbacks

- They are **globals**: `update`, `onClick`, `onOpen`… Nothing else is global. The top level runs once, at load.
- **Numbers and booleans from the host arrive as strings**: `onFrameTick(deltaMs)`, the value of a toggle (`"true"`),
  an index, the position over a graph. Use `tonumber(value) or default`.
- `update()` runs every 250 ms in a bar widget and every second in the others, until `noctalia.setUpdateInterval(ms)`.
  An open panel ignores that function and always ticks once a second. A clock uses `setWantsSecondTicks(true)`, which
  ticks on the second.
- `onFrameTick` comes only after `setNeedsFrameTick(true)`, in panels, desktop widgets and layers. The bar has none.
  Frames are merged, so a slow one skips and `deltaMs` grows: move by time, not by frame.
- Give a panel that calls `noctalia.getSetting` an `onConfigChanged()`. Without it the host loads the script again when
  the shell's setting changes, with no `onOpen`, and the open panel stays still. A setting of the plugin itself closes it.
- **A panel's VM outlives the panel.** Its state is still there at the next `onOpen`. Release in `onClose` what only
  an open panel needs. A layer is the opposite: hiding it destroys the VM.
- `onOpen(context)` gets the optional text of `panel-open <id> <context>`. Render there: until the first
  `panel.render`, a panel with `height = "content"` is only its padding.

## Bar widget

- One VM per placed widget and per bar. `barWidget.outputName()` is its monitor, and `barWidget.isVertical()` says to
  draw a column.
- A widget is as tall as the bar and clips to it. Only its length follows the content, so a number that changes needs
  a minimum width or the bar moves with it.
- After the first `barWidget.render`, `setText`, `setGlyph` and the like do nothing.
- `onScroll(axis, steps, startsGesture)`: a negative step is up or left. Add every step to a value, but change an item
  of a list only when `startsGesture` is true, or one flick skips several.

## Launcher

- `launcher.setResults(query, results)` repeats the exact text `onQuery` received, which is how a late answer is
  matched. Show something at once, then call it again when the data arrives.
- `debounce_ms` in the manifest for anything that uses the network.
- A result with a `query`, or `launcher.setQuery` inside `onActivate`, keeps the launcher open and searches again.
  Include the prefix. Any other activation closes it.

## Service

- One instance, no output: address it with `all`. It is the place for the network, files, timers and anything two
  entries share.
- Without `onConfigChanged()`, a change of settings restarts it. With it, the values change in place and memory stays.
  The other entries are rebuilt either way.
- `onEnable()` runs when the user enables the plugin, not at every start. `onExit(signal, reason)` gets `disable`,
  `uninstall`, `reload` or `shutdown`; a command that must outlive the VM is started without a callback.
- `onResume()` after sleep: connections may be dead, the network may still be starting, and a time difference spans
  the whole sleep.

## Sharing between entries

- `noctalia.state.set`, `get` and `watch` copy **plain data** through JSON, inside one plugin. A function does not
  cross. A table with a list part loses its named keys, a list with holes arrives cut or changed, and a number key
  outside a list is dropped, so use `tostring(id)` as a key.
- A watcher runs later, not inside `set`. It does not fire for the value that is already there, so read it once with
  `get` too.
- State is in memory: it survives a reload and a restarted service, and is gone when the plugin stops. Key a cache by
  the settings that produced it, or it serves the data of the old ones.
- The pattern here: the service owns the data and publishes it; entries draw it and send commands back through state.

## Modules and reload

- `require("./lib/x.luau")` is relative to the file that has the call, with the extension. Each entry loads its own
  copy, so a module cannot share memory between entries.
- Saving a script or a loaded module reloads the entry. Saving `plugin.toml` applies on the next configuration reload.
- Several files saved in a row can load half written and log errors that no longer exist.

## Driving it

`noctalia msg plugin <id>:<entry> <target> <event> [payload]` calls `onIpc(event, payload)`. The target is `all`,
`focused` or a connector; an entry without an output answers only to `all`. Give a panel an event for each screen,
since that is faster and steadier in tests than clicking to it.
