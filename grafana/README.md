# Grafana

Shows panels imported from Grafana, and queries you write, in a Noctalia panel, in the bar, on the desktop and in the
launcher.

![The large panel](docs/expanded.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/grafana` |
| Entries | Bar widget: `stat`; desktop widget: `desktop`; launcher provider: `cards`; panels: `dashboard`, `compact`, `expanded`; service: `service` |
| Launcher Prefix | `/gf` |

## Requirements

- Noctalia 5.8 or newer.
- `secret-tool` (package `libsecret`) and `sh` to keep passwords in the system keyring. Without `secret-tool`, a password
  goes to a file only you can read.
- `xdg-open` to open a panel in the browser.

## Usage

Add the bar widget `stat` in **Settings → Bar**. A click opens the panel at its card, a right click opens the card in full and
a middle click refreshes it. The panel also opens with:

```sh
noctalia msg panel-toggle 8-six/grafana:dashboard
noctalia msg panel-toggle 8-six/grafana:compact
noctalia msg panel-toggle 8-six/grafana:expanded
```

`compact` shows the values in a narrow column, and what needs more room opens the dashboard. `expanded` is the same dashboard in a large window in the middle of the screen.

1. **Connect.** The first time, the panel asks for the address of your Grafana and how to sign in, and tests it.
2. **Add cards** with **+**:
   - **From Grafana**: paste the link of a panel or dashboard, or search for one. The card keeps the queries, variables,
     units, thresholds and transformations of the panel.
   - **Write a query**: choose a data source, write SQL, PromQL or another language, run it and choose how to draw it:
     lines, columns, stat, gauge, bars, donut or table.
3. **Arrange** with the button in the header. On a grid of 12 columns, drag a card to move it, or its lower right corner to
   change its size: the others make room, and the panel grows with them until it is as tall as the screen allows. Point at
   a card for its gear and its trash, which show in the middle of it. After a removal, **Undo** appears in the header. The
   arrow puts back the usual layout. The compact panel has no grid. Until you arrange them, the right and the lower edge of
   a card change its size too.
4. **Set up the panel** with the gear: the number of columns, the large panel, the connections and the settings below.

The panel is as tall as its cards, and `panel_height` sets what happens at the limit of `panel_max_height`.

![Arranging the cards, the gear and the trash of a card, and dragging over a chart to zoom](docs/arrange.webp)

### Charts

| Do this | To |
| --- | --- |
| Point at a chart | See its values. The other time charts mark the same moment |
| Click a chart | Keep the values on screen, and compare other moments with them. Click again to let go |
| Drag over the times under a chart | Open that range. **Previous range** goes back |
| Click a name in the legend | See that series alone, on its own scale. Click again to see all |
| Point at a name beside a donut | See its share. Click to keep it |
| Click the title of a column in a table | Sort by it: descending, ascending, and back |
| Click a card | Open the card in full |

With the keyboard, Ctrl and an arrow go from card to card, Ctrl+I opens one and Alt+Left goes back. Ctrl+E shows the grid,
where Ctrl+K edits the card and Delete removes it.

A card shows a grip and a button to refresh it under the pointer. The gear on the grid opens its editor, which also
duplicates and deletes it, and the card in full copies its value and opens it in Grafana.

![Pointing at a chart, comparing with a moment kept on screen, and one series alone](docs/panel.webp)

### Queries and imported cards

![Editing a card, a card in full, and writing a query](docs/edit.webp)

In SQL, name the time column `time` to draw lines. For columns, bars and donuts, the first text column names each value
and every number column is a series. Grafana macros such as `$__timeFilter(column)` work.

An imported card can follow its panel in Grafana, ask before it changes, or stay as it is. What you edit in the card always
wins. **Write my own query** in the editor separates the card from the panel.

In the launcher, `/gf latency` finds cards and shows their current values, and activating one opens the panel there.
`/gf https://…` imports a link.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `layout` | `select` | `summary` | `summary` puts the cards of a single value in a row of tiles, `grid` keeps your order, `compact` opens the narrow panel. |
| `meter` | `select` | `blocks` | `blocks`, `bars` or `ticks`, also in the `blocks` display of the widget. |
| `chart` | `select` | `line` | `line` or `columns`, for a single series. |
| `colors` | `select` | `resources` | `resources` for one per value, `single` or `neutral`, which also replace the colors fixed in Grafana. |
| `min_refresh_seconds` | `int` | `10` | No card refreshes more often than this, in seconds. |
| `cache_max_mb` | `int` | `32` | Limit for the responses kept in memory and on disk, in MB. |
| `sync_check_hours` | `int` | `6` | How often imported cards check their panel in Grafana, in hours. |

By default the plugin follows the corner scale, UI scale, font scale, card borders, panel transparency and animation
speed of the shell, also while the panel is open. When you change a setting of the plugin itself, Noctalia closes the
panel: open it again to see the change. A card can choose its own line style, fill, legend, shares and gauge under
**Edit**.

![The same cards with other meters, graphs and colors, and in the compact panel](docs/looks.webp)

Colors come from the Noctalia theme, light or dark, and the texts follow its language (English and Portuguese):

![The dashboard and the compact panel in a light theme, in Portuguese](docs/light.webp)

Cards:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `card_outline` | `bool` | `true` | Gives each card the same outline as the panel. Off when `shell.card_borders` is. |
| `card_outline_width` | `int` | `0` | In pixels. 0 follows the panel. From 0 to 6. |
| `card_outline_color` | `color` | `outline_variant` | The default follows the panel. |
| `card_background` | `select` | `filled` | `filled`, `soft`, `clear`. How much the cards stand out from the panel. |
| `card_radius` | `int` | `-1` | In pixels, under the corner scale of the shell. -1 follows the cards of the shell. Up to 40. |
| `card_gap` | `int` | `-1` | In pixels. -1 is 10 at the scale of the shell. Up to 40. |
| `card_padding` | `int` | `-1` | In pixels. -1 follows the cards of the shell. From 4 to 32. |
| `show_card_age` | `bool` | `false` | Old data is always marked. |
| `card_open` | `select` | `single` | `single`, `double`, `none`. What opens a card in full. The compact panel always opens with one click. |
| `shortcuts` | `bool` | `true` | The keys that go from card to card. |
| `card_actions` | `select` | `hover` | `hover`, `always`. When the grip and the refresh button of a card show. |
| `text_scale` | `double` | `1.0` | 1 is the normal size. From 0.85 to 1.2. |
| `animations` | `bool` | `true` | Also follows the animation setting of the shell. |

Panel:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `panel_height` | `select` | `fit` | `fit`, `content`, `fixed`. Fit grows with the cards and shrinks them at the height limit, and scrolls once they would be too small to read. Content keeps their size and scrolls past the limit. |
| `panel_max_height` | `int` | `800` | In pixels. Past it, the panel scrolls. From 400 to 4000. |
| `row_height` | `int` | `184` | Height of the content of a medium card, in pixels. Low and tall cards follow it. From 90 to 600. |
| `fill_rows` | `bool` | `true` | The last card of a row takes the room that is left. A card alone keeps its width. |

Charts:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `palette` | `select` | `theme` | `theme`, `cool`, `warm`, `mono`. For cards that use the colors of the theme, with `colors` as `resources`. |
| `line_style` | `select` | `smooth` | `smooth`, `linear`, `step`. How the samples are joined. |
| `line_width` | `int` | `2` | In pixels. From 1 to 5. |
| `line_fill` | `select` | `single` | `none`, `single`, `all`. Many filled series can hide each other. |
| `fill_opacity` | `double` | `0.16` | From 0 to 0.8. |
| `show_grid` | `bool` | `true` | Lines at the values of the axis. |
| `show_axis` | `bool` | `true` | Values and times around the chart. A range is dragged over the times. |
| `show_thresholds` | `bool` | `true` | The limits set in Grafana, on charts, gauges and bars. |
| `show_points` | `bool` | `false` | Marks each sample when they are far enough apart. |
| `legend` | `select` | `bottom` | `top`, `bottom`, `hidden`. On one line if it fits. A chart with one series shows its value instead. |
| `legend_rows` | `int` | `2` | At most. The chart always keeps its share of the card. From 1 to 6. |
| `legend_value` | `select` | `last` | `last`, `min`, `max`, `none`. Left out when that lets more series show. |
| `tooltip` | `select` | `all` | `all`, `single`, `none`. What shows when you point at a chart. |
| `shared_crosshair` | `bool` | `true` | The other time charts mark the same moment. |
| `chart_click` | `select` | `open` | `open`, `inspect`. With `inspect`, a click pins the values of a moment. Pinning keeps the values on screen and compares other moments with them. With `open`, a chart does the same as the rest of its card. |
| `column_radius` | `int` | `-1` | In pixels, under the corner scale of the shell. -1 follows the shell. Up to 12. |
| `show_column_values` | `bool` | `true` | Written above columns wide enough for them. |
| `pie_style` | `select` | `donut` | `donut`, `bar`. How a pie chart is drawn. |
| `gauge_style` | `select` | `level` | `level`, `arc`, `ring`. A level uses `meter`. An arc shows the ends of its scale. |
| `show_sparkline` | `bool` | `true` | A small line of the period under single values. |
| `show_change` | `bool` | `true` | The percentage beside single values. |

Bar widget:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `card`, `card2` | `string` | empty | Id (`c-…`) or title of the card. An empty `card` is the first one; `card2` adds a second value. |
| `series`, `series2` | `int` | `1` | Which series of the card to show. |
| `display` | `select` | `blocks` | `blocks`, `gauge` (tubes), `underline`, `graph` (a sparkline) or `text`. |
| `show_glyph`, `glyph` | `bool`, `glyph` | `true`, `chart-line` | The icon before the values. |
| `label` | `string` | empty | Short text before the value, on horizontal bars. |
| `show_unit` | `bool` | `true` | The unit after the value. |
| `threshold_colors` | `bool` | `true` | Colors the value by the thresholds in Grafana. |
| `min_width` | `int` | `0` | Minimum width of the value, so that the bar does not move when it changes. |

Desktop widget:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `card` | `string` | empty | Id or title of the card. |
| `width`, `height` | `int` | `360`, `140` | Width of the widget and height of the chart, in pixels. |
| `show_title` | `bool` | `true` | Card title and age of the data, above the chart. |

## IPC

```sh
noctalia msg plugin 8-six/grafana:service all refresh [card]     # one card, or all
noctalia msg plugin 8-six/grafana:service all sync               # check the panels in Grafana now
noctalia msg plugin 8-six/grafana:service all import <link>
noctalia msg plugin 8-six/grafana:service all status             # writes the state of each card to the log
noctalia msg plugin 8-six/grafana:service all reload             # reads config.json again

# With the panel open. The same works on 8-six/grafana:expanded.
noctalia msg plugin 8-six/grafana:dashboard all view grid|options|connections|add|add:query
noctalia msg plugin 8-six/grafana:dashboard all detail|edit|focus <card>
```

## Notes

- **Network:** only the service talks to Grafana, and only to the addresses you add. It reads: it never changes anything
  there. A card is fetched only while something shows it. After a network failure it waits longer each time, and a refused
  password stops the requests until you fix it, so that your account is not locked.
- **Files:** connections and cards are in `config.json` in the plugin's data folder, with the cache of responses. Passwords
  are never in it, in the log or in a command line.
- **Coming from `8-six/noctalia-grafana`:** the first start copies your connections, cards and password files. Add the
  widgets again, because their ids changed, and disable the old plugin.
- Messages in the log start with `[grafana]`.
