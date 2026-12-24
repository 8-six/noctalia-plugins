---
name: noctalia-plugins
description: Create, run, look at, drive and measure the Noctalia plugins of this repository in a real headless Noctalia. Use when adding a plugin, changing what one draws or animates, reproducing a bug in one, or taking screenshots and thumbnails.
---

# Noctalia plugins

`nox` runs this repository's plugins in a container: a real Noctalia on a headless Wayland compositor with a virtual
2560×1440 screen, a pointer and a keyboard. It needs podman or docker, and nothing on the host's desktop.

`nox` below is [scripts/nox](scripts/nox); `just nox <args>` is the same. Output goes to `.nox/`, which git ignores.

## Loop

```sh
just up grafana                                        # the first run builds the image, a few minutes
just nox msg panel-toggle 8-six/grafana:dashboard
just nox look panel.jpg "830,0 900x900" 830            # then read .nox/panel.jpg
# edit the code: Noctalia reloads the plugin by itself
just nox problems                                      # exits 1 if the plugin logged a warning or an error
just check
```

- **Look with `look`, not `shot`.** It writes a small JPEG. Give the region, as `"x,y WxH"` in screen pixels, and a width.
- To judge several states, put them side by side with ffmpeg's `hstack` and read one image.
- Saving several files in a row can reload the plugin half written. If `problems` shows an error you already fixed, run
  `nox up` again before you trust it.
- For two sessions at once, set `NOX_NAME` and `NOX_OUT`.

## Drive it

| Command | Use |
| --- | --- |
| `nox msg <args>` | Any `noctalia msg` command. Faster and steadier than clicking to reach a screen |
| `nox click x y [button]` | Button 3 is right, 2 is middle |
| `nox move x y [ms]`, `nox drag x1 y1 x2 y2 [ms]`, `nox scroll up\|down [n]` | Hover, reorder, scroll |
| `nox type <text>`, `nox key <Key>` | Keyboard, into the focused field |
| `nox log [n]`, `nox sh [cmd]` | The shell's log, a command inside |
| `nox help` | Everything else |

`print` does not reach the log. Use `noctalia.log`.

## Motion

```sh
NOX_CROP=820:900:870:0 just nox record open 2 msg panel-toggle 8-six/grafana:dashboard
```

This prints the frame pacing and writes `.nox/open-sheet.jpg`, twelve moments of the animation in one image. The
container has no GPU, so 2560×1440 is drawn by the CPU: the absolute fps is far below a real desktop. Use it to compare
before and after, and to see what each frame looks like.

## Fixtures

`dev/<plugin>/` prepares the session, and only `noctalia.toml` is needed:

- `noctalia.toml`: the shell's configuration, with the plugin enabled and its widgets placed.
- `setup.sh`: runs before the shell starts. Start mock servers and seed data here; the scenario is in `$NOX_SCENARIO`.

`nox up grafana first` starts with nothing configured. The others are `empty`, `badauth`, `legacy` (data of the old plugin
to migrate) and `data`. `NOX_LANG=pt_BR.UTF-8` changes the language.

The container has no network, so a test cannot reach a real service by accident. To test against a real one, only when the
user asks and only by reading, pass `NOX_NET=host NOX_DATA=<folder> nox up grafana data`. What you see there is private:
keep the folder and its pictures out of the repository.

## New plugin

1. `just new <name>` copies [template/](template/): a bar widget, a panel, a module with a test, translations and a fixture.
   The result passes `just check` as it is.
2. Edit `plugin.toml`. Its `description`, up to 120 characters, is what the store shows.
3. Build it with the loop above. The rules are in [AGENTS.md](../../../AGENTS.md); section 7 is about Noctalia.
4. Fill in `README.md` after [README_TEMPLATE.md](../../../README_TEMPLATE.md).
5. `just nox thumbnail <name> "x,y WxH"` writes the 960×540 `thumbnail.webp` from a 16:9 region of the screen.
6. `just nox lint /plugins/<name>` checks the manifest with the shell's own parser.
7. Add the plugin to the table in the root `README.md`.

## Before you say it works

Look at it: empty, loading, with data, with an error, with long text; light and dark
(`nox msg theme-mode-set light`); and with `just nox problems` clean. Say what you did not check.
