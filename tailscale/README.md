# Tailscale

Your tailnet in the shell: connect and disconnect, pick an exit node, send files, and see how each device is reached.

![The panel, the page of a device, and the settings with the accounts](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/tailscale` |
| Entries | Bar widget: `status`; panel: `panel`; launcher: `launcher`; service: `service` |
| Launcher Prefix | `/ts` |

## Requirements

`tailscale`. When it refuses a change, the panel offers to allow your user: polkit asks for the password once, for each
account of Tailscale. The panel logs in and starts the service in the same way. On Vanilla OS with ufw, both also set
`--netfilter-mode=off`, so that ufw filters what comes from the tailnet, unless the computer is an exit node or a subnet
router. `ssh` and `xdg-open` are for the terminal of a device
and for the login.

## Usage

Add `status` in **Settings → Bar**. The icon is faint while the tailnet is off, and has a color while your traffic leaves
by an exit node: red when that node is offline. It blinks while the connection changes. A click opens the panel, as does:

```sh
noctalia msg panel-toggle 8-six/tailscale:panel
```

- The first block connects and disconnects this computer.
- **Exit node** opens the ones to choose from, those of Mullvad included.
- A click on a device shows its address and its name, to copy with another click, and the networks behind it. **Ping**
  says how long the way takes and whether it is direct, and **SSH** opens a terminal.
- **Send**, on the page of a device, shows your downloads. A click on a file sends it with Taildrop. Tailscale allows that
  only between your own devices.
- "Online" is a device without traffic: Tailscale looks for a way to it only when there is some.
- The gear has choices of Tailscale itself: the DNS, the routes of others, the local network and incoming connections.
  Below them are the accounts, to change to another tailnet or add one.
- In the launcher, `/ts` has the exit nodes, the accounts, SSH, and the devices by their name.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `pinned` | `string_list` | empty | Names of the devices to show first, in your order, also while they are offline. |
| `shown_devices` | `int` | `6` | How many devices the panel has before **See all**, 0 to 12. |
| `show_offline` | `bool` | `true` | Has the ones that are offline among them. |
| `show_traffic` | `bool` | `true` | Shows the block with the speeds and the graph. |
| `main_block` | `select` | `filled` | A block that is on is `filled` with color, or `quiet`, with only an outline. |
| `notifications` | `bool` | `true` | Tells when your exit node goes offline, the login ends or a file was sent, while the panel is closed. |
| `ssh_user` | `string` | empty | The user for **SSH**. Empty leaves it to `ssh`. |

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

## Notes

- With the panel closed the plugin waits for Tailscale to tell of a change, and asks for nothing until then.
- It does not take in files. On Linux they wait until you run `tailscale file get`.
