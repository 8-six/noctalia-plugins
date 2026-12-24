# Sizes that follow the shell

A plugin looks native when it changes with the shell's settings. **Never write a radius, gap, padding, font size,
border width, icon size or animation time as a number.** Take a token, or work the size out from one.
`check_limits.py` rejects a number in those props.

## What the host gives

- **Colors** are the only tokens a prop takes by name (`src/theme/tokens.h` lists them): `fill = "surface_container"`.
- **Sizes are plain numbers.** `src/scripting/ui/ui_tree_reconciler.cpp` reads `radius`, `gap`, `padding`, `fontSize` and
  the like as logical pixels and multiplies them by the UI scale. No function returns the shell's own sizes, which are
  constants in `lib/ui/style.h`. `grafana/lib/tokens.luau` copies them, and is the one file with raw numbers. Compare it
  with `style.h` when `plugin_api` goes up.
- `controlSize` (`sm`, `md`, `lg`) takes the shell's control heights: 32, 38 and 44.
- The shell's own controls (buttons, inputs, selects, toggles) follow every setting by themselves. Prefer one to a row
  drawn to look like it.

## What each setting changes

| Setting, with `noctalia.getSetting` | Applied by the host | Left to the plugin |
| --- | --- | --- |
| `shell.corner_radius_scale` (0 to 2) | its own controls | **every `radius` you pass** |
| `accessibility.ui_scale` | everything a panel or desktop widget draws | `noctalia.outputs()` is in screen pixels: divide by it to know what fits |
| `accessibility.font_scale` | all text | fixed heights and widths that hold text |
| `shell.card_borders` | its own cards | the outline of yours |
| `shell.button_borders`, `shell.input_borders` | buttons and inputs | nothing |
| `shell.panel.border_color`, `border_width`, `borders` | the panel | an outline that should match it |
| `shell.animation.enabled`, `speed` | its own motion | yours |

The bar has scales of its own, `bar.<name>.scale` and `font_scale`, which the host applies to what a widget draws.

## In this repository

`grafana/ui/style.luau` is the model. Call `style.follow(textScale)` before the first draw and whenever the settings may
have changed, then:

- `style.SPACE`, `style.TYPE`, `style.GLYPH`, `style.CONTROL`, `style.BORDER` are the tokens.
- `style.radius(style.RADIUS.xl)` puts a corner under the corner scale. `xl` is a card or the panel, `lg` a block inside
  it, `md` a control, `sm` a bar or a small mark.
- `style.round(height)` is a circle or a pill that turns square with everything else.
- `style.text(height)` is room for text, under the font scale.
- `style.fromScreen(pixels)` turns pixels of an output into the units you draw in.
- `style.stamp()` goes in the key of any drawing you keep, since these settings change what it looks like.

Derive with a name that says what it is: `local BANNER = style.CONTROL.md + 2 * style.SPACE.sm`. Numbers that are not
style stay as named constants: how much of the width a donut takes, how many ticks an axis has, how close a pointer must
be to an edge.

## In the plugin's settings

A size the user may change follows the shell until they do. Give it a default that means so, like `-1` in `card_radius`,
and say it in the description (`grafana/lib/look.luau`). A radius they choose still goes under the corner scale.

## Check

Look at a screen at corner scales 0, 1 and 2, at `ui_scale = 1.5` and at `font_scale = 1.5`. Nothing round may be left at
0, and nothing may be cut or overlap at 1.5.
