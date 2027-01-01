# Monitor

Shows the processor, memory and GPU in the bar, and opens the processes under a tile for each resource. You can end them from
there, or choose another of the four panels.

![The panel, open from the bar, with two designs of the widget](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/monitor` |
| Entries | Bar widget: `status`; panels: `focus`, `panel`, `graphs`, `compact`; launcher provider: `launcher`; service: `service` |

## Requirements

- The shell's own monitor, `[system.monitor]`, which is on by default.
- `cat`, `getconf`, `kill`, `ps` and `sh`, which every distribution has. `ps` is the one of procps.
- Room for the panel, before the scale of the interface: 960 × 650, or 1268 × 790 for the console.

## Usage

Add `status` in **Settings → Bar**. What is at 90% or more turns red. Its settings have the resources, the size and the place of their meters, and hold for
one widget, so that two can differ.
Click it for the panel, or open any of them with a command:

```sh
noctalia msg panel-toggle 8-six/monitor:focus
noctalia msg panel-toggle 8-six/monitor:panel
noctalia msg panel-toggle 8-six/monitor:graphs
noctalia msg panel-toggle 8-six/monitor:compact
```

| Panel | `layout` | What it has |
| --- | --- | --- |
| Processes first | `focus` | A tile for each resource, and the list of processes. |
| Console | `panel` | The processor and its cores, the other resources at the side, and the list of processes. |
| Graphs | `graphs` | A graph for each resource and a meter for each core, without processes. |
| Compact | `compact` | A narrow column with the resources and the five busiest apps. |

### The list of processes

It has three designs: tinted by use, plain, and a tree of apps that open to show their processes. In the tree, an app
whose icon is not found counts as one in the background.

![The three designs of the list, and the details of a process](docs/list.webp)

- A click on a heading orders the list, and a second one turns the order around. Drag a heading to move its column.
- The design, the columns and their order are in the setup of the card, on the grid.
- **Filter** looks in the name, the PID, the user and the command line, which is also the tooltip of a process.
- **Apps** adds up the processes of each app.
- Click a row to pick it, double click it for its details, and right click it for a menu that also copies the PID or the
  command.
- **End** asks the picked row to close. **Force**, in the details and in the menu, stops it at once. In an app, both act
  on all the processes that the list counts beside it, which with a filter are only the ones that match.

The panel opens with the keyboard in the filter:

| Key | What it does |
| --- | --- |
| Up, Down, Page Up, Page Down, Ctrl+Home, Ctrl+End | Pick a row. |
| Enter, in the filter | Opens the details of the picked row, or of the first one. |
| Ctrl+I | Opens the details, and closes them, as Alt+Left does. |
| Alt+Right, Alt+Left | Expand and collapse an app in the tree. Alt+Left also closes the details. |
| Delete, Shift+Delete | End and force, when you press them twice. |
| Ctrl+F | Goes back to the filter. |
| Ctrl+T | Changes between apps and processes. |
| Ctrl+S, Ctrl+R | Order by the next column, and turn the order around. |

### The details of a card

Click a resource for its graph in large, with what the card has no room for: the cores and the busiest apps, the use of
the swap, the address and the traffic of the network, or the model and the peaks of the disk.

### Arranging the cards

The button at the right of the header, in every panel but the compact one, shows the cards on a grid of 12 columns:

- Drag a card to move it, or its lower right corner to change its size. The others make room, and the panel grows with
  them until it is as tall as the screen allows.
- Point at a card for the two buttons in the middle of it. The gear gives it a graph and color of its own, in place
  of those in the settings. The trash removes it, and **+** brings it back.
- The disks have designs of their own there, and the choice of the main disk, which holds for every panel.
  The processes have their columns there.
- The arrow puts back the usual layout. **Undo**, in the header, takes back that or a removal.

Each panel has its own layout, and its own columns.

### From card to card with the keyboard

| Key | What it does |
| --- | --- |
| Ctrl and an arrow | Goes to the next card in that direction. |
| Ctrl+I, or Enter in the filter | Opens the details of that card. |
| Alt+Left, Ctrl+I | Goes back. |
| Ctrl+E | Shows the grid, and hides it. |
| Ctrl+K, on the grid | Sets up that card. |
| Delete, on the grid | Removes that card. |

![Arranging the cards, with the pointer over the one of the processor](docs/arrange.webp)

### The launcher

Type `/mon` for the resources and the busiest apps, or `/mon fire` to look for one. Enter opens its details in the panel.

### Warnings

A notification tells when a disk is almost full, and opens the details of the disks. The memory and the temperature of the
processor have warnings too, which are off until you give them a limit, and wait until the value stays past it for a
minute. Each warning comes once, and again only after the value has dropped.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `interval_seconds` | `int` | `2` | Seconds between samples, from 1 to 10. The graphs keep 120 samples. |
| `gpu_history` | `bool` | `true` | Samples the GPU with the panel closed too, which the widget needs. Turn it off on a laptop with a second GPU that should sleep. |
| `layout` | `select` | `focus` | The panel that a click on the bar opens. |
| `panel_max_height` | `int` | `800` | In pixels, from 400 to 4000. Past it, the panel scrolls. |
| `card_open` | `select` | `single` | What opens the details of a card: `single`, `double` or `none`, which leaves it to the keyboard. |
| `list` | `select` | `heat` | The design of the list: `heat`, `plain` or `tree`. |
| `shortcuts` | `bool` | `true` | The other keys of the panels. |
| `chart` | `select` | `line` | `line` or `columns`. |
| `colors` | `select` | `resources` | `resources` for one per resource, `single` or `neutral`, also in the widget. |
| `disk` | `string` | `/` | Where the main disk is mounted, until you choose one on the grid. The card of the disks shows its model, speed, activity and temperature. |
| `disk_card` | `select` | `graph` | The design of the card of the disks: `graph`, `summary`, `volumes`, `space` for what is free, or `speed`. |
| `warn_disk` | `int` | `90` | Warns when a disk is this full, in %. `0` turns it off. |
| `warn_memory` | `int` | `0` | The same for the memory. |
| `warn_celsius` | `int` | `0` | The same for the temperature of the processor, in °C. |
| `design` | `select` | `blocks` | Of the bar widget, as all below: `blocks`, a `bar` or only the `number`. |
| `position` | `select` | `auto` | Where the meter is, from the icon: `right`, `left`, `below` or `above`. `auto` is to the right, and below in a vertical bar. |
| `direction` | `select` | `across` | Where the meter fills to: `across`, or `up`. It shrinks when it does not fit across the bar. |
| `blocks` | `int` | `6` | How many blocks a meter has, from 2 to 30. |
| `block_length`, `block_thickness` | `int` | `5`, `10` | The size of a block in pixels, in the direction the meter fills and in the other. |
| `block_gap` | `int` | `2` | The pixels between two blocks. |
| `bar_length`, `bar_thickness` | `int` | `28`, `4` | The size of a bar in pixels. |
| `show_number` | `bool` | `false` | Shows the percentage too. |
| `show_icon`, `icon_size` | `bool`, `int` | `true`, `15` | The icon of each resource. |
| `spacing` | `int` | `14` | The pixels between two resources. |
| `show_processor`, `show_memory`, `show_graphics`, `show_disk` | `bool` | `true`, and `false` for the disk | Which resources to show. |

## Notes

- A share of the processor is of all its cores together, so one busy core of eight is 12.5%.
- The list has the first 40 rows of the order you chose. The filter looks in all of them.
- The graphs in the details of a process start when the panel opens.
- The shell gives a plugin no middle click, and a heading that can be dragged gets no right click.
- With the panel closed, the service lists the processes at every fifth sample, so that the panel opens with real numbers.
- A process of another user does not end, and a notification says so.
- The shell gives a script 25 ms at a time, so the service reads the processes a few at a time. Tested with 800, which the
  panel then draws in 11 ms on a server at 2.3 GHz.
- The temperature of a disk is read only with the panel open, and never from one that turns, since that can keep it awake.
- When a disk other than the main one passes 90%, the card of the disks says so beside its title.
- The plugin reads `/proc`, `/sys/block` and `/sys/class/net`. It writes only the layout and the columns of each panel,
  the main disk and the warnings already given, in its data folder, and does not use the network.
