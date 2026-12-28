# Vanilla OS

System updates of [Vanilla OS](https://vanillaos.org) in your shell. It says when a new system image is there, installs
it in the background, and restarts into it or goes back to the previous version when you ask. It updates your Flatpak
apps and apt packages too.

![An update that is available, being downloaded, and ready for the restart](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/vanilla-os` |
| Entries | Bar widget: `status`; panel: `panel`; launcher: `launcher`; service: `service` |
| Launcher Prefix | `/vos` |

## Requirements

Vanilla OS with ABRoot 2. Everything the plugin runs is part of it: `abroot`, `vso`, `flatpak`, `podman`, `pkexec`,
`systemctl`, `env` and `sh`. The image does not have to be an official one.

## Usage

Add `status` in **Settings → Bar**. The icon, with the number of updates, is there while something needs you: an update is available, being
installed or ready, it failed, you are in the previous version, or an app has an update. Click it for the panel, or run:

```sh
noctalia msg panel-toggle 8-six/vanilla-os:panel
```

- **Update system and apps** does both together. Each line has its own button too.
- An update of the system downloads the new image and writes it to the partition that is not in use. You can cancel until the
  writing starts.
- **Restart** appears when the update is installed, and asks first.
- **Go back to B** (or A) restarts the computer. Choose *Previous State* in the boot menu, then **Keep this version** in the panel,
  or the next restart returns to the newer version.
- **Apps** opens the list of Flatpak apps with an update, to update only some of them.
- **apt packages** updates what you installed with `vso` or in its terminal. A configuration file you changed stays as
  it is.
- The gear has the automatic updates, a setting of Vanilla OS itself, so changing it asks for your
  password. It also shows the kernel, its parameters and the packages added to or removed from the system.

In the launcher, `/vos` shows the state and the same actions.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `check_hours` | `int` | `6` | Hours between two checks. `0` checks only when you ask. |
| `notifications` | `bool` | `true` | One notification when the system is ready to restart and one when something fails. |
| `meter` | `select` | `blocks` | How the panel shows that an update is running: `blocks`, `bars` or `ticks`. |
| `colors` | `select` | `states` | `states` has one color per state, `single` uses the main color, `neutral` has none. A failure is red in all. |
| `show_apps` | `bool` | `true` | Of the bar widget: shows the icon when only apps have an update. |
| `show_count` | `bool` | `true` | Of the bar widget: shows the number of updates next to the icon. |
| `always_show` | `bool` | `false` | Of the bar widget: keeps the icon when the system is up to date. |

## IPC

```sh
noctalia msg plugin 8-six/vanilla-os:service all check
noctalia msg plugin 8-six/vanilla-os:service all update
noctalia msg plugin 8-six/vanilla-os:service all update_all
noctalia msg plugin 8-six/vanilla-os:service all cancel
noctalia msg plugin 8-six/vanilla-os:service all update_apps
noctalia msg plugin 8-six/vanilla-os:service all update_packages
```

## Notes

- A cancelled update blocks the automatic ones until you update or restart. That is how `abroot upgrade --cancel` works.
- An update goes on when the shell restarts.
- The plugin reads `/run/abroot` and `/etc/vso/config.json`, and keeps the last check and the output of its commands in
  its data directory. ABRoot's own log is `/var/log/abroot.log.1`.
