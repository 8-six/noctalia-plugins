# Grafana

Grafana dashboards in your shell. Import panels or write your own queries, and see them in a panel, in the bar, on the
desktop and in the launcher.

![The panel](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/grafana` |
| Entries | Bar widget: `stat`; desktop widget: `desktop`; launcher provider: `cards`; panels: `dashboard`, `expanded`; service: `service` |
| Launcher Prefix | `/gf` |

## Requirements

- Noctalia 5.8 or newer, and a Grafana you can sign in to.
- `secret-tool` (package `libsecret`) and `sh` to keep passwords in the system keyring. Without `secret-tool`, a password
  goes to a file only you can read.
- `xdg-open` to open a panel in the browser.

## Usage

Add the bar widget `stat` in **Settings → Bar**. A click opens the panel at its card, a right click edits the card and a
middle click refreshes it. The panel also opens with:

```sh
noctalia msg panel-toggle 8-six/grafana:dashboard
noctalia msg panel-toggle 8-six/grafana:expanded
```

`expanded` is the same dashboard in a large window in the middle of the screen.

1. **Connect.** The first time, the panel asks for the address of your Grafana and how to sign in, and tests it.
2. **Add cards** with **Add**:
   - **From Grafana**: paste the link of a panel or dashboard, or search for one. The card keeps the queries, variables,
     units, thresholds and transformations of the panel.
   - **Write a query**: choose a data source, write SQL, PromQL or another language, run it and choose how to draw it:
     lines, columns, stat, gauge, bars, donut or table.
3. **Arrange.** Drag a card by its handle. The ⋮ menu has everything else, and a deleted card can be undone.

![Writing a query](docs/query.webp)

In SQL, name the time column `time` to draw lines. For columns, bars and donuts, the first text column names each value
and every number column is a series. Grafana macros such as `$__timeFilter(column)` work.

An imported card can follow its panel in Grafana, ask before it changes, or stay as it is. What you edit in the card always
wins. **Write my own query** in the editor separates the card from the panel.

In the launcher, `/gf latency` finds cards and shows their current values, and activating one opens the panel there.
`/gf https://…` imports a link.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `min_refresh_seconds` | `int` | `10` | No card refreshes more often than this, in seconds. |
| `cache_max_mb` | `int` | `32` | Limit for the responses kept in memory and on disk, in MB. |
| `sync_check_hours` | `int` | `6` | How often imported cards check their panel in Grafana, in hours. |

Bar widget:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `card`, `card2` | `string` | empty | Id (`c-…`) or title of the card. An empty `card` is the first one; `card2` adds a second value. |
| `series`, `series2` | `int` | `1` | Which series of the card to show. |
| `display` | `select` | `gauge` | `gauge`, `graph` (a sparkline) or `text`. |
| `show_glyph`, `glyph` | `bool`, `glyph` | `true`, `chart-line` | The icon before the values. |
| `label` | `string` | empty | Short text before the value, on horizontal bars. |
| `show_unit` | `bool` | `true` | Shows the unit. |
| `threshold_colors` | `bool` | `true` | Colors the value by the thresholds in Grafana. |
| `min_width` | `int` | `0` | Minimum width of the value, so that the bar does not move when it changes. |

Desktop widget:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `card` | `string` | empty | Id or title of the card. |
| `width`, `height` | `int` | `360`, `140` | Width of the widget and height of the chart, in pixels. |
| `show_title` | `bool` | `true` | Shows the title and the age of the data. |

## IPC

```sh
noctalia msg plugin 8-six/grafana:service all refresh [card]     # one card, or all
noctalia msg plugin 8-six/grafana:service all sync               # check the panels in Grafana now
noctalia msg plugin 8-six/grafana:service all import <link>
noctalia msg plugin 8-six/grafana:service all status             # writes the state of each card to the log
noctalia msg plugin 8-six/grafana:service all reload             # reads config.json again

# With the panel open. The same works on 8-six/grafana:expanded.
noctalia msg plugin 8-six/grafana:dashboard all view grid|connections|add|add:query
noctalia msg plugin 8-six/grafana:dashboard all detail|edit|focus <card>
```

## Notes

- **Network:** only the service talks to Grafana, and only to the addresses you add. It reads: it never changes anything
  there. A card is fetched only while something shows it. After a network failure it waits longer each time, and a refused
  password stops the requests until you fix it, so that your account is not locked.
- **Files:** connections and cards are in `config.json` in the plugin's data folder, with the cache of responses. Passwords
  are never in it, in the log or in a command line.
- **Programs:** `secret-tool` and `sh` save and read passwords, and `xdg-open` opens links.
- **Coming from `8-six/noctalia-grafana`:** the first start copies your connections, cards and password files. Add the
  widgets again, because their ids changed, and disable the old plugin.
- Messages in the log start with `[grafana]`.
