# The test container

`nox` runs this repository's plugins in a container: a real Noctalia on a headless Wayland compositor, with a virtual
2560×1440 screen, a pointer and a keyboard. It needs podman or docker, and nothing on the host's desktop.

`nox` below is [`scripts/nox`](../scripts/nox); `just nox <args>` is the same. Output goes to `.nox/`, which git
ignores.

## Look

- **Use `look`, not `shot`.** It writes a small JPEG. Give the region, as `"x,y WxH"` in screen pixels, and a width.
- To judge several states, put them side by side with ffmpeg's `hstack` and read one image.
- When `problems` shows an error you already fixed, run `nox up` again before you trust it: a reload can catch files
  half written.
- For two sessions at once, set `NOX_NAME` and `NOX_OUT`.

## Drive

| Command | Use |
| --- | --- |
| `nox msg <args>` | Any `noctalia msg` command. Faster and steadier than clicking to reach a screen |
| `nox click x y [button]` | Button 3 is right, 2 is middle |
| `nox move x y [ms]`, `nox drag x1 y1 x2 y2 [ms]`, `nox scroll up\|down [n]` | Hover, reorder, scroll |
| `nox type <text>`, `nox key <Key>` | Keyboard, into the focused field |
| `nox log [n]`, `nox sh [cmd]` | The shell's log, a command inside |
| `nox help` | Everything else |

## Motion

```sh
NOX_CROP=820:900:870:0 just nox record open 2 msg panel-toggle 8-six/grafana:dashboard
```

This prints the pace of the frames and writes `.nox/open-sheet.jpg`, twelve moments of the animation in one image. The
container has no GPU, so the CPU draws 2560×1440 and the frame rate is far below a real desktop. Compare before and
after, and judge what each frame looks like.

## Fixtures

[`fixtures/`](../fixtures/)`<plugin>/` prepares the session for one plugin and does not ship with it:

- `noctalia.toml`, the only file it needs: the shell's configuration, with the plugin enabled and its widgets placed.
- `setup.sh` runs before the shell starts, with the scenario in `$NOX_SCENARIO`. Start mock servers and seed data
  here, and return: what must stay runs in the background.

`nox up grafana <scenario>` takes `first` (nothing configured), `empty`, `badauth`, `legacy` (data of the old plugin
to migrate), `heavy` (answers of megabytes that come late), `crowd` (many cards with many series), `showcase` (the cards of the README pictures) or `data`. Without one, it has a card of every type. A new
branch of the plugin that needs its own data gets a scenario here.

## Real services

The container has no network, so a test cannot reach a real service by accident. Test against a real one only when the
user asks, and only by reading: `NOX_NET=host NOX_DATA=<folder> nox up grafana data`. What you see there is private:
keep the folder and its pictures out of the repository.
