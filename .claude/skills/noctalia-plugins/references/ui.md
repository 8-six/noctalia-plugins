# Drawing with ui.*

[Official page](https://docs.noctalia.dev/noctalia/plugins/development/declarative-ui/). Props and types are in
`noctalia.d.luau`. The examples are `grafana/ui/` and `grafana/panel/`.

A script describes a whole tree and hands it to `render`. The host compares it with the last one and changes the
controls that are already there. It matches children by **type and `key`**.

## Identity

- Every child of a list, and every child that comes and goes, has a `key` unique among its siblings. Without one, the
  control of a removed row is reused for the next, with its text, focus and handlers.
- A click on a node that the current tree no longer has does nothing.
- **What a later render leaves out is not always reset.** Containers, boxes, labels, progress and rings go back to
  their defaults. Buttons, toggles, sliders, selects and graphs keep the old value of what you omit, handlers
  included, and so do `opacity`, `visible`, `flexGrow`, `enabled`, `translateX/Y`, `scale` and `rotation` on every
  control. Pass those on every render, or change the `key`.

## Layout

- `ui.row` and `ui.column` stretch their children across. Use `align = "center"` in a row of texts and icons.
- **Nothing shrinks.** `flexGrow` only shares the room that is left, and content that is too wide overflows. Work out
  widths from the size you know, and set `maxWidth` and `maxLines = 1` on labels that can be long.
- **`ui.label` ignores `width` inside a row, and `ui.scroll` ignores it everywhere.** Put them in a `ui.row` or
  `ui.column` of that width, as `grafana/ui/cell.luau` does. Columns of a table only line up this way.
- A script cannot measure text. An estimate per letter is good for reserving room, never for alignment.
- `ui.button`, `ui.select`, `ui.segmented` and `ui.input` are 32, 38 or 44 px high (`controlSize` of `sm`, `md`,
  `lg`). The parts of `ui.segmented` are as wide as their text, and always touch. For separate buttons use
  `kit.choice` or `kit.choices` of `grafana/ui/kit.luau`.
- The icon and the text of a `ui.button` are 4 px apart, and no prop changes that. `kit.besideGlyph` makes it 8.
- There is no stacking container. A child drawn later covers an earlier one, so layers are siblings of a row, each
  moved back over the first with `translateX` (`grafana/ui/stack.luau`). The pointer follows the painted place.
- `clip = true` on a container cuts what sticks out, for the eye and for the pointer.
- `opacity` fades a container with its children. For a see-through background, use a color with alpha in `fill`.

## Controls

- Callbacks are functions or the name of a global, and **receive strings**. Give the function the row it belongs to by
  closure.
- `ui.toggle`, `ui.slider`, `ui.select` and `ui.segmented` show the value you pass on each render. `ui.input` takes
  `value` once, when it is created, and then owns the text: read it in `onChange`, and change the `key` to replace it.
- `ui.select` without `selectedIndex` looks as if the first option were chosen. Store a default, or show a
  `placeholder`.
- `focus` and `selectAll` also act once, at creation.
- `ui.slider` **ignores `width`** and stays 180 wide: give it `flexGrow = 1` in a row of the width you want. It calls
  `onChange` for a `value` the script changes too, and for the wheel, which it then keeps from the page.
- **The top node under the pointer gets it, even one that does nothing with it**, and only its ancestors hear it after
  that. A transparent row laid over a card leaves the card deaf (`grafana/ui/stack.luau`).
- A panel with `height = "content"` cuts what goes past its padding, a scroll bar included. `ui.scroll` keeps 4 px at the
  sides and 8 above and below its content, and 11 more on the right while the bar shows.
- `ui.slider` follows the pointer past its ends while pressed, reports `onChange` at once on press and `onDragEnd` on
  release. The wheel over it changes the value, and `height` has no effect. A transparent one under a clip is how
  Grafana's cards are resized (`grafana/panel/resize.luau`).
- Hover goes to the innermost control that listens, so entering a button makes its card report a leave. Every enter
  gets its leave, except for a graph that disappears with a closure as handler: use a named one there.
- `onClick` on a container or image makes it one target, reachable with Tab.
- `ui.input`, `ui.select` and `ui.scroll` do not exist in the bar, which never has the keyboard.
- `ui.image` takes a local path. Get a remote one with `noctalia.download` first.
- `panel.openContextMenu` works only when called directly from a button's `onRightClick`.

## Graph and ring

- `ui.graph` draws values from 0 to 1 as a smooth curve and needs four or more. It treats the first samples as the
  lead-in and keeps 6 to 18% of its height as margin, so axes and markers drawn beside it must use the same numbers
  (`grafana/ui/plot.luau`). A straight or stepped line is the same graph with more samples.
- With `onPointerMove` it reports where the pointer is, from `"0.0000"` to `"1.0000"`, and **gets no clicks**: they go
  to the closest container with `onClick`.
- `ui.ring` always has round ends and is a full circle from 1 up. Slices are rings turned with `rotation`, each
  starting under the one before.

## Drag and drop

- `ui.dragSource` has a `dragType` and a `payload`; `ui.dropZone` has `accepts`, `value` and `onDrop(payload, value)`.
  The host does the dragging and calls once, after a valid drop. You change the data and render.
- For a list, put a thin zone with `expandOnDrag = true` and `hitSlop` between rows and one after the last.
- There is no scrolling during a drag and no keyboard version. Offer the same move in a menu.
- `payload` is up to 16 KiB; the other strings, 256 bytes.

## Motion

- `translateX/Y`, `scale`, `rotation` and `opacity` only paint. Animating a size lays out the tree on every frame.
- Ask for frames while something moves, and call `setNeedsFrameTick(false)` when it stops. A panel at rest draws
  nothing.
- Pass an animated prop on every render, since it keeps its last value.
- Follow `noctalia.getSetting("shell.animation")`, and make the end state right without any frame.

## Color and text

- Use roles (`primary`, `on_surface`, `surface_container`, `outline_variant`, `error`), with alpha as `primary/0.6`,
  so the user's theme applies in light and dark. A hex color is for data that needs a fixed one, in a pair for light
  and dark. `noctalia.getColor(role)` gives the hex when you must compute.
- `surface_variant` and `outline` are retired names.
- Which props take a token, what one left out means and what the shell scales: [`tokens.md`](tokens.md).
- An icon-only button has a `tooltip`. Tooltips do not show on the desktop.
