# Grafana

Shows panels imported from Grafana, queries you write and the alerts that are firing, in a Noctalia panel, in the bar, on
the desktop and in the launcher. It only reads: nothing in Grafana changes.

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
a middle click refreshes it. It blinks until its first value is here. The panel also opens with:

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

### Alerts

The rules of Grafana that are firing show above the cards, and the card of the same Grafana panel gets the color and the age
of its alert. The bell in the header, **See all** and the gear open the page of alerts: what is firing, pending and normal,
and the summary, rule, labels and card of the one you choose. The bar widget changes its icon for a bell with the count.

A notification says when an alert starts and when it ends, and a click on it opens the alert. The ones that were already
firing when the shell started are quiet, and more than two at once come as one notification.

![The alerts above the cards, and the page of alerts](docs/alerts.webp)

A card in full has two more buttons when they make sense:

- **In the bar** shows its value in the bar widgets that name no card.
- **Notify** watches the most serious threshold of the card, also with the panel closed. The editor of the card can choose
  the warning one instead. This is kept on this computer, and it notifies at once if the value is already past it.

### Queries and imported cards

![Editing a card, a card in full, and writing a query](docs/edit.webp)

In SQL, name the time column `time` to draw lines. For columns, bars and donuts, the first text column names each value
and every number column is a series. Grafana macros such as `$__timeFilter(column)` work. A query that is not a read, such as
`DELETE` or two statements, is refused before it is sent.

An imported card can follow its panel in Grafana, ask before it changes, or stay as it is. What you edit in the card always
wins. **Write my own query** in the editor separates the card from the panel.

In the launcher, `/gf` lists the alerts that are firing, the cards with their current values, **Refresh all** and **Open in
Grafana**. `/gf latency` searches them, and activating a card or an alert opens the panel there. `/gf https://…` imports a
link.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `layout` | `select` | `summary` | `summary` puts the cards of a single value in a row of tiles, `grid` keeps your order, `compact` opens the narrow panel. |
| `chart` | `select` | `line` | `line` or `columns`, for a single series. |
| `colors` | `select` | `resources` | `resources` for one per value, `single` or `neutral`, which also replace the colors fixed in Grafana. |
| `alerts` | `select` | `notify` | `notify`, `show` without notifications, or `off`, which asks Grafana for none. |
| `min_refresh_seconds` | `int` | `10` | No card refreshes more often than this, in seconds. |
| `cache_max_mb` | `int` | `32` | Limit for the responses kept in memory and on disk, in MB. |
| `sync_check_hours` | `int` | `6` | How often imported cards check their panel in Grafana, in hours. |
| `card_open` | `select` | `single` | `single`, `double`, `none`. What opens a card in full. The compact panel always opens with one click. |
| `shortcuts` | `bool` | `true` | The keys that go from card to card. |
| `panel_height` | `select` | `fit` | `fit`, `content`, `fixed`. Fit grows with the cards and shrinks them at the height limit, and scrolls once they would be too small to read. Content keeps their size and scrolls past the limit. |
| `panel_max_height` | `int` | `800` | In pixels. Past it, the panel scrolls. From 400 to 4000. |
| `line_style` | `select` | `smooth` | `smooth`, `linear`, `step`. How the samples are joined. |
| `line_fill` | `select` | `single` | `none`, `single`, `all`. Many filled series can hide each other. |
| `legend` | `select` | `bottom` | `top`, `bottom`, `hidden`. On one line if it fits. A chart with one series shows its value instead. |
| `tooltip` | `select` | `all` | `all`, `single`, `none`. What shows when you point at a chart. |
| `chart_click` | `select` | `open` | `open`, `inspect`. With `inspect`, a click pins the values of a moment and compares other moments with them. With `open`, a chart does the same as the rest of its card. |

By default the plugin follows the corner scale, UI scale, font scale, card borders, panel transparency and animation
speed of the shell, also while the panel is open. When you change a setting of the plugin itself, Noctalia closes the
panel: open it again to see the change. A card can choose its own line style, fill, legend, shares and gauge under
**Edit**.

Colors come from the Noctalia theme, light or dark, and the texts follow its language (English and Portuguese):

![The dashboard and the compact panel in a light theme, in Portuguese](docs/light.webp)

Bar widget:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `card`, `card2` | `string` | empty | Id (`c-…`) or title of the card. An empty `card` shows all those marked **In the bar**, or the first; `card2` adds one more value. |
| `series`, `series2` | `int` | `1` | Which series of the card to show. |
| `display` | `select` | `blocks` | `blocks` or `graph`, a sparkline. |
| `show_alerts` | `bool` | `true` | A bell with the count takes the place of the icon while something fires: any alert, or only those of `card` when it is set. |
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
noctalia msg plugin 8-six/grafana:dashboard all view grid|alerts|options|connections|add|add:query
noctalia msg plugin 8-six/grafana:dashboard all detail|edit|focus <card>
```

## Notes

- **Network:** only the service talks to Grafana, and only to the addresses you add. A card is fetched only while
  something shows it, watches it or has it in the bar, and the alerts once a minute. After a network failure it waits longer each time, and a refused
  password stops the requests until you fix it, so that your account is not locked.
- **Read-only:** the plugin can only send `GET`, and the `POST` with which Grafana runs a query, `/api/ds/query`. The check
  of the SQL is a help, not a lock, because the database decides what a query may do: sign in with a **Viewer** account, and
  give the data source of Grafana a database user that can only read.
- **Files:** connections and cards are in `config.json` in the plugin's data folder, with the cache of responses. Passwords
  are never in it, in the log or in a command line.
- **Coming from `8-six/noctalia-grafana`:** the first start copies your connections, cards and password files. Add the
  widgets again, because their ids changed, and disable the old plugin.
- Messages in the log start with `[grafana]`.
