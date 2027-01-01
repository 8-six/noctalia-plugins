# Neko

A browser to share, from your shell. It runs [Neko](https://neko.m1k1o.net) in a container, copies the invitation and
shows who is watching.

![The panel before and after opening a room, and the tools behind the gear](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/neko` |
| Entries | Bar widget: `status`; panel: `panel`; service: `service`; launcher: `launcher` |
| Launcher Prefix | `/neko` |

## Requirements

- **Podman or Docker.** With both, the plugin takes Podman, 4.3 or later, as your own user.
- `xdg-open` and `xdg-mime`, for the page on this computer.
- Optional: **Tailscale**, signed in and with HTTPS certificates, to invite others. Without it only this computer can
  enter.
- Optional: an NVIDIA card with the NVIDIA Container Toolkit, to draw with it.
- Optional: `pkexec`, for what needs an administrator.

## Usage

Add `status` in **Settings → Bar**. The cat is faint while no room is open, and has the number of people beside it while
one is. It blinks while a room opens or closes. A click opens the panel, as does:

```sh
noctalia msg panel-toggle 8-six/neko:panel
```

- With no room open, choose a browser and start it. The first start of each browser downloads its image, some hundreds
  of megabytes. The panel shows what the engine prints, and can cancel the download.
- **Enter** opens the page on this computer, already signed in as the admin. A browser that does not open HTML files, or
  a Snap, gets the page that asks for the password. **Change** restarts the room with another browser. **Close** asks first
  while somebody is watching.
- A room with nobody in it closes by itself after an hour, and tells you. The panel says when.
- **Copy invitation** has the link and the password for guests, and **Copy link** only the link.
- Each person has a name and how much video they get. Who has the control is not there: only an admin inside the room can
  see it.
- A newer image shows up at the end. The panel asks for it when it opens, at most every half an hour.
- The gear shows what this computer has and what is missing, copies the password of the admin, applies changed settings
  to an open room, follows the logs, forgets saved logins, and removes downloaded browsers, about 2 GB each. An update
  removes the version it replaced.
- `/neko` in the launcher opens a room with a browser, changes it, enters, copies the invitation and closes. While
  somebody is watching, changing and closing lead to the panel.

## Permissions

The plugin runs as you. It asks through polkit, which shows the command, only for these:

| When | What it runs |
| --- | --- |
| You open a room and Docker is off | `systemctl start docker` |
| You open a room and Docker refuses your user | `chown` of its socket to you, until Docker restarts. Who may use Docker has the rights of an administrator, as in the `docker` group. |
| You open a room and Tailscale refuses to serve it | `tailscale set --operator` with your user, which lasts. On Vanilla OS with ufw also `--netfilter-mode=off`, so that ufw filters the tailnet |
| You click **Allow** under the firewall | `ufw allow in on tailscale0` for the port of the video |

Podman needs none of the first two.

## Files

- The passwords that the plugin made, and what the open room runs with, are in the data folder of the plugin, closed to
  other users. The plugin reads a password when you click to copy it or to enter. A copied one goes to the clipboard, where a
  clipboard history may keep it.
- **Enter** gives the password to the room itself, which answers with a token. The browser gets the token through a file
  in that folder, removed after half a minute, so it is not among the arguments of a program.
- With **Keep logins and history**, each browser has a volume of the engine, such as `neko-firefox`.

This version replaces the `neko` command of the [toolbox](https://github.com/8-six/toolbox). It does not read
`neko.conf`: set the same in the settings. It takes over a room that the command left open. The first time a browser keeps
its logins, it copies those that the command saved in `~/.local/share/neko`, and leaves that folder as it is.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `browser` | `select` | `firefox` | The one that is chosen when the panel opens. |
| `browsers` | `string_list` | empty | The ones to choose from first, in your order. Empty shows the eight most used. |
| `save_logins` | `bool` | `false` | Keeps logins and history. Whoever controls the browser can use the accounts signed in to it. Opera, Tor and the desktops have nothing to keep. |
| `guest_control` | `bool` | `false` | Guests take the control without asking. |
| `guest_password` | `string` | empty | Empty uses one that the plugin made. |
| `admin_password` | `string` | empty | Empty uses one that the plugin made. Must differ from the other. |
| `tailscale` | `select` | `auto` | Invites through Tailscale: `auto` when it is connected, `on` or the room does not open, `off`. |
| `invite_message` | `string` | empty | The text of the invitation, with `{link}` and `{password}` where they go. Without `{password}` it has only the link. |
| `open_after_start` | `bool` | `false` | Opens the page on this computer once a room you started is ready. |
| `confirm_close` | `select` | `people` | When **Close** asks once more: `people` while somebody watches, `always`, or `never`. |
| `close_after` | `int` | `60` | Minutes until a room without anybody closes. `0` keeps it open. |
| `notifications` | `select` | `all` | What to tell while the panel is closed: `people` who join, the end of `work`, `all` or `none`. |
| `check_updates` | `bool` | `true` | Asks the registry for a newer image. |
| `show_people` | `bool` | `true` | Shows who is watching. |
| `engine` | `select` | `auto` | `auto` takes Podman, or else Docker. `podman` or `docker` takes only that one. |
| `gpu` | `select` | `auto` | Draws with NVIDIA: `auto` when it works, `nvidia` or the room does not open, `off`. |
| `http_port` | `int` | `8080` | The page, on this computer. |
| `https_port` | `int` | `8443` | The page, in the tailnet. |
| `webrtc_port` | `int` | `59000` | The video, over UDP. |
| `environment` | `string_map` | empty | [Options of Neko](https://neko.m1k1o.net/docs/v3/configuration), such as `NEKO_DESKTOP_SCREEN` with `1920x1080@60`. Those that another setting decides are refused. |

A change counts from the next start, or from **Apply the settings** behind the gear.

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

`up` starts the browser of the settings, or the one named after it, or applies the settings to an open room. `down`
closes the room without asking, and `refresh` looks again.
