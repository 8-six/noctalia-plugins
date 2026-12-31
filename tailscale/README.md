# Tailscale

Your tailnet in the shell: connect and disconnect, pick an exit node, and see how each device is reached.

![The panel with and without an exit node, and the page of a device](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/tailscale` |
| Entries | Bar widget: `status`; panel: `panel`; service: `service` |

## Requirements

`tailscale` with its service running. To let the plugin change it without root, run this once:

```sh
sudo tailscale set --operator=$USER
```

`ssh` and `xdg-open` are for the terminal of a device and for the login.

## Usage

Add `status` in **Settings → Bar**. The icon is faint while the tailnet is off, and has a color while your traffic leaves
by an exit node: red when that node is offline. A click opens the panel, as does:

```sh
noctalia msg panel-toggle 8-six/tailscale:panel
```

- The first block connects and disconnects this computer.
- **Exit node** opens the ones to choose from, those of Mullvad included.
- A click on a device shows its address and its name, to copy with another click, and the networks behind it. **Ping**
  says how long the way takes and whether it is direct, and **SSH** opens a terminal.
- "Online" is a device without traffic: Tailscale looks for a way to it only when there is some.
- The gear has choices of Tailscale itself: the DNS, the routes of others, the local network and incoming connections.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `pinned` | `string_list` | empty | Names of the devices to show first, in your order, also while they are offline. |
| `shown_devices` | `int` | `6` | How many devices the panel has before **See all**, 0 to 12. |
| `show_offline` | `bool` | `true` | Has the ones that are offline among them. |
| `show_traffic` | `bool` | `true` | Shows the block with the speeds and the graph. |
| `main_block` | `select` | `filled` | A block that is on is `filled` with color, or `quiet`, with only an outline. |
| `notifications` | `bool` | `true` | Tells when your exit node goes offline or the login ends, while the panel is closed. |
| `ssh_user` | `string` | empty | The user for **SSH**. Empty leaves it to `ssh`. |
| `check_seconds` | `int` | `30` | Seconds between two checks while the panel is closed, 5 to 300. |

Each `status` on a bar has its own:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `glyph` | `glyph` | `grid-dots` | The icon. |
| `always_show` | `bool` | `true` | Keeps the icon while the tailnet is off. |
| `beside` | `select` | `none` | What is beside the icon: the number of `devices` online, the name of the `exit` node, or `none`. |

## IPC

```sh
noctalia msg plugin 8-six/tailscale:service all up
noctalia msg plugin 8-six/tailscale:service all down
noctalia msg plugin 8-six/tailscale:service all refresh
```
