# Tokens: looking like the shell

A plugin looks native when it changes with the shell's settings. For every size, color and shape, take the first of
these that can do it:

1. **A control of the shell** (`ui.button`, `ui.select`, `ui.toggle`, `ui.separator`…) instead of a row drawn to look
   like one.
2. **The prop left out**, when the shell's default is what you want.
3. **A named token**: `fill = "surface_container"`, `controlSize = "md"`, `variant = "outline"`.
4. **A size worked out from the shell's own**, in one shared file (`grafana/ui/style.luau`), for what has none of these.

Never write a number, a hex color or a copy of a default in a style prop. `check_limits.py` rejects them.

Everything here was read at commit `4990542c2812` of the shell. The `ui.*` tree is applied in
`src/scripting/ui/ui_tree_reconciler.cpp` (`knownProps`, `parse…` and `applyProps`), the sizes are in `lib/ui/style.h`
and the colors in `lib/ui/palette.cpp`. Read them again when `plugin_api` goes up.

## Named tokens

| Prop | Tokens |
| --- | --- |
| `fill`, `color`, `border`, `track`, `markerColor`, `fillColor`, `color2` | A role, with alpha as `primary/0.6`, which follows the theme live. Roles: `primary`, `secondary`, `tertiary` and `error`, each with `on_…`, `…_container` and `on_…_container`; `surface`, `on_surface`, `on_surface_variant`; `surface_container` with `_low`, `_high` and `_highest`; `outline_variant`, `shadow`, `scrim`, `hover`, `on_hover` |
| `fontWeight` | `thin`, `light`, `normal`, `medium`, `semibold`, `bold`, `heavy` |
| `variant` of a button | `default`, `primary`, `secondary`, `destructive`, `outline`, `ghost`; `selected = true` is the shell's look for the one chosen |
| `controlSize` of a button, input, select or slider | `sm`, `md`, `lg` (32, 38, 44) |
| `align`, `justify`, `textAlign`, `contentAlign` | `start`, `center`, `end`; `align` has `stretch` and `justify` has `space_between` |

`src/theme/tokens.h` lists more colors, for templates of other apps. A plugin only has the roles above.

## What a prop left out means

| Prop | Default |
| --- | --- |
| `fontSize` of a label, button, input | Body, 14. A select and `ui.segmented` always have it |
| `size` of a glyph | 16; inside a button, 14 |
| `color` of a label or glyph | `on_surface`; in the bar, the color set for the widget |
| `fontWeight` | `normal`; in the bar, the weight set for the widget |
| `borderWidth` with a `border` | 1 |
| `radius` of `ui.progress` and of `ui.scroll` | `sm` and `md`, under the corner scale |
| `radius` of a row, column, box, image | 0 |
| `gap`, `padding` | 0. **They have no token**, so take them from the shared file |
| `thickness`, `color` of `ui.separator` | 1, `outline_variant` |
| `controlSize` | 38 for a control with text and 32 for a button with only an icon, **without the UI scale**. Always give one |

## What the shell scales for you

| Setting | Applied by the host | Left to the plugin |
| --- | --- | --- |
| `accessibility.ui_scale` | Every size in a panel or desktop widget. **Never multiply by it** | `noctalia.outputs()` is in pixels of the screen: divide by it to know what fits |
| `accessibility.font_scale` | Every text | Fixed heights and widths that hold text |
| `shell.corner_radius_scale`, 0 to 2 | Its controls, a default radius, and the `radius` of `ui.dropZone` | **The `radius` of a row, column, box, image, scroll or progress.** On a drop zone it would count twice |
| `shell.card_borders`, `shell.input_borders` | Its cards and inputs | The outline of yours |
| `shell.panel.transparency_mode` | The panel and its cards | How see-through your cards are |
| `shell.panel.border_color`, `border_width` | The panel | An outline that should match it |
| `shell.animation.enabled`, `speed` | Its motion | Yours |

Read them with `noctalia.getSetting`. When one that a script has read changes, its `onConfigChanged()` runs, or the script
loads again if it has none. The bar has its own `scale` and `font_scale`, which the host applies too.

`gap`, `padding`, `radius` and font sizes are numbers, and no function returns the shell's: `ui_prelude.h` only builds
tables, and nothing in `luau_host.cpp` or `plugin_bindings.cpp` reads `Style::`. They are constants in `style.h`, so no
setting changes them and a copy goes stale only with a new version of the shell. `grafana/lib/tokens.luau` is that copy.

## The shared file

Call `style.follow(textScale)` before the first draw and whenever the settings may have changed, then:

- `style.SPACE`, `style.TYPE`, `style.GLYPH`: the sizes. `style.TYPE.body` is nil at the normal text scale, so the prop
  is left out.
- `style.radius(style.RADIUS.xl)`: a corner under the corner scale. `xl` is a card or the panel, `lg` a block inside
  it, `md` a control, `sm` a small mark.
- `style.round(height)`: a circle or a pill that turns square with everything else.
- `style.text(height)`: room for text, under the font scale.
- `style.cardFill()`, `style.hasCardBorders()`: the background and the outline of the shell's cards.
- `style.fromScreen(pixels)`: pixels of an output in the units you draw in.
- `style.stamp()`: part of the key of any drawing you keep, since these settings change how it looks.

Name what you derive: `local BANNER = style.CONTROL.md + 2 * style.SPACE.sm`. Numbers that are not style stay as named
constants, such as how much of the width a donut takes or how close the pointer must be to an edge. Hex colors are for
the colors of data, in `grafana/ui/palette.luau`.

## Where the shell's own control does not fit

- `ui.segmented` has no gap and no prop for one: its constructor sets 0 and draws a line between the parts. For choices
  that stand apart, use buttons with `selected` (`kit.choice` in `grafana/ui/kit.luau`).
- `ui.input` rounds its frame in proportion to its height, so a tall one looks like a pill. `kit.editor` hides the frame
  and draws one.

## In the plugin's settings

A size the user may change follows the shell until they do. Give it a default that means so, like `-1` in `card_radius`,
and say it in the description (`grafana/lib/look.luau`). A radius they choose still goes under the corner scale.

## Check

Look at a screen at corner scales 0, 1 and 2, at `ui_scale = 1.5` and at `font_scale = 1.5`, in light and dark. No block
stays round at 0, and nothing is cut or overlaps at 1.5. `grafana/tests/style_test.luau` checks that nothing is scaled
twice.
