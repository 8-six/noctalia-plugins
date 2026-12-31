# Vanilla OS

System updates of [Vanilla OS](https://vanillaos.org) in your shell. It says when a new system image is there, installs
it in the background, and restarts into it or goes back to the previous version when you ask. It updates your Flatpak
apps, your apt packages and your apx subsystems too.

![An update that is available, being downloaded, and that failed for lack of a connection](docs/panel.webp)

## Plugin

| Field | Value |
| --- | --- |
| ID | `8-six/vanilla-os` |
| Entries | Bar widget: `status`; panel: `panel`; launcher: `launcher`; service: `service` |
| Launcher Prefix | `/vos` |

## Requirements

Vanilla OS with ABRoot 2. Everything the plugin runs is part of it: `abroot`, `vso`, `apx`, `flatpak`, `podman`,
`pkexec`, `systemctl`, `env`, `tail` and `sh`. The image does not have to be an official one.

## Usage

Add `status` in **Settings → Bar**. The icon, with the number of updates, is there while something needs you: an update
is available, being installed or ready, it failed, you are in the previous version, or an app has an update. Click it
for the panel, or run:

```sh
noctalia msg panel-toggle 8-six/vanilla-os:panel
```

- The system has a card of its own. **What changes** lists the packages that the new image updates, adds and removes.
  An update downloads the image and writes it to the partition that is not in use. You can cancel until the writing
  starts. The panel shows the step, how much is downloaded or written and how fast, and ABRoot's log. For an update that
  Vanilla OS started by itself, there are only the steps and the log.
- The second card has the Flatpak apps, the apt packages and each apx subsystem, and its button updates the ones that
  are checked. The packages and the subsystems start unchecked, since nothing says whether they have an update. While
  one is updated, the panel shows what it works on, and the button beside it opens the whole log, also after a failure.
- A failure says what it was, such as no connection, a full disk or a refused signature, and what to do about it. The
  words of the command itself are in the log.
- **Restart** appears when the update is installed, and asks first.
- The clock at the bottom goes back to the version in the other partition, B or A, and restarts the computer. Choose
  *Previous State* in the boot menu, then **Keep this version** in the panel, or the next restart returns to the newer
  version.
- **apt packages** updates what you installed with `vso` or in its terminal. A configuration file you changed stays as
  it is.
- An **apx subsystem** is updated as a whole, without a question, by its `apt`, `dnf`, `pacman`, `zypper` or `apk`. One
  with another package manager says that it could not be updated.
- The gear has a short diagnosis: the last check, the free space in `/var`, where the new image goes first, and the
  last failure. **Copy a report** puts it on the clipboard with the logs, in English, for a bug report. Read it before
  you send it.
- The gear also has the automatic updates, a setting of Vanilla OS itself, so changing it asks for your password. It
  shows the kernel, its parameters and the packages added to or removed from the system.

Alt+Left goes back from a page.

In the launcher, `/vos` shows the state and the same actions.

## Settings

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `check_hours` | `int` | `6` | Hours between two checks. `0` checks only when you ask. |
| `notifications` | `bool` | `true` | One notification when the system is ready to restart and one when something fails. |
| `meter` | `select` | `blocks` | How the panel shows that an update is running: `blocks`, `bars` or `ticks`. |
| `colors` | `select` | `states` | `states` has one color per state, `single` uses the main color, `neutral` has none. A failure is red in all. |
| `show_apps` | `bool` | `true` | Of the bar widget: shows the icon when only apps have an update. |
| `design` | `select` | `count` | Of the bar widget: `count` is an icon per state with the number of updates, `dot` one icon with a dot in the color of the state. |
| `show_count` | `bool` | `true` | Of the bar widget: shows the number of updates next to the icon, with `count`. |
| `always_show` | `bool` | `false` | Of the bar widget: keeps the icon when the system is up to date. |

## IPC

```sh
noctalia msg plugin 8-six/vanilla-os:service all check
noctalia msg plugin 8-six/vanilla-os:service all update
noctalia msg plugin 8-six/vanilla-os:service all update_all
noctalia msg plugin 8-six/vanilla-os:service all cancel
noctalia msg plugin 8-six/vanilla-os:service all update_apps
noctalia msg plugin 8-six/vanilla-os:service all update_packages
noctalia msg plugin 8-six/vanilla-os:service all update_subsystems
```

## Notes

- A cancelled update blocks the automatic ones until you update or restart. That is how `abroot upgrade --cancel` works.
- The subsystems are listed again when the panel opens. Those that run as root are not, as in `apx`.
- An update starts the subsystem, which keeps running after it, as with `apx`.
- An update goes on when the shell restarts.
- The plugin reads `/run/abroot` and `/etc/vso/config.json`, and keeps the last check and the output of its commands in
  its data directory. ABRoot's own logs are `/var/log/abroot.log.*`. Both are read once a second, only while the panel
  is open and something is updated.
