# Monitor

Shows the processor, memory and GPU in the bar, and opens the processes under a tile for each resource. You can end them from
there, or choose another of the four panels.

![The panel, open from the bar, with the three designs of the widget](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/monitor` |
| Entries | Bar widget: `status`; panels: `focus`, `panel`, `graphs`, `compact`; service: `service` |

## Requirements

- The shell's own monitor, `[system.monitor]`, which is on by default.
- `cat`, `getconf`, `kill`, `ps` and `sh`, which every distribution has. `ps` is the one of procps.
- Room for the panel, before the scale of the interface: 960 × 650, or 1268 × 790 for the console.

## Usage

Add `status` in **Settings → Bar**. What is at 90% or more turns red. In a vertical bar, every design shows numbers instead.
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

In a list of processes:

- A click on a heading orders the list, and a second one turns the order around.
- **Filter** looks in the name, the PID, the user and the command line, which is also the tooltip of a process.
- **Apps** adds up the processes of each app.
- Pick a row with a click or the arrows. **End** asks it to close, and **Force** stops it at once. In an app, both act on all of
  its processes.
- Delete does the same as **End** when you press it twice.

### Arranging the cards

The button at the right of the header, in every panel but the compact one, shows the cards on a grid of 12 columns:

- Drag a card to move it, or its lower right corner to change its size. The others make room, and the panel grows with
  them until it is as tall as the screen allows.
- Point at a card for the two buttons in the middle of it. The gear gives it a graph, meter and color of its own, in
  place of those in the settings. The trash removes it, and **+** brings it back.
- The arrow puts back the usual layout. **Undo**, in the header, takes back that or a removal.

Each panel has its own layout.

![Arranging the cards, with the pointer over the one of the processor](docs/arrange.webp)

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `interval_seconds` | `int` | `2` | Seconds between samples, from 1 to 10. The graphs keep 120 samples. |
| `gpu_history` | `bool` | `true` | Samples the GPU with the panel closed too, which the widget needs. Turn it off on a laptop with a second GPU that should sleep. |
| `layout` | `select` | `focus` | The panel that a click on the bar opens. |
| `meter` | `select` | `blocks` | `blocks`, `bars` or `ticks`, also in the `blocks` design of the widget. |
| `chart` | `select` | `line` | `line` or `columns`. |
| `colors` | `select` | `resources` | `resources` for one per resource, `single` or `neutral`, also in the widget. |
| `show_graphics`, `show_network`, `show_disks` | `bool` | `true` | What the panels show. |
| `design` | `select` | `blocks` | Of the bar widget: `blocks`, `tubes`, or `underline` for a bar under each icon. |

## Notes

- A share of the processor is of all its cores together, so one busy core of eight is 12.5%.
- The list has the first 40 rows of the order you chose. The filter looks in all of them.
- With the panel closed, the service lists the processes at every fifth sample, so that the panel opens with real numbers.
- A process of another user does not end, and a notification says so.
- The list needs a fraction of the 25 ms the shell gives a script: 9 ms for 300 processes and 22 ms for 800, on a server at
  2.3 GHz. Past that, the list stops and the rest goes on.
- The plugin reads `/proc` and `/sys/block`. It writes only the layout of each panel, in its data
  folder, and does not use the network.
