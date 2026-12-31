# Neko

A browser to share, from your shell. It starts and stops a room of
[`neko`](https://github.com/8-six/toolbox/tree/main/cmd/neko), copies the invitation and shows who is watching.

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/neko` |
| Entries | Bar widget: `status`; panel: `panel`; service: `service` |

## Requirements

The `neko` program of the toolbox, in `PATH` or in `~/go/bin`, and what it needs: Podman, and Tailscale to invite others.
`xdg-open` opens the page.

## Usage

Add `status` in **Settings → Bar**. The cat is faint while no room is open, and has the number of people beside it while
one is. A click opens the panel, as does:

```sh
noctalia msg panel-toggle 8-six/neko:panel
```

- With no room open, choose a browser and start it. The choice counts only for that start, as with `neko up --image`; the
  one of `neko.conf` is there from the beginning. The first start of each browser downloads its image, and the panel shows
  what Podman prints.
- **Enter** opens the page on this computer. **Change** restarts the room with another browser. **Close** asks first
  while somebody is watching.
- **Copy invitation** has the link and the password for guests, and **Copy link** only the link. Without Tailscale there
  is nobody to invite, and the panel gives the reason.
- Each person has a name and how much video they get. Who has the control is not there: only an admin inside the room can
  see it.
- A newer image shows up at the end. The panel asks for it when it opens, at most every half an hour.
- The gear runs `neko doctor`, copies the password of the admin, opens `neko.conf` and applies it, and follows the logs.

The passwords stay in `neko.conf`. The plugin reads them when you click to copy one, and gives them to nothing but the
clipboard, where a clipboard history may keep them.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `notifications` | `bool` | `true` | Says when somebody joins, and when a start or an update ends, while the panel is closed |

## IPC

```sh
noctalia msg plugin 8-six/neko:service all up
```

`up` starts the browser of `neko.conf`, or applies the file to an open room. `down` closes the room without asking, and
`refresh` looks again.
