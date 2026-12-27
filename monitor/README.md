# Monitor

Shows the processor, memory and GPU in the bar, and opens the whole computer on one screen: each core, the network, the
disks and the processes, which you can end from there.

![The panel, open from the bar, with the three designs of the widget](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/monitor` |
| Entries | Bar widget: `status`; panel: `panel`; service: `service` |

## Requirements

- The shell's own monitor, `[system.monitor]`, which is on by default.
- `cat`, `getconf`, `kill`, `ps` and `sh`, which every distribution has. `ps` is the one of procps.
- Room for a panel of 1268 × 750, before the scale of the interface.

## Usage

Add `status` in **Settings → Bar**. What is at 90% or more turns red. In a vertical bar, every design shows numbers instead.
Click it for the panel, or run:

```sh
noctalia msg panel-toggle 8-six/monitor:panel
```

- A click on a heading orders the list, and a second one turns the order around.
- **Filter** looks in the name, the PID, the user and the command line, which is also the tooltip of a process.
- **Apps** adds up the processes of each app.
- Pick a row with a click or the arrows. **End** asks it to close, and **Force** stops it at once. In an app, both act on all of
  its processes.
- Delete does the same as **End** when you press it twice.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `interval_seconds` | `int` | `2` | Seconds between samples, from 1 to 10. The graphs keep 120 samples. |
| `gpu_history` | `bool` | `true` | Samples the GPU with the panel closed too, which the widget needs. Turn it off on a laptop with a second GPU that should sleep. |
| `design` | `select` | `blocks` | Of the bar widget: `blocks`, `tubes`, or `underline` for a bar under each icon. |

## Notes

- A share of the processor is of all its cores together, so one busy core of eight is 12.5%.
- The list has the first 40 rows of the order you chose. The filter looks in all of them.
- With the panel closed, the service lists the processes at every fifth sample, so that the panel opens with real numbers.
- A process of another user does not end, and a notification says so.
- The list needs a fraction of the 25 ms the shell gives a script: 9 ms for 300 processes and 22 ms for 800, on a server at
  2.3 GHz. Past that, the list stops and the rest goes on.
- The plugin reads `/proc` and `/sys/block`. It writes nothing and does not use the network.
