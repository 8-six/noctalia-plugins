# Neko

A browser to share, from your shell. It starts and stops a room of
[`neko`](https://github.com/8-six/toolbox/tree/main/cmd/neko), copies the invitation and shows who is watching.

![The panel before, while and after opening a room](docs/panel.webp)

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
| `browsers` | `string_list` | empty | The ones to choose from first, in your order, by the names that `neko up --image` takes. Empty shows the eight most used. |
| `open_after_start` | `bool` | `false` | Opens the page on this computer once a room you started is ready. |
| `confirm_close` | `select` | `people` | When **Close** asks once more: `people` while somebody watches, `always`, or `never`. |
| `invite_message` | `string` | empty | The text of the invitation, with `{link}` and `{password}` where they go. Without `{password}` it has only the link. |
| `notifications` | `select` | `all` | What to tell while the panel is closed: `people` who join, the end of `work`, `all` or `none`. |
| `check_updates` | `bool` | `true` | Asks the registry for a newer image. |
| `main_block` | `select` | `filled` | The block of an open room is `filled` with color, or `quiet` like the others. |
| `show_people` | `bool` | `true` | Shows who is watching. |
| `show_speed` | `bool` | `true` | Shows how much video each person gets. |

Each `status` on a bar has its own:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `glyph` | `glyph` | `cat` | The icon. |
| `always_show` | `bool` | `true` | Keeps the icon while no room is open. |
| `show_browser` | `bool` | `false` | Shows the name of the browser. |
| `show_count` | `bool` | `true` | Shows the number of people. |

## IPC

```sh
noctalia msg plugin 8-six/neko:service all up
```

`up` starts the browser of `neko.conf`, or applies the file to an open room. `down` closes the room without asking, and
`refresh` looks again.
